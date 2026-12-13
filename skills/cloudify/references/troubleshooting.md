# Troubleshooting

## Logs first

Every install (local or remote) tees to `$CLOUDIFY_TMP/logs/<timestamp>.log` (default `/tmp/cloudify/logs/`). On any host failure the final message names the file. **Read it before guessing.** The log dir persists across runs.

## Remote repo stale

Remote hosts pull from **GitHub**, cached `CLOUDIFY_UPDATE_DELAY` (30 min). Force a fresh pull:

```bash
CLOUDIFY_FORCE_UPDATE=true cloudify --on host install pkg
# or
cloudify --on host exec 'cd ~/cloudify && git pull'
```

**Did you `git push`?** Unpushed changes never reach a remote host. The remote bootstrap updates only the tool checkout (`~/cloudify`); pull the target's package registry checkout (`~/.local/share/cloudify/pkg`) separately with `git -C ~/.local/share/cloudify/pkg pull`.

## Package registry missing

Commands fail with `Package register is missing at ...` and state that GitHub authentication is required for the private `rachidbch/cloudify-pkgs` repo. Run `cloudify packages clone` (HTTPS) or `cloudify packages clone --ssh` (SSH) under the account running Cloudify on the controller and on each target host, or set `CLOUDIFY_PKGS_REGISTRY_DIR` to an existing checkout.

## `--on` silently ignored

`--on <host>` must precede the verb: `cloudify --on host install pkg`. Placed after, it runs locally.

## Verification fails / hangs

- Raise timeout in `~/.config/cloudify/pkgs/<pkg>.yaml`: `PKG_VERIFY_TIMEOUT: 120`
- Isolate: `cloudify --no-verify install <pkg>`
- Verify-only: `cloudify verify <pkg>`
- `verify.sh` runs in a clean subshell — reading recipe locals fails. Read env vars / config files only.

## Values not forwarded

- Only allow-listed vars reach a host (`CLOUDIFY_*` framework names, package vars). Others are inert.
- Package vars: `~/.config/cloudify/pkgs/<pkg>.yaml` (forwarded only with `--on`).
- Always-forward vars: `~/.config/cloudify/remote-vars.yaml`. Env vars override all config files.

## Run refused for a missing secret

The needs check ran before any change. With a terminal, run the `sudo sv grant` lines it prints and paste each `SV_TOKEN=...` line into the waiting prompt. Headless: export the value, or store it in the vault (`CLOUDIFY/credentials/<NAME>` for working secrets, the deployment's path for inputs) and re-run.

## Full debug

```bash
DEBUG=true cloudify --on host install pkg     # keep ALL temp files, verbose
CLOUDIFY_LOG_LEVEL=DEBUG cloudify ...
```

## sudo prompts hang

Shadow `sudo` reads the password from `CLOUDIFY_REMOTE_PWD` (environment, or the vault at `CLOUDIFY/credentials/CLOUDIFY_REMOTE_PWD`).

## Host key warnings

Expected — cloudify uses `StrictHostKeyChecking=no` (containers churn host keys). Safe on Tailscale/Incus; for production, pre-populate `~/.ssh/known_hosts`.

## cloudify not found

Not on PATH. Do not self-install — ping your human (see SKILL.md).
