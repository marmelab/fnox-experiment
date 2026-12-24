#!/usr/bin/env bash
# Tests bin/vault.sh against stub bw and fnox binaries, under a pseudo-terminal (script(1), Linux
# util-linux syntax). The real bw and fnox are never called, and no real secret is involved.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "${ROOT}"
export VAULT_TOOLS_DIR="${ROOT}/test/stubs"
STUB_STATE_DIR="$(mktemp -d)"
export STUB_STATE_DIR
export VAULT_PROXY_DIR="${STUB_STATE_DIR}/proxy"
trap './bin/vault.sh proxy-stop > /dev/null; rm -rf "${STUB_STATE_DIR}"' EXIT
unset BW_SESSION FNOX_BW_SESSION PARTNER_API_TOKEN STUB_FNOX_DELAY
# These tests play the developer. When an agent runs them, its marker would stop every prompt;
# one test below puts it back on purpose.
unset CLAUDECODE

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

# ctrl_c_after SECONDS PASSWORD COMMAND: same, then presses Ctrl-C in the terminal after SECONDS.
ctrl_c_after() {
    output="$({ printf '%s\n' "$2"; sleep "$1"; printf '\003'; sleep 1; } | script -qec "$3" /dev/null 2>&1 | tr -d '\r')"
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
expect "the vault ends up locked" "state: $(cat "${STUB_STATE_DIR}/state")" "state: locked"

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

reset
output="$(CLAUDECODE=1 script -qec "./bin/vault.sh run PARTNER_API_TOKEN -- ${PROBE}" /dev/null < /dev/null 2>&1 | tr -d '\r')"
expect "in an agent's shell, a terminal is not enough: nothing is asked" "${output}" "coding agent's shell"
refute "in an agent's shell, no unlock is tried" "$(calls)" "bw unlock"

reset
STUB_FNOX_DELAY=4 ctrl_c_after 2 "stub master password" "./bin/vault.sh run PARTNER_API_TOKEN -- ${PROBE}"
expect "Ctrl-C while the vault is open locks it again" "state: $(cat "${STUB_STATE_DIR}/state")" "state: locked"
refute "Ctrl-C while the vault is open does not run the command" "$(calls)" "command starts"

reset unauthenticated
in_terminal "stub master password" "./bin/vault.sh run PARTNER_API_TOKEN -- ${PROBE}"
expect "not logged in: says how to log in" "${output}" "Not logged in to Bitwarden"
refute "not logged in: no unlock is tried" "$(calls)" "bw unlock"

reset
in_terminal "stub master password" "./bin/vault.sh check"
expect "check lists a readable secret" "${output}" "ok       PARTNER_API_TOKEN"
expect "check lists a missing optional secret" "${output}" "skipped  DEMO_ECHO_TOKEN"
expect "check locks the vault again" "$(calls)" "bw lock;"

reset
expect "make start reads nothing from the vault" "$(make -n start)" "./bin/vault.sh proxied"
refute "make start reads nothing from the vault (2)" "$(make -n start)" "vault.sh run"
expect "SECRETS=1 make start reads the runtime token" "$(SECRETS=1 make -n start)" \
    "./bin/vault.sh run PARTNER_API_TOKEN -- node src/app.js"

# The proxy. The probe prints what a command started behind it gets.
PROXY_PROBE="${STUB_STATE_DIR}/proxy-probe.sh"
cat > "${PROXY_PROBE}" << 'PROBE_END'
#!/usr/bin/env bash
echo "token: ${PARTNER_API_TOKEN:-none}"
echo "proxy: ${HTTPS_PROXY:-none}"
echo "partner: ${PARTNER_API_URL:-default}"
echo "session: ${BW_SESSION:-none}"
PROBE_END
chmod +x "${PROXY_PROBE}"

reset
output="$(PARTNER_API_TOKEN=leftover ./bin/vault.sh proxied PARTNER_API_URL=https://echo.example -- "${PROXY_PROBE}" 2>&1)"
expect "without a proxy, proxied runs the command without a token" "${output}" "token: none"
expect "a token left in the shell is dropped, and that is said" "${output}" "PARTNER_API_TOKEN: ignored"
expect "without a proxy, the extra variables are not set" "${output}" "partner: default"
expect "without a proxy, proxied says so" "${output}" "No proxy running"

reset
output="$(./bin/vault.sh proxy-start < /dev/null 2>&1)"
expect "without a terminal, the proxy does not start" "${output}" "there is no terminal to type it in"
refute "without a terminal, no unlock is tried for the proxy" "$(calls)" "bw unlock"

reset
STUB_FNOX_DELAY=5 ctrl_c_after 2 "stub master password" "./bin/vault.sh proxy-start"
expect "Ctrl-C during proxy-start says the vault is locked" "${output}" "the vault is locked again"
expect "Ctrl-C during proxy-start locks the vault" "state: $(cat "${STUB_STATE_DIR}/state")" "state: locked"
sleep 4
refute "Ctrl-C during proxy-start leaves no proxy behind" "$(pgrep -fa "${ROOT}/bin/proxy-hold.sh" || true)" "proxy-hold"
refute "Ctrl-C during proxy-start leaves no start lock" "$(ls "${VAULT_PROXY_DIR}")" "starting"

reset
mkdir -p "${VAULT_PROXY_DIR}/starting"
in_terminal "stub master password" "./bin/vault.sh proxy-start"
rmdir "${VAULT_PROXY_DIR}/starting"
expect "one proxy-start at a time" "${output}" "Another make start-proxy is running"
refute "a second proxy-start in parallel asks for nothing" "$(calls)" "bw unlock"

reset
in_terminal "stub master password" "./bin/vault.sh proxy-start"
expect "proxy-start: unlock, start the proxy, lock" "$(calls)" \
    "bw unlock --raw;fnox --no-daemon proxy run --no-sandbox -- "
expect "proxy-start: the vault is locked once the proxy runs" "state: $(cat "${STUB_STATE_DIR}/state")" "state: locked"
expect "proxy-start says how to stop it" "${output}" "make stop-proxy"
read -r _ proxy_session _ proxy_pid < "${STUB_STATE_DIR}/proxy-session"
expect "the proxy leads a session of its own, safe from the terminal's SIGHUP" \
    "session ${proxy_session}" "session ${proxy_pid}"
refute "the proxy files hold no real token" "$(cat "${VAULT_PROXY_DIR}/env")" "${TRICKY}"
refute "the proxy files hold no session key" "$(cat "${VAULT_PROXY_DIR}/env")" "STUB_SESSION"
expect "the proxy files are for my eyes only" "$(stat -c %a "${VAULT_PROXY_DIR}/env")" "600"
expect "fnox's log is for my eyes only" "$(stat -c %a "${VAULT_PROXY_DIR}/log")" "600"
expect "plain HTTP goes through the proxy too" "$(cat "${VAULT_PROXY_DIR}/env")" "HTTP_PROXY=http://fnox:"
refute "no start lock is left once the proxy runs" "$(ls "${VAULT_PROXY_DIR}")" "starting"

: > "${STUB_STATE_DIR}/log"
in_terminal "" "./bin/vault.sh proxy-start"
expect "a second proxy-start finds the running one" "${output}" "already running"
refute "a second proxy-start asks for nothing" "$(calls)" "bw unlock"

output="$(BW_SESSION=STALE ./bin/vault.sh proxied PARTNER_API_URL=https://echo.example -- "${PROXY_PROBE}" < /dev/null 2>&1)"
expect "behind the proxy, the command gets a placeholder" "${output}" "token: FNOX_PLACEHOLDER_PARTNER_API_TOKEN"
expect "behind the proxy, the command goes through it" "${output}" "proxy: http://fnox:stub-proxy-password@127.0.0.1:9"
expect "behind the proxy, the extra variables are set" "${output}" "partner: https://echo.example"
expect "behind the proxy, no session key reaches the command" "${output}" "session: none"
refute "behind the proxy, nothing is asked" "$(calls)" "bw unlock"

output="$(PARTNER_API_TOKEN=leftover ./bin/vault.sh proxied -- "${PROXY_PROBE}" < /dev/null 2>&1)"
expect "behind the proxy, a token left in the shell loses to the placeholder" "${output}" "token: FNOX_PLACEHOLDER"

echo "$$" > "${VAULT_PROXY_DIR}/pid.real"
mv "${VAULT_PROXY_DIR}/pid" "${VAULT_PROXY_DIR}/pid.hold"
mv "${VAULT_PROXY_DIR}/pid.real" "${VAULT_PROXY_DIR}/pid"
output="$(./bin/vault.sh proxied -- "${PROXY_PROBE}" < /dev/null 2>&1)"
expect "a pid that is not the proxy's does not pass for a running proxy" "${output}" "No proxy running"
mv "${VAULT_PROXY_DIR}/pid.hold" "${VAULT_PROXY_DIR}/pid"

output="$(./bin/vault.sh proxy-stop 2>&1)"
expect "proxy-stop stops it" "${output}" "The proxy is stopped."
output="$(./bin/vault.sh proxied -- "${PROXY_PROBE}" 2>&1)"
expect "after proxy-stop, no placeholder any more" "${output}" "token: none"

# Demo mode, in a scratch repository so a demo mode of the developer is left alone.
DEMO_REPO="${STUB_STATE_DIR}/demo-repo"
mkdir -p "${DEMO_REPO}/bin" "${DEMO_REPO}/test/stubs"
cp bin/demo-vault.sh "${DEMO_REPO}/bin/"
cp test/stubs/bw "${DEMO_REPO}/test/stubs/"
git -C "${DEMO_REPO}" init -q
output="$(cd "${DEMO_REPO}" && ./bin/demo-vault.sh on 2>&1)"
expect "demo-vault on gives the password" "${output}" "the master password is: demo"
expect "demo-vault on puts made-up values in fnox.local.toml" "$(cat "${DEMO_REPO}/fnox.local.toml")" 'type = "plain"'
expect "demo-vault on starts with a locked fake vault" "state: $(cat "${DEMO_REPO}/var/demo-vault/state")" "state: locked"
output="$(cd "${DEMO_REPO}" && printf 'demo\n' | STUB_STATE_DIR=var/demo-vault STUB_PASSWORD=demo var/demo-vault/bin/bw unlock --raw 2>&1)"
expect "the fake bw opens with the password demo" "${output}" "STUB_SESSION"
output="$(cd "${DEMO_REPO}" && ./bin/demo-vault.sh off 2>&1)"
expect "demo-vault off says so" "${output}" "Demo vault off"
refute "demo-vault off removes the demo values" "$(ls -A "${DEMO_REPO}")" "fnox.local.toml"
echo '[secrets]' > "${DEMO_REPO}/fnox.local.toml"
output="$(cd "${DEMO_REPO}" && ./bin/demo-vault.sh on 2>&1)"
expect "demo-vault on leaves a fnox.local.toml of the developer alone" "${output}" "is not the demo one"
expect "demo-vault on leaves a fnox.local.toml of the developer alone (2)" "$(cat "${DEMO_REPO}/fnox.local.toml")" "[secrets]"
(cd "${DEMO_REPO}" && ./bin/demo-vault.sh off > /dev/null)
expect "demo-vault off leaves a fnox.local.toml of the developer alone" "$(cat "${DEMO_REPO}/fnox.local.toml")" "[secrets]"

# The fake vault of demo mode, read through the stub bw.
rm "${DEMO_REPO}/fnox.local.toml"
(cd "${DEMO_REPO}" && ./bin/demo-vault.sh on > /dev/null)
FAKE="${DEMO_REPO}/var/demo-vault"
fake_bw() { STUB_STATE_DIR="${FAKE}" BW_SESSION="" "${FAKE}/bin/bw" "$@" 2>&1; }
expect "demo-vault on writes a fake vault of 5 items" "$(jq length "${FAKE}/items.json")" "5"
expect "bw list items refuses a locked vault" "$(fake_bw list items --session STUB_SESSION)" "Vault is locked."
echo unlocked > "${FAKE}/state"
expect "bw list items refuses a wrong session" "$(fake_bw list items --session nope)" "Vault is locked."
output="$(fake_bw list items --session STUB_SESSION)"
expect "bw list items prints every item" "$(jq length <<< "${output}")" "5"
output="$(fake_bw list items --search partner_api_token --session STUB_SESSION)"
expect "bw list items --search matches names, case-insensitive" "$(jq -r '[.[].name] | join(",")' <<< "${output}")" "MYAPP_DEV_PARTNER_API_TOKEN,MYAPP_PROD_PARTNER_API_TOKEN"
expect "bw list items prints the passwords, like the real one" "${output}" "prod-partner-7f3a9c"
expect "bw get password reads an exact name" "$(STUB_STATE_DIR="${FAKE}" BW_SESSION=STUB_SESSION "${FAKE}/bin/bw" get password MYAPP_DEV_PARTNER_API_TOKEN)" "demo-partner-token-1234"
expect "bw get refuses an ambiguous name" "$(fake_bw get password PARTNER --session STUB_SESSION)" "More than one result"
expect "bw get says when nothing matches" "$(fake_bw get item NOPE --session STUB_SESSION)" "Not found."
(cd "${DEMO_REPO}" && ./bin/demo-vault.sh off > /dev/null)
refute "demo-vault off removes the fake vault" "$(ls -A "${DEMO_REPO}/var" 2> /dev/null)" "demo-vault"

echo
if [ "${failures}" -gt 0 ]; then
    echo "${failures} failure(s)"
    exit 1
fi
echo "all good"
