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
| `step-4-proxy` | In Bitwarden, and at run time in a fnox proxy: the app only gets a placeholder |

> [!WARNING]
> Use made-up values everywhere in this demo. No step asks you to open your real vault, and none
> should: the demo mode below plays the dangerous parts with a fake key.

## No Bitwarden Account? The Demo Mode

You don't need Bitwarden to follow along. On `main`:

```bash
make demo-vault        # made-up values, a fake bw, the master password is: demo
make demo-vault-off    # back to Bitwarden
```

The demo mode writes made-up values in `fnox.local.toml` (git-ignored), through the `plain`
provider of fnox. fnox merges that file over `fnox.toml`, so nothing tracked changes. `bin/vault.sh`
then talks to a fake `bw` (`test/stubs/bw`) whose master password is `demo`. fnox and its proxy
are the real ones. Both files are ignored by git, so the demo mode stays on when you check out an
older tag.

With a real Bitwarden account instead, create one Login item per secret of `fnox.toml`, named
`MYAPP_DEV_<VARIABLE>`, with a made-up value in its password field.

## See It For Yourself

At each step, `make demo` (or `./bin/demo.sh`) answers one question: where can the token be read
from right now? It looks where a coding agent could look, as your user: a file on disk, your
shell, the environment of the running app, and the answer of a partner call. Each line starts with
a verdict:

| Verdict | Meaning |
| --- | --- |
| `[TOKEN VISIBLE]` | The real value is readable there |
| `[TOKEN HIDDEN]` | The token is not there at all |
| `[TOKEN REPLACED]` | A placeholder of the fnox proxy is there, not the real value |
| `[TOKEN MASKED]` | The partner got the real value, and the answer shows the placeholder |
| `[VAULT OPEN]` | A Bitwarden session key is there: a real one opens the whole vault |
| `[VAULT CLOSED]` | No session key there |

The script never prints a whole token: a real value shows as its first 4 characters and its
length. It reads the environment of the app in `/proc`, which is exactly what a process of your
user can do, and what `AGENTS.md` forbids an agent. Run it yourself.

On an older tag, the script is not there yet. Run the version of `main`:

```bash
git show main:bin/demo.sh | bash
```

The outputs below are shortened to the verdicts. Counts, lengths and placeholders vary.

## Step 1: `.env.local`

```bash
git checkout step-1-env-local
cp .env.local.dist .env.local   # then type a made-up value
make partner-api                # in a first terminal
make start                      # in a second one
git show main:bin/demo.sh | bash
```

What you should see:

```
1. A file on disk: .env.local
   [TOKEN VISIBLE]   PARTNER_API_TOKEN=abcd... (20 characters, the real value)
3. The running app, read through /proc/<pid>/environ like any process of yours can
   [TOKEN HIDDEN]    no PARTNER_API_TOKEN in the environment of the app
```

The app line says hidden because Node reads `.env.local` itself (`--env-file`). It doesn't matter:
the file is enough. Any process running as you can read it, a coding agent included.

## Step 2: fnox And Bitwarden

`fnox.toml` holds names only. Each secret is a Bitwarden Login item named `MYAPP_DEV_<VARIABLE>`,
with the value in its password field. The Makefile of this step expects an unlocked vault in the
shell, the way the Bitwarden CLI documents it: `export BW_SESSION="$(bw unlock --raw)"`.

> [!CAUTION]
> Don't run that `export` with your real vault. The session key opens the whole vault, not only
> this project's items, for every command started from that shell and for the app. Any process of
> your user can read it in `/proc/<pid>/environ` until `bw lock`. That's the problem this step
> shows, so the demo plays it with a fake key.

In demo mode, with a fake session key that opens nothing:

```bash
make demo-vault                     # on main, once
git checkout step-2-fnox
rm -f .env.local
export BW_SESSION=fake-session-key  # stands for "$(bw unlock --raw)"
make start                          # in a second terminal, after the same export
git show main:bin/demo.sh | bash
```

What you should see:

```
1. A file on disk: .env.local
   [TOKEN HIDDEN]    no .env.local
2. This shell, and every command started from it
   [VAULT OPEN]      BW_SESSION is set: a real one would open the whole vault (demo vault: a fake key, nothing to read)
3. The running app, read through /proc/<pid>/environ like any process of yours can
   [TOKEN VISIBLE]   PARTNER_API_TOKEN=demo... (23 characters, the real value)
   [VAULT OPEN]      the app carries BW_SESSION, and so the key to the whole vault
```

`.env.local` is gone, but the token is still readable in the app, and with a real session key the
whole vault would be one command away, from the shell and from the app. Then close that shell:

```bash
exit
```

## Step 3: A Session That Lasts One Read

`bin/vault.sh` replaces the exported session key. It asks for the master password, reads the
secrets the target needs, locks the vault, and only then starts the command. The command gets its
secrets and no session key.

The demo mode only exists on `main`, where this script still does the same job. So in demo mode,
stay on `main`. With Bitwarden, `git checkout step-3-ephemeral-session` works too.

```bash
git checkout main
make vault-check            # asks for the master password (demo), says what is missing
SECRETS=1 make start        # asks for the master password, /catalog works
make demo
```

With a real Bitwarden account, first `make install-vault-tools` (pinned, checksum-verified fnox
and bw, outside of `PATH`) and `./bin/vault.sh bw login`, once.

What you should see:

```
2. This shell, and every command started from it
   [VAULT CLOSED]    no BW_SESSION in this shell
3. The running app, read through /proc/<pid>/environ like any process of yours can
   [TOKEN VISIBLE]   PARTNER_API_TOKEN=abcd... (20 characters, the real value)
   [VAULT CLOSED]    no BW_SESSION in the app
```

The vault is closed everywhere. The token is still visible in the app: that's the limit of this
step. Without `SECRETS=1`, `make start` reads nothing, `/catalog` answers 503, and the app line
says `[TOKEN HIDDEN]`.

Without a terminal (CI), or in a Claude Code shell (`CLAUDECODE` is set), the script asks nothing
and stops with a message. That check is a guard rail, not a lock: an agent can get a terminal and
another tool may not set a marker.

> [!WARNING]
> Only type your master password for a command you started yourself. If a password prompt shows
> up in a terminal after your agent ran something, don't answer it.

A Ctrl-C while the vault is open locks it again before the script stops. `AGENTS.md` holds the
rules for a coding agent working in this repository. `make test` runs the script against stub `bw`
and `fnox` binaries and never touches a real vault.

## Step 4: The App Only Gets A Placeholder

`make start-proxy` asks for the master password once, starts `fnox proxy run` in the background,
and locks the vault as soon as the proxy holds the token. From then on, `make start` needs no
password: the app gets a placeholder in `PARTNER_API_TOKEN`, and sends its calls through the proxy.
The proxy puts the real value back in the `Authorization` header of the requests that match a rule
of `fnox.toml` (here `GET https://httpbin.org/anything/catalog`), and refuses every other host.

The proxy only talks HTTPS to public hosts, so behind it the partner is played by a public echo
service, `httpbin.org`. The fake partner API (plain HTTP on localhost) cannot sit behind it.

> [!CAUTION]
> `httpbin.org` is a third party, and it receives the value the proxy injects. So the proxy rule
> holds its own secret, `DEMO_ECHO_TOKEN`, never `PARTNER_API_TOKEN`. The demo mode gives it a
> made-up value. With Bitwarden, create a Login item `MYAPP_DEV_DEMO_ECHO_TOKEN` with a made-up
> value, letters and digits only.

```bash
git checkout main
make start-proxy                 # asks for the master password, then locks the vault
DEBUG_HTTP=1 make start          # no password, in a second terminal
make demo
```

What you should see:

```
2. This shell, and every command started from it
   [TOKEN HIDDEN]    no PARTNER_API_TOKEN in this shell
   [VAULT CLOSED]    no BW_SESSION in this shell
3. The running app, read through /proc/<pid>/environ like any process of yours can
   [TOKEN REPLACED]  PARTNER_API_TOKEN=fnox_proxy_6e75f60bce2743d2baa5e730 (a placeholder of the fnox proxy)
   [VAULT CLOSED]    no BW_SESSION in the app
4. What comes back from the partner call: curl http://localhost:3000/catalog
   [TOKEN MASKED]    the partner received the real value, the answer shows the placeholder
```

The debug log of the app prints the placeholder too, never the value. `var/proxy-audit.log` says
which requests got the value injected and which were refused, without the value. Then:

```bash
make stop-proxy
```

> [!WARNING]
> fnox masks the value in responses only when it comes back as is. When the partner transforms it
> (a quote becomes `\"` in JSON), the real value reaches the app. With such a value, `make demo`
> says `[TOKEN VISIBLE]` on line 4.

`make start` never takes a token from your shell: a `PARTNER_API_TOKEN` left there is dropped, and
the script says so. `SECRETS=1 make start` works as in step 3, without the proxy.
The proxy needs Node 22.21 or 24 and later (`NODE_USE_ENV_PROXY`), and is tested on Linux only. On
macOS it starts through `perl` in a session of its own, untested.

What this does not do: any process running as you can still send requests through the running
proxy, to the hosts and paths its rules allow. The proxy keeps the token out of logs, conversations
and environments. It does not stop a process that wants to use it.
