# fnox-experiment

A pretext project for a blog post about local development secrets, [fnox](https://fnox.jdx.dev)
and Bitwarden. The app is a few lines of Node.js. What matters is how its token reaches it.

- `PARTNER_API_TOKEN`: used at run time by the `/catalog` route.

The history tells the story, one tag per step:

| Tag | Where the tokens live |
| --- | --- |
| `step-1-env-local` | In plaintext, in `.env.local` |
| `step-2-fnox` | In Bitwarden, read through fnox with an exported session key |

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
