# Agent instructions

## Secrets

The tokens of this project live in Bitwarden and are read through `bin/vault.sh` (see `fnox.toml`).

- Never run `bw login` or `bw unlock`, directly or through `bin/vault.sh bw`.
- Never write `BW_SESSION` anywhere: not in a file, not in a command line, not in an export.
- Never print a secret, and never read the environment of a running process to find one.
- Never paste a secret value into a file such as `.env.local`.
- `make start` works without secrets. Use it for everything that does not call the partner API.
- When a command needs secrets (`SECRETS=1 make start`, `make vault-check`), stop and
  ask the developer to run it in their own terminal.
