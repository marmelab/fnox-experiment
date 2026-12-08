#!/usr/bin/env bash
# Tests bin/vault.sh against stub bw and fnox binaries, under a pseudo-terminal (script(1), Linux
# util-linux syntax). The real bw and fnox are never called, and no real secret is involved.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "${ROOT}"
export VAULT_TOOLS_DIR="${ROOT}/test/stubs"
STUB_STATE_DIR="$(mktemp -d)"
export STUB_STATE_DIR
trap 'rm -rf "${STUB_STATE_DIR}"' EXIT
unset BW_SESSION FNOX_BW_SESSION PARTNER_API_TOKEN

TRICKY='p@ss "w0rd" $HOME '"'"'x'"'"' =1'
failures=0

reset() {
    echo "${1:-locked}" > "${STUB_STATE_DIR}/state"
    : > "${STUB_STATE_DIR}/log"
    rm -rf "${STUB_STATE_DIR}/values"
    mkdir "${STUB_STATE_DIR}/values"
    printf '%s' "${TRICKY}" > "${STUB_STATE_DIR}/values/PARTNER_API_TOKEN"
}

# in_terminal PASSWORD COMMAND: runs COMMAND with a terminal on stdin and types PASSWORD in it.
in_terminal() {
    output="$(printf '%s\n' "$1" | script -qec "$2" /dev/null 2>&1 | tr -d '\r')"
}

calls() {
    tr '\n' ';' < "${STUB_STATE_DIR}/log"
}

expect() { # description, actual, expected substring
    case "$2" in
        *"$3"*) echo "ok    $1" ;;
        *)
            echo "FAIL  $1"
            echo "      expected to find: $3"
            echo "      in: $2"
            failures=$((failures + 1))
            ;;
    esac
}

refute() { # description, actual, forbidden substring
    case "$2" in
        *"$3"*)
            echo "FAIL  $1"
            echo "      did not expect: $3"
            echo "      in: $2"
            failures=$((failures + 1))
            ;;
        *) echo "ok    $1" ;;
    esac
}

# The command under test writes to the call log, so its place in the order is visible.
PROBE="${STUB_STATE_DIR}/probe.sh"
cat > "${PROBE}" << 'EOF'
#!/usr/bin/env bash
echo "command starts [session: ${BW_SESSION:-none}]" >> "${STUB_STATE_DIR}/log"
[ "${PARTNER_API_TOKEN:-}" = "$(cat "${STUB_STATE_DIR}/values/PARTNER_API_TOKEN" 2>/dev/null)" ] && echo "value intact"
EOF
chmod +x "${PROBE}"

reset
in_terminal "stub master password" "./bin/vault.sh run PARTNER_API_TOKEN -- ${PROBE}"
expect "unlock, read, lock, then the command" "$(calls)" \
    "bw status;bw unlock --raw;fnox exec --only PARTNER_API_TOKEN -- bash -c"
expect "the vault is locked before the command starts" "$(calls)" "bw lock;command starts [session: none];"
expect "a value with quotes, spaces and a dollar survives" "${output}" "value intact"
expect "the vault ends up locked" "$(cat "${STUB_STATE_DIR}/state")" "locked"

reset
in_terminal "wrong" "./bin/vault.sh run PARTNER_API_TOKEN -- ${PROBE}"
expect "a wrong master password stops everything" "${output}" "Bitwarden did not unlock."
refute "a wrong master password does not run the command" "$(calls)" "command starts"

reset
output="$(./bin/vault.sh run PARTNER_API_TOKEN -- "${PROBE}" < /dev/null 2>&1)"
expect "without a terminal, nothing is asked" "${output}" "there is no terminal to type it in"
refute "without a terminal, no unlock is tried" "$(calls)" "bw unlock"
refute "without a terminal, the command does not run" "$(calls)" "command starts"

reset
output="$(PARTNER_API_TOKEN=from-shell ./bin/vault.sh run PARTNER_API_TOKEN -- "${PROBE}" < /dev/null 2>&1)"
expect "a value from the shell wins and is announced" "${output}" "taken from the shell, not from Bitwarden"
refute "a value from the shell means no call to bw" "$(calls)" "bw "

reset
export BW_SESSION="STALE_SESSION"
in_terminal "stub master password" "./bin/vault.sh run PARTNER_API_TOKEN -- ${PROBE}"
unset BW_SESSION
expect "a stale exported session is not used" "$(calls)" "fnox exec --only PARTNER_API_TOKEN"
refute "a stale exported session is not used (2)" "$(calls)" "STALE_SESSION"
expect "a stale exported session does not reach the command" "$(calls)" "command starts [session: none]"

reset
rm "${STUB_STATE_DIR}/values/PARTNER_API_TOKEN"
in_terminal "stub master password" "./bin/vault.sh run PARTNER_API_TOKEN -- ${PROBE}"
expect "a required secret that fnox did not inject is an error" "${output}" "Bitwarden did not provide: PARTNER_API_TOKEN"
refute "and the command does not run" "$(calls)" "command starts"

reset unauthenticated
in_terminal "stub master password" "./bin/vault.sh run PARTNER_API_TOKEN -- ${PROBE}"
expect "not logged in: says how to log in" "${output}" "Not logged in to Bitwarden"
refute "not logged in: no unlock is tried" "$(calls)" "bw unlock"

reset
in_terminal "stub master password" "./bin/vault.sh check"
expect "check lists a readable secret" "${output}" "ok       PARTNER_API_TOKEN"
expect "check locks the vault again" "$(calls)" "bw lock;"

reset
expect "make start reads nothing from the vault" "$(make -n start)" "node src/app.js"
refute "make start reads nothing from the vault (2)" "$(make -n start)" "vault.sh"
expect "SECRETS=1 make start reads the runtime token" "$(SECRETS=1 make -n start)" \
    "./bin/vault.sh run PARTNER_API_TOKEN -- node src/app.js"

echo
if [ "${failures}" -gt 0 ]; then
    echo "${failures} failure(s)"
    exit 1
fi
echo "all good"
