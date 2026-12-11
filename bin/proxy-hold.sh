#!/usr/bin/env bash
# Runs under `fnox proxy run` (see `bin/vault.sh proxy-start`), which gave it the proxy address, the
# proxy's certificate and the placeholders. It writes them down for `bin/vault.sh proxied`, then
# waits. The proxy lives as long as this script: stopping it stops the proxy.
set -euo pipefail
umask 077 # the proxy password is in there

DIR="$1"

{
    # All three, so that a plain HTTP call is refused by the proxy instead of going around it.
    echo "HTTPS_PROXY=${HTTPS_PROXY}"
    echo "HTTP_PROXY=${HTTP_PROXY:-${HTTPS_PROXY}}"
    echo "ALL_PROXY=${ALL_PROXY:-${HTTPS_PROXY}}"
    echo "NODE_USE_ENV_PROXY=1"
    echo "NODE_EXTRA_CA_CERTS=${NODE_EXTRA_CA_CERTS:-${SSL_CERT_FILE}}"
    # The variable of each rule (its `env`, or its secret's name), which holds a placeholder here.
    for name in $(awk '
        function flush() { if (rule) print (env != "" ? env : secret); rule = 0; env = ""; secret = "" }
        /^\[/ { flush() }
        /^\[\[proxy.rules\]\]/ { rule = 1 }
        rule && /^secret *=/ { secret = $3; gsub(/"/, "", secret) }
        rule && /^env *=/ { env = $3; gsub(/"/, "", env) }
        END { flush() }' fnox.toml); do
        echo "${name}=${!name:-}"
    done
} > "${DIR}/env.tmp.$$"
mv "${DIR}/env.tmp.$$" "${DIR}/env"
echo "$$" > "${DIR}/pid"

sleeper=""
trap '[ -z "${sleeper}" ] || kill "${sleeper}" 2>/dev/null; exit 0' TERM INT
while :; do
    sleep 3600 &
    sleeper=$!
    wait "${sleeper}" || true
done
