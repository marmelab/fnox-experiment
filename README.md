# fnox-experiment

A pretext project for a blog post about local development secrets, [fnox](https://fnox.jdx.dev)
and Bitwarden. The app is a few lines of Node.js. What matters is how its token reaches it.

- `PARTNER_API_TOKEN`: used at run time by the `/catalog` route.

The history tells the story, one tag per step:

| Tag | Where the tokens live |
| --- | --- |
| `step-1-env-local` | In plaintext, in `.env.local` |

## Step 1: `.env.local`

```bash
cp .env.local.dist .env.local   # then paste the value
make partner-api                # in a first terminal
make start                      # in a second one
curl localhost:3000/catalog
```

Any process running as you can read `.env.local`. That includes a coding agent.
