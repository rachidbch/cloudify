---
version: 1.0.0
name: cloudify
description: "Provision software on Ubuntu/Debian hosts with the `cloudify` CLI. Use when installing, uninstalling or verifying packages on a host or fleet, managing the inventory, or using vars/deployments. For authoring recipes see cloudify-pkg-dev, for changing cloudify itself see cloudify-dev."
---

# Cloudify

Bash CLI for installing packages on Ubuntu/Debian, locally or over SSH.
`cloudify packages` lists packages; `cloudify packages show <pkg>` prints a recipe; `cloudify help` lists everything.

## The one rule

`--on <target>` comes BEFORE `install`/`uninstall`:

```bash
cloudify --on srv install bat      # correct
cloudify install bat --on srv      # runs locally, ignores --on
```

Target grammar: `X` (must exist; node or instance), `X:` (a node), `X:Y` (instance Y on
node X), `:Y` (instance Y on the active node - `cloudify node use <node>`, else the ivps
default). No localhost fallback.

## Commands

```bash
cloudify install|inst|i <pkg...>          # local install (auto-installs @default first)
cloudify --on <host|@tag> install <pkg>   # remote install, parallel across hosts
cloudify uninstall|remove|rem|r <pkg>     # uninstall (needs <pkg>/uninstall.sh in registry)
cloudify verify <pkg>                     # verify-only (local)
cloudify --on <host> verify <pkg>         # verify-only on a host
cloudify --verify install <pkg>           # verify-only alias
cloudify --no-verify install <pkg>        # skip verify
cloudify --no-defaults install <pkg>      # install only basics (not full @default)
cloudify --clear-data install <pkg>       # wipe persistent data, force reinstall

cloudify packages [@tag|default|show <pkg>|clone [--ssh]]  # list, show, or clone registry
cloudify hosts [@tag]                          # inventory, filtered by tag
cloudify host <host> / info <host> [ipv4|ipv6] # single-host status / container IP
cloudify <host> shell|-i / exec <host> '<cmd>' # interactive / non-interactive SSH
cloudify launch [remote:]<name> [image]        # create container (default: ubuntu/24.04/cloud)
cloudify delete [remote:]<name>                # delete container
cloudify lint [<pkg>]                        # dev-time lint (secret markers, forwarded names)
cloudify hostnames <host> [IP] / cloudify init  # /etc/hosts entry / first-run setup
cloudify node use <node>                       # set the active node (prints the export)
cloudify app run <app>[/<flavor>] [--name <n>] [--target name=addr]  # run its runbook
cloudify deployment replay <id> [--at <run>]   # re-run a recorded run from its snapshot
```

## Deployments & runbooks

- `cloudify deployment list|show|replay|delete <id>`; `deployment secret set <id> <NAME>` stores a host-generated secret; values via `vars ... --deployment <app>/<flavor>/<name>`.
- A runbook is repo-tracked Markdown (`runbooks/<app>/<flavor>/runbook.md`): front-matter `targets:` (+ optional `inputs:`/`map:`), `bash step=<type>` fences (`launch|install|configure|verify|uninstall|run|human-gate`). `app run` binds targets (`--target name=addr`, else the deployment var `TARGET_<NAME>`), preflights required vars, runs the steps in order (a `human-gate` step pauses), and writes a run snapshot; `deployment replay` re-runs one from its snapshot. See `runbooks/README.md`.
- An install also writes an observation record under the target's ivps node dir; `deployment delete` sweeps it.

## Vars

```bash
cloudify vars set NAME value [--global|--pkg <p>|--deployment <app>/<flavor>/<name>] [--stdin|--file <path>]
cloudify vars show|list [--json] NAME [scope] [--reveal] [--resolve]
cloudify vars delete|unset NAME [scope]
cloudify vars declared <pkg> [--sources]
```
Precedence: recipe default < global < package < deployment < caller env.
`show`/`list` mask `PASSWORD|TOKEN|SECRET|KEY` unless `--reveal`; `--resolve` decodes a `@base64:` value.
A stored value may be `@base64:<b64>` (multi-line; `@@` escapes a literal `@`); every other `@backend:locator` form is refused. Secret-classified names are refused in stores - they come from the environment or the vault.

## Logging (baked in, never invent logs)

Every run auto-logs; on failure it prints `Log: /tmp/cloudify/logs/<ts>.log` (remote runs stream + tee the same). stdout IS the live stream: a foreground run needs no redirect.

- Detach a long run: `setsid cloudify ... &`, then `tail` the newest `/tmp/cloudify/logs/<ts>.log` (`ls -t /tmp/cloudify/logs/*.log | head -1`). Never discard output (`>/dev/null`) and never write your own log/progress file.
- Read raw: plain `tail -N` with no sed/grep pipes; every poll prints fresh content.
- `DEBUG=true` (forwarded) traces each command; `CLOUDIFY_LOG_LEVEL` filters verbosity. Verify retries emit a heartbeat every ~20s.

## Key facts

- Recipes live in the private `rachidbch/cloudify-pkgs` registry, read from `$XDG_DATA_HOME/cloudify/pkg` (default `~/.local/share/cloudify/pkg`, override `CLOUDIFY_PKGS_REGISTRY_DIR`). Clone it with `cloudify packages clone [--ssh]` under the account running Cloudify on the controller and each target host; a missing registry fails with the clone command and auth requirement.
- Remote hosts pull the tool from GitHub (`~/cloudify`), not your local checkout, and read recipes from their own XDG registry checkout.
- `@default` packages auto-install before any requested package. Install verifies by default (`verify.sh` opt-in, deps deep-verified).
- `CLOUDIFY_FORCE` = explicit installs; unset for `pkg_depends` pulls. `--clear-data` implies FORCE and wipes persistent data.
- `uninstall` runs the package's optional `uninstall.sh`. No leg = clear error, nothing changed, non-zero exit. Dependencies are never removed; verify is not run.

## Secrets (ADR-047)

- No credentials file. Non-secrets (`CLOUDIFY_REMOTE_USER`, `CLOUDIFY_GITHUBUSER`, `CLOUDIFY_GITLABUSER`) live in `~/.config/cloudify/config`; secrets come from the environment, then the vault.
- Every run checks its needs once, before any change: environment first, then one vault read per missing key. With a terminal it waits for you to `sudo sv grant` and paste the `SV_TOKEN=...` line (`q` aborts); without one (`--no-input`) it refuses, printing the grant and re-run lines.
- Working secrets (sudo passwords, git tokens, rclone/restic keys) are the owner's: stored once at `CLOUDIFY/credentials/<NAME>`, declared in `<pkg>/secret-needs.yaml` in the package registry (and root `secret-needs.yaml`), never captured. Git auth on hosts needs `CLOUDIFY_GITHUB_READONLY_TOKEN`.
- Deployment inputs are captured to the vault on first supply (`CLOUDIFY/<app>/<flavor>/<dep>/<NAME>`) and replayed from it.
- `cloudify --needed-secrets <command args> [--json]`: what a command needs, why, and the grant line; contacts nothing.
- Forwarding: only vars on the envsubst allow-list reach a host; others are inert.

## Security

- Payload travels on stdin, never argv: no secret in either process list.
- At rest `~/.config/cloudify/` is 0700/0600.
- Masking: `vars show|list` mask secret-looking names unless `--reveal`. Never echo a secret.
- Records and snapshots carry `****` for secrets - names only, never values, digests or provider addresses.
- Tailnet access is least-privilege: scope ACL grants to the smallest set. If only a few devices need a port, create per-role tags (`rdp-client`/`rdp-server`) and grant between them; never make one shared tag reach itself (any-to-any).
- Publish in-tailnet by default (`ivps expose-service`): the ACL is the boundary. Surface off-tailnet routes (funnel, public DNS, account relays) only on a real off-tailnet requirement, with the surface tradeoff stated (2026-10-08: T3 Connect shipped by default, torn down same day).
- URLs and cross-host references use MagicDNS names, never IPs.
