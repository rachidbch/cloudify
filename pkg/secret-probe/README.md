# secret-probe

A manual live test of Cloudify's secret supply (ADR-047). It installs nothing:
it proves sudo works and records, for every secret that reached the host, a
fingerprint (length and 8 hex of the sha256, never the value) in
`~/.secret-probe/receipt`. Use throwaway values.

## What each name exercises

| Name | Kind | How to supply it |
|---|---|---|
| `CLOUDIFY_REMOTE_PWD` (Cloudify's own) | working secret, remote sudo | environment, or vault `CLOUDIFY/credentials/CLOUDIFY_REMOTE_PWD` |
| `CLOUDIFY_GITHUB_READONLY_TOKEN` | working secret, required for install | environment, or vault `CLOUDIFY/credentials/...` |
| `CLOUDIFY_GITLABPWD` | working secret, optional (used when present, never asked for) | same |
| `CLOUDIFY_LOCAL_PWD` | optional local sudo password, local install only | same |
| `CLOUDIFY_PROBE_ENV_SECRET` | input, marked secret | environment (first supply) |
| `CLOUDIFY_PROBE_PROMPT_SECRET` | input, marked secret | leave unset: the hidden prompt, typed twice |
| `CLOUDIFY_PROBE_SUFFIX_TOKEN` | canary: secret by its `_TOKEN` ending alone, no marker | environment (it is required, so set it) |
| `CLOUDIFY_PROBE_GENERATED_SECRET` | input made on the host, stored afterwards | `cloudify deployment secret set` |
| `CLOUDIFY_PROBE_PLAIN` | control: not a secret | default `plain-ok`; must never be captured |

Replay (vault read) is exercised by `verify`, which needs the ENV, PROMPT and
GENERATED inputs. Working secrets are never captured.

### The suffix canary

Needs and capture count explicitly marked secrets only (`secret: true`); the
`_TOKEN` ending classifies a name for masking in records but does not make
Cloudify ask for it or capture it. So today `--needed-secrets` does not list
`CLOUDIFY_PROBE_SUFFIX_TOKEN` and the vault gets no entry for it. This row
records that edge; if it ever starts being asked for or captured, the behaviour
changed and the receipt line should be read again.

## Run sheet (bare package, `_direct` deployment)

```bash
cloudify --needed-secrets --on <node>:<instance> install secret-probe   # dry run: lists every need
export CLOUDIFY_GITHUB_READONLY_TOKEN=throwaway-1                       # or have it in the vault
export CLOUDIFY_PROBE_ENV_SECRET='env secret with spaces $HOME'         # PROMPT is left unset on purpose
export CLOUDIFY_PROBE_SUFFIX_TOKEN=suffix-1
cloudify --on <node>:<instance> install secret-probe                    # prompts for PROMPT; captures ENV, PROMPT, SUFFIX
```

Then, in a fresh shell with none of the input variables set, so the vault is
the only source:

```bash
PKG_VERIFY_TIMEOUT=4 cloudify --on <node>:<instance> verify secret-probe
cloudify --on <node>:<instance> exec 'cat ~/.secret-probe/report'
```

Pass means the output says `Verified secret-probe` and the report ends with
`secret-probe: PASS`. A secret that did not survive the round trip prints
`FAIL` with both fingerprints. `NOTE ... generated secret not stored` is
expected until you run the runbook's gate step below.

## Run sheet (application, the host-generated secret and the mapped input)

`cloudify app run secret-probe --name main --target probe=<node>:<instance>`
(see `runbooks/secret-probe/default/runbook.md`). The human gate shows the two
commands that store the host-generated secret; the verify step then replays all
three inputs from the vault and ends with a plain `PASS`.

## Cleanup

`cloudify --on <node>:<instance> uninstall secret-probe`, then the deployment
delete in the runbook (or the `sudo sv delete` lines Cloudify prints).

## Limits

- A new working secret name can only reach a host if Cloudify already forwards
  it, so the working secrets here reuse existing names (`lib/remote.sh` owns the
  list and its goldens pin it).
- Fingerprints sit on the host in a 0600 file; they are for throwaway values.
- A target whose remote user is root does not exercise sudo.
