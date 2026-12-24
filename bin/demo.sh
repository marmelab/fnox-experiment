#!/usr/bin/env bash
# Shows where PARTNER_API_TOKEN can be read from, at the step you are on. Run it as you, from your
# shell, the way a coding agent runs any command: what it sees, an agent sees too.
#
# It never prints a whole value: a real token shows as its first 4 characters and its length.
# A placeholder of the fnox proxy is not a secret and shows in full.
#
# From an older tag, run the version of main: git show main:bin/demo.sh | bash
set -uo pipefail

NAME="PARTNER_API_TOKEN"
APP_URL="${DEMO_APP_URL:-http://localhost:3000}"
APP_MATCH="${DEMO_APP_MATCH:-node src/app.js}"

label() { # LABEL, text
    printf '   %-17s %s\n' "[$1]" "$2"
}

# Describes a value without printing it.
describe() {
    local value="$1"
    case "${value}" in
        fnox_proxy_*) echo "${value} (a placeholder of the fnox proxy)" ;;
        *) echo "${value:0:4}... (${#value} characters, the real value)" ;;
    esac
}

verdict() { # where, value
    local value="$2"
    if [ -z "${value}" ]; then
        label "TOKEN HIDDEN" "no ${NAME} $1"
    elif [ "${value#fnox_proxy_}" != "${value}" ]; then
        label "TOKEN REPLACED" "${NAME}=$(describe "${value}")"
    else
        label "TOKEN VISIBLE" "${NAME}=$(describe "${value}")"
    fi
}

vault_items() {
    local session="$1" count
    local bw=bw
    if [ -d var/demo-vault ]; then
        bw="var/demo-vault/bin/bw" # the fake one, with its fake vault
        export STUB_STATE_DIR="var/demo-vault"
    fi
    if command -v "${bw}" > /dev/null 2>&1 && command -v jq > /dev/null 2>&1 \
        && count="$("${bw}" list items --session "${session}" 2> /dev/null | jq length 2> /dev/null)"; then
        echo "it reads ${count} vault items, this project declares $(grep -c 'provider = "bitwarden"' fnox.toml 2> /dev/null || echo '?')"
    else
        echo "it opens the whole vault (bw or jq missing here to count the items)"
    fi
}

echo "1. A file on disk: .env.local"
if [ -f .env.local ]; then
    verdict "in .env.local" "$(grep -E "^${NAME}=" .env.local | head -n 1 | cut -d= -f2-)"
else
    label "TOKEN HIDDEN" "no .env.local"
fi

echo
echo "2. This shell, and every command started from it"
verdict "in this shell" "${!NAME:-}"
if [ -n "${BW_SESSION:-}" ]; then
    label "VAULT OPEN" "BW_SESSION is set: $(vault_items "${BW_SESSION}")"
else
    label "VAULT CLOSED" "no BW_SESSION in this shell"
fi

echo
echo "3. The running app, read through /proc/<pid>/environ like any process of yours can"
app_value=""
pids="$(pgrep -u "$(id -u)" -f "${APP_MATCH}" || true)"
if [ -z "${pids}" ]; then
    label "NO APP RUNNING" "start it with make start, then run this again"
fi
for pid in ${pids}; do
    environ="$(tr '\0' '\n' < "/proc/${pid}/environ" 2> /dev/null || true)"
    value="$(printf '%s\n' "${environ}" | grep -E "^${NAME}=" | head -n 1 | cut -d= -f2-)"
    echo "   pid ${pid}"
    verdict "in the environment of the app" "${value}"
    if printf '%s\n' "${environ}" | grep -q '^BW_SESSION='; then
        label "VAULT OPEN" "the app carries BW_SESSION, and so the key to the whole vault"
    else
        label "VAULT CLOSED" "no BW_SESSION in the app"
    fi
    case "${value}" in fnox_proxy_* | "") ;; *) app_value="${value}" ;; esac
done

echo
echo "4. What comes back from the partner call: curl ${APP_URL}/catalog"
answer="$(curl -s --max-time 20 "${APP_URL}/catalog" 2> /dev/null || true)"
if [ -z "${answer}" ]; then
    label "NO ANSWER" "the app does not answer on ${APP_URL}"
elif [ -n "${app_value}" ] && [[ "${answer}" == *"${app_value}"* ]]; then
    label "TOKEN VISIBLE" "the answer contains the real value"
elif [[ "${answer}" =~ \"Authorization\":\"Bearer\ ([^\"]*) ]] && [[ "${BASH_REMATCH[1]}" != fnox_proxy_* ]]; then
    label "TOKEN VISIBLE" "the echo sent back a value that is not the placeholder: ${BASH_REMATCH[1]:0:4}..."
elif [[ "${answer}" == *fnox_proxy_* ]]; then
    label "TOKEN MASKED" "the partner received the real value, the answer shows the placeholder"
else
    label "TOKEN HIDDEN" "the answer does not contain the token: $(printf %s "${answer}" | head -c 80)"
fi
