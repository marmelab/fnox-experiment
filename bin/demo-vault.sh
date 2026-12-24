#!/usr/bin/env bash
# Demo mode: steps 3 and 4 without a Bitwarden account.
#
#   demo-vault.sh on    made-up values through fnox's plain provider (fnox.local.toml), and a fake
#                       bw whose master password is `demo`, with a fake vault of 5 items for `bw list`
#                       and `bw get`. fnox and its proxy stay the real ones.
#   demo-vault.sh off   back to Bitwarden.
#
# fnox merges fnox.local.toml over fnox.toml, so fnox.toml stays as it is.
set -euo pipefail

ROOT="$(git rev-parse --show-toplevel)"
cd "${ROOT}"
DIR="var/demo-vault"
LOCAL="fnox.local.toml"
MARK="# Written by bin/demo-vault.sh"

case "${1:-}" in
    on)
        if [ -f "${LOCAL}" ] && ! grep -qF "${MARK}" "${LOCAL}"; then
            echo "${LOCAL} exists and is not the demo one: move it away first." >&2
            exit 1
        fi
        cat > "${LOCAL}" << EOF
${MARK}. Made-up values, no Bitwarden: remove with make demo-vault-off.
[providers.demo]
type = "plain"

[secrets]
PARTNER_API_TOKEN = { provider = "demo", value = "demo-partner-token-1234" }
DEMO_ECHO_TOKEN = { provider = "demo", value = "demoecho0123token" }
EOF
        mkdir -p "${DIR}/bin"
        ln -sf "${ROOT}/test/stubs/bw" "${DIR}/bin/bw"
        echo locked > "${DIR}/state"
        : > "${DIR}/log"
        # A fake vault for `bw list` and `bw get`: more items than this project needs, as in a real one.
        item() { # NAME PASSWORD
            printf '{"object":"item","id":"%s","folderId":null,"type":1,"name":"%s","notes":null,"login":{"username":null,"password":"%s","totp":null,"uris":[]}}' \
                "demo-$(printf '%s' "$1" | tr 'A-Z_' 'a-z-')" "$1" "$2"
        }
        printf '[%s,%s,%s,%s,%s]\n' \
            "$(item MYAPP_DEV_PARTNER_API_TOKEN demo-partner-token-1234)" \
            "$(item MYAPP_DEV_DEMO_ECHO_TOKEN demoecho0123token)" \
            "$(item MYAPP_PROD_PARTNER_API_TOKEN prod-partner-7f3a9c)" \
            "$(item MYAPP_DEV_NPM_TOKEN npm_demo0000000000000000)" \
            "$(item OTHERAPP_PROD_DB_PASSWORD demo-db-password-42)" > "${DIR}/items.json"
        echo "Demo vault on: no Bitwarden, made-up values, the master password is: demo"
        echo "Back to Bitwarden with: make demo-vault-off"
        ;;
    off)
        if [ -f "${LOCAL}" ] && grep -qF "${MARK}" "${LOCAL}"; then
            rm "${LOCAL}"
        fi
        rm -rf "${DIR}"
        echo "Demo vault off: the secrets come from Bitwarden again."
        ;;
    *)
        sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//' >&2
        exit 2
        ;;
esac
