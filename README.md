# Cloudify

Bash-based host provisioning and package management for Ubuntu/Debian. Install and manage 60+ software packages on local and remote machines through a single CLI.

The approved [state-convergence plan](PLAN.md) tracks feature-branch implementation of the inventory, secrets, and defaults redesign in [issue #17](https://github.com/rachidbch/cloudify/issues/17); live migration requires separate approval.
Current mission: Restore canonical SDLC state (R1) before the next implementation slice; see PLAN.md for completed S0/S1 evidence and recovery tasks.

## What It Does

Cloudify installs development tools and system packages on Ubuntu/Debian machines. It works locally or remotely over SSH — a single command like `cloudify --on myserver install bat` SSHes into `myserver`, pulls the latest recipes from GitHub, and installs `bat` from its GitHub release.

**Key features:**

- **A growing number of package recipes** — apt packages, GitHub releases, custom scripts
- **Remote execution** — install on any host reachable via SSH
- **Tag-based filtering** — group hosts and packages with `@tag` files
- **Host inventory** — define your hosts in `inventory/<host>/`
- **Plugin API** — stable `pkg_*` functions for writing new recipes
- **Install/configure split** — `install.sh` + `configure.sh` (ADR-008), `cloudify configure` re-runs the run phase without re-downloading
- **Deployments** — applications across nodes with per-deployment vars (ADR-011), `CLOUDIFY_DEPLOYMENT` context

## Quick Start

```bash
# Clone and link
git clone https://github.com/rachidbch/cloudify.git
sudo ln -sfn "$PWD/cloudify/cloudify" /usr/local/bin/cloudify

# After configuring GitHub access for the private recipe register
cloudify packages clone

# Install essentials on this machine
cloudify install basics

# Install a specific tool
cloudify install bat

# List available packages
cloudify packages
```

Cloudify itself needs `jq` for deployment state: `cloudify app run` renders
and validates the deployment manifest with it. It ships in the `basics` package
(`cloudify install basics`).

## Usage

```
cloudify [action] [package]

Actions:
  install | i <pkg>           Install a package locally
  configure <pkg>             Configure-only, local (split pkgs: run phase, no re-download)
  uninstall | remove | rem | r <pkg>  Uninstall a package locally (needs pkg uninstall.sh)
  --on <host> install <pkg>   Install a package on a remote host
  --on <host> configure <pkg> Configure-only on a remote host
  --on <host> verify <pkg>    Verify-only on a remote host

Commands:
  help                        Print usage help
  lint [<pkg>]                Dev-time lint: unmarked secret-looking names, working
                               secrets the payload never forwards (all pkgs + runbooks
                               when no package is named)
  init                        Initialize cloudify (once per session)
  credentials                 Retired: prints where its parts went (vault, config file)
  vars set <key> <value> [scope] [--stdin|--file <path>]  Set a var (scope: --global|--pkg <n>|--deployment <id>)
  vars show|list [--json]|delete <key> [scope]   Manage vars (masked unless --reveal)
  app run <application>[/<flavor>] [--name <name>]  Run the application's runbook (bare run: install then verify)
  deployment list|show <id>                      List deployments; show one manifest and its run snapshots
  deployment migrate <id> --application <app>    One-shot bridge: copy single-ID inputs to the nested path
  deployment replay <app> [--name <n>] [--at <run>] [--phase <p>]
                                                 Re-run a recorded run from its snapshot (a
                                                 --phase verify re-run is the drift check)
  deployment delete <app>/<flavor>/<name>       Remove a deployment's manifest and records
                                                (and its vault entries)
  deployment secret set <app>/<flavor>/<name> <NAME>
                                                Store a host-generated secret in the vault
                                                and record its name as ****
                                                 (reliance-checked; events and inputs stay)
  deployment sweep [--dry-run] [--retention-days N]
                                                 Sweep orphaned instance records (keyed to
                                                 ivps liveness) and aged _direct accumulations
  node use <node>             Set the active node (prints the export command)
  packages | pkgs             List installable packages
  packages | pkgs default     List default packages
  launch | run [remote:]<name> [image]  Launch container (default image: ubuntu/24.04/cloud)
  delete | del [remote:]<name>          Delete container
  hosts                       List remote hosts
  host <host>                 Print host status
  <host> shell                Open shell on remote host
  exec <host> <cmd>           Run command on remote host
  hostnames <host> [IP]       Add host IP to /etc/hosts
```

### Local install

```bash
cloudify install neovim       # apt-based install
cloudify install bat          # GitHub release install
cloudify install basics       # meta-package (curl, jq, tree, etc.)
```

### Remote install

```bash
# Install bat on a remote host (requires SSH access and credentials)
cloudify --on myserver install bat

# Install on multiple hosts
cloudify --on server1 server2 install git

# Install on hosts matching a tag
cloudify --on @web install nginx
```

Remote execution flow: cloudify SSHes into the target host, runs the bootstrap gist which clones/pulls `~/cloudify` from GitHub, then executes the package recipe. The payload mandates the controller's ref (`CLOUDIFY_GIT_REF`): the controller's own branch by default, an explicit value to pin, set-empty to leave the remote's checkout alone - a gist that honors it holds the remote checkout on that ref. Credentials are injected into the payload via `envsubst` with an explicit allow-list. All remote SSH output is captured to a timestamped log file. If any host fails, the final status message reports the log path for debugging.

For tests, `CLOUDIFY_TEST_CODE_MODE` picks how a target host obtains the code: `push` (default - the local working tree over ssh, no GitHub round trip), `github` (the origin's default branch), or `branch:<name>`. See `tests/helpers/code-mode.bash`.

**Direct-deployment addressing (`--name`).** A bare mutating invocation (`cloudify --on host install pkg`) synthesizes one `_direct` deployment spanning its hosts and prints the identity it acted under - `Deployment: _direct/direct/<name> (status <word>)` - so the work is never anonymous. Pass `--name <name>` to create or reuse a deployment of your own naming: `cloudify --on host --name web install nginx`, then later `cloudify --on host --name web verify nginx` attaches to `web`, seeds its check from `web`'s applied values, records its event, and moves `web`'s status (`verified`/`degraded`). An unnamed bare verify stays the ad-hoc check: no deployment identity, nothing recorded.

### Targets (`--on`)

`--on` takes a target host, not just an ssh name. The resolver is operator-side and
validation-only: it never provisions a node or an instance to satisfy a target host,
and every form must exist in the ivps inventory.

```bash
cloudify --on cloudai install bat           # X   discover: node, instance, or plain host
cloudify --on cloudai: install bat          # X:  X must be a node
cloudify --on cloudai:cloudify install bat  # X:Y X is a node, Y an instance on X
CLOUDIFY_NODE=cloudai cloudify --on :web install bat   # :Y  Y on the active node
```

Bare form, kind discovered: a name that is only an ivps node resolves as a node;
a name that is only an instance resolves as an instance (its node is discovered);
both at once is an error (fail closed). A name ivps does not know stays a plain
host and ssh validates reachability. `localhost` is the node `local`. `@tag`
expands first and each expanded name goes through the same resolver.

`:Y` uses the active node from `CLOUDIFY_NODE`, else the ivps default
(`IVPS_DEFAULT_NODE`), else it errors with the fix:

```bash
eval "$(cloudify node use cloudai)"   # sets CLOUDIFY_NODE in this shell
```

## Package List

Cloudify reads package recipes from the `rachidbch/cloudify-pkgs` checkout.
The default is `$XDG_DATA_HOME/cloudify/pkg`, or `~/.local/share/cloudify/pkg` if `XDG_DATA_HOME` is unset, empty or relative.
Set `CLOUDIFY_PKGS_REGISTRY_DIR` to use another checkout.
Deployment records live in the ivps inventory.

Clone the register on the controller and each target using the account that runs Cloudify there.
`cloudify packages clone` uses Git's HTTPS authentication.
`cloudify packages clone --ssh` uses Git's SSH configuration.
On an existing host, stage the register with Git before upgrading the tool:

```bash
git clone https://github.com/rachidbch/cloudify-pkgs.git "$HOME/.local/share/cloudify/pkg"
```

Adjust the destination for `XDG_DATA_HOME` or `CLOUDIFY_PKGS_REGISTRY_DIR`, or use `git@github.com:rachidbch/cloudify-pkgs.git` with a configured SSH identity.
The tool repo no longer bundles recipes; the register is their only home.
The remote bootstrap still updates the tool checkout.
Update the register through Git under the same account and keep it paired with a tool version that supports its recipes.

| Category | Packages |
|----------|----------|
| Essentials | basics, utils, git, ssh, ufw, gpg2 |
| Editors | neovim, vim, emacs-nox, spacemacs, leanmacs |
| Shell | bash-it, fzf, fasd, jump, tmux, tmux-compile, entr, xsel |
| Search & Browse | bat, fd, grep (silversearcher-ag via basics), pandoc |
| GitHub tools | gh, hub, lab, lazygit |
| Languages | python, go, ruby, php, mise, nvm, pyenv, miniconda3, sdkman |
| Databases | mysql, mariadb |
| Cloud & Infra | docker, digitalocean, scaleway, rclone, restic, hugo |
| Misc | croc, paping (tcping), yq, json, mosh, keepassxc, dotfiles, grv, snipster, youtube-mcp |

Run `cloudify packages` for the full list with tags.

## Configuration

### Credentials and settings

There is no credentials file any more (ADR-047). Cloudify's own secrets - the sudo passwords, the git tokens, the backup keys - come from the environment, then the vault at `CLOUDIFY/credentials/<NAME>`; a run that needs one it cannot get refuses before changing anything (see "The needs check" below). The owner stores each once by hand:

```bash
printf %s "$VALUE" | sudo sv add CLOUDIFY/credentials/CLOUDIFY_REMOTE_PWD --value-stdin
```

The settings that are not secrets - `CLOUDIFY_REMOTE_USER` (default: your login name), `CLOUDIFY_GITHUBUSER`, `CLOUDIFY_GITLABUSER` - go in `~/.config/cloudify/config`, one `NAME=value` per line (`#` comments). The file is read as data, never run; any other name is refused, naming the line. An exported variable wins over the file. A leftover `~/.config/cloudify/credentials` is never read; Cloudify warns about it until you move its values and delete it.

Git auth on hosts: the git shadow (GIT_ASKPASS + url.insteadOf) needs a TOKEN - GitHub rejects passwords since 2021. Set `CLOUDIFY_GITHUB_READONLY_TOKEN` (fine-grained PAT, Contents: read-only) for clones; the shadow prefers it over the earlier `CLOUDIFY_GITHUBPWD` slot.

Or export directly (overrides the config file and the vault):

```bash
export CLOUDIFY_REMOTE_USER=root
export CLOUDIFY_REMOTE_PWD=serverpassword
```

Skip loading in automated contexts:

```bash
export CLOUDIFY_SKIPCREDENTIALS=true
```

### Package Configuration

Package-specific vars live in `~/.config/cloudify/pkgs/<pkg>.yaml` (flat key:value, `chmod 600`).
They are forwarded whenever the package is installed or configured, locally and via `--on`.

Example `~/.config/cloudify/pkgs/open-webui.yaml`:

```yaml
WEBUI_ADMIN_EMAIL: "admin@example.com"
WEBUI_ADMIN_PASSWORD: "secret"
```

Example `~/.config/cloudify/pkgs/hermes-openwebui.yaml`:

```yaml
CLOUDIFY_HERMES_API_URL: "https://hermes.example.ts.net/v1"
CLOUDIFY_HERMES_API_KEY: "sk-..."
```

The per-package yaml is one source among six, not the single source of truth.
Missing files are silently ignored (vars stay empty).

**Var sources and precedence.** Six sources feed a var, weakest to strongest:

1. recipe default (`${VAR:-default}` in the recipe — applied by the recipe itself on the host; the `.remote-vars.yaml` mirror text is never exported by cloudify, so a declared-but-unsupplied name is simply not forwarded, ADR-029)
2. `~/.config/cloudify/remote-vars.yaml` (global always-forward, `chmod 600`)
3. `~/.config/cloudify/pkgs/<pkg>.yaml` (package values)
4. `~/.config/cloudify/apps/<application>/<flavor>/defaults.yaml` (application defaults)
5. `~/.config/cloudify/deployments/<application>/<flavor>/<deployment>/values.yaml` (deployment desired inputs, ADR-011)
6. caller environment at install/configure time (strongest)

A name is forwarded only when a source knows it: a `.remote-vars.yaml` declaration, or
any of the four file stores. An ambient env var no source mentions never enters
the payload.

**Value encodings.** A stored value may be written `@base64:<base64>`, the way
to keep a multi-line value on one line (it is decoded before use, and still
recorded as a secret name `****`); `@@literal` escapes a literal leading `@`.
Any other `@<x>:` value is refused, naming the variable: set it in the
environment, or let Cloudify read it from the vault (Secret capture to
securevault, ADR-047). Invalid base64 aborts the run — an empty value is never
forwarded.
Base64 is a recoverable value, not a safe secret location; do not publish it through inventory sync.
Classification uses explicit `secret: true` declarations plus exact uppercase endings `_PASSWORD`, `_SECRET`, `_TOKEN`, `_KEY`, `_PWD` (Secret markers with suffixes, ADR-042).
Shipped secrets have explicit markers; substring guessing is replaced, while complete removal of name-based recognition is deferred in ROADMAP.md.
`vars declared` shows secret annotations and masks marked default mirrors; `vars show/list` also masks marked package variables and active runbook aliases across stores unless `--reveal` is used.
The revised MVP design is Secrets enter through the environment (ADR-037): an external wrapper supplies secrets; Cloudify records names, not secret values or provider addresses.
Secret supply, capture and replay (S3) moves secrets to secretspec and securevault (see PRD.md); the `@backend:` lookup is already gone.

**Package lint.** `cloudify lint [<pkg>]` checks a package at dev time, reading local files only: a declared name that looks secret by its ending (`_TOKEN`, `_PASSWORD`, `_KEY`, `_SECRET`, `_PWD`) but carries no `secret: true` marker is an error - the suffix net only masks, it never asks, captures or replays (mark it or rename it); the same rule applies to runbook `inputs:` (mark it `secret NAME`). A `secret-needs.yaml` key that is not a name the remote payload forwards is an error (the needs check would pass while the recipe on the host sees the value empty); local-only entries (`when: local`) are exempt. With no package named it lints every package, Cloudify's own working-secret file and every runbook.

**Secret needs.** `cloudify --needed-secrets <the command's arguments> [--json]` lists the secrets that command would need, why, where each would come from, and one `sudo sv grant` line for the vault reads. It understands bare package commands (`[--name N] [--on <target>...] install|configure|uninstall|verify <pkg>...`) and `app run` / `deployment run`. It reads only local files (declarations, the runbook, the deployment's local records), makes no secretspec or `sv` call, opens no log and writes nothing.
The needs are computed once for the whole run, from each step's command word and package with its dependencies:
- a package secret counts only for the commands in its `needed_for`; through a runbook `map:` it becomes a need on the runbook input;
- a deployment input the deployment has not recorded yet is a *first supply* (environment, then a prompt; optional when the declaration is neither required nor defaulted);
- one it has recorded as `****` is a *replay supply* (environment, then the vault at `CLOUDIFY/<app>/<flavor>/<deployment>/<NAME>`), always required;
- Cloudify's own *working secrets* are declared in `secret-needs.yaml` beside the script, per command (the remote sudo password for any remote target, and - optional, only for local install, configure and uninstall - the owner's local sudo password, `CLOUDIFY_LOCAL_PWD`), and come from the environment, then the vault at `CLOUDIFY/credentials/<NAME>`. A working secret only some packages use is declared by those packages in `pkg/<pkg>/secret-needs.yaml` (same format), counted with their dependencies: the git token of a private repository a package clones (`affine`, `play`, `pi-pocket`: `CLOUDIFY_GITHUB_READONLY_TOKEN`; `dotfiles`: `CLOUDIFY_GITLABPWD`), the rclone S3 keys (`rclone`) and the restic repository password (`restic`), each for `install` only. A package that clones a public repository declares nothing. Working secrets are never captured: they are the owner's, stored once by hand.

**The needs check.** Every run checks its needs once, before its first side effect: a runbook after the preflight and before the manifest is written, a bare command before its deployment name is allocated (child commands of a checked run do not check again).
A name already in the environment is used as is (a working secret set to empty counts, since an empty sudo password means passwordless sudo).
Each missing working or recorded secret is read with one `secretspec get NAME --provider securevault://grants`, through a per-run 0600 spec whose entries `ref` the vault path; grant tokens come from `SV_TOKEN`, `SV_TOKENS` or Cloudify's token file `$XDG_RUNTIME_DIR/securevault/cloudify-tokens` (exported as `SV_TOKENS_FILE`).
With a terminal, missing vault reads wait (default 600 s, `CLOUDIFY_GRANT_WAIT`) for a pasted `SV_TOKEN=...` line or a token-file update, and `q` aborts. Without one (or with `--no-input` / `CLOUDIFY_NO_INPUT=1`) the run refuses with a block naming each missing secret and why, secretspec's own message, the `sudo sv grant` lines and the exact re-run command; a missing required first-supply input says "set NAME and re-run". With a terminal, a missing required first-supply input is asked for instead, hidden and typed twice (empty skips it).
A `verify` or `uninstall` is never refused for a secret it does not use. The old check that refused any run whose recorded secrets were not all in the environment is gone.

**Capture.** A deployment input the run was given - from the environment or the prompt, never one read from the vault - is stored at `CLOUDIFY/<app>/<flavor>/<deployment>/<NAME>` once the deployment is named and before the first side effect, so a replay finds it: with a terminal, one `printf %s "$NAME" | sudo sv add <path> --value-stdin --force --no-prompt --tag cloudify --description ...` each (the value on stdin, never in argv; you type the sudo and vault passwords; a new value overwrites the entry; a failed write stops the run with nothing changed). Without a terminal the run goes ahead and ends with those exact commands, by variable name; until they are run, a replay refuses for the missing entry. `cloudify deployment delete` deletes the entries named by the deployment's `****` records (printing the `sudo sv delete` commands without a terminal).
A secret generated on the target host (a password an installer printed, say) is stored with `cloudify deployment secret set <app>/<flavor>/<name> <NAME>`: the value from the environment or a hidden prompt typed twice goes to the vault the same way, and every record of a package that declares the name secret (NAME, or the package variables the runbook map feeds from it) records it as `****` through a `secret-set` event, so a replay asks the vault for it. A name no package of the deployment declares is refused before any write.

**Reserved names.** `CLOUDIFY_REMOTE_USER`, `CLOUDIFY_REMOTE_PWD`, `DEBUG`,
`CLOUDIFY_BOOTSTRAP_URL`, `CLOUDIFY_UPDATE_DELAY`, `CLOUDIFY_FORCE`,
`CLOUDIFY_NO_VERIFY`, `CLOUDIFY_DEPLOYMENT`, `CLOUDIFY_NODE`,
`CLOUDIFY_INSTANCE`, `CLOUDIFY_APP_MAP`, and `CLOUDIFY_APP_SECRET_INPUTS` are framework-owned: a file store that tries to set one is
warned about and skipped.

**Deployment-wide vars (ADR-011):** the deployment is the application instance,
so desired inputs live at
`~/.config/cloudify/deployments/<application>/<flavor>/<name>/values.yaml`. It is
written and read while an application reference is active
(`CLOUDIFY_APPLICATION`, `CLOUDIFY_FLAVOR`, `CLOUDIFY_DEPLOYMENT_NAME`, as
`cloudify app run` exports them); without one, `vars set --deployment <id>` fails
closed and names the application command. A deployment is an application across
nodes (e.g. a k3s cluster):

```bash
export CLOUDIFY_APPLICATION=my-cluster CLOUDIFY_FLAVOR=default CLOUDIFY_DEPLOYMENT_NAME=prod
cloudify vars set FOO bar --deployment my-cluster
cloudify app run my-cluster --name prod
```

`vars show`/`vars list` mask secret-looking values (`PASSWORD|TOKEN|SECRET|KEY`) by default; add `--reveal` to print them. `vars show <key> --resolve` decodes a `@base64:` value.

`cloudify --on <node> install <pkg>` then forwards the deployment vars to the host.
Deployment values beat package and global values; the caller env still wins.

**Adoption (`cloudify adoption record`).** Taking an existing installation into
the deployment model is an operator action, never a dispatch, in two phases:
the operator (human or agent) investigates the machine read-only, then records
the inference - `cloudify adoption record <app>/<flavor>/<name> --on <target>
[--notes <text>] [--operator <name>] [--facts <file>] <pkg>...` with the
inferred facts on stdin or in the --facts file (TSV, blank lines and `#`
comments skipped: `version<TAB><pkg><TAB><v>` and
`value<TAB><pkg><TAB><NAME><TAB><source_form><TAB><source>`). The --facts file
is the reviewable artifact: write it, review it, feed it. cloudify supplies
the shape: adoption events (writer: operator, no commit), package records
(applied values with provenance, no attempt, health unknown), the manifest
derived to `adopted` - then a seeded read-only verify: pass ends `verified`, a
failure degrades the word (drift observed) without unwriting the records.
The command is fully non-interactive: it never prompts, it fails named.
Secrets are refused on stdin; they belong to stores.

**Runbooks (`cloudify app run`).** A runbook is repo-tracked Markdown
(`runbooks/<app>/<flavor>/runbook.md`, see `runbooks/README.md`): front-matter
(`targets`, optional `inputs`/`map`) plus fenced `bash step=<type> [target=] [pkg=] [id=] [phase=]`
blocks, `<type>` in `launch|install|configure|verify|uninstall|run|human-gate`.
`cloudify app run <application>[/<flavor>] [--name <name>]` resolves the
canonical runbook from the reference, exports the application identity, binds
each target (`--target name=addr` wins, else the deployment var `TARGET_<NAME>`),
preflights the required vars of every pkg-consuming step in the selected phases,
then runs those steps, stopping at the first failure. A step sees
`CLOUDIFY_DEPLOYMENT`, `TARGET_<NAME>`, `CLOUDIFY_OUTPUTS_FILE` (append
`name=value`; later steps read `OUT_<name>`) and
`STEP_ID/STEP_TYPE/STEP_TARGET/STEP_PKG/STEP_PHASE`. Every run writes
the state tree (`~/.local/state/cloudify/deployments/<app>/<flavor>/<name>/runs/<utc>.yaml`, 0600): `status`, timestamps,
`runbook`, `target.<name>`, the raw `value.<NAME>` lines and `output.<name>`.
`--dry-run` prints the plan (seeded value NAMES, never values) and runs nothing.
The lower-level `cloudify_deployment_run` engine keeps `--runbook <path>` for a
runbook outside the tree and for replay. A path that is not canonical carries no
application identity, so the run records no deployment manifest.

`cloudify deployment replay <application>[/<flavor>] [--name <name>] [--at <run>] [--phase <phase>]` re-runs a recorded run: it seeds
the environment from the snapshot (target bindings, and each `value.<NAME>`
resolved - a stored `@base64:` value is decoded here, so a step
receives the value, never the literal) and then uses the same engine. `--at`
takes a path, a basename or a timestamp prefix; the default is the most recently
written snapshot. A replayed value is never printed and never passed on a
command line, and the replay's own snapshot records the values it replayed.

**Secrets in snapshots** (ADR-047): a snapshot records every classified secret as `value.<NAME>: ****`, like the records. A replay does not export a `****` line: the run's needs check supplies the name from the environment (which wins) or the deployment's vault entry, and refuses before any change when neither has it. Lines carried forward from an older snapshot that kept a literal are written as `****` too.
**Snapshot security warning:** snapshots written before this change can still contain literal secret values, and step outputs (`output.*`) are not classified. Snapshots are local 0600 files under Cloudify state, which is not encryption: keep them out of Git, shared directories, and unencrypted backups.

### Environment Variables

| Variable | Default | Purpose |
|----------|---------|---------|
| `CLOUDIFY_TMP` | `/tmp/cloudify` | Temp directory for logs, exit code files, and backups. |
| `CLOUDIFY_PKGS_REGISTRY_DIR` | `$XDG_DATA_HOME/cloudify/pkg`, with `$HOME/.local/share` as the data-home default | Path to the package register checkout. |
| `CLOUDIFY_CREDENTIALS_DIR` | `~/.config/cloudify` | XDG config directory for credentials + pkg config. |
| `CLOUDIFY_CREDENTIALS_FILE` | `~/.config/cloudify/credentials` | System credentials file (`chmod 600`). |
| `CLOUDIFY_SKIPCREDENTIALS` | `false` | Skip credential loading in automated contexts. |
| `CLOUDIFY_DISABLE_COLORS` | `false` | Disable colored output. |
| `CLOUDIFY_FORCE_UPDATE` | `false` | Force git pull on remote hosts regardless of update delay. |
| `CLOUDIFY_UPDATE_DELAY` | `30` | Minutes before auto-updating the remote repo. |
| `CLOUDIFY_LOG_LEVEL` | `INFO` | Log verbosity: `SILENT`, `CRITICAL`, `ERROR`, `WARN`, `INFO`, `DEBUG`. |

### Host Inventory

**Phase 4 note (state model):** durable inventory is written only for hosts the local ivps inventory resolves (`ivps node path`); an external SSH host is refused before any remote execution - its durable state waits for the SSH host-key acceptance phase. Dispatches additionally expect a proved checkout commit on application runs and a synchronized clock on the host (event ids are UTC-second based).

Define hosts in `inventory/`:

```
inventory/
├── myserver/
│   ├── @web          # tag: web server
│   └── @production   # tag: production
├── staging/
│   └── @web
└── localhost/
    └── @local
```

Filter hosts by tag:

```bash
cloudify hosts @web           # list hosts tagged @web
cloudify --on @web install bat  # install on all @web hosts
```

### Package Tags

Tag packages with empty files in `<name>/` at the register root:

```
bat/@default     # bat is a default package
git/@basics      # git is a basic tool
mosh/@default
```

**Two types of tags:**

| Type | Example | Purpose |
|------|---------|---------|
| `@<tag>` | `@default`, `@web` | Grouping, for example `cloudify packages @web` |
| `#<tag>` | `#linux`, `#darwin` | Platform filtering, for example `cloudify packages '#linux'` |

Tags travel with the register.
Controllers and target hosts at the same register revision use the same tags to resolve `@default` packages.

`@default` packages are installed automatically before any user-requested package. They represent packages that should be present on every node. `cloudify install <pkg>` triggers `cloudify_list_default_packages()` which finds all packages tagged `@default` for the current OS and installs them first.

### Remote Execution Flow

When `cloudify --on myhost install bat` runs:

1. **Local** cloudify parses the command, builds a payload, SSHes into `myhost`
2. **Remote:** bootstrap gist clones/pulls `~/cloudify` from **GitHub** (not your local machine)
3. **Remote:** `cloudify init` checks the register checkout, then `cloudify install bat` reads its recipe and the `@default` recipes from that checkout.

**Remote hosts run code from GitHub.** Push before integration tests or your changes won't take effect.

## Repository Structure

```
cloudify              CLI router — sources lib/*.sh modules
Taskfile.yml          Task runner definitions (task setup-container, task test, etc.)
lib/
  colors.sh           Terminal color setup
  containers.sh       Container operations via ivps (launch, delete, IP lookup)
  ivps.sh             The one way Cloudify runs ivps: script mode, errors shown, refusal blocks relayed
  credentials.sh      System credential management: save, load, section-based prompting
  deployments.sh      Deployment-wide store: deployment CRUD (ADR-011)
  registry.sh         Legacy registry storage, read-only: records are no longer
                      written at runtime (state-model-v2 replaces them); migration
                      (4.7) consumes them, `deployment delete` sweeps them
  runbooks.sh         Runbook engine: parse, target binding, preflight, run, replay
  needs.sh            Secret needs of a run, and `--needed-secrets`
  pkg-config.sh       Sources lib/vars.sh for package-config consumers (reader lives there)
  vars.sh             Six-source var helpers + precedence walker core + resolver
  hosts.sh            Host inventory (list, filter by tags)
  os.sh               OS detection (distro, version, arch)
  package-api.sh      Public pkg_* plugin API used by package recipes
  packages.sh         Package discovery, recipe resolution, install/uninstall
  remote.sh           Remote execution via SSH with payload template + var forwarding
  shadow.sh           Shadow command loader (sources lib/shadows/*.sh)
  utils.sh            Utilities: msg, die, backup/restore, git URL parsing
inventory/
  <host>/@<tag>       Host tag files for grouping
runbooks/
  <app>/<flavor>/runbook.md  Deployment procedure (front-matter + typed shell steps)
schemas/
  v1/                 State model v2 machine contracts: identity rules, the manifest,
                      package state, run and event JSON schemas, fixtures, and
                      validate.sh (Phase 1 provenance in the archived attempt;
                      current recovery and completion tracked through PLAN.md)
tests/
  unit/               Unit tests (mocked environment)
  red/                Deliberately failing proofs of the v2 contract (not globbed
                      by task test-unit; run explicitly, see tests/red/README.md)
  integration/        Integration tests (real package installs via SSH)
  helpers/            Test setup/teardown helpers
```

## Core Mechanisms

Four mechanisms carry every dispatch. They are load-bearing and easy to break; this is
their rationale, so nobody has to rediscover it.

### Shadow commands

Recipes call `sudo`, `apt-get`, `add-apt-repository` and `git` as plain commands.
Functions with the same names wrap them and inject the password, the idempotency check
and the authentication. Rationale: a recipe stays a one-liner that behaves the same
locally and over SSH. Details in "Shadow Command System" under the Developer Guide.

### Value forwarding

A dispatch forwards values to a target host. Six sources provide them, weakest first:
the recipe's own default, global defaults, package defaults, application defaults, the
deployment's desired inputs, and the caller's environment.

Values are resolved once, exported into the dispatching shell, rendered into the payload
by a single `envsubst` run, and shipped on stdin as single-quoted exports. The `envsubst`
allow-list is an explicit list of names: only those substitute locally, so `$HOME` and
`$(...)` are substituted on the target or stay inert. Neither the context path nor any
value ever reaches a command line, so neither can appear in a process list.

### The dispatch context

Resolving once is the point. The payload and the run snapshot must agree, so they
both consume one artifact instead of each walking the sources. (The registry record
that used to be a third consumer is retired: dispatches are recorded by the
deployment inventory built from result lines - state-model-v2.)

- The **parent** is the `cloudify` process you ran. It creates the context path, forks one
dispatch job per target, waits for them, then removes each dispatch context.
- The **child** is the backgrounded job for one target. It resolves the values into its
own shell, fills the context, renders the payload and ships it.
- The context is a **file** because it crosses from the child (writer) to the parent
(reader). A fork only inherits downward, so a file is the only channel back.
- **One context per target**, holding the resolved values for every package that target's dispatch carries, in one namespace.
- It is 0600 and ephemeral: never on a command line, removed when the dispatch ends.

Why it exists: the design it replaces computed the same values twice, in two different
walks, and wrote them to two places that nothing compared.

### Why the first source wins

The shell environment is both an input and an output. The caller's values live there, and
resolved values are exported there. So when a source is about to set a name it must
decide: did the caller set this, or an earlier source? The two cases need opposite
handling - the caller wins, an earlier source means refuse - and in the shell they look
identical, because the variable is set either way.

That information exists only at the instant the value is written, so it is consumed then.
The first source to provide a name claims it and records where it came from; every later
source is refused without looking. The recorded source therefore cannot drift from the
value, which is the property the context exists to guarantee. Allowing later writes would
mean re-attributing the source on every overwrite, and one missed re-attribution is
exactly the defect being prevented.

The ladder order is **not** the precedence order. The caller's environment is visited last
yet wins, because a source refuses to overwrite a name that is already set. Precedence,
strongest first: caller environment, deployment desired inputs, application defaults and
mapped inputs, packages (rightmost first, each before its dependencies), global defaults,
recipe default.

## Developer Guide

### Prerequisites

- A running dedicated Ubuntu 24.04 test host: `cloudai:cloudify`
- `ivps` for host lifecycle, not test transport
- `task` on the controller
- Bats 1.13.0, assertion libraries, jq, envsubst, and trash-put on the test host
- Docker for the Guacamole canary
- Tailscale SSH and MagicDNS access through `ssh root@cloudify`

### TDD Workflow

Run tests inside `cloudai:cloudify` through one plain `ssh root@cloudify` session; this uses Tailscale SSH and MagicDNS, not a conventional SSH server.

```bash
task test-unit          # Stream the tree and run unit tests on cloudify
task gate               # Fragile-surface checks on cloudify
task test-canary        # Seven real Guacamole lifecycle checks on cloudify
task lint               # Run shellcheck locally
```

The canary exercises the local CLI and Docker stack inside the test host; payload forwarding and inventory behavior have separate tests.
It refuses leftover Guacamole state; clean it explicitly before a fresh test ladder, never during one.
The runner archives a clean register checkout from `CLOUDIFY_PKGS_REGISTRY_DIR` or its XDG default and sends its committed revision with the tool and tests in the same SSH session.
Use `task test-register` to verify recipe and fixture discovery against that register revision.
Reports are retained under `results/<suite>.<unique>/report.tap`; `results/<suite>.tap` points to the latest.
The remaining legacy integration/snapshot tasks still need transport conversion before use; they are not an approved route around the single-SSH rule.

### Writing a Package Recipe

Each package has a visible directory at the register root.
A legacy package uses `init.sh`, while a split package has `install.sh` and `configure.sh`.
Keep bundled files with the recipe and resolve them from `${BASH_SOURCE[0]%/*}`.

#### Directory structure

```
hermes/
├── init.sh           # Required — the install recipe (or install.sh for split pkgs)
├── install.sh        # Split pkg: idempotent bits + install guard (ADR-008)
├── configure.sh      # Split pkg: run phase — rewrite unit, restart, resolve secrets (no guard)
├── verify.sh         # Optional — verification hook (see "Verification" below)
├── README.md         # Optional — user-facing docs (what it is, config vars, exposure, gotchas)
├── docs/             # Optional — extended docs for packages needing more than a single README
├── .remote-vars.yaml # Optional — var NAMES forwarded from caller env (see below)
├── secret-needs.yaml # Optional — working secrets it uses (git token, backup keys; ADR-047)
├── .version          # Required — package version, one line (result lines + inventory)
└── @default          # Optional — tag file (empty file)
```

**install/run split (ADR-008):** packages with a real run phase (systemd unit,
secrets, cluster membership) may split into `install.sh` (idempotent bits +
install guard) and `configure.sh` (no guard — rewrite unit, restart, resolve
secrets). For split pkgs, `cloudify install <pkg>` runs install.sh THEN
configure.sh; `cloudify configure <pkg>` runs configure.sh only — cheap secret
rotation without re-downloading the binary. Verify-hook runs after both.
`cloudify configure` on a non-split pkg errors clearly. `init.sh` stays fully
supported (no split → runs as today).

Tag files are empty files used for filtering.
`@default` marks packages Cloudify installs automatically before the requested package.
Create custom tags such as `@web` or `@dev` to group packages for listing.

Packages with non-obvious config, exposure, or gotchas ship a `README.md` and, if needed, a `docs/` subdirectory.
Keep `init.sh`'s header comment lean and point at the package README.

#### Recipe conventions

Recipes are plain bash scripts. They run with `set -Eeuo pipefail` inherited from the main router. The `pkg_*` API functions are available automatically (no sourcing needed). The script runs inside the target environment (local or remote via SSH), so commands like `curl`, `apt-get`, and `bash` are available directly.

**`.version` (required):** every recipe package declares its version in a one-line `.version` file. It is the package's declared version — dev-owned, trusted, never probed from the machine (packages are opaque). Initialize new packages to `1.0.0` and bump when the package meaningfully changes. The framework puts it on the package's `result v1:` line and stores it in the inventory; a missing, empty or off-charset declaration records the attempt as failed (`version=unknown`).

#### Minimal examples

**APT package:**
```bash
#!/usr/bin/env bash
# entr — run commands when files change
# doc: http://entrproject.org/
apt-get install -y entr
```

**GitHub release:**
```bash
#!/usr/bin/env bash
# bat — better cat
pkg_install_release bat "sharkdp/bat"
```

**Custom script with dependency:**
```bash
#!/usr/bin/env bash
# my-tool — needs git first
pkg_depends git
curl -fsSL https://example.com/install.sh | bash
```

#### Available API functions

| Function | Purpose |
|----------|---------|
| `pkg_apt_install <pkg...>` | Install apt packages (skips already-installed) |
| `pkg_apt_update [--force]` | Update apt cache |
| `pkg_apt_repository <repo>` | Add apt repository |
| `pkg_depends <pkg...>` | Install cloudify packages as dependencies (falls back to apt) |
| `pkg_install_release <name> <repo>` | Install latest GitHub release (auto-detects arch) |
| `pkg_backup <path>` | Backup file/dir to temp location (rotated, up to 5) |
| `pkg_restore <path>` | Restore from backup |
| `pkg_in_startuprc <line>` | Add line to ~/.bashrc (deduplicated) |
| `PKG_DEBUG <msg>` | Print debug message when `DEBUG=true` |

#### `pkg_depends` behavior

For each argument, `pkg_depends` checks if a cloudify recipe exists (`pkg/<name>/init.sh`). If yes, it runs that recipe. If not, it falls back to `pkg_apt_install`. This means `pkg_depends git jq bat` works regardless of whether those are cloudify packages or plain apt packages.

#### Install guards

Stateful packages (config, data dirs, containers) must protect against redundant installs and accidental data loss. Thin packages (apt-only or binary-only, e.g. `bat`, `fd`, `jq`) don't need guards.

**Software vs Data:**
- **Software** = binaries, venvs, docker images, apt packages. Overwritten on forced reinstall.
- **Data** = user config, databases, sessions, uploads, API keys. Preserved unless `--clear-data`.

**How the framework sets the vars:**
- `CLOUDIFY_FORCE` — set for explicitly dispatched packages (`cloudify install hermes`); unset for deps pulled by `pkg_depends`.
- `CLOUDIFY_CLEAR_DATA` — set by `--clear-data` flag. Implies FORCE. Wipes persistent data only.

**Pattern — place after `pkg_depends`, before install work:**

```bash
pkg_depends <deps>

# --- Install guard ---
if <already_installed> && [[ -z "${CLOUDIFY_FORCE:-}" ]] && [[ -z "${CLOUDIFY_CLEAR_DATA:-}" ]]; then
    log_info "<Pkg> already installed. Skipping (use --clear-data to reinstall)."
    return 0
fi

# --- Clear data if requested ---
if [[ "${CLOUDIFY_CLEAR_DATA:-}" == "true" ]]; then
    log_info "Clearing <pkg> data..."
    rm -rf <data_dir>
fi

# ... install software below ...
```

- `<already_installed>` = fastest reliable check: `command -v binary`, `-f config_file`, or `-d dir`.
- `<data_dir>` = the package's persistent data (e.g. `~/.hermes`, `/opt/open-webui/data`).
- Config files generated by the recipe (`docker-compose.yml`, `.env`) are NOT data — they are regenerated on every install.

#### `.remote-vars.yaml` — var names in repo, values from caller env (ADR-007, ADR-047)

Packages that need per-deployment values (tokens, URLs) declare the var NAMES in
the repo; the caller supplies the VALUES via environment at install time.
`pkg/<name>/.remote-vars.yaml` maps each name to its fields, one per line (`#` comments allowed):

```yaml
# pkg/guacamole/.remote-vars.yaml
CLOUDIFY_GUACAMOLE_ADMIN_PASSWORD: {required: true, secret: true, why: "set and check the Guacamole web admin login", needed_for: [install, configure, verify]}
CLOUDIFY_GUACAMOLE_RDP_HOST: {required: true}
CLOUDIFY_GUACAMOLE_ADMIN_USER: {default: "guacadmin"}
```

- `required: true` - the name is required; `default: "<text>"` - defaulted (the text mirrors the recipe's `${NAME:-default}` for display, it is never exported); neither - optional.
- `secret: true` marks a secret; `why` finishes "… needs NAME to …"; `needed_for` lists the commands that need it (`install`, `configure`, `uninstall`, `verify`; default `[install, configure]`).
- Any other field, a lowercase name, or broken YAML is an error naming the file; the shared suffix safety net covers conventional names, but markers remain required on shipped secrets.
- The file is read with mikefarah yq v4 on the controller and on every target host; `cloudify init` installs it when missing.

```bash
K3S_TOKEN=abc123 cloudify --on host install k3s-server
```

The value is taken from the caller's env (`${!key}`) and forwarded to the remote
payload. A declared name may also be supplied by any file store; the caller env
wins when it is set. A declared-but-unset name with no value from any source
prints a warning and is not forwarded (nothing empty reaches the recipe).

Parallel-safe by construction: values never touch a shared file, so two
concurrent installs of the same package with different env values each forward
their own — no last-write-wins race. The classic per-pkg yaml
(`~/.config/cloudify/pkgs/<pkg>.yaml`) and the global `remote-vars.yaml` remain
supported; the full six-source ladder is documented under "Package
Configuration" above.

#### Variable scope: one dispatch, one namespace

A **dispatch** is one target's job. It resolves the values of every package it
carries - the top-level packages and the dependencies they pull in - into **one
set of names**, and forwards that set to the host as environment variables. There
is one value per name for the whole dispatch.

Global scope is deliberate: it is how one package configures another. If
`myapp-config` declares `PORT` and depends on `myapp` (`pkg_depends myapp`), then
`cloudify --on <host> install myapp-config` resolves `PORT` from the configuration
package and forwards it, and `myapp`'s recipe reads the configured value. The named
package is resolved before the packages it pulls in, so its value wins.

The consequence: two packages that declare the same name share one value, and the
one resolved first wins. To give a variable a package-scoped value, prefix it with
the package name in upper case, e.g. `CLOUDIFY_GUACAMOLE_DB_PASSWORD` or
`CLOUDIFY_XFCE_RDP_PORT`.

#### Lifecycle (install / configure / uninstall)

- `install` provisions: create-if-absent, never mutates existing config.
- `configure` configures: run phase, applies desired config, converges.
- `uninstall` tears down: runs the package's optional `uninstall.sh`.
  No `uninstall.sh` -> clear error, nothing changed, non-zero exit. Cloudify never guesses a teardown.
  Dependencies are never removed (they may be shared); orphan cleanup is a separate, consent-gated future feature.
  Uninstall forwards the same resolved vars as install and configure, and does not run verify.

#### Verification (`verify.sh`)

By default, `cloudify install` does not return until each installed package is **verified** — no more manual `ssh`/`curl` afterwards. Verification is opt-in per package via an optional `verify.sh` file.

```
pkg/hermes-dashboard/
├── init.sh
└── verify.sh      # optional — defines pkg_verify()
```

`verify.sh` defines a single function, `pkg_verify()`, that returns `0` when the package is healthy and non-zero otherwise. Cloudify runs it in a retry loop (2s sleep, `${PKG_VERIFY_TIMEOUT:-30}s` timeout) **after** the recipe completes.

```bash
# pkg/hermes-dashboard/verify.sh
pkg_verify() {
    local port="${HERMES_DASHBOARD_PORT:-9119}"
    systemctl --user is-active hermes-dashboard >/dev/null 2>&1 || return 1
    curl -sf --max-time 5 "http://127.0.0.1:${port}" >/dev/null || return 1
}
```

**Hard rules for `verify.sh`:**

1. **Clean subshell.** `verify.sh` is sourced in a subshell that carries **exported env + on-disk state only** — never the recipe's local shell variables. Read inputs from env vars (set via `pkgs/<pkg>.yaml`) or from config files the recipe wrote.
2. **No hardcoded endpoints.** Every `host:port` must come from an env var (yaml) or a config-file read — never a literal. This keeps a package deployable in both same-container and separate-container modes (the mode is detected by *which* env var is populated, not by hostnames).
3. **Self-contained, standard commands only.** It may not call recipe-defined helpers — both the install+verify and verify-only paths source it in the same clean subshell, so it must work identically in both. Any bash construct is allowed (nested braces, heredocs, local helpers defined inside the file).
4. **Idempotent.** Called repeatedly by the retry loop.

**Deep verification.** Verification runs after **every** package, including dependencies pulled via `pkg_depends`. This is what makes a parent package's install block until its whole tree is up.

This introduces an **authoring contract** for packages that rewire their dependencies:

- **(a) Parent overrides a dependency's behavior via an env var** → declare the value in the parent's `pkgs/<parent>.yaml` (forwarded parent-priority). The dependency's `verify.sh` reads it from the env. Do **not** set it imperatively in the parent recipe body — that runs *after* the dependency is already verified.
- **(b) Parent hardcodes a rewire of a dependency** → the parent's `verify.sh` asserts the rewired behavior. The dependency's `verify.sh` must **not** assert on it (it cannot know about the rewire). This is why the base `hermes` package has no `verify.sh`, while `hermes-openwebui` owns the API-connection check.

**CLI flags:**

```
cloudify install <pkg>                install + verify (default)
cloudify --no-verify install <pkg>    install, skip verification
cloudify --verify install <pkg>       verify only, no install
cloudify verify <pkg>                 verify a package
```

`PKG_VERIFY_TIMEOUT` (seconds) is read from `pkgs/<pkg>.yaml` or the environment. Slow-starting services (e.g. first web-UI builds) should raise it. For remote installs it is forwarded automatically.

#### Result lines

Every package attempt prints one machine-readable line to the log, when the attempt ends - on the host and in the streamed controller log alike:

```
result v1: parent=- package=nginx instance=default phase=install action=install outcome=succeeded exit=0 verification=ok version=1.24.0
```

- `parent` is `-` for a top-level package, the declaring package for a dependency pulled via `pkg_depends`, `@defaults`/`@init` for framework work.
- `outcome` is `succeeded` or `failed` - the framework's verdict. A non-zero recipe exit, a failed verification, or an unknown version force `failed`; `exit` stays the recipe's real status either way.
- `version` is the package's declared `.version` (see "Recipe conventions"); `unknown` means the declaration was missing or malformed; native fallback subjects (installed straight through apt, no cloudify package) report `none`.

From these lines the deployment status derives (GLOSSARY `manifest status`):
`installed` means completed but **not verified** (a verified deployment says
`verified`); a failed verify stage after a successful install keeps
`installed` with failing health (written-but-unverified), while a failed
verify dispatch degrades - drift observed. The dispatch exit code stays the
honest signal for scripts either way.

These lines are the future inventory feed (state-model-v2): ordinary keyed lines in the log, safe to grep, carrying no values or secrets.

The child also prints one checkout line before its package work — `checkout v1: commit=<40-hex|unknown> dirty=true|false` — stating which commit of cloudify the host runs. On dispatches tied to a deployment, the worker compares it against the commit the manifest declares: a mismatch (or an undeterminable commit) degrades the run and no inventory is written — you cannot take credit from uncommitted code. A collection stage rides the log pipeline: it passes every line through untouched and copies the keyed lines aside for the worker. Malformed keyed lines (bad fields, bad enums, broken consistency, over the 64-line/512-byte caps) fail the dispatch.

### Shadow Command System

Package recipes call `sudo`, `apt-get`, `add-apt-repository`, and `git` as plain commands — no password handling, no idempotency checks, no authentication logic. These commands are **shadowed** by wrapper functions that transparently inject the necessary behavior. This is what makes a one-line recipe like `apt-get install -y entr` work both locally and on a remote host over SSH.

**How shadowing works:** `lib/shadow.sh` sources all scripts in `lib/shadows/*.sh` at startup. Each script defines a function with the same name as the command it replaces (e.g., `function sudo() { ... }`). Inside the function, `command sudo` calls the real binary. Recipes never import or configure anything — the shadows are active by the time `init.sh` runs.

#### Password flow (local to remote sudo)

```
Credentials stored in               Password injected at point of use
~/.config/cloudify/credentials      (shadow sudo() function)
        │                                    │
        ▼                                    ▼
cloudify_credentials_load       cloudify_get_password reads CLOUDIFY_HOSTPWD
sets CLOUDIFY_REMOTE_PWD                 │
        │                                ▼
        ▼                       command sudo -kS -p "" bash -c "$cmd" <<< "$password"
envsubst injects                        │
CLOUDIFY_REMOTE_PWD              -k forces re-auth
into CLOUDIFY_HOSTPWD             -S reads password from stdin
on remote host                    herestring supplies password
```

System credentials are loaded from `~/.config/cloudify/credentials` at startup. Package config is loaded from `~/.config/cloudify/pkgs/<pkg>.yaml` by `lib/vars.sh` on demand. Caller environment variables are the strongest var source for names a store or declaration knows (see "Package Configuration"). For remote execution, `lib/remote.sh` uses `envsubst` with an explicit allow-list to inject creds and package vars into the SSH payload. Passwords are redacted to `***********` in debug output.

#### Shadow `sudo`

The shadow `sudo()` (`lib/shadows/sudo.sh`) handles the core challenge: sudo needs the password on stdin (via `-S`), but stdin may already be in use by a pipe (e.g., `echo 'data' | sudo tee file`). The function:

1. Calls `cloudify_get_password` to read `CLOUDIFY_HOSTPWD`
   - **Empty password = passwordless sudo** (root, or a `NOPASSWD` account; Fresh-host setup, ADR-049): runs `command sudo -n "$@"` with argv and stdin untouched, so piped input and sudo flags such as `-u` work; a root shell without sudo installed runs the command itself. When sudo still asks for a password, it dies naming the variable to set (`CLOUDIFY_REMOTE_PWD` on a target, `CLOUDIFY_LOCAL_PWD` locally). Steps 2-4 below are the supplied-password path. `pkg_install_release` and `cloudify_add_in_hosts` use the same helpers (`cloudify_sudo_check`, `cloudify_sudo_argv` in `lib/utils.sh`).
2. Detects whether stdin is a pipe or a terminal
3. If piped: captures stdin into a variable, then rearranges the call as `echo '<piped_data>' | <command>` passed as a string argument to `bash -c` — this frees stdin for the password herestring
4. Executes `command sudo -kS -p "" bash -c "$sudocmd" <<< "$password"` — the herestring supplies the password via stdin while `-S` tells sudo to read it from stdin. Debug output shows `****` in place of the password.

Known limit of the supplied-password path: flattening argv into one `bash -c` string breaks sudo flags such as `-u` (`bash: -: invalid option`, #22).

#### Shadow `apt-get`

The shadow `apt-get()` (`lib/shadows/apt-get.sh`) adds two layers on top of the shadow `sudo`:

- **Idempotency**: `apt-get install` checks `dpkg -l` and skips already-installed packages
- **Auto-update**: if the apt cache is older than 60 minutes, it runs `apt-get update` automatically before installing

The `apt` command is also shadowed as a simple alias to the `apt-get` shadow.

#### Shadow `add-apt-repository`

The shadow `add-apt-repository()` (`lib/shadows/add-apt-repository.sh`) adds:

- **Idempotency**: checks `/etc/apt/sources.list.d/*` for the repository before adding
- **Auto-update**: runs `apt-get update --force` after adding a new repository

#### Shadow `git`

The shadow `git()` (`lib/shadows/git.sh`) handles two concerns:

- **Authentication**: for `git clone` and other operations against GitHub/GitLab, it sets up `GIT_ASKPASS` with a script that echoes the appropriate token (`CLOUDIFY_GITHUBPWD` or `CLOUDIFY_GITLABPWD`). It also configures `url.insteadOf` rules to force HTTPS connections.
- **Clone-to-pull conversion**: if `git clone` targets a directory that already exists and contains a repo pointing to the same remote, it silently converts the operation to `git pull` instead of failing.

### Logging & Error Reporting

When cloudify runs package installations (locally or remotely), it captures all output to a timestamped log file and reports failures clearly.

**What gets logged:** Every `cloudify_remote_sync` call (both localhost and SSH branches) tees its output to `$CLOUDIFY_TMP/logs/<timestamp>.log`. This includes the full SSH stdout/stderr from remote hosts, prefixed with the hostname.

**Failure propagation:** Backgrounded installs run in parallel across hosts. Each one writes its exit code to `$CLOUDIFY_TMP/<host>.exit`. The main router waits for all background PIDs individually — if any fails, the final message shows:

```
Setup completed with errors. Log: /tmp/cloudify/logs/20260421-143052.log
```

**Log persistence:** The `cleanup()` function preserves `$CLOUDIFY_TMP/logs/` on exit, so log files survive for post-mortem debugging. All other temp files are removed. When `DEBUG=true`, everything is preserved.

**Exit code files:** `$CLOUDIFY_TMP/<host>.exit` contains the numeric exit code from each host's SSH session. These are cleaned up with the rest of the temp directory (but logs persist).

### Integration Tests

Integration tests exercise the full production path: `cloudify --on <host> install <pkg>` over SSH. Each test gets a clean container via snapshot restore.

```bash
task test-integration:bat       # Run single package test
task test-integration:json      # Run another
task test-integration           # Run all integration tests
```

Test file pattern (`tests/integration/package-<name>.bats`):

```bash
#!/usr/bin/env bats

TEST_HOST="cloudify"
TEST_SSH="ssh -o UserKnownHostsFile=/dev/null -o StrictHostKeyChecking=no"

@test "cloudify --on $TEST_HOST install mypackage succeeds" {
    run cloudify --on "$TEST_HOST" install mypackage
    [ "$status" -eq 0 ]
}

@test "mybin binary exists on $TEST_HOST" {
    run $TEST_SSH "root@$TEST_HOST" 'command -v mybin'
    [ "$status" -eq 0 ]
}
```

### Testing Docker & AI Packages

Packages that run Docker containers (e.g. `open-webui`) or connect to AI services (e.g. `hermes-openwebui`) need special handling in integration tests because they have heavier dependencies (Docker, a running LLM backend).

#### Docker packages

Docker is declared as a dependency via `pkg_depends docker` in the recipe. The integration test doesn't need to pre-install Docker — `cloudify install` pulls it in automatically. Tests verify the systemd service, container status, and health endpoint.

#### AI packages requiring an LLM backend

Testing `hermes-openwebui` requires a running Hermes gateway with an active LLM provider. Using a paid API (OpenRouter, Anthropic, etc.) is risky because:
- API keys are tied to accounts with billing enabled
- Keys can leak in test output or CI logs
- Free tiers on major providers still require a credit card on file

The solution is **KeylessAI** — a free, keyless, no-account, no-credit-card OpenAI-compatible endpoint with auto-failover across Pollinations and ApiAirforce:

```
Base URL: https://keylessai.thryx.workers.dev/v1
Model:    openai-fast
API key:  not-needed (any string works)
```

Hermes supports a `custom` provider that can point at any OpenAI-compatible URL. The test fixture configures it like this:

```bash
# Test fixture: write to ~/.hermes/.env on the container
API_SERVER_ENABLED=true
API_SERVER_PORT=8642
API_SERVER_KEY=test-integration-key
```

```bash
# Test fixture: write to ~/.hermes/config.yaml on the container
model: openai-fast
provider: custom
base_url: https://keylessai.thryx.workers.dev/v1
```

No secrets, no environment variables, no risk. If the URL leaks, it's already public. The Hermes gateway talks to KeylessAI for LLM inference (which auto-fails over across providers), and Open WebUI connects to the Hermes API server at `http://127.0.0.1:8642/v1`.

**Pattern for AI integration tests:**

1. Install the AI package (`hermes`) — `cloudify --on cloudify install hermes`
2. Write config files to `~/.hermes/` with the KeylessAI endpoint
3. Start the gateway in the background, wait for `/health`
4. Install the UI package (`open-webui`)
5. Install the glue package (`hermes-openwebui`)
6. Assert the wiring is correct (backend URL in docker-compose.yml, API key set, services healthy)

**Caveat:** KeylessAI is a free community service with no SLA. It wraps Pollinations and ApiAirforce with auto-failover, so it's more resilient than a single provider — but if all upstreams are down, AI-related tests will fail. For CI reliability, consider making these tests skippable with a guard check on the endpoint.

### Contributing

1. Create a feature branch: `git checkout -b my-feature`
2. Write tests first, make them pass
3. Commit and push: `git push github my-feature`
4. Open a PR against `master` on GitHub

### Security Considerations

**Host key verification is disabled.** Both cloudify and ivps use `StrictHostKeyChecking=no` on all SSH connections (including rsync-over-SSH). This is necessary because:

- Containers are created and destroyed frequently — their host keys change every time
- Remote execution is non-interactive — there is no TTY to prompt for host key acceptance

**The risk:** disabling host key checking means SSH will not detect man-in-the-middle attacks. An attacker who can intercept network traffic between your machine and a target host could impersonate that host.

**Mitigations:**

- On trusted networks (local Incus containers, Tailscale mesh), the MITM surface is minimal
- For production hosts, pre-populate `~/.ssh/known_hosts` manually and remove `StrictHostKeyChecking=no` from your SSH config
- Tailscale SSH provides its own host verification independent of SSH host keys — this is the recommended approach for remote hosts

**Future improvement:** cloudify could pre-populate `known_hosts` from the inventory or parse SSH banners to prompt the user on first connection (as noted in `lib/remote.sh`).

### Snapshot Management

Integration tests use an Incus snapshot (`itest-base`) for isolation:

```bash
task itest-base    # Create snapshot (clean Ubuntu 24.04 + bats + tailscale)
task itest-reset   # Restore clean snapshot
task itest-clean   # Delete snapshot
```
