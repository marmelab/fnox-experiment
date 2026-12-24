#!/usr/bin/env bash
# Local secrets through fnox and Bitwarden (fnox.toml). Never prints a secret value.
#
# usage:
#   vault.sh check                      say what is missing to read the secrets, and how to fix it
#   vault.sh run NAME... -- COMMAND     read the named secrets, lock the vault, then run COMMAND
#   vault.sh proxy-start|proxy-stop     start or stop the fnox proxy that holds the tokens of the
#                                       [[proxy.rules]] of fnox.toml (start asks for the password)
#   vault.sh proxied [NAME=VALUE...] -- COMMAND
#                                       run COMMAND behind that proxy, with placeholders and the
#                                       given variables, or as it is when no proxy runs
#   vault.sh bw|fnox ARGS...            run the pinned bw or fnox (e.g. `vault.sh bw login`)
#
# The vault is unlocked for the time of one read: `run`, `check` and `proxy-start` ask for the
# master password, read, then lock again. COMMAND starts after the lock, with the secrets it asked
# for and no session key. A session key opens the whole vault, and any process of the same user can read it
# from a running command's environment.
# Without a terminal (CI), or in a coding agent's shell (CLAUDECODE set), nothing is asked and
# the command stops.
set -euo pipefail

ROOT="$(git rev-parse --show-toplevel)"
SELF="./bin/vault.sh"
TOOLS_DIR="${VAULT_TOOLS_DIR:-$(git rev-parse --path-format=absolute --git-common-dir)/vault-tools}"
# The pinned binaries first, then whatever the developer installed. fnox finds bw through PATH.
PATH="${TOOLS_DIR}:${PATH}"
# Demo mode (make demo-vault): a fake bw with the master password `demo`, made-up values in
# fnox.local.toml. fnox stays the real one.
if [ -d "${ROOT}/var/demo-vault" ] && [ -z "${VAULT_TOOLS_DIR:-}" ]; then
    PATH="${ROOT}/var/demo-vault/bin:${PATH}"
    export STUB_STATE_DIR="${ROOT}/var/demo-vault" STUB_PASSWORD="demo"
    DEMO_VAULT=1
    echo "(demo vault: no Bitwarden, the master password is demo)" >&2
fi
export PATH
CALLER_DIR="${PWD}"
cd "${ROOT}"

secret_lines() {
    awk '/^\[/ { in_secrets = ($0 == "[secrets]") } in_secrets && /^[A-Z0-9_]+[ ]*=/' fnox.toml
}

names() {
    secret_lines | awk '{print $1}'
}

is_optional() {
    secret_lines | grep -E "^$1[ ]*=" | grep -q 'if_missing = "ignore"'
}

item_of() {
    secret_lines | grep -E "^$1[ ]*=" | sed -E 's/.*value = "([^"]*)".*/\1/'
}

# unauthenticated, locked or unlocked. Empty when bw is missing or does not answer.
vault_status() {
    bw status 2>/dev/null | grep -o '"status":"[a-z]*"' | cut -d'"' -f4 || true
}

# Says why Bitwarden cannot be read from here and returns 1, or returns 0 when only the master
# password is missing. This script looks at `bw status` itself and does not count on fnox to
# report a locked vault.
diagnose_access() {
    local missing=""
    command -v fnox >/dev/null 2>&1 || missing="fnox"
    command -v bw >/dev/null 2>&1 || missing="${missing:+${missing} and }bw"
    if [ -n "${missing}" ]; then
        echo "${missing} not installed. Run:"
        echo "  make install-vault-tools"
        return 1
    fi

    case "$(vault_status)" in
        locked | unlocked) ;;
        unauthenticated)
            echo "Not logged in to Bitwarden. Run, in your own terminal:"
            echo "  ${SELF} bw login"
            return 1
            ;;
        *)
            echo "bw status did not answer. Run it to see why:"
            echo "  ${SELF} bw status"
            return 1
            ;;
    esac

    # A terminal is not proof of a human: an agent can get one (the terminal tools of its app, or
    # `script`). Claude Code sets CLAUDECODE in the shells it starts, so nothing is asked there.
    if [ -n "${CLAUDECODE:-}" ]; then
        echo "This looks like a coding agent's shell (CLAUDECODE is set): no master password is asked here."
        echo "The developer has to run this make command in their own terminal."
        return 1
    fi
    if ! [ -t 0 ]; then
        echo "The master password is needed and there is no terminal to type it in."
        echo "The developer has to run this make command in their own terminal."
        return 1
    fi
}

lock_vault() {
    bw lock >/dev/null 2>&1 || echo "Could not lock the vault again, run: ${SELF} bw lock" >&2
}

# Ctrl-C, or the terminal closing, while the vault is open: lock it before leaving, and do not
# leave a half-started proxy behind.
on_vault_interrupt() {
    trap - INT TERM HUP
    abort_proxy_launch
    lock_vault
    echo "Interrupted: the vault is locked again." >&2
    exit 130
}

# Outside demo mode, the next prompt unlocks the developer's real vault: say it loud before.
warn_real_vault() {
    [ -z "${DEMO_VAULT:-}" ] || return 0
    local red=$'\e[1;41;97m' yellow=$'\e[1;33m' reset=$'\e[0m'
    [ -t 2 ] || { red=''; yellow=''; reset=''; }
    {
        echo
        echo "${red}                                                                            ${reset}"
        echo "${red}   WARNING: THIS UNLOCKS YOUR REAL BITWARDEN VAULT                          ${reset}"
        echo "${red}                                                                            ${reset}"
        echo
        echo "The demo vault is off, so the next prompt asks for your real master password,"
        echo "and the whole vault of your account stays open while fnox reads from it."
        echo
        echo "${yellow}To try the demo without your vault:${reset} press Ctrl-C, then run"
        echo
        echo "    make demo-vault      (a fake vault, the master password is: demo)"
        echo
        echo "and run this command again. Back to Bitwarden later with: make demo-vault-off"
        echo
    } >&2
}

# with_vault COMMAND...: asks for the master password, runs COMMAND with the session, locks again,
# Ctrl-C included.
with_vault() {
    local session status=0
    trap on_vault_interrupt INT TERM HUP
    warn_real_vault
    echo "Bitwarden master password, only if you ran this command yourself (the vault is locked again right after):" >&2
    if ! session="$(bw unlock --raw)" || [ -z "${session}" ]; then
        trap - INT TERM HUP
        echo "Bitwarden did not unlock." >&2
        return 1
    fi
    BW_SESSION="${session}" "$@" || status=$?
    lock_vault
    trap - INT TERM HUP
    return "${status}"
}

check_secrets() {
    local name failed=0
    for name in $(names); do
        if fnox get "${name}" >/dev/null 2>&1; then
            echo "ok       ${name}"
        elif is_optional "${name}"; then
            echo "skipped  ${name} (optional, no Bitwarden item $(item_of "${name}"))"
        else
            echo "MISSING  ${name} (no Bitwarden item $(item_of "${name}"))"
            failed=1
        fi
    done

    if [ "${failed}" = 1 ]; then
        echo
        echo "For each MISSING secret, create a Login item in Bitwarden with that name and the"
        echo "secret in its password field, then: ${SELF} bw sync"
        return 1
    fi
    echo "All required secrets are readable."
}

check() {
    diagnose_access || return 1
    with_vault check_secrets
}

# Runs inside `fnox exec`: prints `NAME=<base64>` for each secret that has a value, so that a
# value with spaces, quotes or newlines survives the trip back to this script.
# shellcheck disable=SC2016
EMIT='for name in "$@"; do
    value="${!name:-}"
    [ -z "${value}" ] || printf "%s=%s " "${name}" "$(printf %s "${value}" | base64 | tr -d "\n")"
done'

run() {
    local name wanted="" only="" loaded="" word missing=""
    local -a secrets=()
    while [ "$#" -gt 0 ] && [ "$1" != "--" ]; do
        secrets+=("$1")
        shift
    done
    if [ "${#secrets[@]}" = 0 ] || [ "$#" -lt 2 ]; then
        echo "usage: ${SELF} run NAME... -- COMMAND" >&2
        return 2
    fi
    shift

    # A value already in the shell wins, and says so: a forgotten export must not pass for Bitwarden.
    for name in "${secrets[@]}"; do
        if [ -n "${!name:-}" ]; then
            echo "${name}: taken from the shell, not from Bitwarden" >&2
        else
            wanted="${wanted} ${name}"
            only="${only} --only ${name}"
        fi
    done

    if [ -n "${wanted}" ]; then
        diagnose_access >&2 || return 1
        # shellcheck disable=SC2086
        loaded="$(with_vault fnox exec ${only} -- bash -c "${EMIT}" _ ${wanted})" || return 1
        # The vault is locked again from here on.
        for word in ${loaded}; do
            export "${word%%=*}=$(printf %s "${word#*=}" | base64 --decode)"
        done
        for name in ${wanted}; do
            [ -n "${!name:-}" ] || is_optional "${name}" || missing="${missing} ${name}"
        done
        if [ -n "${missing}" ]; then
            echo "Bitwarden did not provide:${missing}. Run \`make vault-check\` to see which item is missing." >&2
            return 1
        fi
    fi

    exec "$@"
}

# The proxy: `fnox proxy run` reads the tokens of its rules once, keeps them in memory, and gives
# its child (bin/proxy-hold.sh) a placeholder for each. The vault is locked again as soon as the
# child has written down the proxy address and the placeholders. Commands started later get those,
# never the token, and need no password.
PROXY_DIR="${VAULT_PROXY_DIR:-${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}/fnox-experiment-proxy-$(id -u)}"
LAUNCHING_PID=""
STARTING_LOCK=""

# The pid of bin/proxy-hold.sh, if it still runs. The name check keeps a reused pid (after a reboot,
# with a stale pid file) from passing for the proxy, and from being killed by proxy-stop.
hold_pid() {
    local pid
    [ -f "${PROXY_DIR}/pid" ] || return 1
    pid="$(cat "${PROXY_DIR}/pid")"
    case "$(ps -o args= -p "${pid}" 2>/dev/null)" in
        *bin/proxy-hold.sh*) ;;
        *) return 1 ;;
    esac
    echo "${pid}"
}

proxy_running() {
    [ -f "${PROXY_DIR}/env" ] && hold_pid > /dev/null
}

clear_proxy_files() {
    rm -f "${PROXY_DIR}/env" "${PROXY_DIR}/pid"
}

release_starting_lock() {
    [ -z "${STARTING_LOCK}" ] || rmdir "${STARTING_LOCK}" 2>/dev/null || true
    STARTING_LOCK=""
}

abort_proxy_launch() {
    local pid
    if [ -n "${LAUNCHING_PID}" ]; then
        kill "${LAUNCHING_PID}" 2>/dev/null || true
        if pid="$(hold_pid)"; then
            kill "${pid}" 2>/dev/null || true
        fi
        clear_proxy_files
        LAUNCHING_PID=""
    fi
    release_starting_lock
}

launch_proxy() {
    local waited=0
    # The proxy must outlive the terminal that starts it. When that terminal goes away, every process
    # of its session gets a SIGHUP, and fnox stops on it even under nohup. So fnox starts in a session
    # of its own, with no terminal to hang up: setsid on Linux, perl's POSIX::setsid elsewhere.
    local -a detach=(nohup)
    if command -v setsid > /dev/null 2>&1; then
        detach=(setsid)
    elif command -v perl > /dev/null 2>&1; then
        detach=(perl -MPOSIX -e 'POSIX::setsid() or die "setsid: $!\n"; exec @ARGV or die "exec: $!\n"')
    fi
    # fnox's own messages, for my eyes only.
    : > "${PROXY_DIR}/log"
    chmod 600 "${PROXY_DIR}/log"
    # FNOX_AUDIT records each secret read and each request the proxy handles, never a value.
    FNOX_AUDIT=on FNOX_AUDIT_PATH="${ROOT}/var/proxy-audit.log" \
        "${detach[@]}" fnox --no-daemon proxy run --no-sandbox -- "${ROOT}/bin/proxy-hold.sh" "${PROXY_DIR}" \
        >> "${PROXY_DIR}/log" 2>&1 < /dev/null &
    LAUNCHING_PID=$!
    until proxy_running; do
        if ! kill -0 "${LAUNCHING_PID}" 2>/dev/null || [ "${waited}" -ge 30 ]; then
            echo "The proxy did not start. The end of ${PROXY_DIR}/log:" >&2
            tail -n 5 "${PROXY_DIR}/log" >&2
            abort_proxy_launch
            return 1
        fi
        sleep 1
        waited=$((waited + 1))
    done
    LAUNCHING_PID=""
}

proxy_start() {
    if proxy_running; then
        echo "The proxy is already running."
        return 0
    fi
    diagnose_access >&2 || return 1
    mkdir -p "${PROXY_DIR}" var
    chmod 700 "${PROXY_DIR}"
    # One start at a time: a second one would ask for the password again and race on the files.
    if ! mkdir "${PROXY_DIR}/starting" 2>/dev/null; then
        echo "Another make start-proxy is running. If none is, remove ${PROXY_DIR}/starting." >&2
        return 1
    fi
    STARTING_LOCK="${PROXY_DIR}/starting"
    clear_proxy_files
    if ! with_vault launch_proxy; then
        release_starting_lock
        return 1
    fi
    release_starting_lock
    echo "The proxy runs. make start now gives the app a placeholder. Stop it with make stop-proxy."
}

proxy_stop() {
    local pid
    if pid="$(hold_pid)"; then
        kill "${pid}"
    fi
    clear_proxy_files
    echo "The proxy is stopped."
}

proxied() {
    local -a assignments=()
    local line name
    while [ "$#" -gt 0 ] && [ "$1" != "--" ]; do
        assignments+=("$1")
        shift
    done
    if [ "$#" -lt 2 ]; then
        echo "usage: ${SELF} proxied [NAME=VALUE...] -- COMMAND" >&2
        return 2
    fi
    shift
    # A token left in the shell must not reach the command: here it gets a placeholder or nothing.
    for name in $(names); do
        if [ -n "${!name:-}" ]; then
            echo "${name}: ignored, make start never takes a token from the shell (SECRETS=1 does)" >&2
        fi
        unset "${name}"
    done
    if ! proxy_running; then
        echo "No proxy running: starting without secrets (make start-proxy to use one)." >&2
        exec "$@"
    fi
    while IFS= read -r line; do
        export "${line?}"
    done < "${PROXY_DIR}/env"
    [ "${#assignments[@]}" = 0 ] || export "${assignments[@]}"
    echo "Behind the fnox proxy: the tokens are placeholders." >&2
    exec "$@"
}

command="${1:-}"
[ "$#" -gt 0 ] && shift
case "${command}" in
    # A session the developer exported is not used, and not handed to COMMAND either.
    check | run | proxy-start | proxied) unset BW_SESSION FNOX_BW_SESSION ;;
esac
case "${command}" in
    check) check ;;
    run) run "$@" ;;
    proxy-start) proxy_start ;;
    proxy-stop) proxy_stop ;;
    proxied) proxied "$@" ;;
    bw | fnox)
        if ! command -v "${command}" >/dev/null 2>&1; then
            echo "${command} not installed. Run: make install-vault-tools" >&2
            exit 1
        fi
        # From where it was called, so fnox reads the fnox.toml of that directory.
        cd "${CALLER_DIR}"
        exec "${command}" "$@"
        ;;
    *)
        sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//' >&2
        exit 2
        ;;
esac
