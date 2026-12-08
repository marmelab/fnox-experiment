#!/usr/bin/env bash
# Local secrets through fnox and Bitwarden (fnox.toml). Never prints a secret value.
#
# usage:
#   vault.sh check                      say what is missing to read the secrets, and how to fix it
#   vault.sh run NAME... -- COMMAND     read the named secrets, lock the vault, then run COMMAND
#   vault.sh bw|fnox ARGS...            run the pinned bw or fnox (e.g. `vault.sh bw login`)
#
# The vault is unlocked for the time of one read: `run` and `check` ask for the master password,
# read, then lock again. COMMAND starts after the lock, with the secrets it asked for and no
# session key. A session key opens the whole vault, and any process of the same user can read it
# from a running command's environment.
# Without a terminal (an agent, CI) nothing is asked and the command stops.
set -euo pipefail

ROOT="$(git rev-parse --show-toplevel)"
SELF="./bin/vault.sh"
TOOLS_DIR="${VAULT_TOOLS_DIR:-$(git rev-parse --path-format=absolute --git-common-dir)/vault-tools}"
# The pinned binaries first, then whatever the developer installed. fnox finds bw through PATH.
PATH="${TOOLS_DIR}:${PATH}"
export PATH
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

    if ! [ -t 0 ]; then
        echo "The master password is needed and there is no terminal to type it in."
        echo "The developer has to run this make command in their own terminal."
        return 1
    fi
}

# with_vault COMMAND...: asks for the master password, runs COMMAND with the session, locks again.
with_vault() {
    local session status=0
    echo "Bitwarden master password (the vault is locked again right after):" >&2
    if ! session="$(bw unlock --raw)" || [ -z "${session}" ]; then
        echo "Bitwarden did not unlock." >&2
        return 1
    fi
    BW_SESSION="${session}" "$@" || status=$?
    bw lock >/dev/null 2>&1 || echo "Could not lock the vault again, run: ${SELF} bw lock" >&2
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

command="${1:-}"
[ "$#" -gt 0 ] && shift
case "${command}" in
    # A session the developer exported is not used, and not handed to COMMAND either.
    check | run) unset BW_SESSION FNOX_BW_SESSION ;;
esac
case "${command}" in
    check) check ;;
    run) run "$@" ;;
    bw | fnox)
        if ! command -v "${command}" >/dev/null 2>&1; then
            echo "${command} not installed. Run: make install-vault-tools" >&2
            exit 1
        fi
        exec "${command}" "$@"
        ;;
    *)
        sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//' >&2
        exit 2
        ;;
esac
