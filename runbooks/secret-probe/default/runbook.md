---
targets: probe
inputs: secret PROBE_SHARED_SECRET
map: CLOUDIFY_PROBE_ENV_SECRET=PROBE_SHARED_SECRET
---

# Runbook: secret-probe - a live test of Cloudify's secret supply

App `secret-probe` (flavor `default`), one package, nothing installed but a receipt.
Its one job is to make every kind of secret and every way of supplying it visible
in one short run. The package README (`pkg/secret-probe/README.md`) is the run sheet.

Playable: `cloudify app run secret-probe --name main --target probe=<node>:<instance>`
(install, a human gate, verify). Teardown is explicit: `--phase teardown`.

Supply the shared input from the environment (`PROBE_SHARED_SECRET=...`), leave
`CLOUDIFY_PROBE_PROMPT_SECRET` unset so it is asked for, and set
`CLOUDIFY_PROBE_SUFFIX_TOKEN` to any text. The input is mapped onto the package
variable `CLOUDIFY_PROBE_ENV_SECRET`, so the vault entry is the input's.

## Steps

### 1. Install

```bash step=install target=probe pkg=secret-probe
cloudify --on "$TARGET_PROBE" install secret-probe
```

### 2. Human gate - store the host-generated secret

```bash step=human-gate target=probe phase=generated
```

The host made a secret of its own at install. Read it, then store it for the deployment:

```bash
cloudify --on <node>:<instance> exec 'cat ~/.secret-probe/generated'
CLOUDIFY_PROBE_GENERATED_SECRET=<that text> cloudify deployment secret set secret-probe/default/main CLOUDIFY_PROBE_GENERATED_SECRET
```

### 3. Verify

```bash step=verify target=probe pkg=secret-probe
cloudify --on "$TARGET_PROBE" verify secret-probe
```

Read the table: `cloudify --on <node>:<instance> exec 'cat ~/.secret-probe/report'`.

## Teardown

```bash step=uninstall target=probe pkg=secret-probe phase=teardown
cloudify --on "$TARGET_PROBE" uninstall secret-probe
```

Then `cloudify deployment delete secret-probe/default/main` removes the vault entries
the run captured (it prints the `sudo sv delete` lines when there is no terminal).
