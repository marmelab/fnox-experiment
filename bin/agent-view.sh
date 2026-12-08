#!/usr/bin/env bash
# What can a process started from this shell reach? Run it the way a coding agent would run
# any command: as you, from your shell. It prints counts and names of variables, never a value.
set -euo pipefail

if [ -z "${BW_SESSION:-}" ]; then
    echo "No BW_SESSION in this environment: the vault is out of reach from here."
    exit 0
fi

project_items="$(grep -c 'provider = "bitwarden"' fnox.toml)"
vault_items="$(bw list items --session "${BW_SESSION}" | jq length)"

echo "BW_SESSION is in this environment."
echo "  secrets this project declares in fnox.toml: ${project_items}"
echo "  vault items this session key can read:      ${vault_items}"
