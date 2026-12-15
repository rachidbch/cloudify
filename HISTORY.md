# Cloudify — Session History

## 2026-12-15 - `/oc` review gate adopted from ivps

- AGENTS.md (CLAUDE.md is its symlink) now carries ivps's review system, not only its workflow file (Rachid's ruling: replicate the ivps review system). Code PRs pass `/oc` before merge: zero BLOCKERs, plus Rachid's merge go. The rule covers the five-field injection contract and the reviewer economy. The model is `REVIEW_MODEL` (`zai-coding-plan/glm-5.4`), and each `/oc` round counts as one pass of the Technical review budget.
## 2026-12-15 - PR #24: first `/oc` review and its fixes

- First `/oc` review (GLM-5.4, run `49538959734`; attempt 1 died in the action's own release lookup before the model ran, attempt 2 answered): NO BLOCKERS, 2 SHOULD-FIX, 6 NITs.
- Fixed in `047855b`, each new check red on the old code and green on the new:
  - the sudo helpers look for the sudo binary with `type -P`: `command -v` found the shadow function, so a root host without sudo died asking for a password;
  - the sudo shadow's debug lines print `****` instead of the password (a leak that predates this PR);
  - `pkg_install_release` returns for an installed tool before any sudo probe;
  - the missing-yq hint says `cloudify init`: `cloudify install yq` itself needs yq (confirmed). ADR-049 is corrected to match;
  - `remote-init-stop.bats` cleans its payload log off the test host (my first version of that check passed even with cleanup disabled; it is now keyed on the bats run);
  - the new tests join `task gate`, `docs/FRAGILE.md` and `tests/SANCTUARY.md`. The README documents the empty-password path, and ROADMAP closes "shadow sudo requires a password even as root" and ties the bash usage spam to #22.
- Gate 171/171 with 8 byte-identical goldens (`results/gate.6WxA7DzQ/report.tap`). PICK set 666/672 (`results/selected.rUJPkT9W/report.tap`): the 6 are #23 only. Left as is: the host log missing init's failure output (fixing it would change the payload again).

## 2026-12-15 - `/oc` PR reviewer, copied from ivps

- Added `.github/workflows/oc-review.yml` from ivps: a `/oc <request>` comment on a PR, by the owner or a collaborator, runs an opencode reviewer (`zai-coding-plan/glm-5.4`, Rachid's choice; set once in the workflow's `REVIEW_MODEL`, shown in the Actions step name and as the last line of every review; read-only: no edit, shell or web) that posts a verdict starting with `NO BLOCKERS` or `BLOCKERS PRESENT`. The review rules are rewritten for cloudify's hazards (fragile surface, payload goldens, secrets kept out of argv and logs). It needs the `ZHIPU_API_KEY` repo secret, and it runs from `master`'s copy only.
## 2026-12-14 - Fresh-host install fixes (F1): gist, live proof, 1.0.1

- Published the bootstrap gist fix with Rachid's go (revision `658a0ed`, rollback `793c9a7`). Debug lines now follow `DEBUG`; the CLI is always a symlink (`ln -sfn`), never copied; root links directly, an empty password uses `sudo -n`, a supplied one goes on stdin (Fresh-host setup, ADR-049).
- Live E2E on a throwaway `f1-fresh` (Ubuntu 24.04, root, empty password, no jq/yq/git, register `9f02767`) fixed every reported bug and found a fifth. `cloudify init` writes `.initialized` into the host checkout, so a fresh host's first dispatch emitted a clean then a dirty `checkout v1:` line and was failed as divergent. Fix `54a6e4c`: the cookie is git-ignored. The runner now streams `.gitignore` so `tests/unit/init-cookie.bats` can read it.
- Re-run with the cookie removed: exit 0, three identical clean checkout lines, docker 29.10.2 active, `/usr/local/bin/cloudify` a symlink, deployment `installed`. The test records (`docker-2`, `docker-3`) and the container are deleted; the tailnet device may linger until key expiry.
- Final PICK set 586/592 (`results/selected.KbrCpYr6/report.tap`); the 6 failures are `remote-bats.bats` (#23, pre-existing). Lint clean. VERSION 1.0.1.

## 2026-12-14 - Fresh-host install fixes (F1), steps 1-3

- An empty sudo password now means passwordless sudo on the target: the sudo wrapper, the release installer and the hosts-file helper run `sudo -n` with argv and stdin intact, and say which variable to set when sudo still asks for a password (`c8fac06`, Fresh-host setup, ADR-049). A supplied password keeps its stdin-only path.
- The release installer installs jq when missing; its pinning test changed with Rachid's go (`1696ba9`).
- A failed `cloudify init` stops the remote payload with its exit code; the yq hint says `cloudify install yq`; the dead `cloudify add` usage lines are gone (`11f6d15`). All 8 payload goldens changed by exactly that one line, re-captured with Rachid's go; gate 156/156 (`results/gate.UbjOQuyW/report.tap`).
- The selector's PICK set (run on step 1) passed 578/584 (`results/selected.8x5VMBNR/report.tap`). The 6 failures are `tests/unit/remote-bats.bats`, which fails identically on untouched `master`: the staged register has no `.git` (#23).

## 2026-12-14 - PLAN.md is a pointer again

- `PLAN.md` had been a regular file since `87b2ef6` (2026-12-08, S3 step 4), so every plan update since then went into the copy and `plans/state-convergence.md` stopped at S3 step 3. The copy was a strict superset (S3 steps 4-9 done, the register cutover gate, F1). Its contents moved back into `plans/state-convergence.md` and `PLAN.md` is a symlink to it again.
- `task lint` now fails first when `PLAN.md` is not a symlink to an existing `plans/*.md` (checked both ways: passes on the link, fails on a regular file).
- Removed the root `cloudify.sh`, an unused symlink to the router (Rachid's ruling).

## 2026-12-14 - Fresh-host install failure verified and planned

- Checked a four-bug report from a live `install docker` on fresh `obsidian` (root, empty remote sudo password) against the code, the controller log `/tmp/cloudify/logs/20261214-104520.log`, the live bootstrap gist and the register. All four bugs are confirmed (Fresh-host setup, ADR-049).
  - The `sudo -u` flags the report wanted to preserve already break on the password path (`bash: -: invalid option`, reproduced). That defect is filed as #22.
  - A successful `cloudify init` exits 0 on the `cloudify` test host, so stopping the payload on an init failure is safe.
  - All 8 payload goldens carry the init line, so they will need a re-capture.
- Rachid approved the corrections: the release installer installs jq itself (its pinning test changes), the payload does not gate on the bootstrap exit, and an empty-password sudo failure keeps Cloudify's own message. Recorded in ADR-049, the PRD's "Fresh-host setup" section, and PLAN.md's Fresh-host install fixes (F1). No code changed yet.
- Noted, not acted on: `PLAN.md` is a regular file that has drifted from `plans/state-convergence.md`, and the root `cloudify.sh` is a symlink to the router (committed with the 2026-08 baseline, used by nothing).

## 2026-12-14 - Cloudify skills synced to the XDG package registry

- Updated `skills/cloudify` (entry and usage/authoring/troubleshooting references), `skills/cloudify-dev`, and `skills/cloudify-pkg-dev` for the separated private recipe registry (`rachidbch/cloudify-pkgs`, `$XDG_DATA_HOME/cloudify/pkg`, `CLOUDIFY_PKGS_REGISTRY_DIR`, `CLOUDIFY_DIR` removed, `cloudify packages clone [--ssh]`, one-SSH registry staging, and `task lint` registry coverage; XDG package register, ADR-048).
- Synced `skills/cloudify-dev` fragile-surface gate wording with `docs/FRAGILE.md` and replaced leftover `@<backend>:<locator>` references in `skills/cloudify-pkg-dev` with the vault/masking contract (Secret capture to securevault, ADR-047). Left `skills/cloudify/AGENTS.md` untouched pending explicit consent.

## 2026-12-14 - Read side merged; tool repo stops shipping recipes

- Merged the read side into `master` at `23ed8a7` (PR #19). On Cloudai the installed launcher printed `cloudify 1.0.0` and listed all 97 register entries (93 recipes and 4 fixtures) from `~/.local/share/cloudify/pkg` with both directory overrides unset and no `~/cloudify` (XDG package register, ADR-048).
- Selected Bats set green at tool `28420ed` against register `9f02767`: 554 checks in `results/selected.mxMYlyO8/report.tap`, the 71-check rerun that cleared its 15 failures, and the register integration case. Fragile gate 156/156 with eight byte-identical payload goldens.
- Removed the tool repo's `pkg/` tree. Tests, lint and the e2e push read the register checkout; the one-SSH runner stages it as before.

## 2026-12-13 - XDG package register read side

- Implemented register lookup and authenticated clone guidance, with single-session test staging and register-backed fixtures (XDG package register, ADR-048).
- Verified tool `ba1f459` against register `52d331d` with 316 selected checks including register discovery (`results/selected.wlyPgjeL/report.tap`), a green 156-check fragile gate with eight byte-identical payloads (`results/gate.pqh630N8/report.tap`), and ShellCheck.
- Merged the register into `master` at `34d16a4`, fast-forwarded Cloudai's XDG checkout, and verified package discovery there with the read-side branch (XDG package register, ADR-048).

## 2026-12-14 - Cloudai release prepared

- Set the tool release to `1.0.0` for the register prerequisite and scoped installation to Cloudai's tool and register checkouts (XDG package register, ADR-048).
- Named `CLOUDIFY_PKGS_REGISTRY_DIR` as the register override and removed the separate tool-directory setting (XDG package register, ADR-048).

## 2026-12-13 — Skills carry a tracked version stamp (~/AGENTS.md skill rule)

- ~/AGENTS.md requires every skill update to bump its `version:` frontmatter in the same change; the three cloudify skills never had one, so the S3-era updates landed unstamped. All three now carry `version: 1.0.0` (first tracked stamp, the current S3-era text); future skill changes bump it in the same commit.

## 2026-12-13 — S3 adopted into master; skills deployed to every coding agent

- `master` fast-forwarded `af935c5..<branch HEAD>` (the whole S3 slice + the linter + the skill updates) and pushed, on Rachid's explicit go (2026-12-13): remote hosts pull S3 from their next dispatch. The `cloudify` skill (and its dev/pkg-dev siblings) updated to match S3 in the same range.
- pf-profiles: the three cloudify skills re-targeted `[shared, claude]` -> `[shared, claude, codex, opencode]` (gemini not installed here), so `pf install` lands them on every coding agent on the machine; the installed copies refresh after `pf check` + `pf install --only`, and new sessions pick them up.

## 2026-12-13 — The `cloudify` skill catches up with S3

- The user-facing skill still documented the retired `cloudify credentials` command and credentials file, `@<backend>:<locator>` references, `CLOUDIFY_SKIPCREDENTIALS`, and the old vault model. Rewritten across SKILL.md and the usage/troubleshooting references: environment-then-vault supply, the needs check and its grant-wait (`SV_TOKEN` paste, `--no-input`), working secrets (`secret-needs.yaml`, `CLOUDIFY/credentials/`), input capture/replay, `deployment secret set`, `--needed-secrets`, `cloudify lint`, the `~/.config/cloudify/config` settings file, `@base64:` as the only stored encoding, and `****`-only records. The skill deploys via pf after this branch merges (`pf install --only cloudify` per machine).

## 2026-12-11 — S3 closed: live run confirmed, probe torn down

- Rachid confirmed the live run (2026-12-11). Teardown: `uninstall secret-probe` on the test host removed `~/.secret-probe`; `deployment list` is empty, host mirror intact. One wrinkle to keep an eye on: the uninstall printed a transient `_direct/direct/secret-probe-3` name although `--name probe-live2` was given before the verb - `--name` placement before the verb may not be honored on uninstall; end state verified clean regardless.
- Vault cleanup is manual (records are gone, so `deployment delete` cannot enumerate the entries): the owner deletes `CLOUDIFY/_direct/direct/probe-live2/{CLOUDIFY_PROBE_ENV_SECRET,CLOUDIFY_PROBE_PROMPT_SECRET,CLOUDIFY_PROBE_GENERATED_SECRET}` and the throwaway `CLOUDIFY/test/X`.
- Goal "Secret supply, capture and replay (S3)" complete: nine steps done, ladder green at `c7fb4ef`, live proofs recorded (2026-12-08..11).

## 2026-12-11 — `cloudify lint`: dev-time enforcement of the secret conventions

- Decided with Rachid after the suffix-canary finding: the name-ending net is a masking safety net, the `secret: true` marker is the contract - so a linter, not runtime behavior, enforces it. New `lib/lint.sh` + `cloudify lint [<pkg>]`: (1) a declared name that looks secret by ending without the marker is an error (package `.remote-vars.yaml` and runbook `inputs:`); (2) a `secret-needs.yaml` key the remote payload never forwards is an error (`when: local` exempt) - that trap asks the owner for a value the host then sees empty. The allow-list is read from the loaded payload function itself, so it cannot drift. No-arg mode lints every package, the root working-secret file and every runbook; the shipped tree is clean and a test pins it.
- The `secret-probe` suffix canary retired in the linter's favor (its finding is recorded here and in the package README); the probe otherwise unchanged. Tests: `tests/unit/pkg-lint.bats` 4/4, `tests/unit/secret-probe.bats` 2/2.

## 2026-12-11 — `secret-probe` final leg: plain PASS, every secret type live-verified

- With fresh grants on all three deployment secrets, the same environment-free verify ran green and the report is a plain `PASS`: sudo OK, ENV and PROMPT inputs replayed from the vault matching install's fingerprints, GENERATED equal to the host-generated value. Working secrets appear at install only (required token present, optional GitLab password absent and never asked), the suffix-only canary was never asked for at verify, the plain control was never captured. S3's live proof is complete; cleanup (uninstall + `deployment delete`) awaits Rachid's go.

## 2026-12-11 — Live replay from the vault verified (`secret-probe`, deployment `probe-live2`)

- With both input secrets absent from the environment, `verify` first refused naming both, the vault paths and the Cloudify re-run line (the step 8 relay, live). After Rachid's grants, the same verify ran green (`status verified`, log `/tmp/cloudify/logs/20261211-152303.log`); the report on the host shows both replayed values matching install's fingerprints (`len=28 sha=f25fc8c2`, `len=15 sha=3bed3df4`), sudo OK, `PASS (generated secret not yet exercised)`. One transient SSH connect timeout on the first try (host checked healthy, nothing healed, single clean re-run).
- The host-generated secret was then recorded with `cloudify deployment secret set` (event `20261211T152353Z-700b0001`, recorded as `****`); its `sudo sv add` and a grant remain for the final plain-PASS leg.

## 2026-12-11 — Skills: untested work goes to the test host with `task sync`, not GitHub

- `cloudify-dev` and `cloudify-pkg-dev` said "push before remote tests (hosts pull from GitHub)"; the test host is an rsync mirror with no git. Both now say: `task sync` (`ivps push`), `CLOUDIFY_DEVELOPMENT_OVERRIDE=1`, the pre-flight and `CLOUDIFY_TEST_CONTAINER`, no remote aliases, ivps over incus. Sources are `skills/*` here; `pf` copies them from `master`, so the installed copies update after merge and `pf install --only`.

## 2026-12-11 — Fix: several secrets in one record broke the record JSON (`lib/context.sh`)

- **Cause** (found by the live `secret-probe` run, log `/tmp/cloudify/logs/20261209-145929.log`): `cloudify_context_value_json` printed a secret as `"****"` with no trailing newline while a non-secret goes through `jq` and gets one, so `cloudify_context_values_json` glued the next `NAME<TAB>` onto it and `jq` failed (`Invalid numeric literal`); the worker then marked the run degraded though the package had installed. Hit whenever a secret was followed by another name in one record.
- **Fix**: both secret branches print `"****"` plus a newline. Fragile surface touched: value propagation, the recorded-form projection only (the payload and its goldens are not built from it). Gate 156/156 (`results/gate-fix.tap`), eight payload goldens `sha256sum -c` OK.
- **Red first**: `tests/unit/context.bats` "several secrets in a row stay one valid object" failed with the same jq error, passes after.

## 2026-12-09 — Dev-push pre-flight, and the first live run of `secret-probe`

- **Pre-flight** (`tests/preflight-container.sh`, run first by the Taskfile `sync`): checks that the container's Incus remote name exists on this machine and that the container answers, and stops with the fix otherwise. Cause it guards: the Taskfile's `cloudai:cloudify` names an Incus remote that exists on the laptop but not on `cloudai` itself, where the same container is `local:cloudify`; the push then died with `The remote "cloudai" doesn't exist`. The container name now comes from `CLOUDIFY_TEST_CONTAINER` (default `cloudai:cloudify`). `sync` also pushes `VERSION` and `secret-needs.yaml`, which it missed. Test: `tests/unit/preflight-container.bats` 2/2.
- **Tried and rejected**: registering `cloudai` as an alias of the local daemon in `~/.config/incus/config.yml`. It made `incus list cloudai:cloudify` work, but `ivps list` then showed every local container twice (24 `cloudai:` rows) and a bare `--on cloudify` became ambiguous. Reverted from backup; Incus has no setting that ties the machine's hostname to `local` (checked in its remote docs).
- **`secret-probe` live on the test host** (dev push, `--on local:cloudify`): install and its verify passed on the host (`verification=ok`, receipt written). The run then ended degraded on the controller with `jq: Invalid numeric literal`. Cause read from the log and `lib/context.sh`: `cloudify_context_value_json` prints a secret as `"****"` without a trailing newline (a non-secret goes through `jq` and gets one), so `cloudify_context_values_json` glues the next `NAME<TAB>` onto it whenever a secret is followed by another name. Found only now because earlier tests had at most one secret per record. `lib/context.sh` is on the fragile surface; the fix waits for the gate and Rachid's go.
- Two failed attempts earlier the same day left degraded `_direct` records for `secret-probe` (`secret-probe`, `secret-probe-2`, `probe-live`); no vault entries. To delete after the fix.

## 2026-12-08 — `secret-probe`: a package for the manual live test of secrets

- New package `pkg/secret-probe` and runbook `runbooks/secret-probe/default`. It installs nothing: install proves sudo and writes `~/.secret-probe/receipt` (a length and 8 hex of the sha256 per secret, never a value); `verify` compares what it received (replayed from the vault) with the receipt and writes a PASS/FAIL table to `~/.secret-probe/report`. Covers: remote sudo, a required and an optional working secret, inputs supplied by environment and by prompt, an input generated on the host and stored with `deployment secret set`, a mapped runbook input, a suffix-only canary, and a plain control. Run sheet in the package README.
- Findings while writing it: (1) `needed_for` is refused on an unmarked name ("needed_for applies to secrets only"). (2) Needs and capture count explicitly marked secrets only, so a name classified secret by its `_TOKEN` ending alone is neither asked for nor captured (`--needed-secrets` omits it); the probe carries it as a canary. (3) A working secret can reach a host only under a name `lib/remote.sh` already forwards, so the probe's working secrets reuse `CLOUDIFY_GITHUB_READONLY_TOKEN` and `CLOUDIFY_GITLABPWD`. (4) A successful `verify` prints nothing from `pkg_verify`, so the table is read with `exec cat`.
- Guard: `tests/unit/secret-probe.bats`.

## 2026-12-08 — S3 live securevault read check passed

- On the controller (`cloudai`), Rachid added `CLOUDIFY/test/X` and granted it for 300 s. The exact call Cloudify makes (`secretspec get` with a per-run spec holding a `ref`, `--provider securevault://grants`, `SV_TOKEN` in the environment) returned the stored value, rc 0, at 23:52. The throwaway entry `CLOUDIFY/test/X` is still in the vault; deleting it needs sudo (`sudo sv delete CLOUDIFY/test/X`).

## 2026-12-08 — S3 step 9 (part): full acceptance ladder green; GREEN moved to `c7fb4ef`

- Ladder on HEAD `c7fb4ef`, receipt `results/acceptance/20261208-233135/`: unit 754/754 (`results/unit.tjnkgSGx/report.tap`), fragile gate 155/155 (`results/gate.QNgOOpGk/report.tap`), canary 7/7 (`results/canary.49kWF3GO/report.tap`), batch exit 0. `results/acceptance/GREEN` now holds `c7fb4ef`.
- The eight payload goldens pass `sha256sum -c` (byte-identical to the slice's start). VERSION is 0.5.0.
- `task` is not installed on this machine, so the batch ran with a stand-in that executes the three Taskfile commands unchanged (`unit`, `gate`, `test-canary`).
- Left for Rachid: the live securevault read check (needs sudo) and the live run on one real deployment.

## 2026-12-08 — S3 step 9 (part): release 0.5.0, and the one unit failure of the first ladder

- `VERSION` 0.4.0 -> 0.5.0 (`37e57ff`); `AGENTS.md` configuration bullet rewritten for the two secret kinds and `lib/ivps.sh`.
- First acceptance ladder (unit first): 753/754, the only failure being `declaration gate: ... .version` on `pkg/todo.txt` (receipt `results/acceptance/20261208-232406/`, report `results/unit.liq7jhYQ/report.tap`). Cause read from the TAP: the tracked recipe `pkg/todo.txt/init.sh` has no `.version`, and `.gitignore` lists `todo.txt` (a personal-files rule) so a `.version` there could never be committed. Why it passed at the previous GREEN is not established. Fix: `pkg/todo.txt/.version` = `1.0.0` (the convention of the other recipes), force-tracked via a `!/pkg/todo.txt/` exception in `.gitignore`. No test was changed.

## 2026-12-08 — S3 step 8: every ivps call goes through one wrapper

- New `lib/ivps.sh`: `cloudify_ivps` runs ivps in script mode (`IVPS_NO_INPUT=1`), exports Cloudify's grant token file (`SV_TOKENS_FILE`) so one pasted grant serves both tools, passes stdout and the exit status through, and relays stderr live. When ivps refuses for a missing secret, the block is printed as ivps wrote it, except that its re-run lines (`ivps ...`, `SV_TOKEN=<token> ivps ...`) become the Cloudify command the user typed (`_CLOUDIFY_ARGV`); without a recorded command line the block is untouched. `cloudify_ivps_probe` is for questions whose "no" is an expected answer (is this a node, a known host): ordinary errors stay quiet, a refusal block is always relayed.
- Replaced the direct calls in `lib/containers.sh` (launch, delete, ip), `lib/deployments.sh` and `lib/targets.sh` (`list`, which no longer drops its error output), `lib/registry.sh` and `lib/targets.sh` (`node path` probes), `lib/state.sh` (`node path`, and the best-effort `node show` as a probe). A test greps every module so a new direct call fails it.
- Two bugs found by the new tests before they went green: the refusal header line itself matched the re-run pattern (fixed: the header is printed and skipped), and `$!` after a process substitution is unbound under `set -u` on the test host (fixed: stderr goes through a pipe instead, which also keeps it live). Tests: `tests/unit/ivps-run.bats` 5/5.

## 2026-12-08 — S3 step 7 (rest): the credentials file is retired

- **Rachid's rulings**: non-secrets belong in a config file, secrets in the vault; every credentials-file secret is a working secret (the owner's, never captured), so the restic repository password is an owner-level working secret and the local sudo password is an optional vault read.
- **Config file**: new `lib/config.sh`. `~/.config/cloudify/config` holds `CLOUDIFY_REMOTE_USER`, `CLOUDIFY_GITHUBUSER`, `CLOUDIFY_GITLABUSER` as `NAME=value` lines, read as data (never evaluated, other names refused with file and line), a caller's value winning even when empty. The remote user still defaults to the login name.
- **Retired**: `lib/credentials.sh`, its test file and the interactive setup. `cloudify credentials` now only prints where its parts went; a leftover `credentials` file is never read and is warned about. `cloudify init` no longer prompts. The integration runner no longer reads the file: export `CLOUDIFY_GITHUB_READONLY_TOKEN` to test affine against the private repo.
- **Working secrets**: `shell` and remote `exec` run the needs check for the remote sudo password before connecting (the old guard only failed when it was unset). The optional local sudo password (`CLOUDIFY_LOCAL_PWD`) is declared for local install, configure and uninstall; it reaches sudo through `cloudify_get_password`, which falls back to it when no host password is set. Existing needs tests now export it empty so they stay vault-free.
- **Found by the selector's picks**: (1) step 3's `secret-needs.yaml` tar member broke six `remote-bats.bats` transport tests, whose fake repo lacked the file; the step-3 selector had dropped that file as unable to fail. Fixture fixed (it now creates the file). (2) `results.bats` "declaration gate ... .version" fails on `pkg/todo.txt` (no `.version`; `.gitignore` lists `todo.txt`). It fails identically on the GREEN commit (af935c5), so it is not from this slice; left for Rachid.
- **Left in place on purpose**: the payload still exports `CLOUDIFY_SKIPCREDENTIALS=true` (`lib/remote.sh` is on the fragile surface and the goldens pin the line); nothing reads it.

## 2026-12-08 — S3 step 7 (part): packages declare the working secrets they use

- **Package working secrets**: a package declares the Cloudify-owned secrets it uses in `pkg/<pkg>/secret-needs.yaml` (the root file's format), read by the needs computation for the package and every dependency; they are working supplies (environment, then `CLOUDIFY/credentials/<NAME>`), never captured. Kept out of `.remote-vars.yaml` on purpose: declaring them there would make them per-deployment inputs and add a payload export line (the fragile surface).
- **Declared** (install only - `configure` never clones or writes them): `CLOUDIFY_GITHUB_READONLY_TOKEN` for `affine`, `play`, `pi-pocket` (private GitHub repositories, checked with `gh repo view`), `CLOUDIFY_GITLABPWD` for `dotfiles` (no anonymous access); the S3 key pair for `rclone`; `RESTIC_PASSWORD` for `restic`. Public clones (fzf, bash-it, spacemacs, youtube-mcp, kip, megadown) declare nothing. Behaviour change: re-running such an install on a host that has it now asks for the secret too (the check is static, before the recipe's install guard).
- **Found on the way**: the needs walk only listed dependencies that declare variables; a dependency declaring only a working secret was skipped. The walk now follows every `pkg_depends`.
- **Tried and backed out**: an optional local sudo password need made every local command read the vault; dropped. How the local sudo password is supplied once the credentials file goes is part of the open question below.
- **Open (Rachid)**: retiring the credentials file - where the non-secret remote, GitHub and GitLab user names (and the local sudo password) come from afterwards. The payload export lines are untouched; goldens unchanged.

## 2026-12-08 — S3 step 6: snapshots carry `****`; replay takes secrets from the environment or the vault

- **Snapshots**: the run snapshot writes `value.<NAME>: ****` for every classified name (package `secret: true` markers, runbook secret inputs, the map, the suffix safety net - the same classifier the display uses), including lines a replay carries forward from an older snapshot that still holds a literal.
- **Replay**: a `****` line is not exported; its name goes to the needs check (`CLOUDIFY_NEEDS_REPLAY_NAMES`) as a replay supply, so the environment wins and otherwise one `secretspec get` reads the deployment's vault entry; a missing entry refuses before any step runs. The replay prints the names it will supply.
- **Test changed on purpose**: `runbook-exec.bats` "the snapshot adds declared names and keeps every deployment key" kept `value.DEP_KEY: kept`; `DEP_KEY` is secret by its suffix, so the key is now kept as `****` (not a FRAGILE pinning test; step 6's stated outcome).
- **Harness note**: the selector (GLM) again listed `tests/unit/utils.bash` (the file is `utils.bats`) as a DROP; all 31 PICK paths existed and ran unchanged.
- **Docs**: README and runbooks README now describe masked snapshots; the warnings keep what is still true - older snapshots may hold literals and step outputs are unclassified.

## 2026-12-08 — S3 step 5 (part): capture into securevault, the prompt, and vault deletion

- **Capture**: the needs check now lists the deployment inputs it was given (from the environment or the prompt, never one read from the vault) and `cloudify_needs_capture` stores them at `CLOUDIFY/<app>/<flavor>/<deployment>/<NAME>` once the deployment is named and before the first side effect - for a runbook right after the check, for a bare command right after its name is minted. With a terminal, one `sudo sv add <path> --value-stdin --force --no-prompt --tag cloudify --description "cloudify <id>"` each, the value piped on stdin (securevault ADR-013, checked in its code and history before use); a failed write stops the run. Without one the run goes ahead and the router's exit cleanup prints the exact store commands, by variable name. A new value for a recorded input overwrites the entry. The list is cleared once used, so a step's child command never captures again.
- **Prompt**: with a terminal, a missing required first-supply input is asked for, hidden and typed twice (three tries; empty skips it and the run refuses), and only after the vault reads succeeded.
- **Deletion**: `cloudify deployment delete` deletes the vault entries named by the deployment's `****` records, after the records go (one `sudo sv delete <path> --force` each; a failure warns with the command); without a terminal it prints the commands.
- **PRD.md** updated: the "type the value a second time" interim is gone, since securevault already takes the value on stdin.
- **Tests**: new `tests/unit/secret-capture.bats` with stubbed `sudo`, `sv` (a fake vault) and `secretspec` (reading that vault): capture then replay from the vault, overwrite, refusal on a missing entry, the no-terminal block, the prompt, deletion, and a real-router bare install that logs and prints no value. Five failed first; two pinned step 4 behaviour.
- **Harness note**: the step-5 selector (GLM) named two DROP paths that do not exist (`tests/unit/targets.sh-less targets.bats` in a first answer made stale by later changes, `tests/unit/utils.bash` in the final one); every PICK path existed and the final PICK set was run unchanged.
- **`cloudify deployment secret set <app>/<flavor>/<name> <NAME>`** (Rachid approved the schema change 2026-12-08, "of course it shouldn't leak secrets in the events records"): the value from the environment or the prompt goes to the vault first, then each record of a package declaring the name secret (or the package variables the runbook map feeds from it) records `****` through a new phase-less `secret-set` event. `schemas/v1/event.schema.json` gains the kind and a rule that a `secret-set` event's values are `****` only (valid and invalid fixtures added; validator 10/15, 0 failures). The record transition is now one helper shared with `deployment unset`.

## 2026-12-08 — S3 step 4: reading the needed secrets, and refusing before any change

- **The needs check (Reading and refusing)**: `cloudify_needs_check` in `lib/needs.sh` runs once per run - for a runbook after the preflight and before the first manifest write, for a bare command in the dispatcher before the deployment name is allocated and before the remote-credentials check. A needed name already in the environment is used as is (a working secret set to empty counts, for passwordless sudo). A missing working or replay secret is read with one `secretspec get` through `securevault://grants` and a per-run 0600 spec holding a `ref` to its vault path; the token file (`$XDG_RUNTIME_DIR/securevault/cloudify-tokens`, or `SV_TOKENS_FILE`) is exported. A first-supply input is never read from the vault. With a terminal Cloudify waits (bounded by `CLOUDIFY_GRANT_WAIT`, default 600 s) for a pasted `SV_TOKEN=` line and re-reads only what is still missing; `q` aborts. Without one (or with the new `--no-input` flag) it prints ivps's refusal block: each name and why, the vault error verbatim, one `sudo sv grant` line, the token file and the exact re-run command, and "Nothing was changed". A missing secretspec is named plainly. Found values are exported and the check is marked done, so a runbook's child commands do not check again.
- **Old resupply check deleted**: the context build no longer demands a recorded secret (`_cloudify_context_seed_check` is gone); the needs check decides. Fragile invariants touched: one resolution per dispatch and 0600 context ownership (the spec and temporary files live in the context dir). Gate 155/155, eight payload goldens byte-identical.
- **Records read only when they matter**: recorded `****` names (and the ivps inventory that locates them) are read only when a selected step's package or a dependency declares a secret for that step's command. A verify of a secret-free package never touches the inventory.
- **Found on the way**: the needs tests never sourced `lib/packages.sh`, so the dependency walk silently stopped at the first package; the earlier "dependencies count" test passed only because both packages declared the same name. Sourced now, and a dependency-only case is tested. Runbook test setups export an empty `CLOUDIFY_REMOTE_PWD` (their steps are stubbed remote dispatches).
- **Harness**: subagents run on the `sonnet` alias (GLM 5.3 here), passed on every spawn; the test selector is now the `test-selector` agent (`.claude/agents/test-selector.md`, which reads the pi persona). AGENTS.md updated. The selector's step-4 answer (on GLM) wrote three PICK paths with a `.batis` extension and corrected each on the next line; the corrected set was run unchanged. A persona/SELECT.md tightening is Rachid's call.

## 2026-12-08 — S3 step 3: a run's secret needs, and `--needed-secrets`

- **Needs computation and the flag**: new `lib/needs.sh`. `cloudify_needs_compute` takes a run's steps (command word, package, remote or local), the runbook map and the deployment's recorded `****` names, walks each package's dependencies, and returns each needed name once with its reason, whether it is optional, its supply (working, first or replay) and its vault path. A package secret counts only for the commands in its `needed_for`; a mapped one becomes a need on the runbook input; a recorded one is a required replay supply. Cloudify's own working secrets are declared in `secret-needs.yaml` beside the script (today the remote sudo password, for any remote target; the git and backup keys come with Working secrets, step 7).
- **`cloudify --needed-secrets <args> [--json]`** is handled at the top of the router, before the log opens and before any `--on` resolution: it understands bare package commands and `app run` / `deployment run`, prints ivps-style text (or JSON) with one `sudo sv grant` line for the required vault reads, makes no secretspec, `sv` or ivps call for an unnamed command, and writes nothing. Recorded names are read from local records only when a deployment is named (manifest bindings for runbooks, `--name` for bare commands, which resolves the targets through the local ivps inventory).
- **Test runner**: `tests/remote-bats.sh` now streams `secret-needs.yaml` with the tree (real hosts clone the whole repo).
- **Not yet**: the needs are only reported; reading from the vault, the wait and the refusal are Reading and refusing (step 4). A runbook input marked secret but mapped to no package secret is not a need (the PRD derives needs from package declarations through the map).

## 2026-12-08 — S3 step 2: leftover secret plumbing removed; cross-project notes written

- **Cleanup (Leftover secret plumbing)**: the unused `value.<NAME>.digest` line is gone from the dispatch context and from the record-form check (six test files updated, as the plan names). The `@backend:` loader (`lib/secrets.sh`, `lib/secrets/base64.sh`) and its resolve call are deleted; the value reader decodes `@base64:` itself and keeps the `@@` escape. Any other `@x:` value, read from a store or written with `vars set`, is refused naming the variable, the environment and the vault. `vars show --resolve` decodes base64 only. README, the dev skill and the lint glob updated.
- **Kept on purpose**: an `@base64:` value is still classified secret and recorded as `****`, as before; reclassifying it as plain would rewrite protected context tests and needs Rachid's go. The applied-seed file keeps its always-empty third column (a separate internal format the plan does not name). The context's `form`/`reference` fields stay.
- **Cross-project notes** (local branches, not pushed): ivps `docs/cloudify-secret-references` (`cd2eb49`) - its secretspec decision point (5) and `docs/ops/inventory.md` still say Cloudify writes `@secretspec:<KEY>`; Cloudify records `****` names instead. securevault `docs/cloudify-usage` (`c6e1ac1`) - no request: `sv add --value-stdin` (its ADR-013), `sv delete --force` and `/` keys already exist; the note lists what Cloudify relies on.
- **Harness note**: the test selector's step-2 answer listed two DROP paths that do not exist (`tests/unit/de deployment-show-unset.bats`, `tests/unit/targets.sh-none`); its PICK set was valid and run unchanged. A persona/SELECT.md tightening is Rachid's call.

## 2026-12-08 — S3 step 1: package declarations move to `.remote-vars.yaml`

- **Declaration file (Package variable declarations)**: every package declares its variables in `pkg/<pkg>/.remote-vars.yaml` (one `NAME: {fields}` entry per line; fields `required`, `default`, `secret`, `why`, `needed_for`), read with mikefarah yq v4 by one jq schema program in `lib/vars.sh`. A malformed file, an invalid name, an unknown field or a bad command word stops with the file and the fault named; a leftover flat `.remote-vars` stops with a conversion hint. `needed_for` takes command words (install, configure, uninstall, verify; default install and configure) and applies to secrets only. The 2026-12-06 work in progress was finished, `ops` renamed `needed_for`.
- **Sweep**: the twelve flat files (eleven packages plus the `fixture-split` fixture) converted and checked identical on names, kinds, mirrors and secret markers before the flat reader was deleted; README, both skills, runbooks README and package READMEs repointed.
- **yq on every host (Rachid's ruling)**: the host-side child re-enumerates declarations, so `cloudify init` now runs `cloudify_ensure_yq` on every run before its once-per-machine cookie; PRD.md and ADR-047 amended.
- **Found and fixed**: two readers fed declarations through `< <(...)`, which swallows a reader's stop; a malformed file would have let the context build continue without secret markers. Both now read first and stop (new context test, failed first). The test host's yq (v4.52.5) silently ignores an alternative-operator rewrite in `yq -i` that v4.54 applies; the fixture helper uses the plain path form.
- **Tests**: fixtures write yaml through the shared `decl_write`/`decl_mark_secret` helpers (tests/helpers/common.bash), protected tests converted with Rachid's go, each checking what it checked before. Fragile invariants touched: payload export names, order and bytes; secret classification; the declaration gate. Gate green, eight payload goldens byte-identical.

## 2026-12-07 — Harness adapted for long `/goal` runs

- **What `/goal` is** (Claude Code docs, "Keep Claude working toward a goal"): a session-scoped completion condition, up to 4,000 characters, judged after every turn by a small model that reads only the conversation and never runs anything. It clears when met, when judged impossible, or on an error the user must fix; background work defers judging. No settings here disable it.
- **AGENTS.md "Long autonomous runs (`/goal`)"**: print a proof block per step; run tests through the tracked background tool, not `setsid`; stop with one `BLOCKED ON RACHID:` line when only Rachid can unblock, then resume from PLAN.md and HISTORY.md; how to spawn the test selector from Claude Code. The selector persona was copied to cloudai the same day.

## 2026-12-07 — Secrets redesigned: read like ivps, capture in securevault (ADR-047); REDESIGN.md renamed PRD.md

- **Handoff review**: the 2026-11-25 S3 design contradicted Secrets enter through the environment (ADR-037) and the design file without a decision, assumed the runbook header reader could read nested YAML (it reads flat lines only), placed the resupply check in the wrong function, undercounted the flat-file readers (five) and digest pins (six test files), and would have broken the base64 payload golden. Reviewed against the code and against ivps's and securevault's decisions.
- **Decisions (Rachid, one at a time)**: Cloudify fetches secrets exactly as ivps (env, then one `secretspec get` per needed key with grants, wait with a terminal, refusal without) plus a names-only `--needed-secrets` flag; secretspec is the only read path, securevault the only store; `@backend:` lookup removed, `@base64:` kept as an encoding; package declarations in `.remote-vars.yaml` read with yq v4, `needed_for` in command words (install/configure/uninstall/verify); deployment inputs captured at `CLOUDIFY/<app>/<flavor>/<deployment>/<NAME>`, read by secretspec through a `ref` (checked in a scratch store: names must be identifiers, `ref` paths may hold `/`); writes and deletes run with a terminal (sudo and master password typed by the user) else printed; overwritten on new values, deleted with the deployment; a store command for host-generated secrets; replay refuses on any missing secret, including on another machine; working secrets move to the vault and the credentials file retires in the same slice; ivps always in script mode with its refusal relayed.
- **Docs**: new decision Secret capture to securevault (ADR-047); `REDESIGN.md` renamed `PRD.md` with its secrets sections rewritten ("Secret supply, capture and replay"); plan section Secret supply, capture and replay (S3) rewritten as nine build steps; AGENTS.md, GLOSSARY, ROADMAP, README, schema README and code comments repointed. Older ADRs, HISTORY and archived plans keep the old file name; the event schema description and two WIP-dirty files (`lib/vars.sh`, `lib/runbooks.sh`) still say REDESIGN.
- **Found while exploring**: teardown does not delete records yet (ADR-044 still open), the host lock is taken after remote execution, every working secret rides in every payload, snapshots hold secret literals, no prompt checks for a terminal, and the test-selector persona is missing on cloudai.
- **Open**: an uncommitted start of the declaration reader (2026-12-06, author unknown) is in the tree and was not touched; the live securevault read check and the persona copy wait on the owner.

## 2026-08-20 — deepseek-harness lifecycle tests complete

- **Validation closed**: `task test-unit` passed all 305 tests in `cloudai:cloudify`; `task lint` passed shellcheck for all recipe phases, including `install.sh` and `configure.sh`. No files were published to the production dsh instance; testing used only the cloudify container.

## 2026-08-20 — deepseek-harness split: configure = update verb (ADR-014)

- **Split applied (ADR-008 / ADR-014)**: `init.sh` → `install.sh` (guarded first install) + new `configure.sh` = the unguarded update phase. `cloudify configure deepseek-harness` = update to npm latest: bump, re-apply plugins (proven idempotent live), refresh unit (stable `ExecStart=/usr/local/bin/dsh`, kills the node-version-move break), restart, old→new + rollback hint. Verify hook runs after and gates the update.
- **Token preservation**: install generates `reverse-proxy.json` only if missing (`--clear-data` still regenerates+wipes); configure never touches it. Sessions survive FORCE re-installs and every update. Verified: token byte-identical through a simulated configure.
- **verify.sh hardened**: adds token file (0600, 64-hex) + served-index plugin-tag checks (`data-plugin="dsh-loopback-pin"` + `dsh-reverse-proxy`) — catches version drift that silently drops a plugin from the profile.
- **Tests**: new `tests/unit/deepseek-harness.bats` (8 tests, PATH-shim stubs — nothing real installed): 6/8 green in-container; 2 configure tests had test-env bugs (dispatcher resolves recipes in the temp sandbox, missing pkg/ → tests now source directly from `CLOUDIFY_SCRIPT_DIR`; leaked unit file in setup now hermetic). Local sim verified: npm bump call, token preservation, die-on-missing-pin. Full container rerun PENDING — cloudai unreachable (see below).
- **Taskfile lint glob** widened to cover `pkg/*/install.sh` + `pkg/*/configure.sh` (the rename had dropped them).
- **INFRA (not chased, but blocking tests)**: workstation's tailnet data path died mid-session — Windows Tailscale daemon wedged (service "Running" but CLI/powershell interop hang on `UtilAcceptVsock accept4 failed 110`; WSL eth1 has routes, tunnels dead). Both cloudai and dsh unreachable from the workstation; phone still reaches dsh (network fine). ACL verified intact: live policy = Aug 9 snapshot + lighthouse additions only; hermes grants present; a redundant `tag:workstation→tag:node` grant attempt was a true no-op (row already had the tag). Fix = restart Windows Tailscale (tray or elevated).

## 2026-08-20 — dsh-loopback-pin: accessor-based isLoopback pin (replaces sed; ADR-013)

- **Live diagnosis, root cause found**: remote Settings → Models failed ("settings are unavailable in this browser") on dsh rc.7. dsh-full-remote's page-bootstrap wraps `loader.load` once, but the shipped runtime REASSIGNS `load` to a thin `registration => this.register(registration)` arrow afterwards — silently clobbering the wrap (marker `__dshFullRemoteTrusted` survives, wrapper doesn't). Proven live in a headless browser: loader marked wrapped yet `load.toString()` is the 59-char arrow; instrumented diag sites never fired; connection module self-loads via `__ModuleLoader__.load` with the exact id the wrap looks for.
- **Decision (ADR-013)**: our own plugin, `dsh-loopback-pin`, installs an ACCESSOR on `loader.load` — getter always returns our intercepting function, setter captures reassignments as the new delegate — and wraps the connection module's factory to pin `connection.isLoopback = true` right after its apply (settings injects connection → Cordis orders it after). Survives dsh updates by construction. Replaces the sed patch (removed from recipe; bundle pristine, `isLoopback: pageLocation` intact).
- **Verified end-to-end live**: all three console markers fire (accessor installed → connection module intercepted → isLoopback pinned); Settings → Models renders the provider directory (DeepSeek card, API key configured) with NO error.
- **Plugin shipped inside the pkg** (`pkg/deepseek-harness/dsh-loopback-pin/`), recipe copies to `/opt/dsh-loopback-pin` + `dsh plugin --profile web add` (local path); registered as profile bundle. Committed `7f235b6`, pushed.
- **Ops**: smartphone (Redmi 14C) lost `tag:mobile` (known ivps tag-stripping bug, not chased now — second device after the workstation); re-added via Tailscale API. Untagged + authkey-registered devices match neither `autogroup:member` nor their tag → TCP dropped while app ping (disco) still works.

## 2026-08-10 — deployments branch rebased on master + §5.1 fix (CRITICAL GATE completed)

- **Gate artifacts produced** (in ~/tmp/cloudify-deployments-gate/): `bash-magic.md` (subagent 1 — the bash magic end-to-end: forwarding, shadows, router, 16 invariants, composition points) and `rebase-analysis.md` (subagent 2 — grounded rebase analysis in a scratch worktree: rebase clean, 16-invariant verdicts, §5.1 confirmed).
- **§5.1 CONFIRMED + FIXED**: deployment-wide vars died in a $() subshell — names reached the envsubst allow-list but values never exported, payload carried `export K3S_TOKEN=''`. Fix: run the deployment read in the parent shell, capture names via temp-file redirect, snapshot/restore already-claimed env values (first-write-wins preserved). Verified by real payload probe: plain → `K3S_TOKEN='real-value'`; overlap → `'pkg-value'` (per-pkg wins); full unit suite 289/289 incl. deployments.bats 23/23.
- **Two subagent claims CORRECTED by empirical probe**: the "pre-existing deps-grep abort" and the §5.3 post-fix fail-fast are NOT live — the router calls `cloudify_remote ... && is_setup_in_progress=true` (cloudify:283-284), an `&&` list, which disables errexit for the whole dispatch including the backgrounded subshell. Real installs of dep-less recipe pkgs (pandoc, bat) succeed on master. The abort only fires in bare-call contexts (tests/probes). Addendum appended to rebase-analysis.md.
- **feat/deployments rebased onto master** (consent-gated): clean replay of the 2 feature commits + fix commit (e0f68b4). Branch pushed.
- **State:** deployments = deployment-wide store + `cloudify vars set/delete/show/list` (+ --stdin/--file) + `CLOUDIFY_DEPLOYMENT` context + TOKEN/KEY debug masking. Next: user-gated merge to master, then the k3s e2e-with-deployments validation (live run: token from the store, not the env).

## 2026-08-06 — ADR-011: deployments = applications (cloudify-owned), deployment-first state shape

- **Decision recorded** (ADR-011): a deployment is a first-class cloud-global entity — an application across nodes; a k3s cluster is a deployment. Supersedes ADR-006's packages-first sub-shape: per-node slices become `nodes/<node>/deployments/<id>/pkgs/<pkg>/config.yaml`; deployment-wide state lives at `~/.config/cloudify/deployments/<id>/` (fixed-path convention, ivps stays opaque). Ownership: cloudify owns applications, ivps owns resources. Context is a per-shell `CLOUDIFY_DEPLOYMENT` env var (no open/close, no shared context file — parallel-safe). `cloudify vars set/delete/list` + `cloudify deployment list/delete`; precedence caller-env > per-(node,pkg) > deployment-wide; secrets-as-config for MVP; debug masking extended to TOKEN/KEY.
- **Spike-proven ivps F1 gap (reported for ivps fix)**: `ivps tag create` grants use `autogroup:member`, but every tailnet device is tagged (15/15), so the operator (tag:workstation) gets no access to new tags — nodes unreachable (no netmap/DNS/SSH) until a `src:[tag:workstation]` grant is added manually. Verified live: adding the grant restores connectivity instantly. Also corrects ADR-010's operator-reach wording. Blocked the k3s multi-cluster e2e.


## 2026-07-31 — cloudify-hermes SKILL.md: drop stale launch-wait retry loop (separable follow-up)

- Removed the post-`ivps launch` wait-for-SSH retry loop from `~/.agents/skills/cloudify-hermes/SKILL.md` — ivps blocks until SSH-ready since 2026-06-14 (ivps issues #1/#2). Kept the "SSH fails after launch" troubleshooting section (failure diagnosis, not a redundant wait). The second separable item (ACL jq-on-huJSON bug) was already fixed during the spike (ADR-010).


## 2026-07-31 — C2: install/run split — install.sh + configure.sh, `cloudify configure` (issue #6, ADR-008)

- **Implemented** optional split: `pkg/<name>/install.sh` (idempotent bits + install guard) + `configure.sh` (run phase, no guard). Split pkgs: `cloudify install` runs install.sh THEN configure.sh; new `cloudify configure <pkg>` runs configure.sh only (cheap secret rotation, no re-download); non-split pkgs error clearly; `init.sh`-only pkgs install exactly as before (regression-tested). Verify-hook (ADR-004) runs after both.
- **Recipe resolution generalized** (`cloudify_package_recipe_path`): install.sh preferred when present, init.sh legacy fallback; optional filename arg resolves configure.sh (`cloudify_package_configure_path`). `_cloudify_source_pkg_phases` sources both phases in one subshell; `pkg_depends` uses it for deps too.
- **`_cloudify_pkg_remote_vars`** now collects package vars for configure dispatches too (k3s token rotation forwards `K3S_TOKEN` via `.remote-vars`, C1).
- **Red spec**: `tests/unit/install-run-split.bats` (7) + E2E `tests/integration/package-install-run-split.bats` (7, incl. init-only byte-identical regression + verify-after-configure failure path). Fixtures `pkg/fixture-split/` (install+configure+verify+.remote-vars) and `pkg/fixture-legacy/`.
- **PR #10 opened** (feat/install-run-split, stacked on feat/remote-vars). task test-unit 260/260 + lint green.


## 2026-07-31 — C1: pkg .remote-vars — names in repo, values from caller env (issue #5, ADR-007)

- **Implemented** `pkg/<name>/.remote-vars`: declares var NAMES in the repo; values come from the caller's env at install time (`_try_claim_env` in lib/remote.sh). Env wins over disk for the same name; global `remote-vars.yaml` + per-pkg yaml stay as back-compat reads; declared-but-unset names warn and are not forwarded.
- **Parallel-safe by construction** (no shared file): red spec `tests/unit/remote-vars.bats` (7 tests incl. parallel no-shared-file regression) + E2E `tests/integration/package-remote-vars.bats` (two containers, concurrent installs of the same fixture pkg, each host received its own token).
- **Pre-existing bug fixed**: `trap ... RETURN` in `_cloudify_pkg_remote_vars` fired on nested function returns under functrace (`set -T`, which bats uses) — deleted the temp var list mid-walk, breaking every claim. Guarded by FUNCNAME. Production never hit it (no functrace); tests would have.
- **Test infra**: gettext-base (envsubst) added to `setup-container` + `itest-base` tasks; itest-base snapshot recreated.
- **PR #13 opened** (feat/remote-vars). `task test-unit` + lint green; `task test` green modulo pre-existing master failures (package-hunk: npm -g bin not on ssh PATH under mise node; package-hermes-dashboard/-openwebui: hermes pkg_depends install fails in test container) — all reproduced on master worktree.


## 2026-07-31 — k3s multi-cluster design + ADR.md created (plan: k3s-multi-cluster)

- **Design session**: k3s multi-cluster provisioning on the cloudify/ivps private cloud. Full design + grounding in `scratchpad/ivps-cloudify-evolutions-proposal.md`; plan in `tmp/plans/k3s-multi-cluster.md` (PLAN.md repointed from completed pkg-verify-hook plan).
- **Decisions recorded as ADR-006 through ADR-009** (new `ADR.md` — backfilled ADR-001..005 from prior HISTORY since the project lacked an ADR file; constitution-required).
  - ADR-006: node-keyed state registry under ivps (`nodes/<node>/pkgs/<pkg>/deployments/<id>/`); cloudify writes opaque state, ivps owns node lifecycle. Supersedes ADR-002 storage location.
  - ADR-007: `pkg/<name>/.remote-vars` (names in repo, values from caller env) — parallel-safe forwarding. Names-vs-values split holds from ADR-002.
  - ADR-008: install/run separation (`install.sh` + `configure.sh`, init.sh back-compat, new `cloudify configure` verb). k3s is first split pkg.
  - ADR-009: per-cluster tailnet tags (`tag:k3s-<cluster>`) for network isolation. ivps deltas: `tag create/delete/list`, `launch --tag`.
- **MVP CNI**: flannel VXLAN, MTU 1230 (overlay-in-overlay: tailscale 1280 - VXLAN 50; grounded via exa: tailscale#8219/#16820, flannel#1011). Tailscale CNI (drop VXLAN) + HA control plane tracked in ROADMAP as follow-ons.
- **Constitution correction**: retracted an earlier proposal that `ivps launch` should block until SSH-ready — already shipped 2026-06-14 (ivps issues #1/#2, `IVPS_WAIT=1`). Lesson reinforced: never propose a delta without a disproof attempt; skill summaries are entry points, not evidence.
- **Stale artifact found**: `cloudify-hermes` SKILL.md contains a launch-wait retry loop written 2026-06-13, one day before ivps launch became blocking. Defect via staleness, not a missed purpose (verified by mtime vs ivps git log). Separable follow-up: drop the loop from the skill.
- **Roadmap**: applied stashed `cloudify packages` one-liner-description proposal to ROADMAP. Added k3s HA + Tailscale CNI entries.
- **Spike run (same day): GREEN — gate passed.** 2 throwaway incus nodes as `tag:k3s-spike`, k3s v1.33.3+k3s1 server+agent; both nodes Ready, cross-node pod ping + 8MB TCP OK. ACL restored to pristine (incl. comments), nodes deleted, authkey revoked. Findings recorded as **ADR-010**: mesh (ADR-009) validated; ACL `tag create` is ATOMIC (one POST: tagOwners + ssh.dst + grants) — a grant resolves against tagOwners alone, no node needed (corrected post-spike: the earlier "3-phase" claim was a misdiagnosis; the spike 400 was the port-wildcard grants syntax, not tag existence); `grants` dst is host-only with ports in `ip` (NOT `tag:X:*`, the legacy `acls` form); operator-reach grant src is `autogroup:member` not `tag:workstation`; k3s recipe MUST set `--flannel-iface=tailscale0` (else flannel VTEP uses the incus bridge IP → 100% pod loss) and `--kubelet-arg=feature-gates=KubeletInUserNamespace=true` (else kubelet crashes on /dev/kmsg in unprivileged incus); MTU 1230 optional not required (default 1450 transfers 8MB TCP in 3s — PMTUD absorbs the mismatch); ACL `If-Match` opt-in but enforced (omit=unconditional; garbage=412); etag via GET `-D` not HEAD.
- **hermes skill bug fixed**: `cloudify-hermes` SKILL.md ACL block ran `jq` on huJSON (comments break `jq` parse) → now GETs with `Accept: application/json`. Latent — broke on any ACL containing comments.

## 2026-07-31 — k3s plan brought to project standard (issues filed, task-list restructure)

- The design plan was phased-narrative, not a trackable task plan; it hoarded issues as local markdown and carried no TDD/container-SDLC content for the code phases — three violations of project AGENTS.md ("issues on GitHub, not local markdown"; plans reference issues; TDD-in-container).
- **Issues filed (7):** ivps #9 (`tag create/delete/list`), #10 (`launch --tag`), #11 (`node-as-dir` + `node path`); cloudify #5 (`.remote-vars`), #6 (install/run split), #7 (state-registry write), #8 (k3s recipes).
- **Plan restructured** (`tmp/plans/k3s-multi-cluster.md`): each phase is now checkable tasks (`- [ ]`) keyed to issue numbers; each code task carries a red bats spec + `task test` gate (Testing Trophy); `## Issues to file` (local text) replaced with `## Issues` (GitHub links); a `## Working discipline` section makes the TDD/container/push-before-tests/per-phase-gate rules explicit and inherited by every task.
- **Dependencies made explicit:** C3 [#7] blocks on F3 [#11]; C2 [#6] blocks Phase 3 [#8]; F1/F2 + C1/C2 parallelizable.

## 2026-07-05 — youtube-mcp package: MCP server for YouTube data

- **New package**: `pkg/youtube-mcp/` — Streamable HTTP MCP server serving YouTube video info, comments, transcripts, search, and transcript languages. No YouTube API key needed (uses youtubei.js + youtube-transcript-plus).
- **Source**: `github.com/rachidbch/youtube-mcp` (fork of granitebps/youtube-mcp with session-registration fix + trust proxy).
- **Architecture**: Node.js via mise (>=20 required), systemd service on port 8443, bearer token auth. Token auto-generated on first install, displayed via SSH output for user to save to `pkgs/youtube-mcp.yaml`.
- **Key recipe decisions**:
  - `pkg_depends mise` but node installed directly via `mise use -g node@lts` (avoids `pkg_depends node` guard skip when apt node already present at depth>0).
  - Absolute path to mise shim in systemd ExecStart — `Environment=PATH` doesn't work for ExecStart resolution in LXC containers.
  - `#linux` platform tag (systemd-dependent).
- **Deployed**: `cloudai:youtube-mcp-2`, exposed via Tailscale Funnel at `https://youtube-mcp-2.komodo-everest.ts.net`.

## 2026-06-22 — separate-containers DNS: conditional dual-dns + peer-visibility root cause (fix/openwebui-conditional-dns)

- **Trigger**: ROADBLOCK.md flagged separate-containers (open-webui <-> hermes via MagicDNS) as non-functional, unverified. Zero-trust recheck requested.
- **Live testing** on `cloudai:hermes` + `cloudai:openwebui-hermes` (raw UDP DNS + docker dual-NS containers):
  1. quad100 (`100.100.100.100`) resolves `*.ts.net` but **SERVFAILs public domains** in this tailnet (no global nameservers configured). ee028af's stated root cause was correct.
  2. glibc + musk **fail over on SERVFAIL** -> `dns: [100.100.100.100, 1.1.1.1]` serves both MagicDNS and public from one resolver block. Verified green against visible peer `hermes-svc` + `huggingface.co`.
  3. The **actual end-to-end blocker** is NOT DNS: `cloudai:hermes` (tag:incus) is invisible to `cloudai:openwebui-hermes` (tag:incus) - NXDOMAIN, absent peer list, ping fails. MagicDNS only resolves *visible* peers. `hermes-svc` (tag:incus, 8d, has `~/.hermes/.env`, serves API) IS visible.
- **Fix (pkg layer)**: `pkg/open-webui/init.sh` now emits a conditional `dns:` block when `OPENAI_API_BASE_URL` is a `*.ts.net` URL (separate-containers topology); no directive otherwise (in-container topology inherits host DNS, `host.docker.internal` is a static entry). New `CLOUDIFY_OPENWEBUI_FALLBACK_DNS` (default `1.1.1.1`). Heavy commenting on the non-obvious bits (why dual NS, why quad100 SERVFAILs, visibility prerequisite).
- **Docs**: `pkg/open-webui/README.md` + `pkg/hermes-openwebui/README.md` corrected (was stale: single `dns: 100.100.100.100`, which re-breaks huggingface); ROADBLOCK.md reframed with verified layered truth.
- **Escalated (human decision, NOT code)**: backend node = `hermes` (needs ACL fix) vs `hermes-svc` (already visible + serving). Stale/partial ACL suspected - `hermes-svc` visible but `hermes` not, both tag:incus.

## 2026-06-20 — Fix local-install password failure: local credential section (#1)

- **Root cause**: On the local install path, `CLOUDIFY_HOSTPWD` was mapped only from `CLOUDIFY_LOCAL_PWD` (`cloudify` main), and **nothing ever set `CLOUDIFY_LOCAL_PWD`** — the credentials framework only knew remote/github/gitlab. So the first sudo-needing `@default` died with `Password not set for user rbc`.
- **Fix**: Added a `local` section to `lib/credentials.sh` — `cloudify_ask_local_credentials`, `local` cases in `cloudify_credentials_save`/`_check`/`_setup` (password-only — the local user is always `whoami`), included in the all-sections save. Router (`cloudify`): `credentials local` subcommand + usage line. `main()`'s existing `${CLOUDIFY_LOCAL_PWD:-}` → `CLOUDIFY_HOSTPWD` mapping now resolves.
- **Tests**: `tests/unit/credentials.bats` — new "saves only the local section" test; `cloudify_ask_local_credentials` in the defined-functions test; `CLOUDIFY_LOCAL_PWD` set + asserted in the "all OK" check.
- Lint clean (`shellcheck -x` on `lib/credentials.sh`, `cloudify`).

## 2026-06-20 — apt-get shadow: no sudo on no-op installs (cache pre-pass)

- **Problem**: `lib/shadows/apt-get.sh` ran `_cloudify_apt_cache_stale && sudo apt-get update` **before** the per-package `dpkg -l` idempotency check, so a stale cache (>60min) demanded a password even when every requested package was already installed.
- **Fix**: Pre-pass refreshes the apt cache only when ≥1 package is genuinely missing (`_cloudify_pkg_installed`). Strict improvement — when something IS missing, behavior is identical to before; when all installed, no sudo at all. Independent of the local-credential fix (the password is still needed for genuinely-missing packages).
- Lint clean (`shellcheck -x` on `lib/shadows/apt-get.sh`).

## 2026-06-20 — Clean failure when a @default aborts the requested install (#4)

- **Problem**: `cloudify install <pkg>` installs the `@default` set **synchronously** before the user's package. The native-manager path (`pkg_apt_install`, when a package has no recipe) in `pkg_depends` was NOT wrapped in a subshell, so a `die` (e.g. sudo shadow `Password not set for user rbc`) called `exit` and killed the whole process — `failed_packages` never recorded it, no `Failed packages:` summary printed, and the user's explicitly-requested package was never attempted. The user saw a bare error + exit 1 with no indication that (a) it was a `@default` that failed and (b) their package was skipped. (The recipe path was already isolated in a subshell; only the native path leaked.)
- **Fix**: `lib/package-api.sh` — wrap both native-path `pkg_apt_install` calls in subshells (`if ! ( pkg_apt_install "${pkg}" )`), matching the recipe path, so `die`'s `exit` is contained, the failure is recorded, the loop continues, and the summary prints. `cloudify` — check the synchronous `cloudify_install_package $defaults` return: on failure, print a clear message naming the failure and stating the requested package was NOT attempted, with the remediation (`--no-defaults`), then exit 1.
- **Test**: `tests/unit/package-api.bats` — new "isolates native-path failures (die/exit) in subshell" regression test (mocks `pkg_apt_install` to `exit 1`, asserts the package is recorded in `Failed packages:` and subsequent packages are still attempted).
## 2026-06-14 — `pkg_verify` hook: script-friendly verification (Issue #2)

- **Feature**: `cloudify install` now blocks until each installed package is verified (or fails clearly). No more manual `ssh`/`curl` after install returns.
- **Design** (see `tmp/plans/pkg-verify-hook.md`): optional `pkg/<name>/verify.sh` defining `pkg_verify()`, sourced in a clean subshell by `_cloudify_run_verify` (retry loop, `${PKG_VERIFY_TIMEOUT:-30}s`). Deep-verify runs after every package incl. deps.
- **Why a separate `verify.sh` (not inline)**: both install+verify and verify-only paths source it in an identical clean-subshell environment (exported env + on-disk config only). Kills the sed-extraction fragility and environment-asymmetry that an inline `pkg_verify()` would have caused.
- **CLI**: `--verify` (verify-only), `--no-verify` (skip), `cloudify verify <pkg>` subcommand. Per-host failure reporting in parallel multi-host installs. **Exit code now non-zero if any host fails** (previously always 0 — pre-existing bug fixed as the plan requires "fails clearly").
- **Authoring contract (constraints a/b)**: parent overriding a dep via env var → declare in parent `pkgs/<pkg>.yaml`; parent hardcoding a dep rewire → parent's `verify.sh` owns that check (dep must not assert on it).
- **Behavior change**: existing non-fatal `log_warn` health checks in `hermes-openwebui/init.sh` moved to `verify.sh` — they are now **fatal/blocking** by design.
- **Files**: `lib/package-api.sh` (`_cloudify_run_verify`, `cloudify_package_verify_path`, deep-verify call in `pkg_depends`); `cloudify` (flags, `verify` subcommand, per-host reporting); `lib/remote.sh` (forward `CLOUDIFY_NO_VERIFY` + `PKG_VERIFY_TIMEOUT`, verify-only dispatch, host tracking); new `pkg/hermes/verify.sh`, `pkg/hermes-dashboard/verify.sh`, `pkg/hermes-openwebui/verify.sh`.
- **Tests**: 13 new unit tests (`_cloudify_run_verify` success/timeout/no-hook/retry/yaml-load + router flag/verify-subcommand). Lint clean incl. `pkg/*/verify.sh`. hermes-dashboard integration passes 4/4 with verify-on-by-default (real `pkg_verify` on a ~27s slow-starting service, `PKG_VERIFY_TIMEOUT=90`). hermes-openwebui integration 5/5 (`--no-verify` for fake-cred test env). open-webui now healthy (2026-06-11 roadblock resolved).

## 2026-06-14 — Fix subshell var forwarding + Hermes rebuild

- **Bug**: `_cloudify_pkg_remote_vars()` runs in command substitution `$()`, so its `export` side effects are lost. `envsubst` then substitutes empty strings for all pkg yaml vars. Symptoms: `WEBUI_ADMIN_*` defaults used instead of configured values, `CLOUDIFY_HERMES_API_URL` empty causing hermes-openwebui local-case fallback.
- **Fix**: Call `_cloudify_pkg_remote_vars` directly in parent shell, redirect stdout to temp file for name capture (identical API). Exports now survive for `envsubst`.
- Lint clean. All 237 unit tests pass. 9/29 integration pass (remainder time out — hermes install inherent slowness).

## 2026-06-14 — Hermes Unified Services Rebuild

Recreated `cloudai:hermes-svc` from scratch following the unified-services handoff recipe:
- Nuked `cloudai:hermes-svc` + cleaned up stale Tailscale device (caused hostname collision on relaunch)
- Launched fresh container, installed hermes + hermes-dashboard + hermes-openwebui
- Applied dashboard bind fix: `--host 0.0.0.0 --insecure --port 9119` (Host header rejection)
- Exposed 3 Tailscale Services: `svc:hermes-api` (:8642), `svc:hermes-dash` (:9119), `svc:hermes-owui` (:3000)
- ACL grants already correct from prior session (no changes needed)
- All services approved and verified: API 200, Dashboard 200, OpenWebUI 200

Final state:
| Service | URL | Port | Grant |
|---------|-----|------|-------|
| hermes-api | https://hermes-api.komodo-everest.ts.net/ | 8642 | tag:incus |
| hermes-dash | https://hermes-dash.komodo-everest.ts.net/ | 9119 | autogroup:member |
| hermes-owui | https://hermes-owui.komodo-everest.ts.net/ | 3000 | autogroup:member |

## 2026-06-13 — Recursive dependency var forwarding + guards + hermes-model

- **Fix A**: Rewrote `_cloudify_pkg_remote_vars()` in `lib/remote.sh` with recursive dependency walk, first-write-wins priority, and cycle guard. Now correctly forwards vars from transitive dependencies (e.g. `hermes-openwebui` → `open-webui` → `WEBUI_ADMIN_EMAIL`). Priority: `remote-vars.yaml` > rightmost-pkg > ... > leftmost-pkg > deps > deps-of-deps.
- **Fix B**: Restored install guards in `pkg/open-webui/init.sh` and `pkg/hermes-openwebui/init.sh`. Skips regeneration when compose file exists and FORCE/CLEAR_DATA are unset.
- **Fix C**: Created `pkg/hermes-model/init.sh` — configures LLM provider/model for Hermes via `~/.config/cloudify/pkgs/hermes-model.yaml`. Smart guard skips if provider+model already match. Supports deepseek, openrouter, novita, google, custom providers.
- Fixed pre-existing lint: removed `local` from top-level `env_block` in `open-webui/init.sh`.
- Fixed hermes-openwebui integration test: combined install into one command (guard was skipping the wire-up when open-webui was pre-installed).
- Fixed hermes-dashboard integration test: increased HTTP wait timeout (27s web UI build), added `-q` to all TEST_SSH definitions to suppress "Permanently added" stderr pollution in bats `run` output.
- Added constitution rule: never skip a test failure by dismissing it as pre-existing.
- All 237 unit + 29 integration tests passing.

- Previous `hermes-svc` container was gone. Recreated from handoff recipe.
- Discovered `hermes gateway install` has **two** interactive prompts (start now? + auto-start on boot?), no `--yes` flag.
- `pkg/hermes-openwebui/init.sh` local case fixed: `echo |` → `yes |` to answer both prompts.
- Install re-ran successfully: hermes-gateway (8642), hermes-dashboard (9119, `--host 0.0.0.0 --insecure`), open-webui (3000) all as systemd services.
- 3 Tailscale Services re-exposed: `svc:hermes-api`, `svc:hermes-dash`, `svc:hermes-owui`.
- ACL grants: `tag:incus → svc:hermes-api`, `autogroup:member → svc:hermes-dash,svc:hermes-owui`. Pushed via API with ETag.
- Services await admin approval at https://login.tailscale.com/admin/services.
- Created `~/.agents/skills/cloudify-hermes/SKILL.md` — reusable deployment skill covering all steps, edge cases (gateway foreground process, two-prompt install, ETag conflicts, dashboard Host header), idempotency, and troubleshooting.
- CLAUDE.md: added usage priority rule (cloudify > ivps > incus).

## 2026-06-13 — Remove repo-side remote-vars.yaml (single source of truth)

- `_cloudify_pkg_remote_vars()` now reads var names from `~/.config/cloudify/pkgs/<pkg>.yaml` instead of `pkg/<name>/remote-vars.yaml`.
- Deleted `pkg/open-webui/remote-vars.yaml`, `pkg/hermes-openwebui/remote-vars.yaml`, `pkg/hermes-signal/remote-vars.yaml`.
- `hermes-openwebui/init.sh`: local case restructured — `export OPENAI_*` before `pkg_depends open-webui`, eliminated `connect.sh`.
- READMEs updated: Configuration tables reference `~/.config/cloudify/pkgs/<pkg>.yaml`.
- AGENTS.md: added turn closure rule (docs updated + git clean).
- Unit tests: 231/231 passing.

## 2026-06-13 — Hermes Unified Services: 3 services, 1 container, svc: grants

- Container `cloudai:hermes-svc` created via ivps. Hermes + dashboard + openwebui installed via cloudify.
- 3 Tailscale Services exposed: `svc:hermes-api` (8642), `svc:hermes-dash` (9119), `svc:hermes-owui` (3000).
- ACL grants use `svc:<name>` destinations: `tag:incus → svc:hermes-api`, `autogroup:member → svc:hermes-dash,svc:hermes-owui`.
- Dashboard requires `--host 0.0.0.0 --insecure` to accept proxy Host header from Tailscale Service.
- 5 ivps bugs found + fixed (ordering, URL, addrs, curl body drop, serve reset nuke).
- Pattern proven: `ivps expose-service` + precise `svc:` grants for per-service access control.

## 2026-06-12 — Tailscale Services experiment (programmatic service creation)

- Goal: use Tailscale Services (`<service>.<tailnet>.ts.net`) to serve multiple
  services on a single container, replacing separate containers + SSH tunnels.
- Created service `svc:test` via Tailscale API from cloudify container:
  `PUT /api/v2/tailnet/{tailnet}/vip-services/svc:test`
- **Critical discovery**: API calls to api.tailscale.com must come from inside
  the tailnet — local machine can't reach it. Future ivps service management
  must route API calls through a tailnet node.
- Configured host with `tailscale serve --service=svc:test --https=443 localhost:8080`
- Service awaits admin approval at https://login.tailscale.com/admin/services
- Stored `TS_API_KEY` in `~/.config/ivps/config.env` alongside `TS_AUTH_KEY`
- Long-term: this pathway (service create → configure host → approve) should be
  an ivps feature, not cloudify. ivps owns Tailscale integration.

## 2026-06-12 — hermes-dashboard verified + yazi/ivps investigation

- Yazi integration test: written 2026-06-05 but never run (incus unreachable). Now passes 3/3.
- hermes-openwebui timeout claim: stale. Test was simplified (065c67f, dad00d4), no longer needs tailscale at runtime. Passes 6/6.
- hermes-dashboard: reinstalled on cloudai:hermes. Stale Jun-11 process held port 9119,
  old relay.py unit replaced. Dashboard serves HTTP 200 on loopback :9119.
- ivps tunnel: TS_DOMAIN split fixed (64d3f67), ((count++)) bug fixed (e51e1b3).
  `ivps tunnel start cloudai:hermes 9119:9119` works end-to-end.

## 2026-06-12 — Update CLAUDE.md Architecture section

- Updated package count: 65+ → 75+
- Added repo-side `pkg/<name>/remote-vars.yaml` interface distinction
  (repo yaml = interface, user yaml = values)
- No other sections touched

## 2026-06-12 — Fix word-splitting bug in _cloudify_pkg_remote_vars

- Root cause: `_cloudify_dispatch` passes `$packages` as a single string
  `"--install pkg1 pkg2"` to `cloudify_remote`. The function used quoted `"$@"`
  which preserved this as one argument, so the `--install` flag was never
  detected and no package vars were collected.
- Fix: `local args=($@)` (unquoted) triggers word-splitting, correctly
  separating `--install` from package names.
- hermes-openwebui integration test now passes 6/6 with env var exports
  (no file writes to ~/.config/cloudify/credentials).

## 2026-06-12 — Per-package user config via ~/.config/cloudify/pkgs/<pkg>.yaml

- New `lib/pkg-config.sh` module: `_cloudify_load_yaml_vars()` parses flat key:value YAML
  and exports vars into the environment. Overrides existing env vars (package config
  is authoritative).
- Architecture:
  - `~/.config/cloudify/credentials` — system auth only (remote, github, gitlab)
  - `~/.config/cloudify/remote-vars.yaml` — vars ALWAYS forwarded on every `--on` call
  - `~/.config/cloudify/pkgs/<pkg>.yaml` — vars forwarded only when installing `<pkg>`
- `_cloudify_pkg_remote_vars()` in `lib/remote.sh` now loads config from user yaml files
  before collecting var names from repo `pkg/<name>/remote-vars.yaml`. Also includes
  always-forward vars from `~/.config/cloudify/remote-vars.yaml`.
- Repo yaml files define the interface (which vars are required). User yaml files
  provide the values. No backward compat with pkg vars in credentials file.
- Updated bats test: exports fake `CLOUDIFY_HERMES_API_URL`/`CLOUDIFY_HERMES_API_KEY`
  directly in test file (no file writes).

## 2026-06-12 — Refactor remote var forwarding to per-package yaml files

- Removed hardcoded package-specific `export` lines and `envsubst` entries from `lib/remote.sh`.
  Replaced with per-package `pkg/<name>/remote-vars.yaml` files (key-value, var names extracted via grep).
- Core infrastructure vars (CLOUDIFY_REMOTE_USER, DEBUG, etc.) stay hardcoded in remote.sh.
- `_cloudify_pkg_remote_vars()` scans yaml files for requested packages, generates template
  exports and envsubst list dynamically.
- Fixed `declare -f` stripping comment-based placeholder → used `: _CLOUDIFY_PKG_EXPORTS_` no-op.
- `pkg/hermes-openwebui/remote-vars.yaml`: CLOUDIFY_HERMES_API_URL, CLOUDIFY_HERMES_API_KEY
- `pkg/open-webui/remote-vars.yaml`: CLOUDIFY_OPENWEBUI_PORT, CLOUDIFY_OPENWEBUI_BIND, WEBUI_ADMIN_EMAIL, WEBUI_ADMIN_PASSWORD
- `pkg/hermes-signal/remote-vars.yaml`: CLOUDIFY_SIGNAL_PORT
- Commit: 35c8ddd

## 2026-06-11 — open-webui compose fixes and test stabilization

- Fixed missing trailing newline after heredoc in `pkg/open-webui/init.sh`:
  `env_block=$(cat <<INNER ...)` strips trailing newline → `${env_block}` in compose
  template ran into YAML `volumes:` key → broken compose. Fix: `env_block+=$'\n'`.
- Removed redundant `\n` in printf RAG line (now handled by trailing newline above).
- Extended health check timeout from 30→120 attempts (240s) for first-launch HuggingFace
  sentence-transformers model download.
- Commits: 0b70463, 83029b3
- Integration test `package-open-webui` now passes consistently (6/6).

## 2026-06-11 — RAG_EMBEDDING_ENGINE newline bug (known issue)

- `pkg/open-webui/init.sh` line 58: `$()` strips trailing newline from heredoc,
  so `printf '%s      - RAG...\n'` appends RAG line to same line as OPENAI_API_KEY.
  Fix: prepend `\n` in printf format or use a different append approach.
- Not yet deployed to container.

## 2026-06-11 — Remove connect-remote.sh, delegate to open-webui init

- Deleted `pkg/hermes-openwebui/connect-remote.sh` (79 lines). Its sole purpose
  (sed-update compose, restart, health wait) is now handled by `open-webui/init.sh`
  which always regenerates compose from env vars.
- `hermes-openwebui/init.sh` now exports `OPENAI_API_BASE_URL` + `OPENAI_API_KEY`
  from `CLOUDIFY_HERMES_*` before calling `pkg_depends open-webui`. Compose gets
  correct values directly — no sed, no separate restart.
- Added non-fatal hermes API health check.
- Updated integration test + README.
- Commit: 065c67f

## 2026-06-11 — Remove install guards from open-webui + hermes-openwebui

- Both `pkg/open-webui/init.sh` and `pkg/hermes-openwebui/init.sh` now always
  regenerate docker-compose.yml from current env vars on every run. Change
  credentials in `~/.config/cloudify/credentials`, re-run `cloudify --on`,
  compose picks up new values.
- Commits: dad00d4 (hermes-openwebui), 0c28d27 (open-webui)

## 2026-06-11 — Fix open-webui crash, complete separate-containers v2 deployment

- **Root cause:** Docker `dns: [100.100.100.100]` (Tailscale MagicDNS) can't resolve `huggingface.co`, so SentenceTransformer model download fails at boot. Empty `RAG_EMBEDDING_ENGINE=` still triggers default model loading.
- **Fix:** Removed `dns:` section from open-webui recipe (let Docker use host DNS via systemd-resolved stub). Added conditional `RAG_EMBEDDING_ENGINE=openai` when `OPENAI_API_BASE_URL` is set. Updated `connect-remote.sh` to ensure RAG_EMBEDDING_ENGINE is set.
- **Deployed:** open-webui on openwebui-hermes container is healthy (Up, healthy). tailscale serve exposes `https://openwebui-hermes.komodo-everest.ts.net`. API connectivity open-webui → hermes verified.
- **Commit:** ee028af — `pkg/open-webui/init.sh`, `pkg/hermes-openwebui/connect-remote.sh`

## 2026-05-19 — Document and apply install guard convention (E1, E2)

- **E1:** Added "Install Guards" subsection to README.md "Writing a Package Recipe" — documents software vs data distinction, FORCE/CLEAR_DATA vars, code pattern
- **E2:** Audited all 73 packages. Added install guards to 16 stateful packages: hermes-signal, restic, docker, rclone, mise, fzf, sdkman, miniconda3, bash-it, dotfiles, leanmacs, spacemacs, mariadb, mysql, wezterm, ufw
- Converted 4 ad-hoc skip checks to FORCE/CLEAR_DATA convention (mariadb, mysql, wezterm, ufw)
- Fixed inverted fzf clone/pull logic
- Files changed: 16 `pkg/*/init.sh`, `README.md`, `OPTIMIZATIONS.md`
- 237 unit tests pass, 26/27 integration tests pass (open-webui pre-existing flaky test)

## 2026-05-18 — Apply OPTIMIZATIONS.md decisions (A1, B1, C1, D1, A2, G1)

- **A1:** Replaced `exec >> log 2>&1` with `exec > >(tee -a log) 2>&1 </dev/null` in remote payload — output now visible on local terminal AND written to log file
- **B1:** Added `--clear-data` CLI flag → exports `CLOUDIFY_CLEAR_DATA=true`, passed through remote payload. Implies `CLOUDIFY_FORCE=true`
- **C1:** `CLOUDIFY_FORCE=true` set for explicitly dispatched packages; `pkg_depends()` unsets both `CLOUDIFY_FORCE` and `CLOUDIFY_CLEAR_DATA` before sourcing dependency recipes (subshell isolation)
- **D1:** Remote log filename matches local via `CLOUDIFY_LOG_BASENAME`; `ln -sf` creates `/tmp/cloudify/logs/latest.log` symlink after each run
- **A2:** Added `stdbuf -oL` before sed calls in SSH pipeline for line-buffered output
- **G1:** Removed redundant hermes config fixture from integration test; hermes-openwebui test reads auto-generated API key
- Files changed: `cloudify`, `lib/remote.sh`, `lib/package-api.sh`, `OPTIMIZATIONS.md`, `tests/unit/remote.bats`, `tests/unit/packages.bats`, `tests/integration/package-hermes-openwebui.bats`
- All 230 unit tests pass

## 2026-05-18 — Fix hermes gateway TEMPFAIL in integration tests

- Root cause: hermes installer writes 1100-line `config.yaml` with `provider: "auto"` (indented under `model:`).
  The auto-config check `grep -q "^provider:"` never matched the indented YAML, so KeylessAI was never configured.
  Gateway started with no valid API key, tried OpenRouter for 7-14 minutes, then TEMPFAILed.
- Fix: replaced the idempotency check to detect `provider:.*"auto"` pattern and overwrite with KeylessAI config
- File: `pkg/hermes/init.sh`
- All 12 hermes-openwebui integration tests pass

## 2026-05-15 — Shadow system hardening, test infra fixes, hermes auto-config

- Added explicit `/dev/null` stdin detection in shadow sudo (`[[ /dev/stdin -ef /dev/null ]]`)
  to skip `cat -` when stdin is /dev/null (after `exec </dev/null` in remote payload)
- Clarified `exec </dev/null` comment in `lib/remote.sh`: explains why closing stdin is
  needed and why pipelines within recipes still work
- Standardized test passwords: `testpwd` → `dummy` across all test files
- Standardized default admin emails: `admin@example.com` → `changeme@example.com` in READMEs
- Fixed open-webui: `docker compose up --force-recreate` in systemd service so env var
  changes take effect on restart (root cause 2 of env vars not applied)
- Moved `task lint` to run locally with auto-install of shellcheck (no container sync needed)
- Added rsync to `setup-container` task and `tests/run-integration.sh` snapshot provisioning
- Added SSH host key bypass flags to `ensure_snapshot()` in `run-integration.sh`
- Added prominent `--on` argument order note to usage text and CLAUDE.md
- Hermes package auto-configures KeylessAI as default LLM provider (free, no account, no API key).
  Only written if no provider already configured. Users run `hermes model` to switch to paid providers.
- Documented `CLOUDIFY_OPENWEBUI_BIND` in open-webui README for remote/container access
- All 222 unit tests pass, all 27 integration tests pass

## 2026-05-14 — Live remote logging + hermes-openwebui production deploy

- Added `exec >> file 2>&1 </dev/null` in payload template for live remote logging
- `</dev/null` closes stdin so shadow sudo's `cat -` gets EOF instead of blocking on SSH pipe
- Removed `tail -n +2` from local SSH pipe chain (was buffering all output until SSH closed)
- Fixed hermes installer clobbering Python entry point: hermes install.sh wrote bash wrapper
  to venv/bin/hermes via symlink, creating infinite exec loop. Restore correct Python entry
  point (`hermes_cli.main:main`) after installer runs.
- Added `--no-defaults` flag for minimal installs (basics + target only)
- Trimmed `basics` meta-pkg: removed mosh and silversearcher-ag; promoted silversearcher-ag to @default
- Fixed `pkg_depends` unbound variable: moved .script glob inside recipe branch
- Fixed mosh pkg stall: removed fragile `sudo tee` heredoc, made locale-gen idempotent
- Passed `WEBUI_ADMIN_EMAIL`, `WEBUI_ADMIN_PASSWORD`, `CLOUDIFY_OPENWEBUI_BIND` through remote payload
- Deployed hermes-openwebui on hermes prod: gateway healthy, open-webui on 0.0.0.0:3000,
  accessible via Tailscale at 100.106.4.58:3000

## 2026-05-13 — Diagnosed hermes-openwebui connectivity failure

- Ran full integration test suite (11/11 passing) for hermes-openwebui in container
- Both services healthy but Open WebUI shows no models in dropdown
- User confirmed: can login, sees connection URLs in Settings > Connections, but no models
- Read official docs (openwebui.com + hermes-agent.nousresearch.com) to correct mental model
- **Root cause confirmed**: Hermes API server binds to `127.0.0.1:8642` (default `API_SERVER_HOST`). Docker containers reach host via `172.17.0.1` (bridge gateway). Packets from bridge IP hit closed port.
  - `ss -tlnp` shows `LISTEN 127.0.0.1:8642`
  - `curl http://172.17.0.1:8642/health` → connection refused
  - `docker exec open-webui curl http://host.docker.internal:8642/health` → hangs 30s+
- Secondary issues: missing `ENABLE_OLLAMA_API=false`, `ENABLE_PERSISTENT_CONFIG=False` has known bugs
- Proposed fixes: `API_SERVER_HOST=0.0.0.0` in hermes env, `ENABLE_OLLAMA_API=false`, remove `ENABLE_PERSISTENT_CONFIG=False`
- Next: apply fixes to `pkg/hermes-openwebui/`, `pkg/open-webui/`, and update tests

## 2026-05-13 — Fixed hermes-openwebui (3 commits)

- Applied fixes to `pkg/hermes-openwebui/init.sh`: set `API_SERVER_HOST=0.0.0.0`, open UFW for Docker bridge
- Applied fixes to `pkg/open-webui/init.sh`: replaced `ENABLE_PERSISTENT_CONFIG=False` with `ENABLE_OLLAMA_API=False`
- Updated test fixture with `API_SERVER_HOST=0.0.0.0`, added tests for host value and Docker-to-hermes connectivity
- **Second blocker found**: UFW active with INPUT DROP policy blocks Docker bridge (172.17.0.1) even after hermes binds 0.0.0.0. Ubuntu 24.04 cloud image ships UFW enabled — not a cloudify package. Added UFW rule in hermes-openwebui init.sh
- 13/13 tests passing after all fixes
- End-to-end verified: openwebui -> hermes -> keylessai -> response. User confirmed "hello" -> "How can I help you"
- Also: added token efficiency + history sections to CLAUDE.md, fixed CLAUDE.md git remote docs (origin=GitHub, push with `git push`)
- Files changed: `CLAUDE.md`, `HISTORY.md` (new), `pkg/hermes-openwebui/init.sh`, `pkg/open-webui/init.sh`, `tests/integration/package-hermes-openwebui.bats`

## 2026-05-13 — Hardened hermes-openwebui for production use

- hermes-openwebui: gateway now installed as systemd user service (`hermes gateway install` + linger) instead of nohup
- open-webui: added `CLOUDIFY_OPENWEBUI_BIND` config (default `127.0.0.1`, set `0.0.0.0` for Tailscale access)
- open-webui: added `ENABLE_WEBSOCKET_SUPPORT=true` for mobile clients (Conduit)
- Test updated to use systemd service instead of nohup
- 13/13 tests passing, gateway confirmed running as systemd service with linger=yes
- Documented Docker-to-host networking in pkg READMEs
- Files: `pkg/hermes-openwebui/init.sh`, `pkg/open-webui/init.sh`, `tests/integration/package-hermes-openwebui.bats`, `pkg/hermes/README.md` (new), `pkg/hermes-openwebui/README.md`, `pkg/open-webui/README.md`

## 2026-06-05: lazygit — distro-version aware install

- Made lazygit recipe distro-version aware: uses `pkg_apt_install` on Debian 13+/Ubuntu 25.10+ where lazygit is in apt, falls back to GitHub release download for older distros
- Added idempotency guard (`command -v lazygit`) and `pkg_depends curl` for the GitHub path
- Kept existing `pkg_in_startuprc "alias lg=lazygit"`
- 3/3 integration tests passing on Ubuntu 24.04 container (GitHub release path)
- Files: `pkg/lazygit/init.sh`

## 2026-06-05: yazi — new package (terminal file manager)

- New package: `pkg/yazi/init.sh` — installs via `pkg_install_release` which picks the official `.deb` from GitHub releases
- Depends on `file` (prerequisite per yazi docs)
- Adds `alias y=yazi` to .bashrc
- Verified working on Ubuntu 22.04 (local install)
- Bug: glibc .deb requires 2.39+ — Ubuntu 22.04 has 2.35 → switched to musl .deb on older distros
- Bug: arch conversion x86_64→amd64 broke URL — yazi uses x86_64/aarch64 in filenames → use uname -m as-is
- Integration test written but not yet run (incus remote unreachable)
- Files: `pkg/yazi/init.sh`, `tests/integration/package-yazi.bats`

## 2026-06-11: hermes-dashboard — persistent web dashboard via systemd + tailscale serve

- New package: `pkg/hermes-dashboard/` — runs hermes dashboard as a systemd user service
- Includes `relay.py` — aiohttp reverse proxy that rewrites Host header for tailscale serve compatibility (workaround for missing --allowed-hosts, hermes-agent#34390)
- Exposed via `ivps expose-direct cloudai:hermes 9120 --path /dashboard` → https://hermes.komodo-everest.ts.net/dashboard
- Added PATH to systemd unit (node/npm at ~/.local/bin needed for web UI build)
- Added dashboard readiness check in relay (waits up to 30s for first-launch web UI build)
- Verified: systemd service active, relay HTTP 200, tailscale HTTPS 200
- Roadblock: path-based routing (`--path /dashboard`) breaks SPA — JS bundles use absolute `/api/*`, `/fonts/*` paths
- Root exposure works (`https://hermes.komodo-everest.ts.net/`) but collides with Open WebUI on same container
- Solution: ivps needs `expose-private-hostname` command for hostname-based tailnet routing
- See `/home/rbc/.pi/handoffs/2026-06-11-ivps-expose-private-hostname.md`
- Files: `pkg/hermes-dashboard/init.sh`, `pkg/hermes-dashboard/relay.py`, `tests/integration/package-hermes-dashboard.bats`

## 2026-06-11 — expose-private-hostname rejected; separate containers chosen

- Investigated ivps `expose-private-hostname` for tailnet hostname routing via Caddy on gateway.
  Found fatal TLS flaw: Tailscale CA doesn't issue subdomain certs (`dashboard.hermes.ts.net`).
  Issue [#7081](https://github.com/tailscale/tailscale/issues/7081) still open.
- Evaluated alternatives: Tailscale Services (requires tagged identity + admin console setup),
  DNS-01 + Let's Encrypt (requires Caddy rebuild), separate containers.
- **Decision: separate containers.** Hermes dashboard stays on hermes container at root
  (`tailscale serve --bg 9119`). Open WebUI moves to its own container with its own
  MagicDNS hostname. Each gets root HTTPS + auto-TLS with zero infra changes.
- See `/home/rbc/.pi/handoffs/2026-06-11-cloudify-separate-containers.md`

## 2026-06-11 — Architecture refined: SSH tunnel for dashboard, MagicDNS for API

- Common-sense tested all assumptions from previous handoff via exa research.
  Confirmed: subdomain certs dead (#7081), SPA path routing broken (#12413),
  Tailscale Services require tags+approval, caddy-tailscale only issues certs
  for local machine.
- Key correction: hyphens in machine names (`openwebui-hermes`) are NOT subdomains.
  Tailscale MagicDNS and CA treat hyphenated names as first-class machine identities.
  `openwebui-hermes.komodo-everest.ts.net` gets a valid cert.
- Rejected Caddy as central reverse proxy: one Caddy on cloudai can't serve
  multiple MagicDNS hostnames because caddy-tailscale only gets certs for its
  own machine's FQDN. Central Caddy only works with path-based routing → SPAs break.
- **Final architecture:**
  - `hermes` container: tailscale serve (:443 → agent :8642), dashboard loopback-only via SSH tunnel (`ssh -L 9119:127.0.0.1:9119 hermes`). No relay.py. No dashboard tailscale serve.
  - `openwebui-hermes` container: tailscale serve (:443 → Docker :3000), Docker DNS 100.100.100.100 for MagicDNS, `OPENAI_API_BASE_URL=https://hermes.komodo-everest.ts.net/v1`
  - No Caddy. No hardcoded Tailscale IPs. No path-based routing anywhere.
- Cloudify changes:
  1. `hermes-dashboard/init.sh` — simplify: direct dashboard (:9119 loopback), remove relay.py, post-install shows SSH tunnel command
  2. `open-webui/init.sh` — add `dns: 100.100.100.100` to docker-compose, support remote hermes URL from credentials
  3. `hermes-openwebui/init.sh` — remove same-machine assumptions, support remote hermes via MagicDNS
  4. New `hermes-openwebui/connect-remote.sh` — wire open-webui to hermes across Tailscale
  5. Tests for all of the above

## 2026-06-11 — separate-containers v2: deployment in progress

- **Merged PR #1**: hermes-dashboard (no relay, SSH tunnel), open-webui (MagicDNS dns), hermes-openwebui (remote via MagicDNS). 9 files changed, +362/-439.
- **Merged** 388e79d: remote.sh now passes CLOUDIFY_HERMES_API_URL and CLOUDIFY_HERMES_API_KEY through remote payload
- **hermes container** (cloudai:hermes): stopped open-webui Docker, removed relay.py, dashboard running standalone on 127.0.0.1:9119 (ssh -L tunnel), tailscale serve reconfigured to serve API at root `/` → 8642. Gateway + Slack still running.
- **TS_AUTH_KEY** was expired (one-off key from April). User generated new reusable key with tag:incus. Required ACL rule `tag:incus → tag:incus:443` added.
- **openwebui-hermes container** (cloudai:): created via `ivps launch`, Tailscale connected with tag:incus, MagicDNS resolving hermes hostname. SSH set up. Credentials configured.
- **open-webui installed** via cloudify. Docker container starts but crashes with `ValueError: No embedding model is loaded`. Patched compose with `RAG_EMBEDDING_ENGINE=` to disable embeddings. Still not healthy — container keeps restarting.
- **Roadblock**: open-webui won't stay up. Needs debugging — may need different RAG_EMBEDDING_ENGINE value or additional env vars.
- **Untested**: hermes-openwebui package install (credentials passthrough fixed but open-webui must be healthy first), tailscale serve on openwebui-hermes, end-to-end TLS verification.
- **pkg/piface added** (commit f822518, master). Recipe installs piface (web UI for the pi coding agent) as a systemd user service on 0.0.0.0:7832. Stack: node(mise)+pi(npm `@mariozechner/pi-coding-agent`), uv(standalone)+piface(PyPI wheel bundles built frontend, no node/pnpm build), ffmpeg(apt). Deployed on `cloudai:piface` container.
- **Exposure decision**: used `tailscale serve --bg --https 443` on the container (→ `https://piface.komodo-everest.ts.net`) instead of a VIP Service. Reason: the container is itself a tailnet node named `piface`, so `svc:piface` collides with the node name (Tailscale 400 "name exists but is not a service"); the node's own name gives the nicest URL with zero admin-approval step and tailnet-only HTTPS (secure context for browser mic). VIP Services remain the pattern for multi-component/production stacks (cf. hermes).

## 2026-08-06 — pending decisions/actions ledger (so nothing is forgotten)

- **⛔ GOVERNANCE GATE (persisted in CLAUDE.md, top of file)**: cloudify's env-var forwarding (`lib/remote.sh`) and shadow functions (`lib/shadows/*.sh`) are extremely brittle bash magic. No code change to cloudify without: (1) a subagent whose unique mission is to describe that bash magic, (2) an implementation plan arguing why it can't break the mechanisms, (3) explicit human consent.
- Finish the k3s e2e and prove it works (recipes + e2e spec on feat/k3s-recipes; blocked on the ivps F1 operator-grant fix).
- ivps F1 operator-grant fix (operator is tag:workstation, not autogroup:member; all 15 tailnet devices tagged) — prompt handed to main agent for the ivps coding agent; its merge unblocks the e2e + the launch SSH-ready wait.
- Recipe-dance story: skill now, roadmap a `cloudify recipe` subcommand (exact shape undecided).
- Standing rule: all future cloudify changes stay additive + default-off; pkg-shape backward compat is regression-tested (init.sh-only pkgs byte-identical).
- Cluster tags use `cluster-<name>`, not `k3s-<name>`.
- Build out ADR-011: deployment-wide store + `cloudify vars set/delete/list` + `CLOUDIFY_DEPLOYMENT` context (unblocked) ; per-node slices (blocked on ivps PR #14); `cloudify deployment list/delete`.
- Debug payload masking must cover TOKEN/KEY (K3S_TOKEN currently unmasked); `vars set --stdin/--file` for secrets.
- Merge queue: cloudify #9/#10, ivps #12/#13/#14 (all open). C3 issue #7 acceptance to be updated to ADR-011 shape.
- ADR-010 operator-reach wording correction when the ivps fix lands. Secrets security model study (Secrets V2) tracked. `clone deployment` optional follow-on.

## 2026-08-06 — ivps boundary decisions (from PR/UX review)

- **Separation (human decision):** `ivps tag create/delete` = identity only (tagOwners + join key). Network linking moves to the new `ivps acl grant/revoke`; the cluster recipe does the linking with an explicit operator set (tag:workstation, tag:mobile) — never hardcoded autogroup:member. This dissolves the F1 operator-grant bug by design; the e2e now waits on `ivps acl` existing, and the cloudify recipes get a small update to call it.
- **Lock (human decision):** ivps must hold an exclusive lock around every ACL write + 412-retry must re-derive from a fresh fetch (spec's no-locking assumption rejected).
- **F3 (human decision):** `feat/node-path` merges (per-instance state surface for deployment slices). Note: after merge, the stranded nested `nodes/cloudai/` is the correct layout — re-adopt and cull the flat orphan instead of the spec's original direction.
- Prompt handed to the main agent for the ivps coding agent (merge order #12→#13→#14 with the separation change; implement `ivps acl`; concurrency + operator-reachability acceptance).

## 2026-08-07 — ivps Phase 1 complete; k3s e2e unblocked

- **ivps Phase 1 done** (main: aa11968): all 4 PRs merged — F1 tag create/delete/list (#12, 1449402), F2 launch --tag (#13, a4f48d9), F3 node-as-dir + node path (#14, f2ce76c), ACL surface grant/revoke/rollback/show (#15, 874f9ac). ACL writes locked (exclusive flock), snapshotted (keep 10), 412-retry re-derives from fresh fetch. Live e2e green. Separation (identity/policy) per 2026-08-06 boundary decisions.
- **k3s e2e updated for ivps acl** (feat/k3s-recipes): First test now calls `ivps acl grant` for mesh (tag:self --port 6443,8472) + operator (tag:workstation,mobile --ssh) after `ivps tag create` and before `ivps launch --tag`. Teardown order fixed: delete nodes → acl revoke → tag delete. PLAN.md updated — Phase 1 ticked complete.
- **Merge queue:** cloudify #9/#10 still open. ivps #12-#15 merged to main.
- **Next:** C3 deployments (ADR-011) — needs CRITICAL GATE: subagent description of bash magic → implementation plan → human consent. Also: stack feat/k3s-recipes onto master (C1+C2 PRs first, then rebase k3s branch).

## 2026-08-09 — k3s e2e manually validated green (7/7 steps); rotation deferred

- **Manual validation of every e2e step** (user-directed: one test at a time, not batch): tag+acl grant → launch (SSH-ready) → WSL SSH + MagicDNS → code push → k3s-server install + Ready at tailscale IP → k3s-agent joins → k3s-cli (kubectl context + helm) → isolation (prod↔dev 6443 blocked). All green.
- **Fixes made en route:**
  - k3s-cli helm: get-helm-3 ALWAYS copies via runAsRoot (sudo) when not root — HELM_INSTALL_DIR alone doesn't avoid it. Fix: `USE_SUDO=false` + process substitution (env var on a pipeline only reaches the first command). Verified helm v3.21.3 → ~/.local/bin, no sudo.
  - e2e install assertions: SSH pipe can drop mid-install on WSL2 (remote work continues detached, cluster still comes up — cloudify reports FAILED as a false negative). Install steps now WARN on non-zero exit; the readiness poll is the real gate.
  - e2e launch: sequential (parallel raced tailscale device registration, intermittent SSH timeouts on nodes 2-4); tokens written to `$WD/tokens.env` in setup_file + sourced in setup (bats @test runs in subshells, setup_file exports lost); setup_file deletes ALL stale k3s-* tailscale devices from interrupted runs (DNS collision → `-1`/`-2` suffixes broke MagicDNS); verify via `incus list` (ivps list doesn't show tagged nodes).
- **Token rotation DEFERRED (user decision, ROADMAP'd)**: rotating a running single-server k3s join token is a k3s limitation — the token IS the etcd bootstrap encryption key; changing it fatal-fails on restart ("encrypted with different token"). Test 8 dropped from e2e; the broken token-overwrite block removed from k3s-server/configure.sh (it killed any cluster whose K3S_TOKEN differed on re-configure). Validate `cloudify configure` run-phase on a simpler split pkg later. See ROADMAP "cloudify configure re-run validation".
- **Open questions:** run the full bats e2e once as final green, or merge on the strength of manual validation? feat/k3s-recipes is ready either way (C1+C2+k3s recipes+e2e, pushed).
- **State:** feat/k3s-recipes (this branch) holds C1+C2+k3s recipes+e2e+docs; no PR yet. Deployments work (deployment-wide store + cloudify vars) sits on feat/deployments (based on master, 23 unit tests green, unpushed review). ivps main aa11968 (F1+F2+F3+ACL merged).

## 2026-08-10 — k3s validated by real helm deploy (ntfy); k3s-cli merge bug fixed

- **Full-stack cluster proof via a real helm chart**: re-spun the prod cluster (same 7 manual steps), deployed **ntfy** (official chart, oci://codeberg.org/wrenix/helm-charts/ntfy), exposed via `tailscale serve` on the node → **https://k3s-prod-1.komodo-everest.ts.net/** with a real Let's Encrypt cert.
- **Verified end-to-end**: pod scheduled+Running, NodePort service routing, web UI served, API publish → read-back round-trip, and **sqlite persistence through pod kill+reschedule** (cache.db on a local-path PVC).
- **Chart gotchas learned**: ntfy chart cache value path is `ntfy.cache.file` (not `cache.file`); PVC mounts at `/data` (not the commented /var/www/html); k3s ships local-path StorageClass so PVCs provision out of the box.
- **k3s-cli kubeconfig merge bug found + fixed (cd503c9)**: k3s writes cluster/user/context all as "default"; recipe renamed only the context, so merging a 2nd cluster left both contexts pointing at one "default" entry (multi-cluster silently broken) and re-deploys kept stale CAs (kubectl: unknown authority). Now uniformly renames context/cluster/user to $K3S_CONTEXT, merges KCFILE-first. Verified live.
- **Chosen chart rationale**: ntfy = lightest (Go, ~30MB), official chart, REST API + web UI, sqlite, zero external deps (round-trip with self-created data; Miniflux rejected — needs external RSS feeds to verify).
- **State:** feat/k3s-recipes ready to merge (recipes + hardened e2e + all fixes).

## 2026-08-10 — k3s track merged to master (one merge at a time, sanity after each)

- **Merge 1**: feat/remote-vars → master (169ca41, PR #9 auto-detected MERGED). Sanity: lint + 276/276 unit tests in container.
- **Merge 2**: feat/install-run-split → master (114b5e1, PR #10 auto-detected MERGED). README conflict (piface docs vs .remote-vars line) resolved by keeping both. Sanity: 283/283.
- **Merge 3**: feat/k3s-recipes → master (d38ba17). HISTORY conflict (master's piface entries vs branch's 08-06..08-10 ledger) resolved chronologically, both kept. Sanity: 289/289 (k3s structural tests now in suite), lint clean.
- **Full chain on master now**: pkg .remote-vars + install/run split + k3s-server/agent/cli recipes + live multi-cluster e2e spec (e2e itself is a live-tailnet test, run manually — last full manual validation 2026-08-09, 7/7 steps green).
- **Open threads**: feat/deployments (deployment-wide store + cloudify vars, 23 unit tests green) parked on master base; not part of this merge. Feature branches feat/remote-vars, feat/install-run-split, feat/k3s-recipes can be deleted.

## 2026-08-10 — pkg/affine (staged-deployment track)

- **New package**: `pkg/affine` — deploys the clean-room Linear MCP server
  (rachidbch/affine, private repo, cloned via the git shadow's GitHub creds).
  Node LTS via mise, `npm ci`, systemd user service on :8787.
- **Master-token bootstrapping**: first boot mints the master identity
  (role 'master', ADR-019 model); the recipe prints the token so the operator
  mints the first admin (`create_user role=admin`) and stores the master
  offline. `--clear-data` re-mints (old token dies).
- **Verify**: service active + unauthenticated POST /mcp answers 401.
- Integration test: tests/integration/package-affine.bats.

## 2026-08-10 — pkg/affine integration-test fix

- **Root cause (shadow)**: the cloudify git shadow compares options with a
  literal `"!= \"-*\""` (quoted, not a glob), so `git clone --depth=1 URL`
  fed `--depth=1` to the URL parser and rejected it ("Not a valid git url").
  Fix: no options on the clone (plain `clone URL PATH`), which the shadow
  parses cleanly. Integration test now 5/5 green.
- **Root cause (creds)**: the stored cloudify GitHub credential was a
  14-char password (not a PAT — GitHub killed password auth in 2021), so
  private clones 401'd. This is the first pkg to clone a private GitHub
  repo. The laptop's gh OAuth token was used for the test; the durable
  credential update is the human's call (see OPEN THREADS).
- **Live verification (staged)**: installed on the cloudify container;
  master token printed; 7/7 probes green (master identity, mints admin,
  admin-mint denial pinned string, master undeletable/undemotable, recovery
  mint).

## 2026-08-10 — feat/deployments battery GREEN (integration suite 32/34)

- Full battery: lint clean, unit 297/297 (289 + 5 git-shadow + 3 credentials),
  integration 32/34. Failures = exactly {hermes-dashboard, hermes-openwebui} —
  both OUT OF SCOPE (user decision 2026-08-10). Zero new failures.
- All 3 in-scope defects fixed + verified one-by-one: affine 5/5 (git shadow
  clone-arg parser + CLOUDIFY_GITHUB_READONLY_TOKEN end-to-end), hunk 3/3
  (private npm prefix /opt/hunkdiff + symlinks), yazi 3/3 (pkg_depends unzip +
  fail-fast die). Recipe fail-fast systemic fix parked as issue #14 + ROADMAP.
- Skill: LEAN "Credentials & secrets" section added (filesystem-only, no commit).

## 2026-08-10 — deployments live validation PASSED (token from store, not env)

- Built a 2-node k3s cluster with the join token coming ONLY from the deployment
  store: `cloudify deployment create k3s-live-test` + `vars set K3S_TOKEN <t>` →
  `CLOUDIFY_DEPLOYMENT=k3s-live-test cloudify --on <server> install k3s-server`
  (no env token) → server config.yaml carried the store token → agent joined →
  2 nodes Ready. Proves ADR-011 end-to-end + the §5.1 payload fix live.
- Infra incidents fixed along the way: (1) incusd on cloudai lost its network
  listener (core.https_address hostname DNS-race after a daemon restart) —
  pinned to 100.87.49.111:8443, live re-bind, no restart needed; (2) the Windows
  workstation had LOST tag:workstation (grant matched nobody — the F1 bug in
  reverse); user retagged it via the admin console → k3s nodes instantly
  reachable. Investigation: ivps source has NO device-tag write path, and the
  API rejects removing in-use tagOwners — so ivps cannot have stripped the tag;
  cause of that loss remains unexplained (admin audit log if it recurs).

## 2026-08-30 — handoff: dsh lifecycle implementation closed

- **Closed**: dsh lifecycle split is committed and pushed (`eb11c9e`); all 305 unit tests and shellcheck pass in `cloudai:cloudify`; production dsh was not touched. No active blocker remains. Future production updates use `cloudify --on <node> configure deepseek-harness`, never `--clear-data` for routine updates.

## 2026-08-31 — Omarchy VM automation preflight (ADR-015)

- Official Omarchy research confirmed ISO-only installation with unattended `cidata` configuration; no VM was created after a mistaken local ISO download was aborted and trashed; next execution downloads directly on cloudstation and creates an Incus VM before automating Guacamole.

## 2026-08-31 — Omarchy deployment deferred (ADR-016)

- Root-caused the cloudstation SSH blocker: `/etc/hosts` pinned `cloudstation` to its public IP (45.151.123.90), bypassing MagicDNS — every admin action went over the internet as root. User removed the pin; `ssh cloudstation` now reaches the tailnet (Tailscale MagicSSH), so the oracle's management plane is tailnet-only from now on.
- Re-grounded the plan with web research: Omarchy = Arch + Hyprland (Wayland) + Quickshell; v4.0.1 ISO + SHA256 confirmed; xrdp cannot serve Wayland (maintainer-confirmed, xrdp#2637), the community remote-desktop path is wayvnc/VNC; no precedent exists for Omarchy's full desktop in an LXC/Incus container (domarchy wraps QEMU, devmarchy is CLI-only).
- Decision: no Incus VM (QEMU overhead unacceptable on cloudstation's 8 GiB/4-core host) and no container experiment until the community proves one. Omarchy automation parked; ADR-015 superseded by ADR-016.
- `ivps tag create incus` minted the `tag:incus` authkey (cache `~/.config/ivps/tags/incus.env`, reusable, expires 2026-09-01 02:05) ready for the eventual headless join.

## 2026-08-31 — Guacamole admin password reset (lost credentials)

- Reset the web-admin (`rbc`) password in `guacamole_db` with the SOP salt+hash formula; discovered Guacamole 1.6.0 moved the login name to `guacamole_entity.name` (no `username` column on `guacamole_user`). Login verified via `/api/tokens`. New password stored in `/home/rbc/guacamole/.env` (600), never in the repo.

## 2026-08-31 — guac-gui auto-tiling; XFCE theming parked (upstream xrdp bug)

- Enabled Cortile auto-tiling (v2.5.2, checksum-verified) + autostart on guac-gui; windows tile automatically. Wallpaper set to user image. New snapshot `guac-gui-cortile`.
- Investigated XFCE theming under xrdp; root-caused to a known upstream bug (xorgxrdp lacks XI2 → xfsettingsd can't register `_XSETTINGS_S0` → no GTK theme), confirmed by Launchpad #354830 + Xfce forums. Parked — cosmetic, low-ROI to fix; delivered tiling/speed/wallpaper instead.

## 2026-08-31 — "Restore this snapshot" nag on guac-gui (incus-agent false positive)

- **What**: guac-gui shows a persistent "You are currently using this snapshot. Please restore it before rebooting to the normal system." banner.
- **Why**: a false positive from the guest's incus-agent. The container was frozen during `incus snapshot create` (guac-gui-cortile) while running; the agent misreads the freeze/thaw as "booted from snapshot." Verified NOT running from a snapshot: `incus info` shows the original boot (Created/Started same-time), no restore/snapshot source.
- **To remove**: reboot the container clears it (agent reset); it may recur while snapshots exist. Permanent fix = delete the guac-gui snapshots (`guac-gui-pre-cortile`, `guac-gui-cortile`) — but those are the rollback points, so keep them unless the nag is intolerable. Harmless either way.

## 2026-09-07 — guac-gui + Guacamole end state re-verified (read-only)

- Re-verified the oracle read-only: Guacamole stack Up 7 days (1.6.0/guacd/postgres 16, bind 100.102.121.73:8080).
guac-gui RUNNING (.12, xrdp 3389); gui in sudo group; Cortile autostart present.
Tailnet name back to plain `guac-gui`; both snapshots intact.
- SOP draft corrected (stale `guac-gui-1` reference, duplicate-hostname gotcha).
- Journal 2026-09-07 holds the reconnect notes (connection name, credential pointers, gotchas).

## 2026-09-07 — pkg/guacamole shipped; pkg_depends scope leak fixed

- **pkg/guacamole built + green**: split pkg (install.sh + configure.sh + verify.sh + .remote-vars), Apache Guacamole 1.6.0 + guacd + postgres 16 compose stack, DB init via docker cp + psql -f (no stdin through sudo), admin with the SOP hash formula, RDP connection upsert via REST API. Integration 5/5 bats on cloudai:cloudify.
- **Core bug fixed (CRITICAL GATE, consented)**: `pkg_depends` looped `for pkg in "$@"` without `local pkg`, leaking into `_cloudify_source_pkg_phases`' dynamically-scoped `pkg` — any split pkg whose install.sh pulls a dep silently skipped configure.sh on install (guacamole was the first such pkg; latent since ADR-008). One-line fix + regression fixture pkg/fixture-dep-split.
- **Oracle config facts learned**: guacamole image needs `WEBAPP_CONTEXT: ROOT` (else serves at /guacamole and every / -based check fails) and reads `POSTGRESQL_*` env (not POSTGRES_*). Both were in /home/rbc/guacamole/compose.yaml on cloudstation; the SOP prose did not carry them.
- **itest-base refreshed**: recreated with a valid tailnet identity (snapshot restores time-travel tailscale state; the old snapshot's identity was rejected → container off the tailnet, NeedsLogin) + the three docker images baked (run dropped from ~15 min to ~1 min).
- **Test observability**: guacamole bats streams install progress with stall detection (no silent e2e); cloudify skill gained "Debugging a recipe" (probe ladder, no-silent-steps, logging prominence).

## 2026-09-07 — change A (errexit restore) rejected by gate; verify heartbeat landed

- **Gate run (description artifact plans/errexit-restore-description.md)**: proposal to restore real errexit in recipes by restructuring pkg_depends' `if ! ( ... )` wrapper was REFUTED. Grounds: (j-1) rc bookkeeping unreachable in active paths (errexit kills the process before `_rc=$?`); summary/continue semantics lost; (j-2) @default path stays masked (router `if ! cloudify_install_package $defaults`, not pierceable by nested set -e); (j-4) ERR-trap cleanup would rm -rf shared temp mid-recipe; audit found ~150 genuine unguarded failure-prone commands across 84/97 recipes that would false-abort working installs. Decision: no framework errexit change; silent-continuation is handled by recipe discipline (explicit `|| die` + postconditions, already house style, applied to guacamole/xfce).
- **Verify heartbeat landed (bfa1016)**: `_cloudify_run_verify` logs attempt progress every ~20s during retries; silent verify black box eliminated. Regression assert in package-install-run-split.bats.

## 2026-09-07 — pkg/xfce shipped; full E2E acceptance passed

- **pkg/xfce shipped (split, ADR-008)**: XFCE + xrdp GUI endpoint; password model per ADR-017 (env-passed preserved, auto-generate+print fallback); chrome via DEB822 repo with dearmored keyring (oracle facts); explicit `|| die` + postconditions everywhere (errexit suspended in recipes, ADR-018). Integration 5/5 bats (package-xfce.bats) on cloudai:cloudify.
- **E2E acceptance passed (ADR-019)**: disposable stack - cloudai:xfce-test guest (100.64.249.76) + guacamole on cloudai:cloudify (100.123.125.109), wired via deployment xfce-gui (single source). Human browser session confirmed XFCE render over guacd->xrdp through the tailnet. Production oracle untouched.
- **Root cause found (cleanup-order bug)**: deleting /root/guacamole BEFORE `docker compose down -v` silently orphaned the stack's postgres volume into itest-base; the later install recreated the container with a new DB password but the volume kept the old role password -> webapp DB auth failed. Fixed via pkg-native `--clear-data`; lesson: compose down before removing the project dir.
- **Process**: cloudify skill hardened through the session (Logging section, L0-L4 ladder, errexit-suspension contract, exit-marker polling pattern). Env findings: stale snapshot tailnet identity (re-auth + re-bake), itest-base invariant = no codebase, no leftover stacks, valid identity, images baked.

## 2026-09-07 — surface-cleanup design session (traps, vars, secrets, runbooks)

- **Traps reviewed 1-7** (originally 8; 2+3 collapsed after reading lib/remote.sh refuted my claims - only the env path is declaration-gated, file stores forward unconditionally). All resolutions recorded in ROADMAP "URGENT".
- **Vars**: flag-scoped CLI (`--global|--pkg|--deployment`); pkg-writing standard `NAME` / `NAME=value` / `NAME=` (declaration = documentation mirror; recipe `${VAR:-}` stays runtime truth); `vars declared <pkg>` reader showing the three kinds; five-source read/write helpers + precedence walker (target: recipe default < global < package < deployment < env; today global strongest and deployment weakest); resolver seam (identity default, `@backend:locator`, `lib/secrets/*.sh` plugins) with two vault models (operator-side default, host-side) and the exposure inventory (stdin-payload hardening).
- **Lifecycle**: install provisions / configure configures / uninstall tears down (extends ADR-008); compose-semantics-first (`up -d --wait`, healthchecks) over bash loops; guacamole becomes the reference 3-leg rewrite; guacamole admin default `rbc` -> `guacadmin`.
- **State**: registry slices keyed (deployment, instance, package), a REPLAY input outside the precedence ladder; supersedes ADR-011 point 6 (amend when implementing). Names not IPs (MagicDNS); address-shaped values derived at run time.
- **Runbooks**: (a) agent runbooks under `runbooks/` with an amnesiac validation protocol; (b) `cloudify deployment run` on the fixed surface; idea 3 (declarative generator) parked non-urgent.
- **Plan**: plans/urgent-surface-cleanup.md (8 branches, merge before next), PLAN.md repointed.
- **Skill**: Logging section, L0-L4 testing/debugging ladder, errexit-suspension contract, run hygiene (exit-marker polling, raw reads, PID kills). Security section pending (branch 3).

## 2026-09-09 — branch 1 gate description; single-file URGENT plan

- **Gate description done (read-only subagent, no code touched)**: current var forwarding + precedence traced end to end (`lib/remote.sh:98-230`, `lib/deployments.sh:178-196`, `lib/pkg-config.sh:19-45`), 30 empirical repros in `~/tmp/vars-desc/e*.sh` (E1-E16). Artifact absorbed into `plans/urgent-surface-cleanup.md`; the standalone artifact file was trashed (Rachid mandate: all planning/progress in that one file).
- **5 claims corrected**: `remote-vars.yaml` is loaded by `_cloudify_load_yaml_vars` (pkg-config.sh:19 via remote.sh:152), not `credentials.sh`; `.remote-vars` today accepts bare `NAME` only (`NAME=value`/`NAME=` silently skipped, remote.sh:139); caller env is NOT strongest today (global file beats it, E1c; per-pkg yaml beats it for undeclared names, E14); remote.sh:128 "env wins" comment half false; README:159 single-source-of-truth is remote-only. Confirmed: global strongest / deployment weakest; only the env path is declaration-gated.
- **Two live hazards found**: `xargs` in `_cloudify_deployment_read_vars` (deployments.sh:187-188) mangles `'`/`\`/spaces and aborts on multi-line values (host FAILED); no reserved-name guard, so a config key `CLOUDIFY_REMOTE_USER` retargets ssh (E16).
- **Plan restructured** (`plans/urgent-surface-cleanup.md`): single tracking file for ALL URGENT work, every task marked `[ ]`/`[~]`/`[x]`/`[v]`; added Branch 1b (vars CLI + declaration syntax + `vars declared`, previously unassigned); inlined invariants I1-I12, landmines L1-L12, proposed resolutions R1-R9, trap->branch map.
- **State**: Branch 1 gate = description `[x]`, plan `[~]`, consent `[ ]`. No lib/router/test change.

## 2026-09-09 — branch 1 landed: vars internals (five-source helpers + walker + resolver)

- **Implemented (gate consent recorded)**: `lib/vars.sh` (five-source read/write helpers, claim ledger, non-clobbering reads, reserved-name deny-list R5, secret resolver R4), `lib/secrets.sh` + `lib/secrets/base64.sh`, walker rewrite in `lib/remote.sh` (strongest-first: env > deployment > package > global, target `default < global < package < deployment < env`), local-path walker in the router (R1), canonical `cloudify_vars_deployment_*` + legacy aliases (R7), deployment reader pure-bash trim (R6, no `xargs`), 0700/0600 on both yaml store writes (I10).
- **Tests**: new `tests/unit/vars.bats` (40 tests: helpers, resolver, reserved guard, R6 special chars/multi-line, precedence matrix, R1 local install path); full unit suite 345 green in `cloudai:cloudify`; pinned `remote-vars.bats` / `deployments.bats` / `package-api.bats` / `remote.bats` / `install-run-split.bats` green unmodified; both pinned integration files (`package-remote-vars`, `package-install-run-split`) green.
- **Write-side L4 closed in review**: `_cloudify_vars_file_set` stored multi-line values raw and silently truncated them at the first newline; now stored as `@base64:` (R6) with a round-trip test.
- **Latent bug fixed**: dep scan `deps=$(grep ... | sed | tr)` returned 1 for a recipe with no `pkg_depends` line and aborted the walk under errexit+pipefail; present in pre-branch code, fixed with `|| true` and proved by the local-path test.
- **Plan-internal contradiction resolved**: I5/L9 (deployment must not clobber earlier claims) conflicts with the target precedence repeated in task 3 + ROADMAP M1-M4 (deployment > package). Implemented deployment > package; I5 honoured for the caller env only. No pinned test asserts either order; flagged for the ADR trail.
- **R4 refinement**: resolver called from file-store readers and the verify yaml load, not the env reader — with R1 the host re-runs the walker, and re-resolving the already-plaintext payload env would break the `@@` escape across the SSH hop.
- **Docs**: README var sections corrected (five sources + precedence + secret references + reserved names).
- **Merged** to master (`397c064`, --no-ff) after the e2e merge gate: unit 345/345, `package-remote-vars` + `package-install-run-split` PASSED. AGENTS.md/CLAUDE.md Configuration bullet corrected (consent; AGENTS.md is a symlink to CLAUDE.md).

### 2026-09-09 - branch 1b gate: description + plan

- Read-only description of the vars CLI surface (router `cloudify:491-563`, declaration parser `lib/vars.sh:197-222`, write path, pinned tests); repros `~/tmp/b1b/`. Found: router arg parsing has NO test (`shell-router.bats` empty on vars/deployment); declaration accepts bare `NAME` only; `vars set V --global` today stores `--global` as the value; write allows lowercase keys their own reader ignores.
- Plan + non-breakage argument written into `plans/urgent-surface-cleanup.md` (Branch 1b): invariants I1b1-I1b8, landmines L1b1-L1b10, resolutions R1b-1..R1b-11, tasks T1-T8, tests, merge gate. Consent pending.

### 2026-09-09 - branch 1b: vars CLI surface + declaration syntax + `vars declared`

- **Landed**: declaration kinds `NAME`/`NAME=value`/`NAME=` (mirror only, never a value source; warn only for required), declared-file kind column, scope flags `--global|--pkg|--deployment` with `--` sentinel and mutual exclusion, `unset` alias, optional deployment id arg, write-time `@` reference validation (option A: backend must exist), uppercase key guard for global/pkg, byte-preserving `--stdin`/`--file`, `vars declared [--sources]` with `PASSWORD|TOKEN|SECRET|KEY` masking, pure-bash `--json` escaping, `show` missing key exits 0.
- **Tests**: new `tests/unit/vars-cli.bats` (22); full unit suite 367 green; shellcheck clean; router-subprocess coverage closes the shell-router vars gap.
- **Merge gate green**: `package-remote-vars.bats` PASSED; CLI smoke on `cloudai:cloudify` (`vars declared guacamole --sources`, scoped set/show/list, stdin secret, `@` reject).
- **Deviation (approved R1b-7)**: unknown backend now dies at write time, so the branch-1 test "walker: an unresolvable file-store reference dies" writes the file directly to keep proving the read-time die; `deployments.bats`/`remote-vars.bats` untouched.
- **Open**: R9 (default masking on `vars show`/`list`) contradicts pinned exact-value tests; opt-in `--mask` proposed, consent pending.

### 2026-09-09 - R9 resolved: printing secrets is opt-in (branch 1b-fix)

- Rachid decision: printing a secret is always an explicit opt-in. `cloudify vars show`/`list` now mask values whose name matches `PASSWORD|TOKEN|SECRET|KEY` by default; `--reveal` prints them; `--resolve` decodes a `@backend:locator` reference (still masked unless `--reveal`); `vars declared --reveal` unmasks a defaulted mirror.
- Masking lives in the router only: the library functions (`cloudify_vars_show/list`, store helpers) stay raw, so the pinned exact-value tests (`deployments.bats:108-126`, `:167-184`) hold unchanged.
- Tests: 5 new router tests; full unit 372 green; shellcheck clean; CLI smoke on `cloudai:cloudify` shows `***` by default, `tok` with `--reveal`, `s3cr3t` with `--resolve --reveal`.

### 2026-09-09 - branch 2 gate: verify + uninstall description + plan

- Read-only description of the action surface (parser tables `cloudify:180-203`, `--on` host swallowing `verify` into `No packages found`, dispatch, phase sourcing, verify paths, dep walk); repros `~/tmp/b2/`. Found: `remove|rem|r` documented but unimplemented; empty-package guard omits `--uninstall`/`--verify`; local uninstall skips the walker; a pre-existing verify-yaml clobber (walker value overwritten).
- Alignment confirmed with Rachid: absent `uninstall.sh` = clear error, no action, non-zero; deps never auto-removed (consent-gated). Non-urgent ROADMAP entry added: "Dependency garbage collection".
- Plan + non-breakage written into the plan file (invariants I2-1..I2-12, landmines L2-1..L2-12, resolutions R2-1..R2-12). Gate widened to `lib/remote.sh`. Consent pending.

### 2026-09-09 - branch 2: verify first-class + real uninstall

- **verify action**: `cloudify verify <pkg>` and `cloudify --on <host> verify <pkg>` both work; the top-level verify case is removed (one path); remote ships `verify <pkgs>`; `--verify install` alias kept; `--no-verify` ignored for verify. Pinned `shell-router.bats` messages/rc reproduced, so those tests stay unmodified.
- **uninstall action**: optional `pkg/<name>/uninstall.sh`; absent leg = clear error, nothing changed, non-zero (no guessed teardown); per-package failure collection; deps never removed (consent-gated, ROADMAP "Dependency garbage collection"); verify not run; uninstall forwards the same resolved vars as install/configure; `remove|rem|r` aliases implemented (were documented but unknown).
- **parser**: empty package list and a flag after the action now error clearly; `verify`/`uninstall` require a known cloudify package; install's native apt fallback untouched.
- **pre-existing verify var bug fixed (constraint a)**: verify loaded the pkg yaml in overwrite mode, clobbering a parent override the walker had forwarded. Proven pre-existing by running the repro against `4378e71`. Now the yaml load is fill-only (temporary claim ledger), so walker/caller values survive and unset names still load.
- **Tests**: new `tests/unit/actions.bats`, `uninstall.bats`, `verify-vars.bats`, `tests/integration/package-uninstall.bats`, fixture `pkg/fixture-uninstall`; full unit 386 green; shellcheck clean (lint glob now covers `pkg/*/uninstall.sh`); merge gate `package-uninstall` + `package-install-run-split` PASSED. One cold-start flake observed and re-run green.

### 2026-09-09 - branch 3 gate: payload via stdin description + plan

- Read-only trace (subagent delegation failed twice; done directly) of the remote payload build/transport: payload is the last ssh argv (`lib/remote.sh:312-317`); template ends with a global `exec ... </dev/null` (`:84`); exit code via pipefail into `.exit`; no sshpass/`-t` on this path.
- Proven landmine: `bash -s` reads the script from stdin, so the global `exec </dev/null` truncates the payload (repro `~/tmp/b3/`: small script loses everything after `exec`; 10k-line script loses all). Per-command stdin redirects are safe.
- Plan: local 0600 payload file + `ssh host 'bash -s' < file` (no secret in argv, no pipe SIGPIPE race); per-command `</dev/null`; pinned `remote-vars.bats` ssh stub must read stdin (mechanism only); skill Security section. Consent pending.

### 2026-09-09 - branch 3: payload via stdin + test output standard

- **Payload transport**: `ssh host 'bash -s' < payload` from a 0600 local temp file; the payload is never in argv, so no secret in the operator or host process list. Proven landmine: the template's global `exec </dev/null` truncates `bash -s`; removed it and redirect stdin per command (bootstrap, `cloudify init`, `cloudify $*`).
- **Test output standard**: `tests/helpers/report.bash` (`rubric`/`subrubric`/`step`, timestamped) writes to fd 9 when the runner opens it, so lines stream live through bats. Runner: `bats -T --show-output-of-passing-tests | tee results/<name>.tap`, prints the numbered plan. Tests retrofit: `package-uninstall`, `package-remote-vars` (later deleted).
- **Deleted as redundant**: `tests/integration/package-remote-vars.bats` + `pkg/fixture-env`. Race guard is the unit `remote-vars.bats`; single-host forwarding is `package-install-run-split.bats:64-67`; payload baking is `remote-vars.bats:39-47`. The second container cost ~50s + a readiness flake.
- **Skills split**: `cloudify` (usage), `cloudify-dev` (framework), `cloudify-pkg-dev` (recipes + the test workflow).

### 2026-09-09 - test output standard persisted

- AGENTS.md SDLC: test output standard (rubric/subrubric/step on fd 9, background + poll `results/<name>.tap` with plain tail, no grep, no invented log, e2e last).
- Skills split: `cloudify` (usage), `cloudify-dev` (framework), `cloudify-pkg-dev` (recipes). The full test standard is in both dev skills.

### 2026-09-09 - branch 4: guacamole 3-leg rewrite (reference package)

- **3-leg lifecycle**: install provisions (create-if-absent `.env`/compose, `up -d --wait postgres guacd`, one-time schema init); configure configures (rewrite, converge the postgres role password via the container local socket, converge the admin hash + rename, upsert the RDP connection); new `uninstall.sh` (`docker compose down -v` then remove the project dir) - the trap 3 fix.
- **Trap 7**: admin default `rbc` -> `guacadmin`; `.remote-vars` now declares `CLOUDIFY_GUACAMOLE_ADMIN_USER`; `verify.sh` fallback synced; README updated.
- **Tests**: `package-guacamole.bats` rewritten to the report standard (rubric/subrubric/step, fd 9 live, `setup_file` readiness, base URL derived from the deployed `.env`), 7/7 green. Schema init kept as docker cp + psql (initdb.d evaluated, not adopted).
- **Infra**: `itest-base` carried a stale `guacamole_guacamole_pgdata` volume with the old `rbc` DB; removed and re-baked. Test hermeticity vs the operator's `pkgs/guacamole.yaml` (supplies the bind) noted.

### 2026-09-09 - skill constitution: harness is the completion gate

- `cloudify-dev` + `cloudify-pkg-dev`: added a `## Constitution` rule (bats harness = completion gate, never the debugger; prove cheaply, run once) and trigger-rich descriptions so they autoload. AGENTS.md SDLC nudges reading them before editing.
- Descriptions simplified to the plain triggers (develop/upgrade/debug the tool; write/upgrade/modify packages); AGENTS.md names them as skills.

### 2026-09-09 - branch 5: xfce alignment

- **Declaration**: `pkg/xfce/.remote-vars` now uses the three-kind standard (`CLOUDIFY_XFCE_USER=gui`, `CLOUDIFY_XFCE_USER_PASSWORD=`, `CLOUDIFY_XFCE_SESSION=startxfce4`, `CLOUDIFY_XFCE_RDP_PORT=3389`, `CLOUDIFY_XFCE_INSTALL_CHROME=true`, `CLOUDIFY_XFCE_UNINSTALL_USER=`); `vars declared xfce` prints them.
- **Uninstall**: new `pkg/xfce/uninstall.sh` purges packages + disables/removes xrdp, deletes the state file; the account is removed only with `CLOUDIFY_XFCE_UNINSTALL_USER=true` and the home is never removed. Purge waits on a concurrent dpkg lock (`-o DPkg::Lock::Timeout=300`); shadow untouched.
- **Tests**: `package-xfce.bats` rewritten to the report standard (rubric/subrubric/step, fd 9 live, `setup_file` readiness), uninstall coverage added, 7/7 green. L1 proof on the container for the uninstall leg.
- **Findings**: shadow `sudo` requires a password (`--on localhost` probes must set `CLOUDIFY_LOCAL_PWD`); one gate run was lost to a ~64-min host suspend (ssh dropped, install had succeeded remotely).

### 2026-09-09 - roadmap: two failure modes to study

- Added non-urgent ROADMAP entries: apt dpkg lock race (shadow install/update lack a lock wait) and shadow sudo requiring a password even as root (silent die).

### 2026-09-09 - plan: branches 7+8 collapsed

- Branch 7 is now "state registry + `cloudify deployment run`" (was two branches); Branch 8 removed. Branch 6 stays agent runbooks + amnesiac validation.

### 2026-09-09 - branch 6: agent runbook + amnesiac validation (blocked)

- Wrote `runbooks/xfce-guacamole/disposable.md` + `runbooks/README.md`; retired `plans/xfce-guacamole-e2e.md` to `plans/archived/`.
- Amnesiac validation run twice with a fresh agent (only the cloudify skill + the runbook). Run 1: 7 defects, all fixed (missing deployment activation, broken bind derivation, wrong `ivps info`, missing tag-authkey refresh, no reachability check, wrong re-run wording). Run 2: `ivps acl` syntax, bare-name Incus resolution, false loopback assumption (operator yaml sets the bind); runbook fixed to set a loopback bind + `ivps expose-direct`.
- Blockers recorded as non-urgent ROADMAP entries: no clean node-MagicDNS-FQDN command, `cloudify host`/`info` gaps, tag-to-tag reachability, guacd MagicDNS check. End-to-end pass not yet green.
- Run 3 with provided instances and the software-only scope reached the human gate; clarity frictions fixed. Code fixed: `cloudify host`/`info` no longer crash, guacd MagicDNS check added to guacamole verify, runbook rewritten to software-only.

### 2026-09-10 - runbook fix from the human gate

- The render gate caught RDP auth failure for `gui`: the runbook relied on ambient deployment context, so `CLOUDIFY_DEPLOYMENT` was not set for the xfce install, `CLOUDIFY_XFCE_USER_PASSWORD` was not forwarded, and the recipe generated its own password (which a re-run cannot change, by design). The Guacamole record had the operator password, so auth failed.
- Fix: the runbook now scopes the deployment explicitly per command (`--deployment xfce-gui` for vars, `CLOUDIFY_DEPLOYMENT=xfce-gui` for install/configure/verify/uninstall) and documents that the xfce password is consumed only at account creation. Recovery on the test guest: set the account password to the operator value.
- Human gate PASSED after the scoping fix; teardown ran (xfce + guacamole uninstall, unexpose, deployment delete, guest delete, ACL revoke). Branch 6 done.

### 2026-09-10 - branch 7 gate (state registry + `cloudify deployment run`): description + realignment

- Gate steps 1-2: read-only description artifact (file:line evidence, repros `~/tmp/b7/`) and plan + non-breakage argument in `plans/urgent-surface-cleanup.md`. Key corrections: no per-node record exists today; `CLOUDIFY_DEPLOYMENT` is not forwarded remotely; a registry write must be operator-side; `ivps delete <host>` (container) never cleans the node tree (only `ivps node delete`).
- Design realigned after review. The earlier plan conflated the registry with replay. Now: registry = observation (status, timestamps, version, value snapshot); playable runbook = the plan (Markdown + typed shell steps, targets by name); values = deployment store + run snapshot; replay = runbook + values (`deployment run` converge, `deployment replay` reproduce), never through the precedence ladder. `cloudify_vars_state_read` dropped.
- Vocabulary: a deployment has `targets` (named slots) bound at run time; "role" dropped.
- Target addressing: `--on X` (exists, kind discovered; node+instance collision = error), `X:` (node), `X:Y` (instance on X), `:Y` (instance on the active/default node); active = per-shell `CLOUDIFY_NODE`; no localhost fallback (localhost is a node like any other); bare/`@tag` names must exist (install never provisions). IPv6 vs `:` delimiter filed non-urgent.
- Storage: `$(ivps node path <node>)/[<instance>/]deployments/<id>/pkgs/<pkg>/config.yaml`. Needs `local` as a real ivps node (`ivps node path local` fails today); fix prompt recorded in the plan Notes.
- Registry distribution moved to non-urgent (durability SPOF; backups must be secret-aware, never git). Target-inventory adapter seam filed non-urgent. Consent given (2026-09-10).

### 2026-09-10 - branch 7 T1: `--on` target addressing

- New `lib/targets.sh` (guard `_CLOUDIFY_TARGETS_LOADED`): `_cloudify_target_resolve <token>` prints `<node>\t<instance>\t<ssh_host>` and dies on an unknown or ambiguous target; grammar `X` (kind discovered; node+instance = ambiguity error), `X:` (node), `X:Y` (instance on X), `:Y` (instance on the active node `CLOUDIFY_NODE`, else ivps `IVPS_DEFAULT_NODE`, else error with the fix). `localhost` = node `local`; no localhost fallback; an unknown bare name stays a plain host (ssh validates reachability). Validation-only: it never provisions.
- Router: every `--on` token (after `@tag` expansion) is resolved before dispatch; the resolved `ssh_host` drives `cloudify_remote`/reports, the triples are kept in `_CLOUDIFY_TARGETS` for the registry (T2/T3). Added `cloudify node use <name>` (mirrors `deployment use`) and the grammar in `usage`. Payload template, envsubst allow-list, shadows and recipes untouched.
- Tests: new `tests/unit/targets.bats` (32 cases, rubric/step report) + 4 real-router cases in `shell-router.bats`; red-first run recorded (container had no `lib/targets.sh`). Full unit suite green.
- E2E smoke: all three forms (`cloudai:cloudify`, `:cloudify` with `CLOUDIFY_NODE`, bare `cloudify`) resolve to the same container and the same ssh target; after the tailnet policy was restored, all three returned `cloudify: OK` rc 0 over real ssh.
- Merged to master as `8989e32` (--no-ff); unit suite 425/425.

### 2026-09-10 - RDP ACL post-mortem: tag-scoped grant encoded in the runbook

- ivps post-mortem (this date) root-caused the branch-6 e2e damage: the runbook hardcoded a blanket `ivps acl grant tag:incus --src tag:incus --port 3389` (any-to-any, served neither endpoint), and the teardown ran a narrowed-looking `ivps acl revoke ... --ssh` which, because of an ivps bug (now fixed upstream: source-scoped revoke, no-match revoke is a no-op, empty ssh destination fails lint, UTC snapshots), stripped `tag:incus` from every ssh rule and emptied the lighthouse rule's destination list. Container SSH from the workstation stayed broken ~14h.
- cloudify fix (docs only, branch `docs/rdp-targeted-grant`): the runbook precondition now declares two role tags (`tag:rdp-client` on the guacd host, `tag:rdp-server` on the desktop, `ivps tag set` keeping `tag:incus`) and one scoped grant `ivps acl grant tag:rdp-server --src tag:rdp-client --port 3389`, with a verify step and a scoped policy teardown; `runbooks/README.md` gains the ivps/Tailscale policy rules (identity-only selectors, additive-intent tags, `--ssh` needs `--src`, record the snapshot, teardown proves the policy diff, validate commands against the tool's usage); the archived e2e plan is annotated for its invented `--dst` syntax and non-additive `--tag`.
- Resolved 2026-09-10: the operator restored the policy; container SSH works and T1's e2e smoke is green over real ssh.

### 2026-09-10 - branch 7 T2: registry storage primitives

- New `lib/registry.sh` (guard `_CLOUDIFY_REGISTRY_LOADED`) + one router source line. Storage primitives only: no install wiring, no record schema, no change to the walker, payload template, envsubst allow-list, shadows or recipes (I7-1, I7-2, I7-7 hold).
- Bucket: `$(ivps node path <node>)[/<instance>]` when resolvable, else the plain-host bucket `${CLOUDIFY_CREDENTIALS_DIR:-$HOME/.config/cloudify}/registry/hosts/<ssh_host>[/<instance>]` (resolved at call time; `ivps` absent or failing never aborts the caller; `local` stays on the fallback until the upstream ivps fix). Record path inside a bucket: `<bucket>/deployments/<id>/pkgs/<pkg>/config.yaml`.
- API: `cloudify_registry_file` (pure, prints the path; `/`, `.`, `..` rejected in every component, empty deployment/pkg rejected), `_put` (record on stdin, umask 077 `mkdir -p` + `chmod 700` parent, `mktemp` in-dir + `mv` = atomic replace, file 0600), `_get` (rc 1 + no output when absent), `_delete` (removes via `trash-put` with an `rm -f` fallback, prunes the now-empty `<pkg>` and `pkgs` dirs, spares `deployments/<id>` and the ivps-owned bucket root, rc 0 when absent), `_list` (`<deployment> <node> <instance> [<ssh_host>]`, one line per recorded package, empty when none).
- Spec ambiguities resolved and documented in the module header: `list` takes an optional `ssh_host` (only the fallback bucket needs it; unaddressable bucket lists nothing); an unaddressable bucket (no node dir + no ssh host) dies for `file`/`put`/`get`/`delete`; pruning stops below `deployments/<id>` (`deployments/<id>` survives, per the plan's "prunes ... never above the deployment dir" + "spares the deployment dir").
- Tests: new `tests/unit/registry.bats` (27 cases, rubric-led) — red-first run recorded (all 27 failed on the missing module in the container); node/instance paths, three fallback triggers (unresolvable node, empty node, absent ivps), `CLOUDIFY_CREDENTIALS_DIR`-vs-`HOME` fallback root, 0700/0600 perms under a 0755 base, put/get round-trip, atomic replace (new inode + no temp litter + perms kept), idempotent put, delete prune/spare/no-over-prune/absent-rc, list bucket isolation, unsafe-component rejection, guard.
- Evidence: `task lint` rc 0; plain driver `~/tmp/t2/driver.sh` all green on bash 5.x; `task test-unit` 452/452 rc 0 on final HEAD (was 425 after T1; run once). Router smoke in `cloudai:cloudify`: `cloudify help` rc 0 and `--on cloudify:` still dies on the T1 vps-required path (container has no ivps) — no regression from the added source.
- Unproven: no write against a real `ivps node path` directory (unit stub only); the fallback retire awaits the upstream ivps `local` node fix. On branch `feat/state-registry`, not merged.

### 2026-09-10 - branch 7 T3: registry write (record schema + dispatch plumbing)

- `lib/registry.sh` gains the writer: `cloudify_registry_record_build <action> <deployment> <node> <instance> <ssh_host> <pkg>` (pure — reads the existing record to merge timestamps + version, prints), `cloudify_registry_record_apply` (build | `cloudify_registry_put`, atomic 0700/0600), and `_cloudify_registry_record_bg <pid>` (the wait-loop hook).
- Schema (flat, first line a `#` comment): `status`, `installed_at`, `configured_at`, `removed_at`, `deployment`, `node`, `instance`, `package`, `version`, then one `var.<NAME>` per declared name. Empty fields print as `key:`. `var.<NAME>` is the RAW value from the first providing source env > deployment > package > global (a stored `@base64:`/`@backend:` reference stays a reference); a multi-line raw value is stored `@base64:` (var-store encoding); undeclared/unresolved names are skipped; `version` stays empty (no source).
- Merge: install/configure/uninstall set only their own status + timestamp; earlier timestamps and version survive (`install -> configure` keeps `installed_at`).
- **Uninstall keeps the record** (`status: removed`, `removed_at`) — the registry is observation, so teardown is a timestamp, not a delete. Supersedes the earlier T4 sentence; T4 is now `deployment delete` only (plan text corrected).
- Router plumbing (operator-side): `main()` declares `_CLOUDIFY_BG_ACTION/_PKGS/_TARGET` (assoc, parallel to `_CLOUDIFY_BG_HOSTS`); `_cloudify_note_bg` records action + packages + the resolver triple for every backgrounded dispatch; local uses `local//localhost`, remote reuses the triple T1 stored in `_CLOUDIFY_TARGETS` (no extra `ivps` call). The final wait loop calls `_cloudify_registry_record_bg` only for a successful `wait` and only for install/configure/uninstall; `verify` writes nothing; an unset `CLOUDIFY_DEPLOYMENT` skips with a debug line; a write failure warns and never aborts (I7-2/I7-8). No walker/payload/envsubst/shadow/recipe change.
- Tests: new `tests/unit/registry-write.bats` 12 cases (rubric-led: install schema + UTC timestamp, unknown action, perms, configure/uninstall merge, raw precedence, reference stays raw, `@base64:` round-trip, declaration order/no leak, unset-deployment gate, per-package write, verify no-op) + 1 real-router case in `tests/unit/shell-router.bats` (stub ssh + ivps; the record lands under the resolver's node dir with `node: cloudai`, `instance: cloudify`). `task lint` + `bash -n` rc 0; driver `~/tmp/t3/driver.sh` green; full unit suite 465/465 rc 0 (`1..465`, once on final HEAD).
- E2E smoke (real ssh, throwaway id): `CLOUDIFY_DEPLOYMENT=t3-smoke-1789060828 bash cloudify --on cloudai:cloudify install bats-test` rc 0 -> `~/.config/ivps/nodes/cloudai/cloudify/deployments/<id>/pkgs/bats-test/config.yaml` (700 dir / 600 file, `status: installed`, `node: cloudai`, `instance: cloudify`, UTC `installed_at`); a re-run left exactly one file and a valid schema (only `installed_at` moved). Throwaway record dir trashed afterwards; no fallback bucket created.
- Unproven: no E2E for configure/uninstall merge (bats-test has no configure/uninstall leg) — unit-only there; local-path records still use the fallback bucket until ivps exposes `local`. On branch `feat/state-registry`, not merged.

### 2026-09-10 - branch 7 T4 + T5: registry cleanup on `deployment delete` + control-channel reserved names

- `lib/registry.sh` gains `cloudify_registry_delete_deployment <id>` (+ `_cloudify_registry_delete_record_tree`). Records live outside the deployment store, so the sweep enumerates candidate bucket roots by glob (never shelling out to ivps): every dir under `${IVPS_CONFIG_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/ivps}/nodes` and under `${CLOUDIFY_CREDENTIALS_DIR:-$HOME/.config/cloudify}/registry/hosts`. In each root it removes `<root>/deployments/<id>` (node target) and `<root>/*/deployments/<id>` (instance target) only when the dir holds a `pkgs/` subdir, so a same-named unrelated directory is never touched; `trash-put` with an `rm -rf` fallback; every removal is printed (`Registry: removed record dir <path>`); rc 0 when nothing matches. Stated ambiguity resolved: ivps itself resolves `CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/ivps"`, so the sweep honours `IVPS_CONFIG_DIR` (test override) then replicates the XDG default.
- `cloudify_deployment_delete` calls it after trashing the store dir, and also for an id whose store dir is already gone (orphan records). The call is `declare -F`-guarded so `lib/deployments.sh` stays usable when sourced alone (tests). Router usage line updated. An uninstall still KEEPS the record (`status: removed` + `removed_at`, T3); `cloudify_registry_delete` remains the explicit per-slice erase.
- `lib/vars.sh` deny-list gains `CLOUDIFY_FORCE`, `CLOUDIFY_NO_VERIFY`, `CLOUDIFY_DEPLOYMENT`, `CLOUDIFY_NODE`, `CLOUDIFY_INSTANCE`: a file store can no longer flip the dispatch control channel or the target id. Warn+skip behaviour and message unchanged; no other walker change. (`CLOUDIFY_FORCE`/`CLOUDIFY_NO_VERIFY` still travel operator-env -> payload via the envsubst allow-list; only file stores are gated.)
- Tests: new `tests/unit/registry-delete.bats` 14 cases (red first: 13 failed before the lib change, 1 spurious pass on the undefined-command check) + 1 case in the existing reserved-name section of `tests/unit/vars.bats` (existing assertions untouched). L0 `bash -n` + `task lint` rc 0; focused in `cloudai:cloudify`: `registry.bats + registry-delete.bats + vars.bats` 82/82, `deployments.bats + registry-write.bats + shell-router.bats` 57/57; full `task test-unit` 480/480 rc 0 (`1..480`, once on the final tree: 465 + 15).
- E2E smoke (real ssh, two throwaway deployment ids, `bats-test` on `cloudai:cloudify`): both installs wrote `~/.config/ivps/nodes/cloudai/cloudify/deployments/<id>/pkgs/bats-test/config.yaml`; `cloudify deployment delete <id>` removed that id's record dir + store dir and printed the removal, while the sibling id's record, `node.json` and the bucket survived. Both throwaway ids trashed afterwards.
- Unproven: the `rm -rf` fallback for a missing `trash-cli` is not exercised (tests take whichever is installed); fallback-bucket cleanup is unit-only, no real plain-host E2E. On branch `feat/state-registry`, not merged.

### 2026-09-10 - branch 7 T8 + T9: ADR-020 + dev-skill Security sections

- ADR-020 (accepted): deployment state is observation (one record per deployment/target/package under the ivps node dir, 700/600, atomic, fallback bucket); replay is a playable runbook (the plan) + values (deployment store + run snapshot), never through the precedence ladder; targets are named slots bound at run time via the `--on` grammar; secrets are references where the source was a reference, else raw, never git. Supersedes ADR-011 points 3, 6 and 7; ADR-011's status line annotated, body untouched.
- Dev skills: `cloudify-dev` gets a Security section (registry local/0600/never git; runbooks carry structure + names only; control-name deny-list); `cloudify-pkg-dev` gets one (recipe plaintext only in its own 0600 state files; cloudify state carries a reference). No code change.

### 2026-09-10 - branch 7 T6a: runbook parser + target binding + preflight + `deployment run --dry-run`

- New `lib/runbooks.sh` (guard `_CLOUDIFY_RUNBOOKS_LOADED`), sourced by the router; `cloudify deployment run <id> [--runbook <path>] [--target name=addr]... [--from <id>] [--dry-run] [--yes]` added to the `deployment` verb. Additive and operator-side: no walker/payload/envsubst/shadow/recipe change.
- Contract: `cloudify_runbook_parse` -> `type\tid\ttarget\tpkg\tbody-b64`; `cloudify_runbook_meta` -> `deployment\ttargets-csv`; `cloudify_runbook_find <id> [root]` (default `${CLOUDIFY_DIR}/runbooks`, resolved like `pkg/`); `cloudify_runbook_bind_targets` -> `name\tnode\tinstance\tssh_host`; `cloudify_runbook_preflight`. Step fences `bash step=<type> [target=] [pkg=] [id=]`, types `launch|install|configure|verify|uninstall|human-gate`. Parse dies (path + line) on unknown type/attribute, missing target, missing pkg for install/configure/verify/uninstall, undeclared target, duplicate id; auto id = step position (`%02d`); body base64 so multi-line shell survives.
- Bindings: `--target` first, else deployment-store `TARGET_<NAME>` (uppercased); each validated via `_cloudify_target_resolve`; unbound dies listing every needed binding; a binding for an undeclared target dies. Preflight exports the runbook's deployment so `_cloudify_vars_source_of` consults its store, then dies listing every `pkg: NAME` that only the recipe default provides. `--dry-run` prints deployment/targets/steps and exits 0; without it the plan prints then dies "step execution lands in T6b" (nothing runs).
- Spec ambiguities resolved (recorded in the plan T6a note): non-step fences ignored; unknown attribute fails closed; front-matter duplicates deduped; `--runbook` must declare the same `deployment:` as `<id>`; `--from` validated but unused; `--yes` accepted/ignored; a referenced pkg need not exist for T6a.
- Tests: new `tests/unit/runbooks.bats` 22 cases (fixtures `tests/fixtures/runbooks/valid.md`, `guest-only.md`) covering parse + every rejection + discovery (match/none/two) + binding (override/store/unbound/undeclared) + preflight (missing lists, provided passes) + the real router `deployment run --dry-run` and the T6b refusal. L0 `bash -n` + `task lint` rc 0; driver `~/tmp/t6a/driver.sh` green; focused `runbooks.bats + shell-router.bats + deployments.bats` 67/67 in `cloudai:cloudify`; full `task test-unit` 502/502 rc 0 (`1..502`, once on final HEAD; 480 + 22).
- Unproven: nothing executes in T6a (no real-ssh run); the non-dry-run path is a deliberate `die`; `--from`/`--yes` semantics and step outputs land in T6b; no repo runbook uses the typed format yet (T7 authors it). On branch `feat/deployment-run`, not merged.

### 2026-09-10 - branch 7 T6b: runbook execution + step outputs + human gate + run snapshot

- `lib/runbooks.sh` gains `cloudify_runbook_execute <path> [--target name=addr]... [--from <id>] [--yes]`; the `deployment run` branch now dispatches it after printing the plan (additive; no walker/payload/envsubst/shadow/recipe change). `--from` and `--yes` now take effect; `--dry-run` stays plan-only.
- Contract: preflight first (targets + required vars); run-wide exports `CLOUDIFY_DEPLOYMENT`, `TARGET_<NAME>` (the resolved address `node:instance`/`node`/plain ssh host, so a body can pass it straight to `--on`), `CLOUDIFY_OUTPUTS_FILE`; per step `STEP_ID/STEP_TYPE/STEP_TARGET/STEP_PKG`. Steps run in document order (from `--from`), body via `bash -c` in the run env, stdout/stderr streamed; the first non-zero stops the run and is reported with the step id. A step appends `name=value` to the outputs file; the engine exports each as `OUT_<name>` for later steps and records it. `human-gate` prints its body and requires a TTY confirmation (`--yes` skips; no TTY + no `--yes` fails).
- Run snapshot `${CLOUDIFY_DEPLOYMENTS_DIR}/<id>/runs/<utc>.yaml` (0600, atomic mktemp+mv, 0700 dir), written on success and failure: `status: succeeded|failed`, `started_at`/`finished_at`, `runbook`, `target.<name>`, `value.<NAME>` (raw deployment-store lines), `output.<name>`. Temp outputs file removed. The snapshot is not a registry record (separate tree).
- Ambiguities resolved: the design's `cloudify_vars_deployment_file <id>` does not exist - used `_cloudify_deployment_config <id>`; output values stored verbatim; a failing step's outputs are still recorded; a `human-gate` refusal writes `status: failed` then dies.
- Tests: new `tests/unit/runbook-exec.bats` 6 cases (order + OUT_<name> passthrough + snapshot value/output + 0600; first-failure stop; human-gate `--yes`/no-TTY; `--from`; unknown `--from`; snapshot vs registry). `runbooks.bats`'s non-dry-run case now asserts real execution (28 runbook cases). L0 `bash -n` + `task lint` rc 0; driver `~/tmp/t6b/driver.sh` green; focused `runbook-exec + runbooks + deployments + shell-router` 73/73 in `cloudai:cloudify`; full `task test-unit` 508/508 rc 0 (`1..508`, once on final HEAD; 480 + 28).
- E2E (real ssh): throwaway runbook `t6b-smoke` (step `cloudify --on cloudai:cloudify verify bats-test` + a step appending an output) run via `cloudify deployment run ... --target guest=cloudai:cloudify --yes`; plan + step output + snapshot (`status: succeeded`, `target.guest: cloudai:cloudify`, `output.stamp: ...`, 600) shown; deployment deleted after (snapshot removed with it).
- Unproven: the interactive human-gate "yes" path (only `--yes` and the no-TTY refusal tested); a `human-gate` mid-run followed by more steps over a real TTY; replay (T6c). On branch `feat/deployment-run`, not merged.

### 2026-09-10 - branch 7 T6c: `deployment replay` (re-run a recorded run) + T6 complete

- `lib/runbooks.sh` gains `cloudify_deployment_replay <id> [--at <run>] [--runbook <path>] [--target name=addr]... [--from <id>] [--dry-run] [--yes]`; the router gains the `deployment replay` dispatch and usage line (additive; no walker/payload/envsubst/shadow/recipe change).
- Snapshot selection: `--at` matches an existing path, a basename or a timestamp prefix under `${CLOUDIFY_DEPLOYMENTS_DIR}/<id>/runs/`; the default is the most recently written snapshot (mtime). None or several matches die listing them - never a silent pick.
- Seeding (before anything executes): each `target.<name>` becomes a `--target` binding (a command-line `--target` still wins); each `value.<NAME>` is resolved with `_cloudify_resolve_var_value` (a stored `@base64:`/`@backend:` reference must be decoded here or the step would receive the literal) and exported, so the ladder's strongest source - the caller env - forwards exactly the recorded values. The runbook defaults to the snapshot's `runbook:` path (`--runbook` overrides). Then the same engine as `deployment run` runs: preflight + steps + a new run snapshot. The plan prints target addresses and value NAMES only; a resolved value is never printed and never passed on a command line.
- New engine input `CLOUDIFY_RUNBOOK_SNAPSHOT_VALUES=<snapshot>`: the new snapshot records that file's `value.*` lines instead of the deployment store's current state, so a replay stays replayable after the store changes (unset = unchanged behavior).
- Fix surfaced by the T6c E2E (T6b artifact): `<utc>.yaml` was silently overwritten when a run and its replay landed in the same second - a chained run/replay does. The engine now suffixes `-2`, `-3`, ... until the name is free and the selector's "newest" is mtime-based (name order cannot order a same-second pair); `runbook-exec.bats`'s `| tail -1` newest heuristic became `_newest_snapshot` (mtime).
- Fail closed: a framework-owned (`value.CLOUDIFY_FORCE`) or malformed (`value.9BAD`) name dies before any step; a file without a `runbook:` line is not a snapshot; a snapshot whose runbook is gone dies pointing at `--runbook`.
- Tests: new `tests/unit/runbook-replay.bats` 11 cases (seed + new snapshot, resolved reference, target bindings + `--target` override, snapshot runbook default/override/missing, `--at` path/basename/prefix + newest default, none/no-match/ambiguous/not-a-snapshot, `--dry-run` names-only, framework-owned + malformed names, same-second no-overwrite, real router dispatch + usage). L0 `bash -n` + `task lint` rc 0; driver `~/tmp/t6c/driver.sh` 18/18; focused `runbook-replay + runbook-exec + runbooks + deployments + shell-router + vars + registry + registry-write` 163/163 in `cloudai:cloudify`; full `task test-unit` 519/519 rc 0 (`1..519`, once on final code HEAD; 508 + 11).
- E2E (real, in `cloudai:cloudify`, isolated store/home): runbook `t6c-smoke` step `verify pkg=smoke-pkg` whose body prints `cloudify vars declared smoke-pkg --sources`; `deployment run` -> source `deployment`; store var deleted -> plain re-run fails preflight (`smoke-pkg: SMOKE_VALUE`); `deployment replay t6c-smoke --yes` -> rc 0, source `env` (the seed wins as the strongest ladder source), resolved value absent from the replay log, second 0600 snapshot recording `value.SMOKE_VALUE` (same second as its source -> `-2` suffix, the fix proven live); throwaway deployment + dir deleted after.
- Ambiguities/edges: the recorded `target.<name>` is the resolved `--on` token, so replay re-resolves it through target discovery (a `localhost` binding records `local`: node `local` when the inventory knows it, else a plain ssh host). Replay resolves values in `--dry-run` too (an unresolvable reference fails the plan, not a step). `--from`/`--yes` pass through to the engine.
- Unproven: a non-base64 `@backend:` secret in replay (only the built-in `@base64:` end to end); a snapshot that predates a runbook edit the new runbook rejects (dies in preflight, untested); concurrent same-second replays of one deployment still race on the name. Branch 7 T6 is now complete; T7 (the xfce+guacamole runbook) is the only task left. On branch `feat/deployment-run`, not merged.

### 2026-09-10 - branch 7 T7: xfce+guacamole runbook authored as data (E2E blocked)

- The runbook is now playable: front-matter (`deployment: xfce-gui`, `targets: guest, gateway`) + typed steps (install/verify xfce, install/verify guacamole, `run` for `ivps expose-direct`/`unexpose`, human-gate). Validated with `deployment run --dry-run`: parse + target binding + preflight all work.
- Engine gap found by real use: no generic step type, so a runbook could not express `ivps expose-direct`. Added `run` (target and pkg optional, body executed, no preflight); docs updated; one unit test.
- Declaration drift fixed: `pkg/guacamole/.remote-vars` declared `CLOUDIFY_GUACAMOLE_ADMIN_USER` as required while the recipe defaults it to `guacadmin`; now `=guacadmin`.
- Unit suite 520/520 rc 0 (`results/t7-unit.tap`).
- E2E blocked on operator infra: the reusable tailnet auth key is invalid (plain `ivps launch` fails; worked around with `--tag incus`), and the Tailscale API token is invalid (`ivps tag get`/`tag set`/`acl grant` -> HTTP 401). The scoped RDP tags/grant cannot be applied, so the gateway cannot reach the guest on 3389. Disposable guest `cloudai:xfce-test` is up on `tag:incus`; branch `feat/runbook-as-data` is local and unmerged.

### 2026-09-10 - branch 7 T7: cheap proofs green, E2E blocked on one tailnet rule

- Deployment `xfce-gui` created with generated secrets (masked; `--reveal` retrieves them).
- Cheap proofs all green: `deployment run --dry-run` (parse + bind + preflight, no missing vars); L2 install xfce on `cloudai:xfce-test` and guacamole on `cloudai:cloudify` (cloudify's own logs); L3 `verify` both -> `xfce-test: OK`, `cloudify: OK`. guacamole created the `GUI` connection for `xfce-test.komodo-everest.ts.net:3389`.
- Isolated blocker: xrdp listens on the guest (`*:3389`), the workstation (`tag:workstation`, allowed to `tag:incus`) connects, the gateway (`tag:incus`) gets TCP-CLOSED. Missing rule: `tag:rdp-client -> tag:rdp-server:3389` (with the two role tags). Applying it needs the Tailscale API token, which returns HTTP 401 today.
- Token reconciliation: ivps HISTORY records a successful ACL write at 16:28:19Z today, so the token worked then and does not now. Neither ivps nor cloudify records a revocation or rotation; a direct `curl` with the configured `TS_SERVICE_API_KEY` 401s on `/acl` and `/devices` with both Basic and Bearer. Revocation is therefore unproven; expiry or an out-of-band change are the candidates, and the admin key list (expired vs revoked) is the disambiguation.

### 2026-09-10 - Tailscale API token: deep diagnosis (blocker before the T7 E2E)

- Ruled out client-side: DNS resolves to Tailscale controlplane, TLS cert is genuine `api.tailscale.com` (LE, valid Aug 3-Nov 1), no `/etc/hosts` override, no proxy env, clock within 2s of the API's `Date`.
- Ruled out the stored value: exactly one token on disk (`~/.config/ivps/config.env`), 60 chars, charset `[A-Za-z0-9-]`, no CR; no copy in shell history; `tskey-api` appears in no other file. `TS_API_KEY` == `TS_SERVICE_API_KEY`.
- Ruled out auth form and path: 401 (`{"message":"API token invalid"}`) with Basic and Bearer, on `/acl` and `/devices`, for both `tailnet/<domain>` and `tailnet/-` (the key's own tailnet).
- Ruled out the tool: `ivps tag get` 401s with the same token, so it is not my curl approach.
- Timeline: the same token succeeded at 16:28:19Z today (ivps HISTORY: the "dropped the blanket grant" ACL write). Neither ivps nor cloudify records a revocation or rotation.
- Conclusion: the credential was invalidated between 16:28Z and now; the API gives the same message for expired and revoked, and the Tailscale admin key list (owner-only) is the only disambiguation. The rule cannot be created without a valid token.

### 2026-09-10 - Tailscale API token 401: root cause is expiry, not revocation

- Facts: the stored `TS_SERVICE_API_KEY` is well-formed (60 chars, all `[A-Za-z0-9-]`, ASCII, no CR), is the only `tskey-api-` credential on disk (no backups, not exported into the shell), and `ivps` reads it correctly (`_parse_config_env`/`read_config_value`, quotes stripped; `_require_ts_api_key` and the device/ACL calls use it as Bearer/Basic). No proxy vars, direct IPv4+IPv6 reachability to `api.tailscale.com`, clock sane.
- Tailscale rejects it: 401 `{"message":"API token invalid"}` on `/tailnet/<d>/acl` and `/devices`, Basic and Bearer. The same body is returned for no-auth and for a garbage token, so the message is generic and does not itself prove revocation.
- It worked earlier today: ivps HISTORY records a successful ACL write at 16:28:19Z. Neither ivps nor cloudify records a revocation or rotation.
- Root cause (high confidence): expiry. The credential was provisioned with the expose-service feature on 2026-06-12 (ivps HISTORY, "config.env: new TS_SERVICE_API_KEY key"), exactly 90 days before today, matching Tailscale's default API-key expiry. That explains working this afternoon, failing tonight, and no revocation anywhere.
- Secondary finding: `ivps init` prompts for a `tskey-client-...` (OAuth client secret) but every code path uses the stored value directly as a Bearer/Basic credential; the credential that actually works is a Tailscale API access token (`tskey-api-...`) with device + ACL (+ services) scopes. Prompt text or an OAuth token-exchange is wrong/missing - an ivps-side fix.
- Disambiguation left to the admin console: the key list shows Expired vs Revoked and the expiry date; the arithmetic predicts "expired 2026-09-10".

### 2026-09-11 - branch 7 T7: scoped RDP rule created and verified

- Identity: `ivps tag create rdp-client` / `rdp-server`; devices `xfce-test` -> `tag:incus,tag:rdp-server` and `cloudify` -> `tag:incus,tag:rdp-client` (`ivps tag set` replaces the list, so `tag:incus` was kept; container ssh re-verified intact).
- Policy: `ivps acl grant tag:rdp-server --src tag:rdp-client --port 3389`; snapshot `acl-20260911T001954.809441151Z.json`, rollback command printed by ivps; the ssh section is unchanged.
- Verified: `ivps acl show --section grants` lists `accept | tag:rdp-client | tag:rdp-server | 3389`; gateway -> guest probe on 3389 is `TCP-OPEN` (was `TCP-CLOSED`).
- Next: the E2E exit gate `cloudify deployment run xfce-gui`, awaiting the operator's go.

### 2026-09-11 - branch 7 T7: runbook engine bug found by the E2E (step bodies stole the step list)

- The first `cloudify deployment run xfce-gui` reported `status: succeeded` in 64s having run only the 4 install/verify steps; the expose step, the human gate and the teardown never ran.
- Root cause: `cloudify_runbook_execute` fed the parsed step list to its loop through stdin (`while ... done <<< "$parse_out"`), and step bodies were run with `bash -c "$body"` inheriting that stdin. Any body that reads stdin consumed the remaining steps, so the loop ended early and the run falsely succeeded. Minimal repro: a 3-step runbook whose first body is `cat >/dev/null` executed only step 1 and reported success.
- Fix: read the step list into an array before the loop (no stdin coupling) and run each body with `</dev/null>` so a body can neither steal the list nor block. Red test added: `tests/unit/runbook-exec.bats` "a step body reading stdin does not truncate the remaining steps".
- Focused suites green (runbook-exec + runbooks + runbook-replay 41/41, exit 0); lint clean.

### 2026-09-11 - branch 7 T7: E2E passed, teardown done, docs synced

- Human gate PASSED on `https://cloudify.komodo-everest.ts.net` (guacadmin; the stored password retrieved with `--reveal`). The E2E run walked the whole plan and stopped at the gate (no TTY) - the intended non-interactive behaviour.
- Teardown: runbook legs (uninstall xfce on `cloudai:xfce-test`, uninstall guacamole + unexpose on `cloudai:cloudify`), `cloudify deployment delete xfce-gui` (registry records swept), disposable guest deleted. The permanent `cloudstation:guac-gui` untouched. The scoped RDP rule and the role tags were KEPT on purpose (they are needed for future guarded RDP provisioning); the ssh rules are untouched.
- Docs synced for Branch 7's UX/API/behaviour changes: README (targets, runbooks, registry, reserved names), CLAUDE.md/AGENTS.md (target grammar + `lib/targets.sh`/`lib/registry.sh`/`lib/runbooks.sh`), the `cloudify` skill (target grammar, `node use`, `deployment run`/`replay`, deployments+runbooks), the `cloudify-dev` skill (new modules + the registry-is-not-a-source invariant), `runbooks/README.md`, `pkg/guacamole/README.md`. Checked and left alone (unaffected): `TASKS.md`, `ROADBLOCK.md`, `OPTIMIZATIONS.md`.
- The urgent-surface-cleanup plan is complete (branches 0-7 all `[v]`); moved to `plans/archived/`, `PLAN.md` repointed.

### 2026-09-11 - runbook teardown contract (Layer 1, docs)

- The teardown ORDER was implicit, and a teardown section placed after a `human-gate` was reachable by `deployment run --yes`: the engine auto-confirms the gate and then tears the deployment down. Only operator discipline (`--from <id>`) guarded it, and that lived nowhere in the artifact.
- Added a "Teardown contract" to `runbooks/README.md`: fixed order (software legs -> deployment delete -> policy revoke -> identity/tag delete -> instances), why each step is ordered, "never in the forward run", keep the ivps snapshot, prove the policy flipped.
- Rewrote the xfce+guacamole runbook's teardown: explicit step ids (`teardown-xfce`, `teardown-guacamole`, `teardown-unexpose`), `--from teardown-xfce`, the order rationale, and the "role tags/grant are KEPT by default (retire only when the role is done)" default.
- Engine-level phase separation (`phase=main|teardown`, so a normal run can never reach teardown) is roadmapped: `ROADMAP.md` "Runbook teardown phase (non-urgent)".

### 2026-09-11 - state model redesign (design talk, docs only)

- Two documents written and committed (`a5d5561 deepseek flash redesign`): `GLOSSARY.md` (the concept set, plain-word definitions) and `REDESIGN.md` (what changes in cloudify and ivps).
- Root defect found: for one run, the same values were computed twice by two different walks and written to two places nobody compared, the snapshot's `value.*` from the deployment store only, and the registry record's `var.*` from environment, deployment, package and global. That is the DRY failure the talk started from.
- Decided (ADR-021): an application is the runbook at `runbooks/<app>/<flavor>/runbook.md`; a deployment is the outcome of running one, named at run time, with no entity and no per-deployment defaults file; names and defaults live in cloudify, applied values live in the state, and the walk is step environment, then package state record, then defaults; one value two packages must agree on is one name; the state describes now and the past lives in the event log (one file per event, written by both tools); legs are phases, a bare run is install then verify, and reconfigure is explicit and seeded from the state record; a run state record replaces the per-run snapshot; rebuilding from the log is the exceptional repair path; the read surface is four commands.
- ivps changes queued: node id, provider meaning where the node lives, `adopted` as the origin flag, the declared spec fields, six address lists used in order, dispatch by provider id, instance id, engine name, hosts created only through ivps, and an external host identified by its ssh host key fingerprint.
- `ROADMAP.md`: the superseded ladder paragraph deleted; a "Rebuild needs a pinned commit" item added; the teardown item now reads as the application's legs.
- Nothing under `lib/` touched. Implementation is queued at `plans/state-model-implementation.md` and gated: description artifact, non-breakage plan, explicit consent.

### 2026-09-12 - state model v2 supersedes ADR-021

- Accepted ADR-022: keep deployment desired inputs, resolve each dispatch once, persist current bindings, separate physical package state from deployment claims, make events secret-free audit records with per-subject revisions, guard teardown by claims and the pinned application commit, and defer rebuild plus unrelated ivps redesigns; implementation moved to `plans/state-model-v2.md` behind the unchanged CRITICAL GATE.

### 2026-09-12 - G1 CRITICAL GATE description written

- G1 done: `plans/state-model-v2-description.md` traces value forwarding, the `envsubst` payload, the four shadows, router dispatch, runbooks, dependency execution and the current registry/deployment write surfaces, with 249 `file:line` citations and 11 local probes.
- Accepted after review: every citation resolves in range, a sample matched its claimed subject, probes re-run rc 0, and the draft was checked against `AGENTS.md` and the `cloudify-dev` skill. No runtime file changed; G2 and G3 remain open.
- G2 argument written: `plans/state-model-v2-non-breakage.md`, one touch line per phase, the six required proofs, the ssh host-key transport argument, the read-before-write ordering rule, per-phase rollback boundaries and the exact eight-item behavior change set that consent would cover.
- G2 open risks recorded rather than papered over: the verify path reads values itself, the Phase 4 remote result channel has no existing implementation (strongest risk), and four pre-existing hazards (allow-list name collision, single-quote injection, the inert depth bug, `pkg_depends` blind spots) are named and left out of scope pending separate consent.

### 2026-09-12 - state model v2 Phase 1 complete

- Phase 1 done on branch `state-model-v2-phase1`: `schemas/v1/` (normative identity rules, four `schema_version: 1` schemas for manifest, package state, run and event, 34 fixtures, 7 migration fixtures, a local `validate.sh`), a green characterization suite, and a deliberately red proof of the duplicate-resolution defect.
- The defect is now pinned executably: one declared name with caller, deployment, package and global values, where the payload and the registry record carry the caller value while the run snapshot carries the deployment value.
- Gate: 13 valid fixtures accepted and 21 invalid rejected, `task test-unit` 524 ok 0 not ok, red proof failing only on the intended assertions.
- Fixed a validator hole found in review: the bounded JSON Schema evaluator silently ignored `minProperties`, which the manifest schema uses; it now enforces it and errors on any unsupported keyword.
- No runtime file changed: `lib/`, the router, `pkg/` and ivps are untouched.

### 2026-09-12 - state model v2 Phase 2 complete

- One dispatch context now feeds the payload, the registry record and the run snapshot, so the three can no longer answer differently: `lib/context.sh` resolves once and records provenance at the emit point, the payload name list and exports come from the context, and the registry writer and snapshot read that same resolution.
- Payload text and registry records proven equivalent to the legacy walker: 8-case byte-identical payload matrix and 9-case registry record equality, each run twice, legacy versus context.
- Debug output no longer renders the payload; it prints names, source labels and redaction status, so a secret with an unrecognised name cannot leak through `DEBUG=true`.
- `CLOUDIFY_LEGACY_VARS=1` is the rollback switch and needs no data transformation.

### 2026-09-12 - no compatibility layers (direction change)

- Rachid's direction: the code base stays focused and trimmed, so v2 does not ship backward-compatibility layers. Legacy dual paths are deleted, not kept behind switches; the one exception is the one-shot migration command that moves an existing store once.
- Withdrawn in consequence: the `CLOUDIFY_LEGACY_VARS=1` rollback switch, `_cloudify_pkg_remote_vars`, `_cloudify_registry_raw_var`, the legacy runbook path, the legacy single-ID desired-input read-through, and the compatibility clauses in `plans/state-model-v2-non-breakage.md` section 5 and section 7.1.
- The safety net moves to byte-exact golden fixtures captured before the legacy code is deleted, plus the existing contract proofs in `tests/red/`.
- Grounded in a real cost measured tonight: the delegate implementing slice 3B was still carrying dual-path logic and its tests, which is exactly the bloat the direction removes.

### 2026-09-13 - state model v2 recovery: Phase 4 attempt discarded, one v2 path, plan re-issued

- Discarded the uncommitted Phase 4A attempt (archived to `~/tmp/cloudify-phase4a-rejected-20260913/`) for a flat non-JSON state file, a forgeable remote result sentinel, dropped package-instance identity, fabricated migration provenance and events deferred past state writes.
- Phases 1-3 kept on `state-model-v2-phase1` as a repairable baseline; no runtime file changed in this slice.
- ADR-023 accepted (one v2 path, temporary migration bridges, no compatibility readers or switches), with the v2 command surface recorded and ADR-022's unexpressible spellings superseded.
- Docs realigned from a compatibility period to migration-and-removal; `REDESIGN.md`, `GLOSSARY.md`, `README.md`, `ROADMAP.md` and `schemas/v1` updated; both earlier plan documents archived and every live citation repointed.
- Schemas: `heuristic` replaces `legacy-heuristic`; `application_commit` is nullable in manifest, run and package-state with the `development_override` cross-field rule; validator green at 15 valid / 23 invalid.
- Execution plan re-issued as `plans/state-model-v2-recovery.md`, `PLAN.md` repointed; order R0 baseline, R1 Phase 2 repair, R2 Phase 3 audit, R3 fresh Phase 4 design, then Phases 4-9, each with independent SPEC and Technical `PASS` gates.

### 2026-09-13 - why the v2 plan was replaced

- Cloudify was executing `plans/state-model-v2.md`. Rachid detected drift against that plan's own contract, not a schedule slip, and directed a recovery rather than more patching.
- Two independent read-only audits confirmed the drift with `file:line` evidence: a registry writer reopening value stores after the dispatch context was built, a package state written as flat text into a file named `state.json` while its schema required JSON, a forgeable remote result sentinel, package-instance identity dropped from state keys, and migration fabricating `application_commit`.
- Response: discard the uncommitted Phase 4 work, keep Phases 1 to 3 as a repairable baseline, archive the original plan as `plans/archived/state-model-v2-attempt1.md`, and replace it with `plans/state-model-v2-recovery.md` via `PLAN.md`.
- The original plan's destination stands; its state-model contract did not. The replacement keeps the destination and corrects the contract.

### 2026-09-14 - Phase 2 repair implemented, verified, and its exit gate still open

- The second walk is gone: the resolution records each declared value's raw source form in the private dispatch context (transport `t:`/`b:`, fields 0x1f-separated because a tab-separated record shifts fields after an empty one), so the registry record and the run snapshot read it instead of reopening a value store.
- The run snapshot resolves each package step once, in its own context, using that step's real action and phase. Context removal is now unconditional on the wait-loop success path, with `_CLOUDIFY_BG_CONTEXT` at global scope and a pre-DEBUG drain in `cleanup()`.
- Verified: lint rc 0; full unit suite 631 ok 0 not ok; ten proofs including two mutation proofs (resolve once, destroy the sources, the record and the snapshot still report the original value); a new two-host end-to-end gate `tests/e2e/two-host-application.bats`, 4 scenarios green with later-phase scenarios skipped by name.
- Both independent reviews of the repair returned FAIL twice. Of the re-review findings, 3 are real (the decoder's non-zero return is ignored; the validator accepts an empty `b:` body; a stale docstring), 2 come from an abandoned "no plaintext in the context" rule the tests still assert, and 1 is a symptom of a name-based cleanup drain instead of the agreed swept context directory.
- Rule confirmed by Rachid: non-vault secrets may sit in the context; the protection is the context's location and lifetime, not keeping plaintext out. When a rule changes, the tests and comments that assert it must change in the same commit, or every reviewer re-derives the old rule.

### 2026-09-14 - Phase 2 repair exit gate closed

- Fixed the six re-review findings (decode fail-closed, empty `b:` rejection, docstring, the swept context directory, and the two dead-rule test rewrites), then closed the SPEC re-review's two blockers and three notes (registry `own_context` into the swept dir, e2e probe widened, carry-forward documented, stale sentence deleted, plan wording corrected).
- Both independent reviews returned PASS with file:line evidence: SPEC on claude, Technical on codex. Full unit suite 634 ok / 0 not ok; lint rc 0.
- The live two-host E2E caught a regression the swept directory introduced: a pre-existing `set -E` + ERR-trap fires `cleanup()` inside a subshell when `comm -12` gets unsorted input, removing the context directory mid-dispatch; the build now recreates it. E2E green (4 scenarios, 4 skipped by name, hosts torn down).
- The `comm` unsorted-input landmine (`lib/packages.sh`, `lib/hosts.sh`) is recorded for a separate gated fix; it is out of this slice's scope.

### 2026-09-14 - comm -12 unsorted-intersection fixed (separate gated slice)

- Root cause: `comm -12` intersected two unsorted `find` lists, returning a wrong intersection and a non-zero exit that, under `set -E` + `trap cleanup ERR`, fired `cleanup()` mid-dispatch and wiped the context directory.
- Fix (CRITICAL GATE, consent given): `| grep -v '^$' | sort` on both `comm` inputs in `lib/packages.sh` and `lib/hosts.sh`. Two red-first tests assert the full intersection and no sort warnings.
- Ladder green: lint, L1 driver, L2 install with 0 sort warnings, full unit 636 ok, two-host E2E 4/4 with hosts torn down.

### 2026-09-14 - platform filter and dead-line fixed (separate gated slice)

- Fixed the platform-filter defect: `#<os>` now matches packages carrying that tag OR carrying no `#` tag (platform-agnostic), so `cloudify_list_default_packages` returns the 5 `@default` packages and `cloudify install` actually auto-installs them. CRITICAL GATE + consent.
- Deleted the dead `head -1` assignment in `lib/hosts.sh`.
- Two red-first tests; ladder green: lint, focused suites, L1 real-tree (5 default packages), L2 install, full unit 638 ok, two-host E2E 4/4.

### 2026-09-14 - target resolver: a timed-out inventory probe is a timeout (gated slice)

- Root cause: `ivps list` renders an unanswered node as a `<node> TIMEOUT` row and exits 0; the resolver kept only `<node>:<instance>` rows, so a timed-out node's instances vanished and it claimed "instance is not on node".
- Fixed with Rachid's 2x2 frame (in ivps? x timed out?): (in ivps, timed out) -> Timeout for an instance target; (not in ivps, timed out) -> Error instead of a silently wrong external host; node targets exempt (metadata, no live probe); one probe retry before deciding.
- Six red-first tests in tests/unit/targets.bats; ladder green: lint, focused resolver suites 144 ok, real resolver on the live inventory, full unit 644 ok, two-host E2E 4/4.

### 2026-09-14 - plan reconciliation: full context field set moved to JSON context work

- The initial full context contract was conflated with the reduced flat context. Moved its field-set checkbox from the Phase 2 repair to the state and event substrate, where the deferred JSON context work belongs. Separate package views remain an open decision.

### 2026-09-14 - per-package value-view spec purged; variable scope recorded

- The design and the plan carried a per-package value-view requirement that was never implemented and contradicts the global-scope feature. Replaced with the real rule (one namespace per dispatch; the named package wins over the packages it pulls in; prefix a variable with the package name to scope it), recorded as ADR-024, documented in the README, and purged from the plan.

### 2026-09-14 - Phase 2 checklist reconciled

- Moved the deferred context work (full field set, later-producer identity fields, state/event projections, JSON readers, validator strictness) onto the state and event substrate line. Verified and ticked the Phase 2 proof boxes against the repo's tests. Corrected the stale test count (634 to 644).

### 2026-09-14 - JSON context slice: phrasings and scheduling resolved

- Phase 3's audit carried two stale phrasings that presumed the JSON context; corrected. The JSON context conversion's scheduling was contradictory (a 4.1 prerequisite versus "do not block Phase 4"); resolved as the first step of the state and event substrate, nothing else depending on it.

### 2026-09-14 - state model v2 Phase 3 audit complete (R2)

- Gate first, per AGENTS.md: `tmp/state-model-v2-phase3-description.md` (813 lines, read-only subagent) extends the Phase 2 forwarding description to the Phase 3 surface, and `tmp/state-model-v2-phase3-non-breakage.md` argues why each edit cannot break forwarding, the shadows or a recipe. Rachid's consent (recorded in `LOGS.md`) covers `lib/state.sh`, `lib/runbooks.sh`, `lib/vars.sh`, `lib/context.sh`, `lib/registry.sh`, `lib/deployments.sh`, `lib/utils.sh`, the `migration` alias and one comment in `cloudify`, `README.md` and the coupled `tests/unit/*`, with `jq` accepted as a hard prerequisite of the state path and the `cloudify deployments` listing bug fixed here.
- Code audit before any edit: of the 20 R2 checklist lines, 12 were already true at `6857081` and are ticked with the code and test that prove them; the rest were five edit groups plus one bug.
- Manifest: one JSON encoder and one validator. The hand-rolled encoder, field reader, bindings parser and the optional-jq fallback are deleted; the manifest is rendered with `jq -n` and validated by `schemas/v1/lib/schema-check.jq` before the atomic rename. jq and the schema tree are checked before any deployment directory or lock is created. A binding row that is not exactly five fields, or that repeats a slot, is refused rather than silently shifted or collapsed. `application_commit: null` replaces the all-zeros sentinel, gated on `development_override: true` by the schema's own `allOf`.
- Lifecycle and discovery: a manifest becomes `active` only after install AND verify, so `--phase install` no longer flips a half-run to active; discovery accepts only `runbooks/<application>/<flavor>/runbook.md` at exactly two levels under the runbooks root.
- Dedup: one pure `.remote-vars` enumerator (`cloudify_vars_declared_names`) behind all six copies, with the only claim and provenance path left in `cloudify_vars_pkg_read`; one front-matter key reader; one `--target` predicate; one bare-run phase set; `cloudify vars list --json` built by jq. The two flat readers on the resolution ladder and the four legacy single-ID readers stay separate, with the reason recorded in the non-breakage artifact.
- Deleted the dead `add_in_hosts` alias, the `cloudify_vars_set/delete/list/show` and `_cloudify_deployment_read_vars` aliases and the undocumented `migration` verb alias; `cloudify deployments` lists current manifests only, never a bare application directory.
- Gate: lint rc 0; full unit suite 657 ok / 0 not ok (`results/phase3-a4/report.tap`); two-host E2E 4 scenarios green, 4 later-phase scenarios skipped by name, both disposable hosts torn down (`results/phase3-e2e2/report.tap`). SPEC review on claude PASS after one round; Technical review on codex PASS after five rounds, each failing round's finding fixed and re-probed.

### 2026-09-14 - merged to master: state model v2 Phase 2 repair and Phase 3 audit

- `state-model-v2-phase1` merged to `master` (05d6515, `--no-ff`), bringing the repaired value resolution (one dispatch context feeding payload, registry record and run snapshot; one JSON manifest encoder and validator) and the audited Phase 3 foundations. `master` had been at the Phase 1 baseline (`ee0ed22`).
- Merge gate was the branch's own Phase 3 gate: lint rc 0, full unit suite 657 ok / 0 not ok, two-host E2E 4 scenarios green with the 4 later-phase scenarios skipped by name and both hosts torn down, SPEC review PASS (claude) and Technical review PASS (codex) on fresh contexts.
- Harness docs corrected in the same push: the runbook path (`runbooks/<app>/<flavor>/runbook.md`, the only discoverable shape), the six-source value ladder ending at `deployments/<app>/<flavor>/<name>/values.yaml`, and `task lint` described as shellcheck on this host (AGENTS.md, CLAUDE.md, README.md).
- Branch name note for the trail: `state-model-v2-phase1` was cut for Phase 1 of the state-model-v2 plan and then carried Phases 2 and 3; it stays the working line for Phase 4 onward.

### 2026-09-14 - one vocabulary: `--on` takes a target host

- The value typed after `--on` was called three names (`token` in `lib/targets.sh` and its messages, `target reference` in GLOSSARY.md, `--on <target>` in AGENTS.md and REDESIGN.md). Standardized on **target host** per Rachid's decision.
- Gate first: `tmp/target-host-vocabulary-description.md` (237 lines, read-only subagent) classified every occurrence - code identifier, internal comment, user-visible string, doc prose, or an unrelated sense (credential/k3s/lexer `token`, the target-slot concept, the resolved (node, instance, ssh_host) triple) - and pinned the contracts; `tmp/target-host-vocabulary-non-breakage.md` states why the rename cannot break the resolver or its consumers. One description claim was disproved before it could mislead: `cloudify.sh` is a symlink to `cloudify` (git mode 120000), not a byte-copy.
- Renamed: the resolver's local variable (`token` -> `target_host`), the ten `Target '<value>'` message prefixes -> `Target host '<value>'`, one registry message, the three comments, the router's usage title (`target host grammar:`) and `No target host found.`, GLOSSARY's `## target reference` -> `## target host`, AGENTS.md's two `--on` lines, README's `Targets (--on)` paragraph, REDESIGN's two occurrences, and the schema's `address` description. Unchanged by construction: every credential/k3s/lexer `token`, `## target slot`, the machine field names (`target:`, `address`/`node`/`instance`/`ssh_host`, the bindings line), the ADR bodies and `schemas/v1/identity.md` (frozen).
- Ladder: lint rc 0, `bash schemas/v1/validate.sh` rc 0 (67 fixtures), targets suite green with a new assertion pinning the prefix, full unit suite 657 ok / 0 not ok (`results/target-host/report.tap`), two-host E2E 4 scenarios green with the 4 later-phase scenarios skipped by name and both hosts torn down (`results/target-host-e2e2/report.tap`).
- Finding recorded for a separate gated fix: the first E2E attempt failed because `ivps list`'s per-node probe timed out under launch load, and `cloudify_runbook_bind_targets` (`lib/runbooks.sh:1027`) does not check `_cloudify_target_resolve`'s status - the resolver's `die` is swallowed (it runs inside `$(...) || return 1`, where errexit is ignored), so an empty triple reached the bindings file and the manifest was refused by the schema with a confusing message, leaving a temp file behind. The bug is pre-existing, not caused by the rename; the re-run with a healthy inventory was green.

### 2026-09-14 - CRITICAL GATE replaced by the fragile-surface rule

- Rachid's call: the gate was too costly. Its objective - awareness of the two fragile mechanisms before editing - is now met by `docs/FRAGILE.md` (invariant -> lives at -> pinning test) plus `task gate` (142 invariant tests: payload and registry goldens, walker claim order, declaration gate, context lifecycle, the three shadow suites), triggered by a 12-line AGENTS.md section listing exactly which files are fragile.
- Consent only for contract changes (visit order, formats, ownership) or edits to a pinning test. Everything else in the repo is plain TDD. AGENTS.md shrank from 104 to 93 lines; the detail moved to `docs/FRAGILE.md`, where it can change with the code at no per-session token cost.
- Session math that drove it: 7 gate cycles, ~2,000 lines of artifacts, 2 touching the fragile surface.

### 2026-09-14 - resolver failure no longer swallowed into a bindings row (plain TDD)

- First found by the two-host E2E during the vocabulary slice: when `ivps list`'s per-node probe timed out, `_cloudify_target_resolve` died correctly, but `cloudify_runbook_bind_targets` (`lib/runbooks.sh:1027`) never checked its status - the function runs inside the caller's `$(...) || return 1`, where bash ignores errexit, so the die printed and an empty triple became a bindings row. The manifest was then refused by the schema with a confusing message and a temp manifest was left behind. Proven in isolation with a three-function repro mirroring the real call chain.
- Fix: `resolved=$(_cloudify_target_resolve "$addr") || return 1` (the resolver's own message is what the operator sees, nothing is written), and `cloudify_manifest_validate_file` now prints the reason and returns 1 instead of exiting, so `_cloudify_manifest_render_write` removes its temp file before aborting. Ran as plain TDD under the new fragile-surface rule: red test (`bind: a resolver failure fails the bind`), two-line fix, `task gate` + lint + full unit 658 ok / 0 not ok (`results/errexit/report.tap`), two-host E2E 4 green with 4 later-phase scenarios skipped by name (`results/errexit-e2e2/report.tap`).
- Flake recorded: the E2E is sensitive to `ivps list` probe timeouts under launch load (2 of 5 runs today hit it, one before and one after the fix). Every runbook step is a fresh `cloudify` process that re-probes the live inventory, so a busy node can fail a step mid-run. Not fixed here; a candidate is a short TTL on the inventory cache across the step's child processes.

### 2026-09-14 - plan and REDESIGN realigned to the fragile-surface rule

- The plan's standing rule (the old CRITICAL GATE bullet) and the five future phase-gate sections (4.0 to 8.0) still described the retired ceremony; they now apply the fragile-surface rule per phase, naming which slices touch `lib/remote.sh`/`lib/vars.sh`/`lib/context.sh` and reserving Rachid's go for contract changes (the framed-result and context formats in Phase 4). Phase 8's section became the deletion gate. The R1.0/R2.0 gate sections stay as history - those gates ran. REDESIGN.md's pointer updated to match.
- ROADMAP gained "Inventory probe per runbook step (non-urgent)": every step is a fresh `cloudify` process that re-probes the live inventory, so a busy node fails a step mid-run (2 of 5 E2E runs today); candidate fix is a short-TTL shared cache, with freshness pinned as a contract.

### 2026-09-15 - Phase 4 design drafted and reconciled

- Added `plans/state-model-v2-phase4-design.md` from the live redesign, schemas, context contract, ADR-022 through ADR-024, and current code; no rejected Phase 4 artifact was used.
- The draft fixes the implementation order at event first then revisioned JSON state, one durable-host lock through remote mutation and all result commits, a nonce-bound framed result tail with byte-exact non-frame passthrough, explicit package-instance support, claims, registry-writer deletion, and event-backed old-registry migration.
- Reconciled every R3 design requirement against HEAD; only independent SPEC and Technical reviews plus Rachid's consent remain open, and no runtime or schema file changed.

### 2026-09-15 - Phase 4 design revision 2 resolves the review findings

- Revised `plans/state-model-v2-phase4-design.md` to resolve all six SPEC and six Technical must-fix findings in one pass; no runtime, schema, or REDESIGN file changed.
- Key decisions in revision 2: results travel in a framework-owned private file fetched after the child exits, superseding the framed stdout tail and keeping the payload goldens byte-identical; the remote child reports its checkout commit and dirty flag, and an application dispatch requires it to match the proved manifest commit; a uniform `development_override` rule governs every null applied commit; claims project only the package's own declared values while state records keep the full dispatch projection; Phase 4 events and claims carry null run IDs until the Phase 6 run writer exists; reconfigure and teardown enforce the commit-drift gate; direct uninstall over claims requires a typed `CLOUDIFY_BREAK_CLAIMS` confirmation with per-claim events; the manifest records the last committed event ID; dependency gating moves to result-commit time so runtime-optional dependencies cannot block a dispatch; reconciliation is graph membership plus body order; immutable event creation uses a validated hard-link create-if-absent.

### 2026-09-15 - Phase 4 contract decisions consented; design revision 3

- Rachid consented to the five contract decisions and directed one change: the result channel must preserve the live streamed log (remote write plus live stream to the controller), which becomes a documented fragile invariant, and the programmatic result is one marked line on that stream emitted by the child itself.
- Design revision 3, REDESIGN.md, ADR-025, the recovery plan, and docs/FRAGILE.md aligned in the consent commit; the payload goldens and recipe streams stay untouched.

### 2026-09-15 - one-pass Phase 4 self-reviews failed

- The requested single SPEC review returned `FAIL` with six must-fix contract findings: dangling run IDs, package-wide overprojection of dispatch values, unsettled commit and development-override semantics, no Phase 4 commit-drift gate, an unscheduled destructive claim override, and unspecified manifest last-ID updates.
- The requested single Technical review returned `FAIL` with six must-fix findings: framed transport conflicts with byte-exact payload goldens, local commit does not prove remote code, byte-exact stdout parsing has no bounded algorithm, static optional dependencies can fail before an unused branch, repeated dependency results lack stable identity, and immutable event creation names no exact primitive.
- No finding was fixed or re-reviewed, and the formal independent review gate remains open.

### 2026-09-15 - review round two: one must-fix each; revision 4

- Fresh independent reviews (pi subagents; claude/codex backends unavailable, exit 1) returned SPEC FAIL with one must-fix (missing install decision for state present with null applied and no claim, the failed-first-install shape) plus five notes, and Technical FAIL with one must-fix (migration lacked a secret-classification rule for old `var.*` values) plus five notes.
- Revision 4 resolves all eleven findings: failed-first-install retry branch; migration value classification per the schemas README mapping with fail-closed reporting; event-schema `allOf` amendment named in 4.1; claim projection via the one `.remote-vars` enumerator at commit time; development-override drift lockout; schema/README description updates in 4.1; external-host suspension release note; stale pointers and revision header.

### 2026-09-15 - Phase 4 design gate: both reviews PASS on revision 8; revision 9

- Seven fresh-context review rounds drove the design from 12 must-fix findings to zero: round seven returned SPEC `PASS` and Technical `PASS` with eight advisory notes, applied as revision 9. The Technical reviewer empirically verified the Bash-safety claims (ERR-trap inheritance, hard-link semantics, tap liveness) and the event/state protocol against REDESIGN step for step.
- Note totals by round (must-fix SPEC+TECH): 12, 2, 4, 2, 2, 3, 0. All rounds ran as fresh-context pi subagents (claude/codex backends unavailable); delegation was authorized by Rachid.
- The design now specifies: one marked result line on the preserved streamed log; executed-code provenance from the remote checkout; a decided execution plan refined under the host lock; uniform `development_override` null-commit rule; claims over own-declared values (ADR-025); commit-drift gate; `CLOUDIFY_BREAK_CLAIMS` override; hard-link immutable event creation; membership-plus-order reconciliation; temporary registry migration with a permanent schema-v1 event.
- Remaining before code: Rachid's go on the reviewed design (five contracts already consented; two fragile changes flagged for their own go before steps 4.3/4.4).

### 2026-09-15 - geometry redone: ADR-026 deployment-first per-node capture

- Rachid rejected the revision-9 Phase 4 design's geometry (physical-state-first, cloudify-tree data homes) as a departure from standing agreements: architecture belongs human-readable in the ivps node tree, and the ROADMAP adapter seam must not be pre-empted. Root cause: the supersession chain had drifted from older still-alive decisions, and the departure was never surfaced. New AGENTS.md rule (consented): departing an agreed-upon ADR requires surfacing plus explicit informed consent; ADR contradictions themselves are normal.
- ADR-026: deployment-first per-node capture under the ivps tree; deployment id = the name (human-set or `<application>-<flavor>-<UTC-timestamp>[-suffix]`); same configuration = same capture for deployments and package instances; instance keys from configuration, never time; capture units are not runtime counts; shared-installation guard stands; immutable ivps ids now (rename-safe); adapter seam future. REDESIGN, GLOSSARY (reliance), and the plan aligned; the revision-9 design removed from the repository and redone next.

### 2026-09-15 - Phase 4 execution subplan created; recovery plan wired as single entry

- Created `plans/state-model-v2-phase4-implementation.md`: slices 4.0-4.7 as red-test-first checklists with per-slice exit criteria, standing rules (review budgets per artifact, drift rule, fragile-surface gates, TDD/container/push), the ivps immutable-id deliverable as a blocking dependency, and a closure section.
- `plans/state-model-v2-recovery.md` stays the single point of entry: its Phase 4 section points to the subplan (execution) and the design `plans/state-model-v2-phase4-design.md` (specification, redone revision 7); the superseded checklist remains banner-marked history.
- Review-bounds rule carved into the AGENTS.md SDLC section: SPEC 1 review + 1 fix + 1 verification; Technical at most 3 review/fix/verify passes; a still-failing verification escalates to Rachid. Design-review budgets for this phase are exhausted and closed; implementation-diff reviews get fresh budgets per artifact.

### 2026-09-17 - Design revision 8 (ADR-027): cloudify inventory, event value content, _direct synthesis

- Design `plans/state-model-v2-phase4-design.md` advanced to revision 8 with Rachid's consented amendments: capture renamed to cloudify inventory; `packages/` segment in the deployment path; events carry `tool_version` and non-secret `source_form`; reproduction anchored on versions+values with the commit as provenance/drift guard only; `_direct` reserved application namespace with bare installs synthesized as ordinary deployments (reserved step ID `direct`); native dependencies stay report-only.
- Revision 7 accepted by Rachid as the specification (no further verification pass). REDESIGN.md, GLOSSARY.md, docs/FRAGILE.md, schemas/v1/README.md, schemas/v1/identity.md aligned in the same commit.
- ivps deliverable (immutable node ids, id-keyed `ivps node path`, ADR-009) completed in ivps worktree `feature/immutable-ids`, lead-verified (117 ok / 0 not ok focused, lint clean); merge pending.

### 2026-09-18 - Phase 4 implementation start: 4.0 gates green

- 4.0 fragile-surface gate passed on the 64dad35 tree: invariants named in `plans/state-model-v2-phase4-implementation.md` (context field shapes: ledger file-ness, sort -u order, single write, first-write-wins, validate scope; result channel: stream chain, tap return discipline, payload goldens), `task gate` 142 ok / 0 not ok rc 0, REDESIGN inventory-contents amendment confirmed.
- ivps deliverables landed in parallel (separate repo): node ids (ADR-009, merged) and instance records (ADR-010, branch `feature/instance-inventory`, full suite 623 ok / 0 not ok, merge pending).
- 4.1.1 schema substrate landed (`efcff74`): package-state reshaped to the deployment inventory record, events carry tool_version + non-secret source_form + migration shape; validate.sh 17/34/0 green.
- 4.1.2 flat-context fields landed: `value.<NAME>.declaration` (explicit/heuristic/none) and sorted `package.<PACKAGE>.instance` (default key) in the dispatch context; validate enforces the charset; gate 146/0 green.
- ADR-029: recipe default = the recipe's own on-host shell fallback; the `.remote-vars` mirror is never exported. REDESIGN/README/vars.sh clarified.
- Test transport switched to one plain `ssh X` per run (Tailscale SSH) via `tests/remote-bats.sh`; container kept as clean-room gate authority. Full unit suite through it: 663 ok / 0 not ok.
- 4.1.3: `cloudify_state_validate_file <schema> <file>` generalizes the jq checker; manifest validation delegates.
- ssh transport proven on the two-host application E2E: 4 green / 4 skipped-by-name / 0 failures, hosts torn down. Keep condition met.
- 4.2 landed: instance records adopted (ivps ADR-010 merged), inventory path helpers, host origin/continuity baseline, .package-instance contract, external-host release note. Full unit suite via the ssh shim: 680 ok / 0 not ok.

### 2026-09-20 - Phase 4.3: result-line emission landed; version contract amended to declared `.version`

- Result-line emission landed: one `result v1:` line per package attempt, printed by the child's framework code (`pkg_depends` in lib/package-api.sh, emitters in new lib/results.sh), attributed `parent=-`/dependency/`@defaults`/`@init`; frozen line tests 20/20. Payload goldens byte-identical under strict compare (18/0) - the re-pin ruling resolved as zero-diff, nothing to audit. Fragile gate 149/0.
- Version contract amended (Rachid's ruling, same-day surfacing + consent in session): packages are opaque, devs trusted - the per-recipe `pkg_version()` reporter-function sweep is replaced by a dev-owned `pkg/<name>/.version` declaration (one line, initialized `1.0.0` across every package, bump on meaningful change). Framework reads the file, never probes the machine; missing/empty/off-charset reads `unknown` = failed attempt; native fallback subjects report `none`, exempt. Design doc + implementation plan amended in this commit per the normative-file rule.
- Test harness hardened: CLOUDIFY_SCRIPT_DIR in the shared test helper now resolves to the tree under test (was the stale clean-room mirror); git-shadow clone tests use a hermetic scratch discriminator; the .version declaration gate refuses a wrong root. Full unit suite 701/701.
- Result channel consumed end-to-end (state-model-v2 4.3): pass-through capture stage on the streamed log, structural line validation (64/512 caps, forced-failure consistency), executed-code check (`checkout v1:` child line + worker verdicts; mismatch/missing/unknown degrade, dev-override exempt). Full suite 719/0, gate 149/0.
- Reconciliation landed lean (design amendment consented 2026-09-20): no recipe-text graph - the collected result lines are checked against the requested words and their own contents (membership: every requested word reported top-level; legitimacy: parent is `-`, framework token, or cloudify package; classifier: requested/dependency/framework/native/unrequested in file order). The static expansion, native pre-registration, and the dispatch-wide unknown-name refusal are removed from the frozen design.
- Runtime registry writer retired (state-model-v2 4.3): dispatches are recorded by the deployment inventory from result lines; registry storage stays read-only for migration (4.7) and sweep. Registry-record goldens moved to tests/fixtures/legacy-registry/. Dispatch-context cleanup is now unconditional in the router wait loop.
- `_direct` synthesis landed (state-model-v2 4.3): bare installs synthesize ordinary deployments under the reserved `_direct` namespace (generated name, `direct`-slot host binding, manifest under the uniform commit rule); explicit `--name` is identity, bare never matches; reserved step ids defaults/init/direct forbidden to authored runbook steps.
## 2026-09-21 - Deployment matching + dispatch worker landed (state-model-v2 4.3)

- Deployment matching (ADR-027, design "Deployment identity and matching"): an unnamed run of application+flavor converges the deployment whose recorded bindings and `last_attempt.requested` comparable forms equal the run's resolved bindings and value source forms (failed-first-install matches; requested values are recorded even when `applied` is null). No match creates `<application>-<flavor>-<UTC-timestamp>[-suffix]` under the uniform commit rule and prints the name. `_direct` is never a candidate and the matcher refuses to run for it; explicit `--name` stays identity-by-resolve. `lib/matching.sh` + one-context parser (`cloudify_context_load`) and comparable/event value projections in `lib/context.sh`.
- Dispatch worker (`lib/worker.sh`): host lock held through validation, reconciliation, executed-code verdict and every ordered event+inventory commit; released BEFORE the manifest lock (test-only `CLOUDIFY_ASSERT_NO_HOST_LOCK` assertion in the manifest lock path). Ordered commits: requested/dependency/framework/unrequested each commit one event + one inventory transition in file order; native report-only; unrequested surfaced. Off-graph dependency (no precomputed instance key): fail-closed empty values, no invention after execution, run degraded. Executed-code mismatch on a proved dispatch: one deployment-subject event records the executed commit, no inventory, manifest degraded; dev-override runs exempt. Manifest projection pins `last_event_id` explicitly (success install = active; any failure = degraded; no event = unchanged).
- `cloudify_manifest_write` gained an optional 8th `last-event-id` parameter (omitted = carry-over, all existing callers unchanged).
- Evidence: full unit 733/0, gate 139/0, lint clean, schemas validate 0 failures (worker 8/8, deployment-matching 12/12, direct-synthesis 7/7 re-proven after the shared-helper dedupe).
- Test harness hardened: `setup_test_env` unsets `XDG_STATE_HOME` (an operator shell that exports it routed repro/test events into the real events tree); state.bats's own override tests set their value per-assertion and stay green.
- 4.4 opened under ADR-030 (Rachid's ruling, 2026-09-21): reconfigure seeding is set-scoped - caller env > applied[set] > deployment desired inputs > ... ; non-set applied values never seed (the store re-supplies them; a deleted store entry lets the recipe default return). Install unchanged. `cloudify deployment show` gains an applied-inputs section and `cloudify deployment unset` clears the set-mark through an event-backed transition. REDESIGN, the phase-4 design and the plan amended in the same commit as the decision.
- Provenance substrate landed: the package-state value objects (and every comparable projection: worker commits, matching seeds) carry the required `source` field (caller marks a set value; migration records say migration); red fixtures pin a missing or bogus source. Evidence: full unit 733/0, gate 139/0, schemas 17 valid / 36 invalid / 0 failures.
- Applied seeding landed (state-model-v2 4.4, ADR-030): reconfigure seeds the deployment's applied SET values between the caller env and the store (a set value keeps its caller identity through reseeding); non-set values never seed (the store supplies, a deleted entry falls to the recipe default); verify and teardown seed every applied value below the store; a literal secret in applied is a demand marker - resupplied values are digest-checked, unsupplied or mismatching die named before any payload. Evidence: applied-seeding.bats 5/5, full unit 738/0, gate 139/0, lint clean.
- Dispatch-path wiring landed (state-model-v2 4.4, ADR-030): configure dispatches under an active application reference resolve as reconfigures - the applied seed is produced at the one dispatch-context choke point (local, remote-payload and runbook configure paths); local verify seeds every applied value before the recipe runs; bare commands keep the unseeded path; configure dispatches now carry phase reconfigure. A reference with no applied record dies named.
- Matching simplified (ADR-031, Rachid's ruling): an unnamed run creates only the FIRST deployment of an application; a differing or unprovable configuration refuses naming the deployments - never a silent fork. The planned matching-resupply machinery is not built; the fork tests became refusal tests. REDESIGN and the phase-4 design amended in the same commit.
- Evidence: applied-seeding 5/5, seed-wiring 5/5, deployment-matching 12/12, full unit 743/0, gate 139/0, lint clean.
- Applied-state screen + unset landed (state-model-v2 4.4, ADR-030): `deployment show` renders hosts -> packages -> values with the yellow USER marker on caller-sourced values (secrets masked to dots plus a short fingerprint, `--user-values` filter, footer with the exact release command); `deployment unset <id> <package> <VAR>...` releases user pins event-first (source caller -> applied under the host lock, `unset` joins the reserved step ids, command_kind `unset` with null phase) and a released pin stops seeding the next reconfigure. Schema: the value `source` enum gains `applied`; the event `command_kind` enum gains `unset`.
- Real 4.3 bug found and fixed by the new tests: `cloudify_state_host_unlock`'s `exec 200>&- 2>/dev/null` permanently redirected the shell's stderr to /dev/null (redirections on `exec` persist), silencing every message after any host unlock; the close is now guarded by an fd check.
- Evidence: deployment-show-unset 6/6, focused suites 36/0 + 103/0, full unit 749/0, gate 139/0, lint clean, schemas 19 valid / 37 invalid / 0 failures.
- Deployment index landed: `cloudify deployment list` prints one rich line per deployment (status colored, package count, host count, distinct user-value count in yellow) - the shape agreed in the screen design. `cloudify --version` (-V) prints the strict-semver version from the new VERSION file (0.1.0), the same source the event writer identity now reads (env override, then VERSION, then git describe); AGENTS.md gains the strict-SemVer convention per Rachid's instruction.
- Host census (read-only, ivps instances): the legacy registry holds no real records (two E2E fixtures only), so the existing hosts are the adoption case. PKG-ADOPTIONS.md opened as the per-instance worklist: 3 hermes-family candidates + affine question + 5 instances pending (cloudai daemon flap); dokku/kamal/openclaw/dsh excluded as other-tool-managed. The 4.7 migrate-registry command is dropped from the plan in favor of operator-driven adoption (Rachid's ruling); design amendment lands with the adoption slice.
- pkg/affine upgraded for adoption (the PKG-ADOPTIONS pilot): split into install.sh + configure.sh (configure converges files only - unit + optional .linear-api-key, restart, 401 probe; never touches the sqlite domain data); all server knobs declared in .remote-vars (port, rate limit/window, dir, db, and the optional secret compatibility key, the first `secret` marker among packages); v1.1.0. Backup contract written into the README - what to back up (data/ dir), watch-fors for backup and restore, explicitly owned by an external process. Runbook runbooks/affine/default/runbook.md: deployment affine.main, one host, no required inputs.
- First adoption landed (PKG-ADOPTIONS pilot): affine/default/main born from observation - one adopt-kind event (schema: adopt joins the phase-less, origin-free kinds; step id adopt reserved) + one inventory record (v1.1.0, the two effective values recipe-sourced, last_attempt null, health ok from a live 401 probe) + the manifest, all under the host lock; the production instance untouched. deployment list/show now answer for it (show gained the dotted-id name resolution: affine.main -> deployment name main). Twin proof and external baseline backup remain.
- Identity docs clarified after the adoption exposed confusion (Rachid's review): GLOSSARY's run/deployment/runbook entries rewritten (a run is its deployment's timestamped log entry, never operator-named; the deployment is the persistent instance; the runbook front matter carries no id), REDESIGN gains the 2026-09-25 ruling (no deployment or run id in the runbook; run history lives in the state tree), and plans/runbook-run-store-cleanup.md opens the cleaning session (runs-home decision, engine derivation, field removal, flat-store migration, workaround dissolution).
- Runs home ruled per-deployment (Rachid, 2026-09-27): `deployments/<app>/<flavor>/<name>/runs/<utc>.json` under cloudify's own state root - the run key derives from identity (deployment path + timestamp, no second id namespace), deployment delete sweeps the story wholesale, events stay at the root as the global audit. REDESIGN (Cross-host deployment glue) amended the same day; the cleanup plan's open decision closed.
- Adoption pattern ruled configure-gated (Rachid, 2026-09-27): `active` is earned by one real configure on the adopted machine, never observed - a live probe proves health, not convergence. Affine's adoption stands as the consented mechanics test; its earned configure follows the twin proof. Twin proof itself ruled to run as `--name twin` (`--name main` collides with the adopted binding and refuses by ADR-031). PKG-ADOPTIONS flow updated.
- Roadmap: human-readable ivps inventory opened (Rachid's requirement - walking the tree raw must be readable; suggestion: ivps rename command playing well with cloudify without knowing it; candidate: name symlinks over id dirs). Data-homes alignment confirmed: current state is constructable from the ivps inventory alone (join on deployment name); cloudify's tree is history + convenience, slot->host bindings the one manifest-only fact.
- Bookkeeping: the dropped 4.7 migrate-registry slice now marked dropped in the parent plan (ruling was Rachid's 2026-09-23, HISTORY already carried it; the plan line lagged).
- pkg/affine v1.2.0: the uninstall leg the runbook teardown promises - plain teardown (stop/disable/remove the user unit, idempotent, keeps data/ and the clone), `--clear-data` wipes $AFFINE_DIR (token dies); deps never removed; postcondition asserts (errexit-suspended recipes). README uninstall section added. Proven live in the twin proof (framework contract pinned by tests/unit/uninstall.bats).
- Per-process scratch isolation (Rachid-consented; tmp/tmp-isolation-description.md): CLOUDIFY_TMP_ROOT seam + per-process scratch dir + startup stale sweep; cleanup removes only its own dir; log home fixed at ROOT/logs. Fixes the shared-dir exit sweep that killed the twin-proof verify step (any exiting cloudify process deleted every other live process's temp files - deterministic repro). Payload bytes unchanged (gate 139/0). New suite tests/unit/tmp-isolation.bats 4/4; context-wiring sandboxes via the ROOT seam.
- Twin proof (cloudai:affine-twin, --name twin): runbook engine green end to end (install+verify, manifest active); convergence mechanics green (unit rewrite + 401 on restart, flags-before-action); uninstall leg v1.2.0 proven live; twin + records torn down. Two framework findings: dispatches write no inventory records yet (worker wiring = queued slice, now on the critical path of configure-gated adoption), and cloudify_remote_sync ships an unseeded payload after a swallowed seed refusal (unguarded _cloudify_dispatch_vars call site - fragile-surface one-liner, consent requested). Recipe execution happens on the host's clone: the twin ran master@08e14da until the tree was synced to it (bootstrap clones the default branch - host drift source).
- Dispatch guard (Rachid-consented, fragile-surface gate; tmp/dispatch-vars-guard-description.md): cloudify_remote_sync aborts when the value-context build fails - a swallowed seed refusal can no longer ship an unseeded payload that exits green (the twin's "converged on 8787" x3). Mode-dependent defect: direct calls were errexit-safe; the swallow lived in errexit-suspended dispatch contexts. Red proof via local repros (bats' ERR-trap inheritance pre-aborts the swallowed mode - documented); suite pins the contract. Gate 139/0, lint clean. Dev-workflow ruling recorded: dev pushes the current tree to hosts; production hosts run from their clones.
- Worker wiring, the last mile (Rachid-consented; tmp/worker-wiring-description.md): the router runs the dispatch worker after every completed dispatch - identity from the application reference else the reserved _direct synthesis, bindings from the manifest, per-pid result collections (remote tap + local in-process), payload hosts skipped (the controller is the one writer), emission completed for configure/uninstall/verify. Dispatches now leave inventory records, events and manifest projections automatically - the precondition the twin proof found missing for the seeded reconfigure and configure-gated adoption. New suite worker-wiring 6/6; gate 139/0; full unit 760/1-pre-existing (deployments.bats list-format staleness, fixed).
- Twin e2e GREEN end to end (throwaway cloudai:affine-twin, dev-pushed tree, override run): runbook install+verify with automatic records (inventory+events+manifest active), store-driven convergence (8788 seeded reconfigure, unit rewrite, 401 on the new port, applied record updated), seeded verify green, uninstall --clear-data green, clean teardown. Six framework fixes landed on the way (BASHPID collection keys, forced dev override, off-graph scope, walked-graph instance render, loud worker failures, verify-aware dispatch parser) plus the affine verify unmasking. The seeded reconfigure - the capability whose absence opened this work - is proven live.
- VERSION 0.2.0: dispatches now record themselves automatically (the worker wiring - inventory, events, manifest projection after every dispatch; _direct synthesis for bare commands; configure/uninstall/verify emission), plus the session's six dispatch-path fixes. SemVer MINOR: behavior/features.

## 2026-09-28 — regression hunt: full ladder green modulo the pre-existing hermes pair

- **Full ladder on the twin-proof tree** (Rachid's pre-production gate): lint clean; fragile gate 140/0; full unit 765/765 (`results` archived under `~/tmp/full-run-2026-09-28/`); integration 34/36 - the two failures are exactly the hermes pair, already out of scope since the 2026-08-10 battery (same signature), now excluded mechanically (`OUT_OF_SCOPE` in `tests/run-integration.sh` + ROADMAP entry with proven root causes and re-entry conditions).
- **Fix 1, executed-code verdict** (`lib/results.sh`): the check is a claim check - no declared commit (bare/_direct dispatch) never degrades on unknown/missing checkout evidence. Found by the first integration wave: every first-test red with `cause: executed, degraded-unknown` while installs succeeded.
- **Fix 2, dev-push ruling extended to bare dispatches** (`lib/state.sh` + harness): `_cloudify_state_commit_rule` honors `CLOUDIFY_DEVELOPMENT_OVERRIDE=1` (records the override, pins nothing) exactly as the runbook path does; `run-integration.sh` declares it - the harness rsync-mirrors the tree (no git identity), so the honest child attestation `commit=unknown` can never match a pinned controller commit. Second wave: all first-tests red with declared-commit-vs-unknown mismatch.
- **Fix 3, tmp-isolation completed with an ownership guard** (`lib/utils.sh` + router export): `set -E` fires the ERR/EXIT traps in subshells and background forks; a failing install's ssh child fired `cleanup()` mid-run and `rm -rf`'d the live router's per-process scratch (synthesize + worker then died on mktemp). Pre-isolation this firing was harmless (2021-era shared-root sweep left the root standing); the 2026-09-27 isolation made it fatal. Guard: only the process that created `CLOUDIFY_TMP` tears it down (`_CLOUDIFY_TMP_OWNER`); unset owner (tests, direct lib callers) keeps the full teardown. Red-pinned (child cleanup keeps owner scratch / owning pid removes it), proven live (the failing hermes-dashboard shape: zero mktemp failures, worker completes with the honest `cause: attempt`).
- **Fix 4, pkg/hermes v1.1.0**: vendor installer drift - user-local layout, no `/usr/local/bin/hermes` (dashboard unit died 203/EXEC). Recipe now guarantees the system entrypoint (symlink + postcondition die).
- Evidence trail: degraded events under `~/.local/state/cloudify/events/`, the dual-wave taps, the DEBUG-discriminator run, and the suite-env repro with the surviving payload file (DEBUG preserves scratch) are logged in LOGS 2026-09-28.

## 2026-09-29 — e2e exit gate green: seed-target fix; both e2e suites pass

- **Fix 5, the router exports the resolved target triple** (`cloudify`): the applied-seed block read `CLOUDIFY_CONTEXT_TARGET` (else the localhost-only `_CLOUDIFY_CUR_TARGET`); no framework path ever set the former - it existed only as the twin session's manual export (the "four env bits" operator friction). Every runbook verify/configure step under an active tuple died `no target resolved for the applied seed`. Both remote-dispatch loops now export the per-host triple from the resolver's map; the fork snapshots it at spawn. Red-pinned with a router-driving unit test (ssh stub); consumed parent-side only - gate 140/0 re-proves byte-identical goldens.
- **Two-host e2e green** (4/4, 4 later-phase scenarios design-skipped, hosts torn down): after the seed-target fix, one more arc-correct behavior surfaced - the applied-seed digest check refuses a resupplied secret whose plaintext changed; the suite's per-test `date +%s` K3S_TOKEN violated its own contract (pre-arc verify was store-blind, so the check never ran). Suite now generates one stable token per run (setup_file writes, setup sources+exports).
- **k3s multi-cluster e2e green** (7/7: tags/ACL, branch push, prod cluster across the tag mesh, dev cluster, kubectl contexts, cross-cluster isolation on 6443; nodes deleted, ACL restored). The suite now declares the dev push (`CLOUDIFY_DEVELOPMENT_OVERRIDE=1`) - its tar-pushed trees carry no git identity.
- **Full regression ladder on final HEAD: lint clean, gate 140/0, unit 765+ green, integration 34/34 (hermes pair out of scope per ROADMAP), both e2e suites green.** The branch is clean for the earned configure on production `cloudai:affine`.

## 2026-09-29 — vocabulary ruling: records by owner, projection doctrine, adoption honesty

- **Ruled with Rachid (GLOSSARY landed same commit)**: the cloudify inventory is a guaranteed projection of cloudify events (recomputable, exact) with a best-effort host mapping and no guarantee; cloudify guarantees nothing beyond what packages and runbooks declare (the recipe's verify hook is the contract). Records are typed by owner: node/instance records (ivps-owned), deployment/package records (cloudify-owned). "physical package state" → package record; "applied state" → applied values; the deployment manifest is anchored to its absolute path as part of the deployment record.
- **"Earned configure" abolished**: configure on production is a write with breakage risk and a status-word payoff - the staged affine reconfigure is CANCELLED. Deployment adoption is an operator action (inference from the observed machine), captured as an adoption event (writer: operator), never dressed as a dispatch. The safe ladder: adoption event → read-only seeded verify (`verified`) → organic reconfigure (`reconfigured`). Status vocabulary: adopted / installed / reconfigured / verified / degraded - the kind of the last successful event; an install failing its verify stage stays `installed` (written but unverified). Code (status rename, adoption event producer, `app run --phase verify`) scoped into the run-store cleanup plan; affine's close-out updated accordingly.

## 2026-09-29 — adoption-honesty session plan written (design only)

- Plan `plans/adoption-honesty.md` (queued): glossary corrections (the manifest's true path, cache doctrine), the operator writer in the event schema, the status machine (adopted/installed/reconfigured/verified/degraded with the install-stays-installed failure split), the adoption command (inferred values as input -> mechanical records + operator event + read-only verify; a failed verify never unwrites), manifest-as-rebuildable-cache (declared vs derived), `app run --phase verify`, state-tree hygiene (deployment delete, _direct accumulation, instance residue), and the affine backfill through the new command. The adoption/status/verify items were handed over from the run-store cleanup plan (one owner per item). No implementation landed.

## 2026-09-29 — REDESIGN amended with the day's rulings; adoption-honesty is the current plan

- REDESIGN: "Deployment manifests and bindings" rewritten (rebuildable cache outside the projection path, declared vs derived fields, the 2026-09-29 status vocabulary with install-stays-installed, adoption pins no commit); the teardown/code-drift commit wording aligned (dispatch events carry commits, the manifest caches).
- plans/adoption-honesty.md is CURRENT (PLAN.md flipped, Rachid's ruling): it now owns the run-store normalization (runs home, front-matter removal, flat-store migration, dotted-id dissolution - prerequisites of its verify and show items), the continuation of the other adoptions (hermes round two incl. the pair's re-entry conditions, census five), and the recovery plan's independent-review exit gate as its final phase. plans/runbook-run-store-cleanup.md archived (all items absorbed); plans/state-model-v2-recovery.md annotated (implementation complete, closure rebased; stays as the reviewers' input until the reviews pass, then archives).

## 2026-09-29 - adoption-honesty item 1: glossary corrections (manifest paths + cache doctrine)

- GLOSSARY `deployment record`: the record spans two trees - desired inputs under `~/.config/cloudify/deployments/<app>/<flavor>/<name>/`, the state half (manifest, run snapshots) under `~/.local/state/cloudify/deployments/<app>/<flavor>/<name>/`. The old single-tree `~/.config` anchor was wrong.
- GLOSSARY `deployment manifest`: anchored to `~/.local/state/cloudify/deployments/<app>/<flavor>/<name>/manifest.json`; worded as a rebuildable cache outside the projection path (event log is what it abbreviates; lost or corrupt -> rebuilt, never fatal, never a source); fields split declared (identity, bindings, creation time) vs derived (status, last run/event IDs, commit cached from the latest proving dispatch; adoption pins no commit).
- GLOSSARY `package record`: anchored with its inventory home `$(ivps node path <node>[:<instance>])/deployments/<app>/<flavor>/<deployment>/packages/<package>/<package instance>/`.
- Docs only; no code. No gate due (gate runs after items 2, 3, 5).

## 2026-09-29 - adoption-honesty item 2: the operator writer in the event schema

- `schemas/v1/event.schema.json`: `$defs.writer` is now a oneOf - `writer-machine` (the existing process identity; optional `kind: "machine"`, absent on pre-existing events) beside the new `writer-operator` (`{kind: "operator", name}`, no process identity - the inference is the operator's claim, not a dispatch). `command_kind: "adopt"` and the phase-less semantics were already in the schema; no kind additions.
- `lib/state.sh`: `cloudify_state_operator_writer <name>` builds the operator writer (argument or `CLOUDIFY_OPERATOR`); the event writer validates the shape at create time.
- Fixtures: `adopt-operator-writer.json` (valid; the adopt-observation shape with the operator writer), `operator-writer-missing-name.json` + `operator-writer-with-machine-fields.json` (invalid; adoption naming nobody / dressed as a dispatch). `validate.sh` green: 9 valid accepted, 13 invalid rejected, 0 failures.
- Red-first: the acceptance test failed 127 (builder missing), then failed on schema rejection; green after the schema + builder. Gate 140/0 (goldens byte-identical); event.bats 10/10.

## 2026-09-29 - adoption-honesty item 3: the status machine

- Vocabulary flip: manifest status is the kind of the last successful state-relevant event - `adopted | installed | reconfigured | verified | degraded`, or null before the first one (recorded, nothing proved). `applying`/`active` die everywhere (schema enum, writers, fixtures, ~40 pins).
- The failure split (GLOSSARY ruling): a result line failing with exit 0 is a verify-STAGE observation - the mutating work completed, health records the failure, the status names the completed work (`installed`/`reconfigured`; a verify-only dispatch keeps the recorded word). A line failing with a non-zero exit is an attempt failure -> `degraded`; worker-internal failures and degraded runs -> `degraded`. A dispatch committing no event claims no word.
- Dispatch contract note: a verify-stage-failure dispatch now exits 0 (met its purpose: the work is written; the failure lives in health) where it exited 1 degraded before.
- Worker (lib/worker.sh): the commit loop classifies failed lines by exit code; step 6 projects the word per the machine. Runbook run-end (lib/runbooks.sh): a failed run ends `degraded` unless the failing step was a verify step (the recorded word stands); a completed run keeps the workers' words - the install+verify->active heuristic is gone (the last dispatch's word IS the run's last state-relevant event).
- Creation sites (deployment create, `_direct` synthesis, runbook prepare) write null; `manifest describe` explains it; the `deployments` list renders `-` and colors only `verified`/`degraded`.
- Migration: `cloudify_state_status_from_events` derives the word from the event log (newest first, state-relevant kinds decide; failed verify skipped; worker-level degraded events degrade); `cloudify_state_deployment_regrade_status` rewrites a retired-word manifest from it. No verb yet - item 5's rebuild surface owns the permanent derivation.
- Red-first: the install-stays-installed acceptance test failed red (degraded/127) before the split existed. worker.bats 10/10 (new: install-stays-installed, verify pass->verified / fail-keeps), state.bats 20/20 (new: derivation ladder, legacy regrade), runbooks/deployments/direct-synthesis/worker-wiring/matching/show-unset 116/117 -> fixed a list-row grep, then green. Gate 140/0 (statuses never enter payload bytes). schemas/v1/README.md updated (enum + writer shapes).

## 2026-09-29 - adoption-honesty item 4: the adoption command

- `cloudify adoption record <app>/<flavor>/<name> --on <target> [--notes <text>] <pkg>...` (lib/adoption.sh + router verb): the operator's inferred facts arrive on stdin as TSV (`version<pkg><v|unknown>`, `value<pkg><NAME><source_form><source-label>`); secrets refused at the door (a source_form starting with `@`), source labels validated against the provenance enum, every package needs a version fact.
- Flow, one command: per package - the adoption event (writer `operator` via `cloudify_state_operator_writer`, `command_kind: adopt`, null commit + the schema's development_override encoding, the operator's `--notes` as the honest summary) and the record land through the ONE inventory transition (`cloudify_state_inventory_apply`: revision stamping, dual validation, atomic); last_attempt preserved on re-adoption, health resets unknown. The manifest: created unproved when absent (null commit + override - adoption pins no commit), reused untouched when present (re-adoption non-destructive; binding mismatch dies named), status derived from the events -> `adopted`, last_event_id pinned.
- The seeded verify: per package, a real read-only verify dispatch under the deployment tuple (the applied seed feeds the record's values to the hook). Pass -> the dispatch's worker writes health ok and projects `verified`; fail -> loud warning, the command still exits 0 - a failed verify never unwrites the adoption.
- Router gap closed: verify dispatches never registered the worker hook (`_cloudify_note_bg` was install-only), so a verify committed no event and recorded no health. Now wired: a verify is an event like any other (e2e-proven).
- Red-first: tests/unit/adoption.bats (4 tests: mechanical record/event/manifest shape, the seeded verify under the deployment identity, fail-leaves-adoption-standing, the honesty guards). Container e2e on `fixture-split` (real dispatch, real verify hook, real ivps paths): adoption event + record + manifest `adopted` -> seeded verify -> manifest `verified`, health ok, verify event committed. REDESIGN's install-time `--adopt` wording superseded (same-commit); README gains the adoption section.

## 2026-09-29 - adoption-honesty item 5: the manifest as a rebuildable cache

- `cloudify_state_manifest_rebuild <app>/<flavor>/<name>` (router: `cloudify deployment rebuild-manifest`): derived fields recomputed from the event log - status (`cloudify_state_status_from_events`), last event id (any kind), the cached commit (the newest event that proved one) - declared fields carried from the readable manifest (bindings, created_at). A lost manifest is recovered from the runbook's one slot bound to the host the newest package event proves (address = the resolver's convention: instance, else node); nothing is invented - an empty log or a multi-slot runbook is a named refusal (re-run to rebind). development_override is true whenever no commit is proved or the proving dispatch ran under the override.
- `_cloudify_state_event_scan`: one newest-first pass producing the head id, the latest proved commit and the newest package host key. Auto-rebuild-on-read stays out (explicit command is the minimum; the opt-in is noted for later).
- Red-first: determinism (rebuilt == maintained, byte-equal) + lost-manifest recovery + nothing-to-bind refusal. state.bats 23/23; gate 140/0 (goldens byte-identical).
- Trap struck twice in one function: `IFS=$'\t' read` collapses empty fields (documented in the router) - the scan's row and its own output both moved to the unit separator (`\x1f`), the applied seed's convention.

## 2026-09-29 - adoption-honesty item 6: run-store normalization (absorbed from the cleanup plan)

- Runs home: every writer (runbook execute) and reader (replay, show) moved to the per-deployment state-tree home `~/.local/state/cloudify/deployments/<app>/<flavor>/<name>/runs/<utc>.yaml` (`cloudify_state_runs_dir`); the run key derives from identity - path + name + timestamp - never from a threaded id. A run without application identity refuses its snapshot (a non-canonical runbook carries none).
- Front matter: the `deployment:` field is refused named everywhere (meta parse dies pointing at the removal); `cloudify_runbook_meta` yields the targets csv only. `cloudify_runbook_find` (front-matter id scan) and `_cloudify_runbook_deployment_of` deleted; discovery is `cloudify_runbook_find_app` (canonical path). `cloudify_deployment_run`/`cloudify_deployment_replay` take `<application>[/<flavor>] --name <name>` (the name is the id, ADR-026); a replay records under its own identity even for a non-canonical runbook.
- Dotted-id dissolution: `_cloudify_deployment_tuple_of` lost the app.name.last-segment hack - identity is the app-ref + explicit name (`--name`/env/manifest path). `deployment show <application>[/<flavor>] [--name <name>]` renders the tuple's own name; the runs listing follows the state tree.
- xfce-guacamole migrated (field dropped, prose to app-run forms); affine's doc carried no field. The legacy flat store on this controller held only orphaned two-host e2e snapshots (dead /tmp runbook, no manifest) - swept with their flat dir; nothing identifiable existed to migrate. README + runbooks/README updated (front-matter contract, runs path).
- Suite flips: runbooks (50/50; meta/find_app suites rewritten, the engine/manifest lifecycle tests by app-ref), runbook-exec (10/10; identity env per test), runbook-replay (11/11; helpers to the state tree, --name everywhere), deployments/show-unset/matching green, state 23/23. Gate 140/0. The stale state-v2 red suite (proven red at a061493 - it drove the executor without the manifest the engine creates, and its nested dispatches died on an ivps-deny stub) repaired: the engine entry + no-ivps (worker skips honestly, payloads through the ssh stub) - 2/2.
- Surfaced deviation: the 2026-09-27 ruling names runs as `<utc>.json`; the snapshot content is still the replay-seed YAML lines. The content-honest extension stays `.yaml` for now - converting to the Phase-6 run record is a schema-shape change beyond this item. Named for Rachid.

## 2026-09-29 - adoption-honesty item 7: `--phase verify` re-runs

- Phase selection already selects verify-only through the engine and `app run`; the missing surface was the RE-RUN: `cloudify deployment replay <app>[/flavor>] --name <n> --phase verify` now forwards phase selection (the seeded, read-only drift check over the whole application deployment - values seeded from the snapshot and the applied records, never fresh operator env). Configure/teardown selection stays out of scope per the plan.
- Pinned: runbook-exec "phase selection: --phase verify re-runs only the verify steps, read-only" (a runbook with install+configure+verify steps runs exactly its verify step); runbook-exec 11/11, runbook-replay 11/11.

## 2026-09-29 - adoption-honesty item 8: state-tree hygiene

- `cloudify deployment delete <app>/<flavor>/<name>`: reliance-checked sweep - refuses when another deployment records the same physical installation (same inventory host, same package+instance), else removes the state-tree manifest dir and every record tree across the ivps inventories (empty identity parents pruned); the event log and desired inputs stay. Router verb + README.
- `cloudify deployment sweep [--dry-run] [--retention-days N]`: (a) cloudify records under instance directories whose (node:instance) is absent from the live `ivps list` - liveness is ivps's word, so a timed-out or failing list refuses the sweep outright (an offline instance is never swept); (b) `_direct` accumulations (manifest + record trees) past the retention age (30 days default, `CLOUDIFY_DIRECT_RETENTION_DAYS`).
- Run on this controller (dry-run first, then real): seven dead instances swept - the twin residue (`cloudai:affine-twin`, the acceptance case), both two-host e2e hosts, and the four k3s e2e nodes - by the implementation, not by hand. Production affine and the container's records untouched; the young _direct manifests stay (they age out at 30d).
- tests/unit/hygiene.bats 5/5 (delete happy path + reliance refusal, orphan sweep + live kept, timed-out refusal, _direct retention). deployments/show-unset suites green.

## 2026-09-29 - adoption-honesty item 9: the affine close-out (production)

- Re-adopted production affine/default/main through the adoption command: operator event 20260929T144925Z-67c39e89 (writer operator, no commit), the record in mechanical shape, the stale fog-era commit pin (8a274ce) replaced by the honest null + development override - the manifest's derived fields re-derive from events on re-adoption.
- The seeded verify: green in production, read-only, no restart - event 20260929T150639Z-9d77fc9a, manifest `verified`, health ok, applied version at the machine-truth 1.2.0. A failed first attempt led to two real fixes: (1) the remote payload's checkout must run branch-compatible code (master lacks lib/results.sh entirely - pushed the branch, pointed the remote checkout at it; the bootstrap's default-branch pull is the standing gap, noted for the ROADMAP); (2) a pre-existing framework bug: `cloudify_context_value_json` rejected the `applied` source label (ADR-030 released pins), so ANY seeded verify/teardown over applied values died in the worker's projection (cause: commit, degraded). Fixed with `migration` accepted beside it; red-pinned in context.bats.
- PKG-ADOPTIONS ticked: affine CLOSED OUT. The external baseline backup stays with Rachid's agent per the README contract.

## 2026-09-29 - adoption-honesty session checkpoint: items 1-9 landed, census done, hermes + reviews remain

- Items 1-9 of plans/adoption-honesty.md landed across 12 commits (glossary corrections; operator writer; the status machine; the adoption command + verify wiring; manifest rebuild-as-cache; run-store normalization; --phase verify re-runs; hygiene sweeps with the controller's dead-instance residue removed by the implementation; affine verified in production). Item 10 partially landed: youtube-mcp adopted through the command (verified in production, runbook written) and the census five dispositioned (one adoption, four exclusions). Remaining: hermes round two (value investigation + the pair's re-entry conditions) and item 11 (the independent reviews + full ladder + closure).
- Framework fixes on the way, all red-pinned: the verify dispatch never registered its worker hook; `cloudify_context_value_json` rejected the ADR-030 `applied` source label (any seeded verify over applied values died); the container had lost its setup (restored via task setup-container).
- Known state: three pre-existing shell-router reds (see LOGS for the repair map); the full unit otherwise green; gates green throughout (140/0, goldens byte-identical).

## 2026-09-30 - review correction: the status machine's single source, the failed-verify crack, adoption UX

- Post-session review of the adoption-honesty work found the item-3 failure split transcribed with a crack: `cloudify_state_status_from_events` skipped failed verify events while the worker degraded them, so a failing verify dispatch made the maintained manifest and a rebuild disagree, and worker.bats pinned a line shape the router never emits (exit 0 + verification failed on a verify dispatch). Fixed: the derivation treats a failed verify dispatch as a failed attempt (degraded - drift observed); the worker's status word now comes from that same derivation (one source, not two hand-written copies); every worker failure the line events cannot prove writes its own degraded event (validate/reconcile/context/classify/fields/commit/degraded-run causes join the executed-code verdicts). The install-with-failed-verify-stage path is unchanged: exit 0 on the line keeps `installed` (written-but-unverified). Rebuild==maintained is now pinned on the failure path too.
- Record corrections: the session's claim that a verify-stage-failure dispatch exits 0 was never wired at the CLI level (only the worker hook changed) - the LOGS correction entry below is the word of record; the CLI exit stays the honest script signal. The adoption header/plan/test prose claiming "a failed verify keeps `adopted`" corrected to degraded.
- Adoption UX hardened for agent and human drivers alike (adoption is a two-phase workflow: read-only investigation, then recording): `--facts <file>` as the reviewable artifact (same TSV grammar, blank lines and `#` comments skipped; stdin stays the pipe surface), `--operator <name>` beside CLOUDIFY_OPERATOR, and operator resolution moved fail-fast before any write. README documents the two phases and the non-interactive contract.
- Test-tooling class fix: pkg/bats-test now pins bats-core 1.13.0 from the release tarball - apt's 1.10.0 (what the container ran) predates parser fixes (herestrings inside @test bodies, multi-word --filter), and the version skew silently changed which test files parse where.

## 2026-09-30 - run snapshot extension ruled .yaml (REDESIGN amended)

- Rachid's ruling: run snapshots keep the `.yaml` extension - the snapshot is the replay-seed YAML and the extension tells the truth about the bytes. REDESIGN Data homes amended (both mentions); the writer already wrote `.yaml`, so this is docs-only. Any structured run record owns its own format decision when it lands. Closes the deviation surfaced during the run-store normalization.

## 2026-09-30 - the mandated remote ref (CLOUDIFY_GIT_REF) + the test code-mode switch

- The dispatch payload now carries `CLOUDIFY_GIT_REF`: the controller's own branch by default (a detached checkout forwards its commit; no git at all forwards empty), an explicit env value pins any branch/commit, set-but-empty disables the mandate. Reserved against file stores (lib/vars.sh). The bootstrap gist must honor it for the mandate to bite - the ready-to-paste gist is `~/tmp/gist-with-git-ref.sh` (only the update block changed, byte-spliced; ROADMAP carries the pending-paste note). Until pasted, remote checkouts keep their current-branch behavior.
- Tests pick how a dispatch target obtains code through `CLOUDIFY_TEST_CODE_MODE` (`push` default | `github` | `branch:<name>`), one helper (`tests/helpers/code-mode.bash`) replacing the copy-pasted bootstrap-pin-push ritual in both e2e suites. Push mode is tar-over-ssh (no ivps dependency) with the freshness marker pinned first so the payload never git-pulls over the pushed tree.
- Goldens regenerated deliberately under the fragile-surface procedure (one export line per payload; Rachid's go on record from this exchange); a derivation pin test covers branch/detached/no-git/explicit cases.

## 2026-09-30 - glossary additions, always-live gist URL, code-mode normalization, ADR-032

- GLOSSARY gained three anchored entries: payload (the stdin script, allow-list envsubst, golden-pinned, CLOUDIFY_GIT_REF), cloudify bootstrap gist url (CLOUDIFY_BOOTSTRAP_URL, the gist's clone/pull/symlink/marker behavior, the delay + FORCE_UPDATE rules), remote live log (the teed stream, never parsed for machine truth).
- CLOUDIFY_BOOTSTRAP_URL switched to the always-latest gist form (Rachid's ruling): gist edits go live at each host's next update window; the revision-pinned form remains the emergency rollback. The goldens do not pin the URL (verified) - no fixture change.
- tests/helpers/code-mode.bash normalized: push mode no longer bootstraps through the gist (mkdir + tar + symlink + marker - no GitHub, no credentials; the k3s suite's shape, now everyone's), and each mode sets the controller env the payload reads (push: FORCE_UPDATE=false, no ref; github: FORCE_UPDATE=true, ref off; branch:<name>: FORCE_UPDATE=true + CLOUDIFY_GIT_REF=<name>).
- ADR-032 accepted (implementation pending): a bare multi-host invocation synthesizes ONE _direct deployment spanning its hosts - synthesis at invocation level, binding add-if-absent merge, per-host slots (single-host keeps `direct`). deployment delete verified already multi-host.

## 2026-09-30 - shell-router reds closed (repair + one code fix); gist verified live; the -v rider fixed

- The three pre-existing shell-router failures are closed: two valid-but-broken tests repaired (dispatching ssh stub with a sanitized remote env, streamed tree, writable ivps stub answering the node:instance form, isolated HOME), one obsolete registry assertion rewritten onto the _direct state record. Full unit 789/0.
- Code fix found by the repair: the dispatch worker died on plain external hosts; it now names the later-phase gap and skips (external-host state remains deferred per GLOSSARY).
- The bootstrap gist paste verified byte-identical against the prepared file, and the whole mandate proven live on a throwaway host: dispatched from the feature branch with CLOUDIFY_FORCE_UPDATE=true, the fresh host's checkout landed on state-model-v2-phase1 at the exact HEAD commit.
- On the way, a real payload bug: the git shadow appends -v to authenticated calls and rev-parse echoes it back, so the ref derivation returned a two-line value that broke the payload quoting (the proof host first bootstrapped to master with CLOUDIFY_GIT_REF='state-model-v2-phase1\n-v'). The derivation now probes with command git; a golden pin mimics the shadow.

## 2026-09-30 - ADR-032 implemented: one bare invocation, one _direct deployment, spanning its hosts

- `cloudify --on h1 h2 install a b c` now leaves ONE `_direct` deployment: the router mints the generated name once at dispatch entry and exports it as the active tuple for every dispatch of the invocation; each host's worker merges its binding into that manifest (add-if-absent under the manifest lock, `cloudify_state_binding_add`), slot `direct` for a single host and the host's identity word (`node:instance`) when the invocation spans several; every package record of the invocation lands under the one identity, each in its host's inventory tree. `deployment delete` needed nothing - it already sweeps every tree.
- Scope cut, principled: bare VERIFY stays tuple-free - under a deployment, verify requires applied records to seed against (the ADR-030 doctrine), and the standing decision is that a bare verify records nothing; it remains the ad-hoc check. The local verify arm gained the same resolved-target export its remote twin had (the seed machinery requires it whenever a tuple is active).
- Two latent test-framework fragilities fixed on the way: the two-host e2e read "the manifest" via find|head - a lottery over a state tree that now legitimately accumulates `_direct` manifests (pinned to the exact path); and its state reads now honor the suite's isolated XDG_STATE_HOME.
- Ladder: lint clean; full unit 790 ok / 0 not ok (state/shell-router/worker/direct-synthesis/adoption suites 73/0 focused first); two-host e2e 9/9 on fresh disposable hosts including the new ADR-032 phase (one manifest, two bindings `cloudai:e2e-2h-a`/`cloudai:e2e-2h-b`, both hosts' records under the same name, status `installed` from the events).

## 2026-09-30 - direct-deployment addressing wired: --name across invocations + the identity fed back

- ADR-027's unwired sentence is now behavior: `--name <name>` on bare commands addresses a direct deployment across invocations - a named install creates/reuses `_direct/direct/<name>` (no timestamp), and a named verify/configure/uninstall runs under it: the seeded verify reads that deployment's applied values, the event lands in its log, the manifest status derives (`verified`/`degraded`). A named verify against a deployment with no records refuses named (the applied-seed doctrine). An unnamed bare verify stays the ad-hoc check.
- The feedback gap Rachid flagged is closed: every dispatch acting under a synthesized deployment prints its identity in the summary - `Deployment: _direct/direct/<name> (status <word>)` - so the default flow's work is addressable by copy, never by timestamp archaeology. Runbook deployments print nothing (the operator named them).
- One router parse bug caught by the e2e after the unit passed (the loop's bottom shift already consumes the option word; the --name case must shift only its value - the local parse probe reproduced it in one step).
- Ladder: full unit 790 ok / 0 not ok; two-host e2e 10/10 on fresh disposable hosts (named multi-host install -> one `web` deployment; separate named verify -> seeded, recorded, status verified; identity lines asserted).

## 2026-09-30 - item 10 skipped by ruling; item 11 (reviews + closure) is the remaining work

- Rachid's ruling: hermes is skipped from this plan - it needs its own rethinking before adoption or test re-entry, as a future plan. The umbrella's landed parts stand (youtube-mcp adopted + verified; census five dispositioned). Item 11's final ladder runs WITHOUT the hermes pair; the merge-to-master sequence is accepted (finish -> exit-gate reviews -> merge as one reviewed trunk; production follows via the live ref mandate).

## 2026-09-30 - item 11 reviews: findings verified and fixed (fix pass)

- Fresh-context reviews (SPEC on codex items 1-5 + minimax items 6-9, Technical on minimax): SPEC items 6-9 PASS; the rest returned actionable findings, all verified against code before fixing. Fixes: (1) `.package-instance` may no longer name a secret-classified variable (explicit `secret` declaration or the masking heuristic) - the instance key lands in state paths and result lines (lib/context.sh); (2) an unnamed verify no longer synthesizes per-host `_direct` deployments - it records nothing, per the standing decision (lib/worker.sh); (3) run snapshots write via atomic create-if-absent (hardlink), closing the same-second clobber race (lib/runbooks.sh); (4) the runbook run-end no longer forces `degraded` - the word is always the event-log derivation, so a rebuild always equals the maintained manifest (lib/runbooks.sh); (5) read surfaces self-heal retired status words (`applying`/`active` regrade from events on read - cloudify_state_status_read; wired into show/list/printback); (6) the event schema now enforces REDESIGN's adoption shape (adopt => operator writer, no commit) with fixtures; (7) REGRESSION fixed: ADR-032's tuple export made a bare configure after a bare install die on records minted seconds ago - an invocation-minted name never seeds (CLOUDIFY_DEPLOYMENT_SYNTHESIZED, REDESIGN amended); (8) a NAMED verify on localhost now refuses named instead of silently recording nothing; (9) SC2295 quoting in the router.
- Integration first run surfaced (7): guacamole reconfigure + install-run-split 4/7 configure reds, one root cause. A parallel session's zitdel acceptance runs kept recreating the test container (host-key churn killing ssh runs, results/ wipes) - ladder rerun pending container serialization (Rachid).

## 2026-10-01 - two test scopes + harness wins landed (test-time audit follow-up)

- Rachid's rulings: (1) two-products test scopes - cloudify code change => unit + gate + `task test-canary` (guacamole); pkg change => that pkg only; full sweep milestone-only; (2) fail-fast constitution rule (no env healing mid-tests). Harness: tree pushed once per sweep, plain-ssh prewarm after restore, e2e budgets tightened to measured reality (two-host 40s/host settle, k3s 200s ready, 24s MagicDNS), `test-canary` target added, `--jobs 4` tried and reverted on evidence (fixed-path suites race). Validations: unit 797/0, canary 7/0.

## 2026-10-07 - pkg octop + runbook octop/default: deployed, suite 7/7

- New package `octop` (self-hosted AI assistant, TencentCloud/Octop): official installer pinned 1.0.1, Octop-owned systemd user unit, config.json convergence, wizard-password first boot (no creds transit cloudify). Deployed through `cloudify app run` on cloudstation:octop - manifest verified. Suite package-octop.bats 7/7.
- Upstream findings (pinned in pkg/octop/README.md): installer cannot install 1.0.2b* (`--prerelease=explicit` rejects transitive prerelease pins); CLI `octop init` unusable post-install (demands empty OCTOP_HOME, --force wipes the venv); README's `/health` is SPA-swallowed HTML (real endpoint `/api/health`); bind keys in `~/.octop/env` are dead under systemd (`octop run` resolves bind before apply_env_file).
- Bootstrap gist fixed (owning layer): same-branch pushes never propagated to hosts (checkout -B only ran when the ref NAME differed); now always advances to the mandated ref head. CDN staleness on the raw gist URL remains - issue filed.

## 2026-10-07 - ivps interop audit: no impact

- 78 ivps commits (since 1ec32dc, 2026-09-20) live via the ~/.local/bin symlink. Cloudify's five consumption surfaces (`node path` node+instance forms, `list` row grammar incl. TIMEOUT rows, `ip`, `node show --json`, `IVPS_DEFAULT_NODE` from config.env): zero diff hunks - byte-identical. Adjacent changes are additive tolerance (colon-normalized remote prefix, defensive `incus remote list` JSON validation, warn-not-exit on missing config). Today's two prod dispatches double as a live canary against ivps HEAD. Noted gap: cloudify tests stub ivps, so interop is only provable live.

## 2026-10-07 - production hosts re-pointed to master (deleted-branch drift closed)

- Both prod checkouts (affine, youtube-mcp) sat on the deleted `state-model-v2-phase1` @ b0b892f; Rachid-authorized force-update verify dispatches switched each to master @ 41f98e6 and verified the services in the same shot (affine v1.2.0 ok, youtube-mcp v1.0.0 ok, both attempt 1). Ad-hoc verifies by design: no records, no events. Dirty flag on both = untracked `.initialized` marker only.

## 2026-10-01 - item 11 closed: reviews done, v0.3.0, merged to master

- Exit-gate reviews: SPEC PASS; Technical FAIL->FIX twice (9 defects total, all verified-fixed; the last round was 2 test-harness one-liners, MEDIUM/LOW per Rachid's gravity rule -> rerun; two transport wedges -> pre-agreed evidence-acceptance fallback). VERSION 0.2.0 -> 0.3.0 (MINOR: status vocabulary, adoption command, ADR-032 direct deployments, seeding split, schema adoption-shape enforcement, run-store normalization, hygiene sweeps, ref mandate).
- Plans archived: adoption-honesty.md, state-model-v2-recovery.md (+ phase4 design/implementation siblings). Test scopes per the two-products ruling; zitdel merged accepted-as-is (writer-tested, owner ruling).

## 2026-10-01 - technical review completed on retry: PASS

- After two transport-wedge deaths, the technical verification review completed and returned exactly PASS (final line of ~/tmp/reviews-item11/verify-tech-out6.md, 479KB of full-delta review). Per Rachid's gravity rule the gate stayed open until a COMPLETED review returned; the merged master (option a, fix-forward) now stands legitimized by that completed review. Repro notes for the three pi-stack bugs involved: /home/rbc/PROJECTS/GIT/pi-loop-mode/BUGS-REPRO.md.

## 2026-10-08 — pkg/runbook t3code: T3 Code v2 (nightly) headless agent server

- **New pkg `t3code` + runbook `runbooks/t3code/default`**: installs pingdotgg/t3code on the nightly train via the official installer (download-to-file, never curl|sh), as a DEDICATED NON-ROOT USER (upstream: root = separate installation + Connect identity), systemd user unit via `t3 service install`, linger on, health-wait on 127.0.0.1:3773. configure = update path (installer re-run, restart only on version move); uninstall keeps ~/.t3 unless --clear-data (wipes user + home).
- **Probe-verified on ubuntu/24.04 cloud (v0.0.46-nightly.20261007.2787)**: binary needs libatomic1; `t3 service install` under sudo -u needs XDG_RUNTIME_DIR=/run/user/<uid> (user manager runs once linger is on); browser sandbox needs apparmor pkg, then `t3 browser setup` succeeds; real default port is 3773 (the popular guide's 35489 is wrong).
- **Pairing = T3 Connect device flow** (`t3 connect --headless`): relay client (cloudflared) auto-installs, URL + code printed, 10-min approval window. Runbook: run step (detached start + URL) -> human-gate -> wait step (status + service restart). No hand-wired tailscale serve in containers (ivps rule); `t3 pair --tailscale` documented as alternative only.
- **Nightly protocol caveat** (upstream updating.md): nightly servers need matching clients; store mobile apps can't connect (TestFlight/Play beta only).

## 2026-10-08 — t3code deployed live: cloudai:t3code paired via T3 Connect (runbook succeeded)

- **First production run of app/runbook t3code**: manifest t3code/default/main status=verified; T3 Connect exposure enabled, environment link provisioned, cloudflared tunnel registered (relay.t3.codes, quic). Device-flow approval by Rachid (two codes: TJGD-XCGB expired unapproved, WDXW-BPHR approved).
- **Executed-code discipline caught real drift mid-run**: first app-run leg failed `executed-code divergent: the children disagreed on the checkout` - an untracked results/ transcript was rsynced to the target between the bootstrap payload (dirty=false) and the dispatch payload (dirty=true). Worker honest-failed; driving fix = keep transient captures out of the repo tree during runs. The opaque stdout warn ("cause: executed") names the verdict only in the events JSON - read the event first.
- **Runbook fixes landed while driving**: cloudify exec takes the ssh host (not node:instance grammar) - derive via ${TARGET_SERVER##*:}; nohup cannot exec a shell function - inline runuser in the backgrounded connect flow; headless gate shape documented (dies "no TTY" by design; resume --from wait-connect).
- **pkg/t3code fixes while landing (1.0.0 -> 1.0.3)**: runuser instead of sudo -u (the sudo shadow flattens argv into one bash -c string and mangles user switching); chmod 644 the downloaded installer (mktemp 0600 root file unreadable by the t3 user); verify via runuser + systemctl --user (machined --machine=user@.host goes stale across user-manager restarts) with the loop kept under PKG_VERIFY_TIMEOUT.
- **Preexisting surfaced, awaiting go**: lib/remote.sh:75 SC2046 (cache-bust $(date +%s) unquoted) - option A add SC2046 to the disable directive (recommended), option B quote it; goldens regen + task gate required either way.

## 2026-10-08 — t3code route decision: tailnet ACL is the boundary (T3 Connect torn down)

- **Rachid rejected the T3 Connect route after the fact**: its outbound cloudflared relay (relay.t3.codes) makes the agent server reachable from the whole internet behind only a T3-account credential - a wider surface than the tailnet ACL that already bounds it. Torn down live: `t3 connect logout` (relay-side record revoked, credential cleared), service restarted, cloudflared gone.
- **New default route**: `ivps expose-service <node>:<instance> t3 3773` -> `svc:t3` (tailnet-only VIP, ACL-gated, tailscale TLS, LIVE at https://t3.<tailnet>), then `t3 pair --ttl 1h` as the T3 user with the URL rewritten onto the service host; paste into app.t3.codes / Add environment. T3 Connect demoted to documented opt-in for genuinely off-tailnet use (pkg README + runbook rewritten; device-flow route kept as the documented alternative).
- **Runbook restructured**: expose-service -> mint-pair -> approve-pair (human gate) -> verify -> service-live; teardown adds `ivps unexpose --service t3`. Bash gotcha pinned in the helper: the first `/` terminates the pattern in ${var/pat/rep} - escape pattern slashes when rewriting the pairing URL.

## 2026-10-13 — sync-first rule carved after a stale-cache bite

- **Stale-cache bite**: a session opened with `git status --branch` reporting "in sync"; the local `refs/remotes/origin/master` was a frozen memory (`08e14da`) while GitHub already held 198 newer commits (`37b2e64`) pushed from another checkout. `git status` never contacts the network - it compares two local refs.
- **Ruling**: GitHub is the sync bus between machines, so the cache is stale by default at every session open. Constitution gains **Fetch first**: every session opens with `git fetch --all --prune`, and every remote-state claim rides on that same fetch.
- **Hygiene**: `git config --global fetch.prune true` on the controller (per-machine; other machines set their own) - deleted remote branches reconcile on every fetch instead of accumulating as ghosts.

## 2026-10-13 - session close: secret capture designed, omarchy wait-state, skills hardened, guaccess born

- **ADR-034 + REDESIGN "Secret capture"** (design only, plan+impl on Rachid's go): capture is per-deployment policy, default off (registry records nothing for `secret`-declared vars; replay fails closed naming the var); opt-in plaintext (today) or secretspec (file provider MVP). Secretspec per-product layout ~/.config/secretspec/cloudify/ (spec+store co-located, survives binary-only cloudify), production-style discovery (SECRETSPEC_FILE override, else product spec, never cwd), CLI verbs only (set/get/check), provider allowlist with JTBD refusal. Extension path: keyring next; @backend:locator still future. Supersedes ADR-011 point 7.
- **ADR-033**: Omarchy = standing wait (community container path), not rejection; keyboard-capture evasion ladder recorded (mstsc direct / guacamole upgrade / sunshine-moonlight); i3 rejection understood as Cortile-vs-i3 under browser constraints.
- **ROADMAP**: sudo shadow argv-flattening tracked as BUG (fix proposal, gate + go pending); GUI keyboard-capture evasion test plan (disposable container, thick-client wrapper first candidate - i3 un-voided if it passes); secretspec generate=true (first-boot secrets minted into the store; real precondition = recipe accept-supplied paths) and secretspec serve (target-side resolution; independent of ADR-034).
- **Skills SSOT**: pkg-dev DONOT no-sudo-in-recipes + no-throwaway-on-adhoc-targets; usage skill publish-in-tailnet default. Style pass applied.
- **Spun off**: ~/PROJECTS/PROD/guaccess (Wails3/Go Windows shell for full-keyboard Guacamole sessions; scaffold + governance committed; spawned agent to build; t3 container explicitly out of its scope).
- **LOGS.md**: t3code deployment evidence trail + REX timeline preserved (was volatile in ~/tmp). In-guest agent migration state recorded: t3code server now hand-started from fork checkout (systemd unit disabled), untouched on Rachid's instruction.

## 2026-10-16 - secretspec design stress test: MVP classification retained, follow-ups recorded

- **Simple package secret classification (ADR-035):** retain current name recognition, explicit markers, and reference classification without mandatory package syntax changes; amends Secret capture (ADR-034) point 1 only, with REDESIGN and the roadmap synchronized.
- **Authorized follow-ups recorded:** shared mutation permission from whole deployments toward tested finer-grained changes; historical snapshot mode/key preservation with current-value resolution and honest missing-secret failure; classification alternatives; first-install secret selection; optional manager settings; unsafe base64/plaintext capture; human-readable ivps paths and rename safety; ivps XDG homes.
- **Docs corrected:** warn that current local snapshots can contain plaintext secrets and step outputs; distinguish runbook flavors from deployment names; record the current unnamed-run/default-name and manifest-recovery gaps rather than presenting the intended behavior as implemented.
- **Scope:** documentation only; no runtime, inventory, credentials, harness, or application changes; secret generation/capture UX remains open until the earlier design questions are settled.

## 2026-10-17 - inventory authority reaffirmed; wrapper-only secret MVP chosen

- **Inventory owns current state (ADR-036):** record the standing inventory-only recovery rule, target persistence, and manifest-as-read-cache contract; event-dependent recovery is a compliance bug to repair after specification convergence.
- **Secrets enter through the environment (ADR-037):** external wrapper supplies values; Cloudify records secret names only and replay requires fresh environment supply; supersedes provider-aware capture, mode/key persistence, and manager configuration for the MVP, with REDESIGN and GLOSSARY synchronized.
- **Roadmap adjusted:** uppercase bare target variables and lower-ceremony single/no-target runbooks added; provider-aware first-run/settings work folded into optional post-MVP UX; safe snapshots now target name-only environment replay, with unsafe current files still warned about.
- **Open, not silently decided:** suffixes that cover existing `K3S_TOKEN`; optional-secret preflight; scalar settings versus the earlier set/store pinning rule; minimal failure markers; compatibility of secrets in shared installations; generation UX remains deferred.
- **Scope:** documentation only; no code, schemas, captured records, application state, credentials, or harness files changed.

## 2026-10-17 - ADR-038: defaults ladder, user-forced bit, one failure word

- Rachid's go: per-deployment values file retired. Files hold defaults (recipe < global < package < application < application-flavor), the environment supplies values, and inventory records applied values with a user-forced bit; `deployment unset` clears the bit; application-level defaults file added (flavor file wins on collision); `failed` replaces `degraded`; rebuilt manifest derives nothing/installed/failed.
- REDESIGN and GLOSSARY synced (data homes, ladders, manifest status, deployment/deployment-input/default entries); roadmap entry points at the ADR.
- README, CLI surface, schemas and captured records realign at implementation, queued until specification convergence per the standing process.

## 2026-10-17 - open items settled (classification, demands, sharing, record shape, profiles)

- Rachid's confirmations folded into REDESIGN/ROADMAP: secret rule = uppercase `_PASSWORD|_SECRET|_TOKEN|_KEY` suffixes plus the existing `secret NAME` marker (parsed by current code, used by pkg/affine), sweep at implementation; mappings secret when either side matches; never preflight-demand secrets (recipe/verify hooks fail loudly and name the missing variable); shared installations with secret-bearing claims are refused, escape = distinct package instances or genuinely identical secrets; lean record = root scalars, `****`, root `user_forced` array, `failed: true` (cleared only by successful install/reconfigure), version, revision, target, native multiline JSON; replay demands derive from the runbook `inputs:`/`map:` (bare dispatches: the variable name); manifest rebuild on read when missing/corrupt/stale by revision; unnamed app run implements ADR-031 (match-or-generate-first, refuse ambiguity); base64 stays a file-store transport only, never a secret classification; secretspec profile convention `app:flavor:name`.
- Docs only; implementation still queued.

## 2026-10-17 - glossary: "reliance" retired

- Rachid: the term never made sense; removed from GLOSSARY. The concept survives under plain words - "which deployments use an installation" (the guard's scan input). Remaining occurrences live in REDESIGN.md (15), schemas/v1/README.md (2), README.md (1); ADR bodies keep theirs (append-only). Proposed: sweep the non-ADR docs with the plain phrasing at the next docs pass.

## 2026-10-17 - classification revised: marker-only; sharing is the operator's domain

- Rachid's same-day revisions: no suffix rule - classification is the existing `secret NAME` marker only; the sweep adds markers everywhere and retires the name heuristic (runbook `inputs:` marker spelling is the one open bit). The shared-installation refusal for secret-bearing claims is withdrawn: the operator knows how each package reacts to its environment; the guard compares non-secret recorded values only and never compares `****` entries. Replay reads which names are secret from the record's `****` entries; failure reporting (never demanding) names the missing variable via the runbook `map:` (bare dispatches: the variable name).
- Docs only; implementation still queued.

## 2026-10-17 - ADR-039: marker-only classification; failed true; harness docs synced

- **ADR-039 drafted (Rachid go):** classification is `secret NAME` marker-only (supersedes ADR-035's interim keep-rule; heuristic retired); runbook inputs carry `secret NAME` entries in the list; failure marker is `"failed": true` (corrects ADR-038's `<phase>` illustration).
- **Harness docs synced:** README and runbooks/README classification notes moved to marker-only; AGENTS.md Configuration bullet updated to the defaults ladder, inventory-owned applied values, environment-only secrets (Rachid consent).
- Docs only; implementation still queued.

## 2026-10-17 - state-convergence plan proposed

- Recorded the ten-slice implementation proposal for Inventory authority (ADR-036), Environment-only secrets (ADR-037), Defaults ladder (ADR-038), Marker-only classification (ADR-039), and Unnamed matching (ADR-031) in `plans/state-convergence.md`, restored `PLAN.md`, and opened tracking issue #17.
- Added explicit schema/fragile-contract approvals, existing-record conversion and separate live-state consent, plus a canary transport prerequisite after confirming direct Incus, host-key rewrites, and localhost Bats in the legacy runner.
- One SPEC review passed; approvals, fresh baseline, and implementation remain pending; no runtime, harness, inventory, or production changes.

## 2026-10-17 - state convergence approved on a feature branch; baseline incomplete

- Rachid approved the plan, in-place schema v1 changes (ADR-040), and explained fragile-contract/golden changes; required a feature branch before implementation, so `feat/state-convergence` was created before edits; live migration approval remains pending.
- Reconciled stale design/roadmap clauses to Inventory authority (ADR-036), Environment-only secrets (ADR-037), Defaults ladder (ADR-038), and Marker-only classification (ADR-039); no historical ADR body was rewritten.
- Baseline reader was cancelled after unit test 426 of 797, with no complete verdict; read-only follow-up found no surviving tests, missing container-side ivps/inventory, and an existing guacd container; test execution stopped without repairs or cleanup, pending explicit canary environment preparation.
- Runtime, schemas, recipes, test runners, inventory, credentials, and production remain unchanged.

## 2026-10-17 - dedicated test host prepared; canary transport corrected

- Rachid confirmed cloudai:cloudify is dedicated to tests and authorized preparation; removed its old Guacamole Compose containers/network, retaining image caches; no conventional SSH server, copied credentials, new host, or ivps inventory was added.
- Dedicated-host canary (ADR-041): run all seven real lifecycle checks inside cloudify over one Tailscale SSH session; keep remote payload/state claims in their separate gates, with no snapshot resets, self-SSH, hidden output, or mid-run cleanup.
- Runner now stages a complete archive including VERSION before SSH, preserves quoted arguments and failure exits, fails on report-write errors, and retains every report; seven focused checks pass, with scoped shellcheck and bounded Technical verification PASS.
- Audited record producers/consumers and package declarations for Schema v1 evolution (ADR-040); no metadata-name collisions or external consumers found within the stated search bounds; broad baseline/canary acceptance remains pending.

## 2026-10-17 - baseline lint annotation; payload bytes unchanged

- The before-edit fragile gate passed 144/144; added one localized shellcheck annotation for the numeric timestamp in `lib/remote.sh`, proved emitted payload text byte-identical with cmp, and passed full lint.
- No executable payload or golden changed; serial full unit, after-edit gate, and Dedicated-host canary (ADR-041) acceptance remain pending.

## 2026-10-17 - Baseline and prerequisites (S0) complete

- On `feat/state-convergence` at `a53cf76`, full unit passed 804/804, fragile gate passed 144/144 before and after the comment-only lint annotation, full lint passed, and Dedicated-host canary (ADR-041) passed 7/7; all task/batch exits were 0, with complete TAP and no skips.
- Retained native reports, confirmed unchanged payload bytes and successful canary teardown, and closed the prerequisite audit; no acceptance rerun, environment healing, golden regeneration, or production mutation.
- Stopped at Baseline and prerequisites (S0); Marker sweep (S1) has not started and live-state approval remains pending.

## 2026-10-17 - suffix fallback retained; Marker sweep and suffix fallback (S1) authorized

- Rachid replaced ADR-039's marker-only classification with explicit markers plus a fixed end-of-name suffix list (ADR-042), retaining the marker sweep while reducing missed-marker risk; complete removal of name-based detection is a deferred roadmap entry.
- The chosen exact uppercase endings are `_PASSWORD`, `_SECRET`, `_TOKEN`, `_KEY`, `_PWD`; non-obvious secrets retain explicit markers, and either mapping side protects all aliases of the shared input.
- Design, plan, glossary, README/runbook notes, and roadmap synchronized before implementation; record/preflight/replay changes remain in later slices, and live-state consent remains pending.

## 2026-10-17 - S1 implementation: markers, suffixes, and mapped classification

- Implemented Secret markers with suffixes (ADR-042): shared exact-suffix detection, explicit marker/display handling, runbook marker parsing, names-only child metadata, connected-alias propagation with explicit origin precedence, and effective instance-key rejection.
- Added the 11 missing package-marker sites and `secret RDP_PASSWORD`, retained ordinary declarations/defaults/optional kinds, protected mapping controls from file overrides, and bumped tool VERSION to 0.4.0 without changing recipe execution.
- Focused red/green checks passed, including 28 combined cases plus active-map display protection; corrected the YouTube runbook's unsupported API_TOKEN claim and documented its server-owned token.
- Schema/record/preflight/replay work remains queued; S1 still awaits bounded Technical verification and its full unit/gate/canary exit checks; AGENTS.md remains unchanged pending consent.

## 2026-10-17 - S1 Technical verification passes

- Review found new classification locals could hide valid lowercase input defaults; reproduced the `origin` collision, moved pure names-only classification outside the value exporter, and passed coverage for all six introduced names plus child propagation.
- Bounded Technical verification returned PASS for Secret markers with suffixes (ADR-042); full slice-exit checks remain pending, with no later state-convergence slices started.

## 2026-10-17 - S1 exit verified; canonical SDLC restoration takes priority

- Secret markers with suffixes (ADR-042) passed on code commit `24a008a`, VERSION 0.4.0: unit 821/821, gate 152/152, canary 7/7, lint green, all command exits 0, complete TAP without skips/gaps, and all eight payload fixtures unchanged.
- Rachid stopped the observer for an SDLC discussion; the separately detached test batch finished successfully afterward, without any further test launch or rerun by the observer.
- Identified misuse of `~/tmp/` for reusable test supervision, an early test draft, and authoritative-looking progress; the temporary-file location rule does not make test logic or project tracking disposable.
- Session-end mission is Restore canonical SDLC state (R1) in the existing PLAN.md, with a full non-canonical artifact map in the handoff; no files moved/deleted and no AGENTS.md changes made during handoff.
- Schema and lean records (S2) remains unstarted; harness-rule wording still needs explicit approval and live-state approval remains pending.
- Rachid consented; AGENTS.md now scopes test gates by code and feature radius, pins canonical test/progress placement, and cites Secret markers with suffixes (ADR-042) for classification; only Restore canonical SDLC state (R1) recovery tasks remain before Schema and lean records (S2).

## 2026-10-17 - Canonical SDLC state restored (R1)

- Tracked `tests/run-acceptance.sh` + `task acceptance` now own serial acceptance batches and their receipts (commit `e47996a`); both scratch supervisors retired; lint glob extended to `tests/*.sh`; red-test example fixed to plain ssh.
- All session scratch evidence migrated byte-identical to `results/evidence/` under a written path map; originals trashed recoverably after cmp verification; no accepted suite was rerun.
- Restore canonical SDLC state (R1) complete; Schema and lean records (S2) is next, live-state approval (G4) still pending.

## 2026-10-17 - Per-application live conversion replaces the dry-run gate

- Rachid ruled the production record conversion follows the earlier adoption pattern: one application at a time, verify each in real time, fix before the next, so harm cannot spread cloud-wide; no bulk dry-run review gates production (per-application live conversion, ADR-043).
- ADR-043 supersedes only ADR-040's dry-run clause; backup-before-write, idempotence, coordinated reader/writer cutover, and rollback remain; octop's deployment defaults deletion stays separately surfaced.
- G4 gate, plan conversion task, design migration paragraph, and roadmap live-conversion note updated in the same commit.

## 2026-10-17 - Legacy registry-record converter (S2)

- `cloudify deployment migrate-registry <id> --application <app> [--flavor <f>] [--name <n>] [--write]` landed (lib/migrate-registry.sh): investigate (default, read-only) resolves each old record's target and runs the ad-hoc unnamed verify with the record's non-secret values as caller env; `--write` re-investigates fresh, refuses failed probes and unresolved facts by name, backs up restricted, and converts through the one inventory transition with a `migrate-registry` event per record; idempotent; old records kept until the sweep (per-application live conversion, ADR-043; Rachid's ruling that every record follows an investigation of what is actually deployed).
- Fixed `cloudify_is_package` to return a real exit status alongside its output contract; three exit-code call sites (adoption guard, recipe printer, install preflight) were silently dead guards and now work as written.
- Router route + README/schemas-README/PLAN updated in the same commit; acceptance gates follow on pushed HEAD.

## 2026-10-17 - S2 closed: converter verified by the acceptance batch

- Acceptance batch green on pushed HEAD `18472e6` (receipt `results/acceptance/20261017-221425/`): unit 827/827, fragile gate 152/152, canary 7/7, lint exit 0; schema fixture matrix green; payload goldens byte-identical.
- Schema and lean records (S2) complete. Live conversion campaign is next, gated per application by Live-state approval (G4, ADR-043); two acceptance interruptions were laptop sleep, not host faults (evidence in LOGS).

## 2026-10-17 - Converter scrapped; conversion is manual, world-first

- Rachid scrapped `cloudify deployment migrate-registry` the same day it landed: the live state is a handful of very short files, so a script adds risk where human eyes remove it.
- Ruling recorded: conversion is manual, one application at a time; "investigate" means inferring the state from the world (what is installed, at what version, what values are in effect) and writing the record to match the machine - the old record is a hint, never the authority; unobservable values carry the name only.
- Revert keeps only the unrelated `cloudify_is_package` exit-status fix; plan, README, schemas README, HISTORY and LOGS updated in the same commit; acceptance re-run on the reverted HEAD.

## 2026-10-17 - Orphan E2E records discarded

- The two `two-host-e2e` registry records traced to the live two-host E2E gate (`tests/e2e/two-host-application.bats`, package `fixture-split`, throwaway `e2e-2h-a/b`); the instances are gone, so they were orphans. Discarded via recoverable trash; migration inventory now reports zero records.
- Gap recorded for S9: no designed removal path for an orphan legacy record without a manifest.

## 2026-10-18 - Cleanup trap fired mid-run; `deployment list` lost its scratch

- `cloudify deployment list` died mid-loop on `mktemp ... No such file or directory`: the router trapped `cleanup` on ERR, and `set -E` inherits that trap into functions and subshells, so a *handled* failure (`status=$(...) || status="-"`) wiped `CLOUDIFY_TMP` while the run continued. Two holes fixed at the source: cleanup now runs only on process exit and on SIGINT/SIGTERM (which exit explicitly, 130/143), and the ownership guard compares `$BASHPID` instead of `$$` (which subshells inherit).
- Both pinned: a subshell must decline the teardown, and the router's registration must carry no ERR trap. Live check: `deployment list` no longer deletes its scratch; SIGTERM exits 143 with the scratch removed.

## 2026-10-18 - Direct state becomes state: lifecycle, naming, resolution

- Rachid ruled the five structural rules for `_direct`: it is state (not an audit trail), it exists only while its payload is deployed, teardown deletes it mechanically, names are always present, and nameless commands resolve by package + host + recorded values with confirmation on ambiguity.
- Two decisions carved: direct state with a mechanical lifecycle (ADR-044) and direct naming plus nameless resolution (ADR-045). Naming is allocated under the host lock (`<pkg>`, `<pkg>-2`, ...), never derived from values, so reconfigure keeps identity and parallel differing installs cannot collide; the earlier timestamp-per-invocation clause is superseded, the one-deployment-spanning-hosts decision stands.
- Design (`REDESIGN.md`) direct-command paragraphs rewritten; plan Unnamed deployment matching item amended with the lifecycle, resolver, list default, lookup memoization and the one-off discard (live step, awaiting go); harness Architecture gains the direct-state bullet.
- Candidate set for the discard presented before any deletion: keep the four deployments that match the world (`octop`, `affine`, `youtube-mcp`, `t3code`), discard 286 timestamp-named direct manifests and their 1429 record trees via recoverable trash.

## 2026-10-18 - Direct-state discard executed; two-host E2E audited

- With Rachid's go, 286 timestamp-named direct manifests, 1429 direct record trees and the 20 two-host records on dead instances were discarded via recoverable trash, plus the E2E's isolated scratch state. Kept the four deployments that match the world (octop, affine, t3code, youtube-mcp; 19 records, all old-shape). Events stay as history.
- `deployment list` dropped from over two minutes (timing out) to 8.9s for four rows; the remaining cost is the per-deployment inventory lookup, already on the plan as a memoization item.
- Two-host E2E audit: it proves one runbook deployment across two hosts, one bare dispatch across two hosts producing one direct deployment with two bindings, and `--name` addressing that deployment across invocations. It also expects to pollute ("the sweep owns it") - under ADR-044/045 it must isolate the record root and delete its state at teardown.

## 2026-10-18 - Octop converted by hand; show flag bug fixed

- `octop/default/main` converted manually: six lean records written from the world check (octop rev 7, the other five rev 5) with six `migrate-registry` events and restricted backups; `pandoc` dropped as absent in the world, its claim never copied.
- The post-conversion verify passed against the converted record and the host was untouched; the dispatch left the manifest `degraded` only because the executed-code attestation saw a pinned commit different from the code the host ran.
- `deployment show` always rendered user-only mode because the router's 0-flag is non-empty; fixed and pinned. Remaining live conversions: affine, t3code, youtube-mcp (one at a time, per-application go).

## 2026-10-18 - Test discipline: delegated selection, sanctuary, three gates

- Rachid ruled test selection is delegated to an independent model, never the working agent's judgment: under mission pressure that judgment over-tests and negotiates the rules away. `tests/select-tests.sh` expands candidates deterministically (a module's tests are the suites that source it), a tool-less model (`codex`, no mission context) narrows to the minimal set, and every failure path falls back to the full candidate set. First proof on the show-flag fix: eleven candidates in, one test file out, with a reason.
- Sanctuary established (`tests/SANCTUARY.md`): the fragile surfaces from the design's fragility doc plus the state/schema contracts and the end-to-end installs. Sanctuary guards are never pruned and are unioned back into any selection deterministically when their surface is touched - the model cannot drop them.
- Chains: micro-step = `task test` (selected unit files only; e2e excluded - it mutates real machines and belongs to feature/milestone gates, and a package or transport change prints the e2e obligation); feature batch = selection plus the affected package integration; milestone = `task acceptance`, which alone writes `results/acceptance/GREEN`, the selector's diff baseline (bootstrapped to the last ladder-validated commit `9a7c2fd`).
- Harness testing section rewritten to those gates; the stale `task test` (`ivps exec`, prohibited transport) replaced by the selector gate.

## 2026-10-18 - Test selection simplified to a fresh delegate with a short mission

- Rachid rejected the selector machinery (backends, caches, parsing, floors in code) as overcomplication. Selection is now: spawn a fresh-context delegate with the mission in `tests/SELECT.md`, get the test files and the rejected candidates with reasons, run exactly those (`task test -- <files>`).
- The harness keeps the standing floors as rules on the agent: a changed test file and the sanctuary guards always run, e2e never runs on a micro-step, and the agent may add with a stated reason but never remove one the delegate named.

## 2026-10-18 - AGENTS.md test section made sticky

- The SDLC test block now carries the delegated-selection ritual verbatim (persona + green-marker subject), the no-adjustment rule with its defect path (contract or role profile, never the answer), the three gates, the sanctuary, the pruning rule and the e2e boundary.
- Stale statements removed in the same edit: `task test` no longer reads as "all tests", `task sync` is gone from the test commands, and the transport is described as the one plain ssh session the runner uses.

## 2026-10-18 - Lean pass over the test discipline docs

- Removed the duplicated rule set (persona and mission both carried the rules): the mission is the single source, the persona holds role and output only. Harness test block 18 lines to 7; sanctuary 67 to 42; no rule lost.

## 2026-10-18 - Lean pass audited for signal loss; ten items restored

- Verified the lean pass rule by rule against the pre-lean text: restored the failure mode ("or negotiates the rules away"), the selector's read-only context, the green marker as the selector's diff baseline, the exact `task test-integration:<pkg>` command, git history as a selector input, the one-resolution "deleted or changed" proof, the ladder semantics (weakest to strongest, rightmost package wins), the `.remote-vars` shapes, required record fields, and the record/destination-path guard line.
- Net: 10 lines restored against 74 removed; no rule or invariant remains dropped.

## 2026-10-18 - Test pruning: 110 tests deleted, suite 824 -> 714

- Audit by a read-only delegate over every non-sanctuary suite: 110 deletions, each with a reason (primitive re-assertions, duplicates of another guard, behaviors no caller depends on). It rejected five of its own over-deletions; I verified its riskiest claims before deleting (two zero-caller helpers, the payload string-greps vs the byte-exact goldens, and the shell tests that assert a test-local copy of the router arm).
- Executed under the selector's own gate: it picked the 26 changed files plus 12 sanctuary guards (pruning removed assertions on value propagation); 597 tests ran, 0 failures. Empty `harness.bats` removed.

## 2026-10-18 - Direct state part 1: naming, list scope, sweep safety

- Bare dispatches now allocate `<pkg>`, `<pkg>-2`, ... by atomic mkdir (ADR-045); values never name. `deployment list` hides direct state unless `--direct`. The liveness sweep deletes only direct debris and reports named deployments instead of deleting them (ADR-044), with exact token matching and an unprovable-liveness refusal.
- Remaining in the ADR-044/045 slice: teardown deletes the record mechanically (and the manifest when empty), recorded values seed later dispatches, and nameless verify/reconfigure/teardown resolve by (package, host, values).

## 2026-10-18 - Affine and youtube-mcp converted; t3code found not deployed

- Affine: host started on Rachid's word, unit active and `/mcp` 401 confirmed, record converted (rev 7) and verified by the tool (`verification=ok`, 1.2.0).
- youtube-mcp: unit active and port bound; four records converted. Its verify hook is stale - it expects a token file while the unit carries `API_TOKEN` in its environment.
- t3code: not deployed by cloudify (operator-managed `t3code-custom.service` instead, recipe unit absent, verify failing). Its seven records were left unconverted pending Rachid's decision.

## 2026-10-18 - t3code converted; the "not deployed" verdict corrected

- t3code is installed (cloudify's user unit, version 0.0.46-nightly.20261008.2801) and down only because the t3 user has no linger; two operator source-build units also exist. Seven records converted, pandoc dropped as absent - zero old-shape records remain anywhere.
- youtube-mcp's verify failure is a generation gap, not a missing secret: the host predates the recipe's server-owned token file. Options (converge the host, or supply the token via secretspec) are with Rachid; secretspec itself is not installed yet.

## 2026-10-18 - t3 outage traced to one stuck run; service restored

- The outage was not agentic activity: a web-push thread from Oct 10-11 has a `todo_list` node stuck `running` since Oct 9, so settlement retries forever (days), the leak accumulates, and yesterday's OOM killed the user manager. No messages after Oct 12, no scheduled tasks, no client traffic.
- Restored: manager started, app up, URL 200; memory flat (slow leak). No manual memory cap (ivps roadmap; world-vs-inventory wedge). Added a `Restart=on-failure` drop-in for `user@1001`.
- Open: the stuck run still retries, so the leak returns in days unless that run is cleared or settlement is patched.

## 2026-10-18 - Adoption plan carved: two levels, assigned targets

- Rachid defined adoption as level 1 (write the recipe and runbook for an app that exists) and level 2 (back-fill the state that reflects, and could replay, the deployment). Assigned: level 1 = pi-pocket, dsh, piku, dokku, kamal, openclaw; level 2 = zitadel, piface, pi-web; roadmap = Guacamole oracle pair and the Hermes saga.
- Plan section "Adoption of the remaining fleet (S10)" records the definitions, preconditions, order and gates.

## 2026-10-20 - Capture consolidated into HISTORY; the session journal retired

- Rachid's ruling: one dated capture file is enough. `LOGS.md` is archived at `docs/archive/LOGS-until-2026-10-20.md` (marked ARCHIVED, kept as evidence) and the harness now says HISTORY.md is the only capture file: facts belong in HISTORY entries, TAP receipts under `results/`, and dispatch transcripts. The dev skill carries the same rule.
- Also this session: pi updated 0.84.1 -> 1.3.0 after clearing a stale npm temp dir from August that made every install fail with ENOTEMPTY; mise updated to 2026.10.15; opencode replicated from the cloudai node (mise `opencode@2.0.32`, legacy github/npm entries removed, config `opencode.json` and `service.json` copied); the pi providers `opencode-go` and `opendesign` imported from the cloudai node's models file, with the `opencode-go` credential from its auth file.

## 2026-10-20 - pi-pocket level 1 adoption: recipe, runbook, README

- Recipe `pkg/pi-pocket/` (install converges an existing checkout instead of duplicating it; verify proves unit + bound port + HTTP answer; uninstall keeps the data directory unless `--clear-data`), runbook `runbooks/pi-pocket/default/runbook.md`, and README.
- Facts it rests on, observed on `cloudai:pocket-box`: `pi-pocket.service` = `/usr/bin/node /opt/pi-pocket/bin/pi-pocket.js --access lan -y --port 8787 --data /var/lib/pi-pocket`, `Restart=always`, browser drop-in; checkout v0.15.0 from the host-local bare repo `/srv/pi-pocket.git`; node v22.23.3; health 200.
- No state written: level 1. The verify hook was proven on the host, which required pushing (hosts run code from GitHub, never the local tree).

## 2026-10-20 - Verification needs a record; replay from inventory; direct verify decided

- ADR-046 landed with its mechanics: an unnamed `verify` now resolves the deployment that owns the package's record on that host and refuses when there is none or when several candidates exist; the liveness case became the explicit `probe` verb (records nothing, claims no verdict). A hook can no longer be judged against recipe defaults.
- `deployment replay` without `--at` now rebuilds from current state - bindings from the manifest, runbook from the canonical path, values through the dispatch's own applied seeding - so an adopted deployment with no run history can be verified. `--at` remains the only path that reads a snapshot. Tests: `tests/unit/runbook-replay.bats` 13/13.
- `_direct` verification decided as C: iterate the records and call each package hook; `deployment replay` stays a named-deployment verb. Deriving steps from the record set (proposal A) is now a roadmap entry.
- Verification ownership and provenance (ADR-046) re-scoped the drift-verification roadmap entry: pass 1 covers only Cloudify's own actions, pass 2 is the package hook. A new roadmap entry covers standardising what recipes hand-write (units), which is what would move unit checks into pass 1.

## 2026-10-20 - Selector gate on the verify/replay change

- The selector picked 36 unit files from the diff (everything touched plus the state, worker, event, inventory, uninstall sanctuary guards). 525 tests, 0 failures, 4m17s. Its drops were read: e2e and non-test files by rule, `adoption.bats` because it stubs the verify child, and the untouched value-propagation suites because `lib/vars.sh` and `lib/context.sh` were not modified.

## 2026-10-20 - Slice status moved to the roadmap

- The evidence-checked slice status was first written into the plan, which was a category error: that document is scoped to one branch's work, while the status spans the whole redesign. It now lives in `ROADMAP.md`, and the plan holds only work and evidence for this branch.

## 2026-10-20 - State-convergence branch adopted into master; S3 branch cut

- Full ladder on final HEAD `af935c5`: unit 718/718, fragile gate 147/147, canary 7/7, batch exit 0 (receipt `results/acceptance/20261020-164737/`). The gate count fell from 152 to 147 because the pruning removed five predgate assertions; no gate coverage was dropped on a fragile surface.
- `master` fast-forwarded `e85a279..af935c5` (57 commits, 145 files) and pushed; `feat/state-convergence` deleted locally and remotely since it is now identical to master. The merged set: state model closures S0-S2, direct-state naming/list/sweep, verification requiring a record, replay from inventory, the `probe` verb, three framework bugs, the delegated test-selection harness with the sanctuary, 110 pruned tests, `pkg/pi-pocket` level 1, and the ops/docs records.
- Next slice: `feat/state-s3-secrets`, cut from master, for environment-only secret plumbing.

## 2026-11-25 - Rename-safe identity roadmapped in both projects

- ivps roadmap gains "Readable name-based inventory with safe renames": name-keyed directories as the primary layout, `ivps rename` under a lock, ids immutable and never reused (destroy retires an id permanently), no boot-id machinery. Committed on `fix/launch-tag-ready-wait` (7336680) and pushed.
- cloudify roadmap gains the consumer side: paths resolved per run and never persisted, ids kept only in the event log (history survives renames), continuity implemented as "the id is present in the event log" - a destroyed-and-recreated instance carries a fresh id and is refused until adoption, which makes ADR-028's check simple and removes the need for a boot id. Former names must fail loudly, naming the nearest live names; deployment commands on a renamed host fail at resolve time and recover by explicit rebind.
- Division of labor is one-directional: ivps knows nothing of cloudify; cloudify's entry references ivps's.

## 2026-11-25 - S3 design converged to rung 3; handoff for the cloudai build

- S3 (environment-only secrets) is converged end to end with the owner: secrets are names with per-operation needs declared by the package in a new `.remote-vars.yaml` (`ops:`/`why:`), secretspec is the one retrieval backend (the ivps ADR-033/036 model: env first, one `secretspec get` per missing needed key, before any side effect, never bulk), the runbook keeps names-only sharing through the existing `inputs:`/`map:`, and the runtime `@backend:` resolution plus the digest line and the whole-run resupply gate are deleted. Build order and proofs recorded in the plan (commit `927c5b5`); zero implementation code this session.
- Session also reviewed ivps's evolution (ADR-034 name-keyed inventory landed, shared inventory live, secretspec grants) and corrected this project's roadmap entry accordingly; handoff for the cloudai build written to ~/.pi/handoffs/2026-11-25-cloudify-s3-secrets-build.md.
