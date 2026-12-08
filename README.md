# fnox-experiment

A pretext project for a blog post about local development secrets, [fnox](https://fnox.jdx.dev)
and Bitwarden. The app is a few lines of Node.js. What matters is how its token reaches it.

- `PARTNER_API_TOKEN`: used at run time by the `/catalog` route.

The history tells the story, one tag per step:

| Tag | Where the tokens live |
| --- | --- |
| `step-1-env-local` | In plaintext, in `.env.local` |
| `step-2-fnox` | In Bitwarden, read through fnox with an exported session key |
| `step-3-ephemeral-session` | In Bitwarden, read by a script that unlocks and locks the vault around one read |

## Step 1: `.env.local`

```bash
cp .env.local.dist .env.local   # then paste the value
make partner-api                # in a first terminal
make start                      # in a second one
curl localhost:3000/catalog
```

Any process running as you can read `.env.local`. That includes a coding agent.

## Step 2: fnox And Bitwarden

`fnox.toml` holds names only. Each secret is a Bitwarden Login item named `MYAPP_DEV_<VARIABLE>`,
with the value in its password field. You need `fnox`, `bw` and `jq` installed.

```bash
bw login
export BW_SESSION="$(bw unlock --raw)"
make start
```

`.env.local` is gone. But the session key now sits in your shell, and it opens the whole vault,
not only this project's items. See for yourself:

```bash
./bin/agent-view.sh
```

## Step 3: A Session That Lasts One Read

`bin/vault.sh` replaces the exported session key. It asks for the master password, reads the
secrets the target needs, locks the vault, and only then starts the command. The command gets its
secrets and no session key.

```bash
make install-vault-tools    # pinned, checksum-verified fnox and bw, outside of PATH
./bin/vault.sh bw login     # once
make vault-check            # says what is missing and how to fix it

make start                  # no secret, no prompt: the app boots, /catalog answers 503
SECRETS=1 make start        # asks for the master password, /catalog works
```

Without a terminal (an agent's shell, CI), the script asks nothing and stops with a message.
`AGENTS.md` holds the rules for a coding agent working in this repository.

`make test` runs the script against stub `bw` and `fnox` binaries. It checks the order of the
calls (unlock, read, lock, then the command) and never touches a real vault.

What this does not do: once `SECRETS=1 make start` runs, the token is in the environment of the
app, and any process of the same user can read it there. The script shortens the life of the key
to the whole vault. It does not hide a secret from a process that runs as you.
