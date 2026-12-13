# Daily Usage Reference

SKILL.md has the cheat sheet; this has the depth.

## Local vs remote

```bash
cloudify install neovim                 # local
cloudify install default                # all @default packages
cloudify --on srv install bat           # remote (--on FIRST)
cloudify --on srv1 srv2 install git     # multiple, parallel
cloudify --on @web install nginx        # by tag
cloudify uninstall neovim               # remote: prepend --on <host>
```

**Remote flow:** cloudify SSHes in -> bootstrap gist clones/pulls `~/cloudify` from **GitHub** -> `cloudify init` checks the host's package registry -> `cloudify install <pkg>` reads recipes from `$XDG_DATA_HOME/cloudify/pkg` (default `~/.local/share/cloudify/pkg`, auto-installs `@default` first). Each target needs its own cloned registry (`cloudify packages clone [--ssh]`) under the account running Cloudify; push changes before remote runs.

## Host inventory

Hosts are directories under `inventory/`; tags are empty `@<tag>` files inside:

```
inventory/myserver/@web
inventory/localhost/@local
```

```bash
cloudify hosts | cloudify hosts @web | cloudify host myserver
cloudify myserver shell          # open a shell
cloudify exec myserver 'uptime'  # run a command
```

## Package tags

Empty files in `<name>/` at the package registry root (`~/.local/share/cloudify/pkg`):

| File | Effect |
|------|--------|
| `@default` | auto-installed before any requested package, on every host |
| `@<tag>` | grouping — `cloudify install @web` installs the set |
| `#<tag>` | platform filter — install only on matching OS (e.g. `#linux`) |

Tags travel with the package registry, so controllers and hosts on the same registry revision resolve identical sets.

## Verification

Install verifies by default via an optional `verify.sh` (retry loop, default 30s timeout).

```bash
cloudify --no-verify install <pkg>    # skip
cloudify verify <pkg>                 # verify-only
cloudify --verify install <pkg>       # verify-only
```

Slow first-starts → raise the timeout in `~/.config/cloudify/pkgs/<pkg>.yaml`:
```yaml
PKG_VERIFY_TIMEOUT: 120
```

## Secrets & settings

No credentials file (ADR-047). Settings that are not secrets go in `~/.config/cloudify/config` (`NAME=value`): `CLOUDIFY_REMOTE_USER` (default: your login name), `CLOUDIFY_GITHUBUSER`, `CLOUDIFY_GITLABUSER`; the environment wins.

Secrets come from the environment, then the vault. Store each working secret once:

```bash
printf %s "$VALUE" | sudo sv add CLOUDIFY/credentials/CLOUDIFY_REMOTE_PWD --value-stdin
```

Every run checks its needs before any change. With a terminal, a missing vault read waits (default 600 s) for the `sudo sv grant` it names and a pasted `SV_TOKEN=...` line. `--no-input` (or `CLOUDIFY_NO_INPUT=1`) refuses instead of waiting. `cloudify --needed-secrets <command args>` is the no-contact dry run; `cloudify deployment secret set <id> <NAME>` stores a host-generated secret for replay.

## Package config (per-package vars)

`~/.config/cloudify/pkgs/<pkg>.yaml` (flat `KEY: value`, chmod 600) is the **single source of truth** for both var names and values. Forwarded to the remote host when installing that package via `--on`. Missing files are silently ignored.

```yaml
WEBUI_ADMIN_EMAIL: "admin@example.com"
```

**Always-forward vars:** `~/.config/cloudify/remote-vars.yaml` — forwarded on every `--on` call regardless of package. Env vars take precedence over all config files.

## Key environment variables

| Variable | Default | Purpose |
|----------|---------|---------|
| `CLOUDIFY_TMP` | `/tmp/cloudify` | logs, exit codes, backups |
| `CLOUDIFY_PKGS_REGISTRY_DIR` | `$XDG_DATA_HOME/cloudify/pkg` (fallback `~/.local/share/cloudify/pkg`) | package registry checkout override |
| `CLOUDIFY_CREDENTIALS_DIR` | `~/.config/cloudify` | config root override |
| `CLOUDIFY_NO_INPUT` | `false` | refuse on missing secrets instead of waiting |
| `CLOUDIFY_GRANT_WAIT` | `600` | seconds a terminal run waits for a grant |
| `CLOUDIFY_FORCE_UPDATE` | `false` | force git pull on remote hosts |
| `CLOUDIFY_UPDATE_DELAY` | `30` | minutes before auto-updating remote repo |
| `CLOUDIFY_LOG_LEVEL` | `INFO` | `SILENT`…`DEBUG` |
| `DEBUG` | unset | preserve all temp files |

## Containers

```bash
cloudify launch mybox                      # default image ubuntu/24.04/cloud
cloudify launch remote:mybox ubuntu/24.04  # on a remote host
cloudify delete mybox
```
