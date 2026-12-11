# Agent instructions

## Secrets

The tokens of this project live in Bitwarden and are read through `bin/vault.sh` (see `fnox.toml`).

- Never run `bw login` or `bw unlock`, directly or through `bin/vault.sh bw`.
- Never write `BW_SESSION` anywhere: not in a file, not in a command line, not in an export.
- Never print a secret, and never read the environment of a running process to find one.
- Never log `process.env` or a request's headers: behind the proxy, `HTTPS_PROXY` holds its password.
- Never paste a secret value into a file such as `.env.local`.
- Never run `bin/vault.sh fnox`, nor `fnox get` or `fnox exec`.
- Never run `make demo` or `bin/demo.sh`: it reads the environment of the app. It is for the developer.
- Never turn the demo mode on or off (`make demo-vault`, `make demo-vault-off`): the developer decides
  where the secrets come from.
- `make start` works without secrets. Use it for everything that does not call the partner API.
  When the developer has started the proxy (`make start-proxy`), `make start` also gets a
  placeholder for `PARTNER_API_TOKEN`, and `curl localhost:3000/catalog` works. That route is the
  only way you use the proxy.
- Never start or stop the proxy yourself, never read the files it writes (the `fnox-experiment-proxy-*`
  directory, see `PROXY_DIR` in `bin/vault.sh`), and never point a command at its address yourself.
- When a command needs secrets (`SECRETS=1 make start`, `make vault-check`,
  `make start-proxy`), stop and ask the developer to run it in their own terminal. Never get around
  a missing terminal, with `script` or anything else.
