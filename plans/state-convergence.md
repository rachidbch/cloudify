# State convergence

Status: approved for feature-branch implementation; live-state mutation remains gated.
Date: 2026-10-17.
Tracking: [State convergence (#17)](https://github.com/rachidbch/cloudify/issues/17).

## Outcome and authority

Implement Inventory owns current state (ADR-036), Environment-only secrets (ADR-037), Defaults ladder (ADR-038), Boolean failure marker (ADR-039), Secret markers with suffixes (ADR-042), and Unnamed deployment matching (ADR-031).
The settled contract is in `PRD.md` (named `REDESIGN.md` until 2026-12-07); this plan applies the final 2026-10-17 decisions, not superseded clauses in earlier ADRs or stale design paragraphs.
Do not reopen the settled design or implement Host origin and continuity (ADR-028).

A fresh controller with recipes/runbooks, synchronized ivps inventory, and caller-supplied secret environment variables must continue current deployments without local manifests, events, or run snapshots.
Files hold defaults; the environment supplies values; inventory records applied values.

## Approval gates

### XDG package register cutover

- [x] Prepare the read-side change and review it against the private package register.
- [x] Use Cloudai's existing GitHub access for its two checkouts and release the tool as `1.0.0`.
- [x] Verify Cloudai's register under the account that runs Cloudify before merging the tool. The register is at `34d16a4`, and the read-side branch listed packages from it.
- [x] After the read side is deployed and verified, remove the duplicate tool-repo recipes. Cloudai ran `1.0.0` from `master` at `23ed8a7` with all 97 register entries listed first.

The read-side change keeps the variable ladder, declaration shapes, dispatch context ownership, payload bytes, and payload transport as specified in `docs/FRAGILE.md`.
Only the directory from which recipe metadata is read changes in the fragile modules.
`task gate` must pass with the existing goldens.
The test runner stages the register alongside the tool in its existing one-session transport and uses the deployed plugin interface to prove the fixture can be found.
Use the register revision paired with this branch.
The initial register seed predates the tool's YAML declarations and per-package working-secret files.

### State convergence

- [x] Plan approval (G1): Rachid approved this plan, including the test-transport prerequisite and explicit existing-record conversion.
- [x] Schema approval (G2): Rachid approved changing `schemas/v1/` in place, retaining `schema_version: 1`, and updating its validator and fixtures rather than introducing v2 (Schema v1 evolution, ADR-040).
  Recommendation: in-place v1 because no external consumers are reported; confirm that assumption before changing schemas.
  This is an incompatible record change even with the same schema version; back up and explicitly convert existing records, never silently accept both shapes at runtime.
- [x] Fragile-contract approval (G3): Rachid authorized the named declaration, ladder, classification, and seeding changes plus their pinning tests.
  Authorize payload-golden regeneration only for explained export differences caused by these approved changes, not blanket acceptance of arbitrary byte changes.
  All unrelated payload and shadow goldens must stay byte-identical.
- [ ] Live-state approval (G4): approve each per-application live conversion before it runs - one application at a time, backup before every write, verify before the next (per-application live conversion, ADR-043); deleting octop's deployment defaults file stays a separately surfaced decision.
  Plan approval does not authorize any production mutation, adoption, restart, or credential change.

Record each approval here before crossing its gate.
Any newly discovered contract change needs a new explicit go.

## Contract to prove

- Classification comes from `secret NAME` markers or exact uppercase suffixes `_PASSWORD`, `_SECRET`, `_TOKEN`, `_KEY`, `_PWD` (ADR-042); either qualifying mapping side protects the shared input and all aliases.
- Complete removal of name-based recognition is a deferred roadmap item, not part of this implementation.
- Secret values come only from this invocation's environment after names-only mappings; no provider lookup, digest demand, secret preflight, or snapshot-secret restoration.
- Missing secrets may fail recipe/verify hooks; diagnostics name the original runbook input through `map:`, or the package variable for a bare dispatch.
- Inventory, events, and safe snapshots record secret names as `****`, never values, digests, provider locations, or `redacted` flags.
- The guard compares only the package's own declared non-secret recorded values; it never compares `****` entries or refuses sharing solely because secrets exist.
- `@base64:` is file-store multiline transport only; ordinary decoded scalars remain ordinary inventory values.
- Lean package records contain root applied scalars plus `target`, `user_forced`, optional `failed: true`, `version`, `revision`, and the approved schema-version field.
- Identities derive from the inventory path and parent identity records; `_direct` records use target `direct`.
- Records have no `applied` wrapper, `health`, `last_attempt`, per-value source metadata, or digest fields; multiline settings are native JSON strings.
- Failed operations preserve confirmed settings and set `failed: true`; only successful install/reconfigure clears it, never passing verify.
- Defaults resolve recipe < global < package < application < application-flavor < caller environment; a present empty entry remains a claim.
- Reconfigure resolves environment > applied user-forced values > file defaults > recipe fallback; non-forced applied values never seed.
- `deployment unset` removes names from `user_forced`, retaining host locks and event-backed updates.
- Replay without `--at` converges inventory; `--at <run>` restores that YAML snapshot's ordinary settings; secrets always come from the current environment.
- Unnamed application runs match proven-identical bindings, ordinary scalars, and secret-name sets; with no deployments generate the first name, otherwise refuse unmatched or ambiguous candidates and name them.
- Manifest reads rebuild missing, corrupt, or revision-stale caches from inventory, never requiring history.
- Rebuilt status is `failed` when a failure marker exists, otherwise `installed` when settings exist, otherwise no word; adopted records rebuild to `installed`.
- Local observation words remain `adopted|installed|reconfigured|verified|failed`; runtime `degraded` is retired.

## Verification and non-breakage

Use `cloudai:cloudify` only, with one plain `ssh root@${CLOUDIFY_TEST_TARGET:-cloudify}` session streaming the tree, running Bats remotely, and returning the SSH exit status.
Load `headless-ssh` before SSH and `cloudify-pkg-dev` before editing declarations; use cloudify/ivps for lifecycle work, never direct Incus without consent.
Do not use legacy `:container` tasks, reset snapshots mid-ladder, remove/reaccept host keys, erase earlier results, or heal an unhealthy test environment.
Stop and report host-key churn, missing prerequisites, probe timeouts, or lost results with raw evidence and a proposed remedy.
Read dispatch logs and TAP raw; no filtering or discarded dispatch output.
Choose timeouts at three times the measured or estimated duration; do not kill a slow mutation without proving no progress.

For each slice: one focused failing test on the target, minimum implementation, passing test, then refactor.
Prove behavior with target-side drivers/manual runs before acceptance; Bats is the completion gate, not the debugger.
Every tool-code slice closes with full `task test-unit`, `task gate`, `task lint`, and `task test-canary`; declaration-only follow-ups also run affected package tests.
Do not repeat full package sweeps per slice; reserve a full sweep for the final milestone and agreed package scope.
Push committed code before GitHub-backed dispatches and run them with `CLOUDIFY_FORCE_UPDATE=true`.
Keep results outside the dispatched tracked tree or excluded from executed-code attestation; retain raw evidence and the command exit status.
Each run retains `results/<suite>.<unique>/report.tap`, with `results/<suite>.tap` pointing to the latest report.
The canary runs all seven real Guacamole lifecycle checks locally inside cloudify; payload/remote-dispatch/inventory claims require their separate transport, state, and batch-exit E2E gates (Dedicated-host canary, ADR-041).

Fragile invariants touched: one resolution per dispatch; first-claim and empty-value semantics; declared-name/mapping gate; 0600 context ownership and cleanup; explicit sorted envsubst allow-list; single-quoted values; stdin-only payload transport; live unfiltered output.
Ladder order and secret classification change only under Fragile-contract approval (G3).
Shadow recursion/password handling, stdin transport, log streaming, and unrelated payload bytes do not change.
Run `task gate` before and after fragile edits and inspect golden diffs individually.

## Ordered implementation

### Baseline and prerequisites (S0)

- [x] Created `feat/state-convergence` before implementation; tracking issue is State convergence (#17).
- [x] Reconciled stale `REDESIGN.md` clauses to the settled contract: secret preflight/open questions, sharing refusal, old record fields, failure semantics, replay source, and obsolete deployment-input wording.
  Synchronize relevant roadmap entries; never rewrite historical ADR bodies or harness instructions without consent.
- [x] Replaced the legacy canary path with one plain Tailscale SSH session running Bats inside cloudify, without Incus, snapshot resets, host-key changes, or self-SSH (Dedicated-host canary, ADR-041).
  Preserved all seven stack lifecycle checks; remote payload and state behavior retain separate gates rather than being claimed by this local canary.
  Seven focused checks pass: VERSION and spaced arguments, exact SSH/Bats failure exits, extraction failure stopping Bats, retained reports, producer failure before SSH, report-write errors, and Docker failures before mutation.
  Technical review used one review/fix pass and one verification pass: PASS.
  The dedicated host was explicitly cleaned before restarting the ladder; no environment healing is part of a test run.
- [x] Fresh unmodified-runtime baseline completed on pushed HEAD `a53cf76`: full unit 804/0, fragile gate 144/0 before and after the comment-only annotation, full lint exit 0, and real canary 7/0.
  Every task and the serial owner exited 0; independent raw TAP checks found no skips, missing/duplicate results, or bailouts.
  Reports: `results/unit.PQgTrWrD/report.tap`, `results/gate.dZVKpqXT/report.tap` (before), `results/gate.Hl6OeCOB/report.tap` (after), `results/canary.q5GLaZbG/report.tap`.
  The payload remained byte-identical; no golden regeneration, environment healing, or acceptance retry occurred.
- [x] Audited existing package-record producers/readers and conversion inputs: worker and state apply, context seeding/projection, adoption, matching, unset/display/delete, replay, registry staging, and migration reporting.
  All 11 package declaration files were checked: 43 declarations, 41 distinct names, no exact collisions with schema_version/target/user_forced/failed/version/revision.
  No schema filename/URL references were found in selected code paths of ivps, its provider/skeleton, cfy, or clibash; this is bounded evidence, not proof of no external consumers.
  The current active-claim guard hook is reserved and matching is not wired; the approved guard and matching behavior must land during Unnamed matching (S7).

### Marker sweep and suffix fallback (S1)

- [x] Audited all 11 `pkg/*/.remote-vars` and six shipped runbooks; added 11 missing package marker sites plus runbook `secret RDP_PASSWORD`, retaining affine's existing marker.
- [x] Added `secret NAME` input parsing without changing the bare-name API; names-only `CLOUDIFY_APP_SECRET_INPUTS` metadata crosses child processes and resets per runbook.
- [x] Shared the exact suffix predicate and marker reader across context/display; marked default mirrors and stored package-variable values are masked unless explicitly revealed.
- [x] Focused contracts prove suffix boundaries, explicit exceptions, fan-out/cycles, either mapping side, dependency markers, stronger caller overrides, child-process propagation, instance-key refusal, and unchanged declaration kinds/raw/source fields.
  Connected-name propagation is O(names + mappings), with no second value-source walk; file stores cannot replace the mapping controls.
- [x] Bumped VERSION to 0.4.0 and verified CLI file output plus the event writer's test override.
- [x] Used focused red/green contracts on cloudify; combined S1-focused run passed 28/28, plus the active-map display regression and affected display checks passed 3/3, with scoped shellcheck and shell syntax clean.
  Full unit/gate/canary remain slice-exit gates, never debugging loops.
  Fragile invariants: one resolution; unchanged three-field candidate and four-field raw/provenance records; declared-destination gate; caller precedence; 0600 context ownership/cleanup; payload export names/order/bytes and stdin transport unchanged.
  S0's final gate is the fresh before-edit baseline; run the gate again at S1 exit without regenerating payload goldens.
- [x] Closed S1 on tested code commit `24a008a` (VERSION 0.4.0): unit 821/821, gate 152/152, canary 7/7, full lint exit 0, Technical verification PASS.
  All suite and batch exits were 0; independent raw TAP verification found no failures, skips, missing/duplicate IDs, or bailouts; all eight payload fixtures remained byte-identical.
  Retained reports: `results/unit.0rL0UNVS/report.tap`, `results/gate.FhYO4QhP/report.tap`, `results/canary.Xr44M3z7/report.tap`.

### Restore canonical SDLC state (R1) - CURRENT SESSION-END MISSION

Rachid stopped the observer to discuss SDLC and requested a restoration-first handoff; do not restart the old loop or begin Schema and lean records (S2) before this recovery is complete.
The detached batch finished independently; historical PID 17044 is gone, and absent scratch completion markers are not failed tests.

- [x] Verified S1's completed command exits and complete native TAP; recorded the facts above rather than trusting stale scratch progress.
- [x] Inventoried session-authored non-canonical files and their roles; discovery map: `/home/rbc/.pi/handoffs/2026-10-17-cloudify-canonical-restoration.md`, with a durable root/source index in LOGS.md under "Canonical restoration handoff".
- [x] Compared every authored scratch test/runner with tracked code: the one-case transport prototype was fully subsumed by `tests/unit/remote-bats.bats` case 1 (six cases); nothing unique to port.
- [x] Consolidated supervision into tracked `tests/run-acceptance.sh` + `task acceptance` (commit `e47996a`): selectable suites, repo-relative receipts in `results/acceptance/<run-id>/`, lifecycle semantics in the script header (batch.current is last-started, never liveness); shimmed-`task` smoke passed for success and early-stop paths.
- [x] Migrated both scratch roots byte-identical (cmp-verified, 32 files) into `results/evidence/s{0,1}/` with the original-to-new map in `results/evidence/MAPPING.md`; scratch progress files are superseded records, no longer authoritative.
- [x] SDLC consent obtained; harness updated: radius-scoped gates and canonical test/progress placement landed in `c4424f2`, classification citation now cites Secret markers with suffixes (ADR-042).
- [x] Validated with the cheapest checks only (bash -n, shellcheck, shimmed smoke; no accepted suite rerun); originals removed through recoverable trash only after byte verification.
- [ ] Leave this one plan and the tracked tree clean, commit/push the recovery, then continue the remaining implementation from Schema and lean records (S2), with live-state approval (G4) still pending.

### Schema and lean records (S2)

- [x] Cross Schema approval (G2), then update schemas, bounded validator, valid/invalid fixtures, record goldens, and documentation together.
  Landed in `1c959de`: schemas evolved in place (lean package-state record, event values as recorded forms), 5+13 and 9+14 fixture matrices green, schema README rewritten.
  The record-contract pins are the schema fixtures; the only byte-exact goldens are the payload ones (tests/fixtures/golden/payload), which stayed byte-identical through the cutover (gate 152/152).
- [x] Cut over every producer and consumer, including worker, state apply, adoption, matching, deployment rendering, and replay/seeding readers; do not land a schema-only incompatible writer state.
  Landed in `04bf366` through `e3845df` plus `9610af8`: writers emit the lean shape, readers (seed, show/unset, matching, adoption, describe) consume it; unit 821/821, gate 152/152, canary 7/7 (runs of 2026-10-17; exact TAP paths in LOGS).
  A first-operation verify failure records `failed: true` with no settings and null version; an off-graph dependency's succeeded line reports its own version while the run degrades; the record slot travels via `CLOUDIFY_RECORD_SLOT`.
- [x] Preserve revision monotonicity, host locks, atomic validated replacement, event identity fields, failure preservation, and the target association.
  The transition still validates before atomic replacement and bumps the revision under the host lock; the lean record keeps target/version/revision/user_forced/failed and drops the per-object event ids (events carry previous/resulting revisions instead); `inventory_check` is schema-validity only.
- [x] Implement an explicit, idempotent old-record conversion with a restricted backup, value-free reports, unresolved-fact refusals, and Git-revert-plus-backup rollback, built for the per-application live sequence (per-application live conversion, ADR-043).
  Rachid's ruling (2026-10-17): the live state is a handful of very short files, so conversion is done manually, one application at a time - a converter script would add risk where human eyes on every byte remove it. Investigation means inferring the state from the world: inspect the host (what is installed, at what version, what values are actually in effect) and write the record to match it; the old record is a hint, never the authority. Where the world cannot show a value, the record carries the name only. A converter command (`cloudify deployment migrate-registry`) was built, gated, then scrapped the same day; its only surviving part is the unrelated `cloudify_is_package` exit-status fix.
  Manual process per app: read the old files; probe the host by hand; back up before any write; write the lean record and its event by hand; verify the app resolves and behaves; report before the next app (Live-state approval G4, ADR-043).
  Derive targets only from proven facts; never invent adopted bindings or success.
- [x] Prove native multiline/empty settings, secret-name-only records/events, first-operation failure, failed reconfigure preserving settings, successful verify retaining failure, and successful install/reconfigure clearing failure.
  Pinned by the rewritten suites: worker.bats (verify-failure first op, settings preservation, failed clear on reconfigure-success paths), applied-seeding.bats (**** demand lines, forced filter), schema fixtures (multiline/empty, first-failure, failed-preserves-settings), matching.bats (marker-only secret compare).
- [x] Close the tool gates and record-golden review.
  Acceptance batch green on `18472e6` (receipt `results/acceptance/20261017-221425/`): unit 827/827, fragile gate 152/152, canary 7/7, lint exit 0; schema fixture matrix green (22 valid / 39 invalid); payload goldens byte-identical - the pins remain schema fixtures + payload goldens. Two acceptance runs were interrupted by laptop sleep (evidence in LOGS); the test host never went red and nothing was healed. The converter removal is re-gated on the reverted HEAD `93f5fd3` (unit 821/821, gate 152/152, canary 7/7; receipt `results/acceptance/20261017-232056/`).

### Secret supply, capture and replay (S3)

Design: PRD.md "Secret supply, capture and replay"; decision: Secret capture to securevault (ADR-047), approved 2026-12-07 one question at a time.
It replaces the 2026-11-25 convergence record for this slice, which contradicted Secrets enter through the environment (ADR-037) without a decision and misread several code facts (reviewed 2026-12-07).

**Starting facts (read 2026-12-07, HEAD `a7d540d`):**
- Twelve flat declaration files exist; one is a test fixture (`fixture-split`). Five places read them directly besides the one enumerator.
- Every dispatch copies every working secret into the remote payload, used or not; the eight payload goldens pin those export lines.
- No prompt in Cloudify checks for a terminal; no ivps call sets script mode, and several hide ivps's error output.
- The resupply check only runs for `configure` and `verify` under a named deployment; uninstall never reaches it.
- Run snapshots store secret literals (mode 0600).
- Teardown does not delete records yet (Direct state lifecycle, ADR-044, is still open in Unnamed deployment matching (S7)), so vault deletion hooks into `deployment delete` now and into teardown when that lands.
- An uncommitted, unreviewed start of the declaration reader (`lib/vars.sh`, `lib/runbooks.sh`, `tests/unit/vars.bats`, dated 2026-12-06) is in the tree; it reads `secret`/`ops`/`why`. It is finished under step 1 with `ops` renamed `needed_for`, or discarded - never committed as is.

**Fragile invariants touched** (docs/FRAGILE.md): one resolution per dispatch; 0600 context ownership and cleanup; caller-environment precedence; payload export names, order and bytes. The payload goldens must stay byte-identical through the whole slice, including the base64-reference golden.

**Before code:**
- [x] Copy the test-selector persona from the laptop to cloudai (`~/.pi/agents/test-selector/`); without it every micro-step runs the whole unit suite. Done 2026-12-07.
- [ ] Live read check through securevault: the owner runs `sudo sv add CLOUDIFY/test/X` and grants it; one `secretspec get X` through a `ref` to that path must return the value.
- [x] Cross-project notes (done 2026-12-08: ivps branch `docs/cloudify-secret-references`, securevault branch `docs/cloudify-usage`, both local; securevault already had value-on-stdin): ivps - its "secretspec is the only secret store" decision and inventory doc say Cloudify will write `@secretspec:KEY` references; Cloudify records `****` names instead. securevault - request a value-on-stdin option for `sv add`.

**Build order** (each item: failing test first, then the least code; selector gate per micro-step):

1. [x] **Declaration file (Package variable declarations).** DONE `005cccb` (2026-12-08). `.remote-vars.yaml` read with yq v4 (version check at start, like ivps); kinds required/defaulted/optional as today; `secret`, `why`, `needed_for`. Sweep the eleven package files and the fixture, move every direct reader of the flat file to the enumerator, rewrite the test fixtures, then delete the flat reader.
   Proofs: yaml and flat declarations enumerate identically before the flat path goes; secret markers read from yaml; an invalid name or a malformed file fails loudly; `needed_for` defaults to install and configure.
2. [x] **Cleanup (Leftover secret plumbing).** DONE `89a6387` (2026-12-08). Delete the digest line (context build, the record-form check, six test files); delete the `@backend:` loader and resolve call, keeping `@base64:` and `@@` as value encodings inside the value reader; any other `@x:` refuses naming the environment and the vault; `vars show --resolve` decodes base64 only; README updated.
   Proofs: base64 golden byte-identical; multiline round trip unchanged; an `@other:` value refuses; no digest field anywhere in the context.
3. [x] **Needs computation and the flag.** DONE `5c469c8` (2026-12-08). One controller function computes a run's needs from commands, packages with dependencies, the runbook map and the deployment's `****` names: name, reason, optional, first or replay supply, vault path. `cloudify --needed-secrets <args> [--json]` prints it and contacts nothing. Working secrets declared in `secret-needs.yaml` beside the script.
   Proofs: a mapped package secret becomes the input name; a verify whose packages do not need a secret lists none; an optional first-supply secret is listed optional, the same secret once recorded is required; the flag makes no secretspec call and writes nothing.
4. [x] **Reading and refusing.** DONE `59a39d9` (2026-12-08). Environment first, then one `secretspec get` per missing name through a per-run 0600 spec with `ref`s; Cloudify's token file exported as `SV_TOKENS_FILE`; terminal detection as ivps; bounded wait with a terminal, refusal block without one; the check runs once per run (runbook: after preflight, before the first manifest write; bare command: before the name is allocated) and exports what it found; the old resupply check is deleted.
   Proofs: environment-present run makes no secretspec call; one get per missing key; missing needed secret refuses before any side effect, naming the input and why, with grant lines and the exact re-run command; verify and uninstall with recorded but unneeded secrets complete; wait and refusal both pinned with a stubbed secretspec (ivps's stub is the model).
5. [x] **Capture.** DONE `0ea2096` (2026-12-08). First-supply inputs: environment or hidden prompt typed twice; with a terminal `sudo sv add` per input before the first side effect, without one a printed store block at the end; overwrite on a new value; `cloudify deployment secret set` for host-generated secrets, recording the `****` name; `deployment delete` deletes the entries (printed without a terminal).
   Proofs: replay after capture reads from the vault; replay with a missing entry refuses naming it; no value in argv, logs, records or events (stubbed `sv` records its argv).
6. [x] **Snapshots.** DONE `7295503` (2026-12-08). Snapshots carry `****` for classified names; replay from a snapshot takes secrets from the environment or the vault.
   Proofs: no secret literal in a new snapshot; replay `--at` with the secret in the vault runs.
7. [x] **Working secrets.** DONE `a7f763c` (2026-12-08; first part `f92a445`). Remote sudo password needed by remote dispatch, `shell` and remote `exec`; git tokens declared by the packages that clone; rclone and restic keys declared by their packages; values read through the vault; payload keeps every export line (empty when not needed for this run). Retire the credentials file and the `credentials` command, and the integration runner's direct reader of the file; the owner moves the values into the vault by hand once.
   Proofs: payload goldens byte-identical; a package that clones refuses without the token, one that does not never asks for it.
8. [x] **Running ivps.** DONE `0ba0b32` (2026-12-08). `IVPS_NO_INPUT=1` on every ivps call; no call hides ivps's error output; an ivps refusal block is relayed with Cloudify's re-run line.
   Proofs: stubbed ivps refusal reaches the user with the replaced re-run line.
9. [x] **Close the slice.** DONE (2026-12-08..11). Ladder green at `c7fb4ef` (unit 754/754, gate 155/155, canary 7/7, GREEN moved, 8 payload goldens byte-identical, VERSION 0.5.0). Live proofs: securevault read through secretspec (2026-12-08); `secret-probe` on the test host (deployment `probe-live2`) - refusal with the Cloudify re-run line, vault replay of ENV/PROMPT/GENERATED all matching, working secrets install-only, plain PASS (2026-12-11, `252543c`+). Full ladder (`task acceptance`), fragile gate, payload goldens byte-identical, VERSION minor bump, README / runbooks README / package READMEs / HISTORY updated, then the owner's live run on one real deployment.

### Defaults ladder (S4)

- [ ] Add application defaults below application-flavor defaults; retire the deployment rung, values-file runtime readers/writers, `vars --deployment` surface, and stored `TARGET_*` bindings.
- [ ] Bind targets from explicit `--target` and inventory-backed manifest state only.
- [ ] Prove every rung, collisions, present-empty claims, deleted defaults, ordinary required inputs, and recipe fallback without exporting mirror text.
- [ ] Verify octop's recorded mirror with a value-free report; back up and delete its live `values.yaml` only after Live-state approval (G4), never touching the application.
- [ ] Close the tool and fragile gates; regenerate only approved and explained payload export differences.

### User-forced seeding (S5)

- [ ] Replace source-label seeding with `user_forced`; environment-applied names gain the bit and ordinary file-sourced names do not.
- [ ] Reconfigure seeds only forced applied values; verify/teardown keep their applied ordinary settings and obtain secrets from this invocation.
- [ ] Change `deployment unset` to array removal under the existing host lock and event commit.
- [ ] Prove forced values survive default changes, unset releases them, deleted non-forced defaults take effect, empty forced values persist, and failed operations do not replace confirmed values.
- [ ] Close the tool and fragile gates.

### Current-state and historical replay (S6)

**Design (2026-10-20, no implementation yet).** Replay without `--at` rebuilds a run from current state instead of from a snapshot, so a deployment recorded by adoption can be replayed and verified with no local run history.

Where each piece comes from:

- **Identity**: the manifest (application, flavor, deployment name).
- **Hosts**: the manifest bindings (slot -> address, node, instance, ssh host). A binding that no longer resolves is a named refusal, never a skip.
- **What to run**: the recorded package set under each binding (`packages/<package>/<instance>/`). The record set is authoritative for which packages exist; a recorded package with no recipe is a named refusal.
- **Steps**: for a named deployment, the canonical runbook's step list, in file order, filtered by the requested phase. For a `_direct` deployment, steps derived from the record set (see the direct-verification proposal below).
- **Values**: recorded ordinary values seed the dispatch; secret names (`****`) take their values from this invocation's environment; each still resolves through the defaults ladder, weakest to strongest. Nothing is compared against recipe defaults (ADR-046).
- **Secrets**: absent from the record down to the name; a missing one fails in the hook and names the input.
- **Provenance**: the replay writes its own events with the phase's `command_kind`; it claims no `application_commit` it cannot prove, and its summary says it ran from inventory.
- **Never**: read an old snapshot when `--at` is absent, and never write values back into records - a verify converges nothing.

Order of work, each proven before the next:

- [x] Red test first: `replay --phase verify` on a deployment whose runs directory does not exist; it now passes from inventory alone (`--at` absent means inventory, no snapshot read), proven in `tests/unit/runbook-replay.bats`.
- [x] Build the step set from the canonical runbook and bindings from the manifest; values reach the hooks through the dispatch's own applied seeding, never from defaults (ADR-046).
- [x] Verification needs recorded state: an unnamed `verify` resolves the deployment that owns the package record on that host and refuses when there is none or when several candidates exist; the liveness case is the explicit `probe` verb, which records nothing and claims no verdict.
- [ ] Prove: a changed recorded value changes what the hook probes; a missing secret fails naming the input; a recorded package with no recipe refuses by name; a binding that no longer resolves refuses by name.
- [ ] Prove the same path for a `_direct` deployment once the direct step derivation lands.
- [ ] Prove historical replay is unchanged when `--at` names a snapshot (its ordinary values win, secrets still come from the environment).
- [ ] Close the tool gates.

### Verifying `_direct` deployments

A `_direct` deployment is a bare package dispatch recorded as state: application `_direct`, flavor `direct`, a name allocated from the package word (ADR-045), one binding per targeted host, and a record per package per host. It has no canonical runbook file - its one-step runbook (`step_id: direct`) exists in the dispatcher, not on disk - and today it writes no run snapshot, so nothing about it can be replayed or iteration-verified.

Proposals, cheapest first:

Decision (2026-10-20): **C now, A as a roadmap entry.** `deployment replay` stays a named-deployment verb; verifying a `_direct` deployment means iterating its records and calling each package hook, and the help text says so. Proposal A moves to `ROADMAP.md`.

- [ ] **C. Chosen.** Implement "verify a direct deployment" as a thin loop over its records: each recorded (package, host) gets its package hook, values from the record. `deployment replay` continues to refuse `_direct` with a message naming this path.
- [ ] **A. Roadmap.** Derive the steps from the record set (synthesise one verify step per recorded package and host, so direct and named share one mechanism). At replay/verify time, synthesize one verify step per recorded (package, host). Deterministic, needs no new artifact, and reuses exactly the "record set is authoritative" rule that replay-from-inventory needs anyway, so named and direct deployments share one mechanism. Cost: the order is synthetic (package name, then host), and a package whose install failed and left no record is invisible to the verify.
- [ ] **B. Rejected for now:** materialise the virtual runbook into the deployment directory at the first dispatch (packages and hosts as a small plan file). Gives direct deployments a real, auditable step list and uniform replay. Cost: a second copy of the truth, which can drift from the records.


Under all three: a `_direct` verify compares against its records (never defaults, ADR-046), and a named package with no record is a refusal, not a default-driven probe.

### Unnamed deployment matching (S7)

- [ ] Replace literal `default` selection with Unnamed deployment matching (ADR-031).
- [ ] Prove generated first name, identical convergence, differing bindings/scalars/secret-name sets, interrupted/unprovable candidates, and ambiguity refusal naming candidates.
- [ ] Direct state lifecycle and naming (ADR-044, ADR-045). DONE (part 1, `c20bdbe`): allocation by atomic mkdir (`<pkg>`, `<pkg>-2`, ...; values never name), `deployment list [--direct]`, sweep deletes only direct debris and reports named deployments (exact token liveness, refusal when unprovable), inventory lookups memoized. REMAINING: teardown deletes the record mechanically (and the manifest when empty), recorded values seed later dispatches, nameless commands resolve by (package, host, values). Original scope: allocate the name under the host lock (`<pkg>`, `<pkg>-2`, ...; explicit `--name` wins; values never name), delete a package's record mechanically after a successful teardown (and the manifest once no records or bindings remain), seed later dispatches from the recorded applied values (caller environment still wins), and resolve nameless commands by candidates (package, host, values): one equal candidate silently, otherwise list and stop, force on the single-candidate case.
  Prove: parallel differing installs get distinct names, a repeated install reapplies the same state, a reconfigure keeps its name, teardown removes the state, a nameless verify resolves and records under resolved state but stays ad-hoc with none, and a liveness sweep never deletes a named deployment's records. `deployment list` shows named deployments by default and direct state on request; memoize the inventory lookup so listing does not pay one CLI call per binding.
- [ ] Discard the accumulated timestamp-named direct state in one deliberate live operation (backup-free; recoverable trash), keeping only deployments whose installations exist in the world; this is a live-state step and needs Rachid's go (the candidate set is presented first; no verification sweep of package payloads).
- [ ] Prove explicit names still converge in place; implement/wire the currently reserved installation guard so it compares only own-package declared non-secret settings.
- [ ] Close the tool gates.

### Inventory-backed manifest cache (S8)

- [ ] Rebuild from inventory on missing/corrupt/revision-stale reads, retain explicit rebuild, and remove event-reference refusal from inventory apply.
- [ ] Prove multi-host/target binding recovery, `_direct` target recovery, failure-only and settings-only status derivation, and adopted-to-installed reconstruction.
- [ ] Run the fresh-controller acceptance scenario with no local manifests/events/runs/default deployment files or secret-manager dependency; rebuild and continue verify/reconfigure/replay from copied inventory and current environment.
- [ ] Close the tool gates; leave Host origin and continuity (ADR-028) helpers untouched.

### Fresh-host install fixes (F1) - CURRENT

A live `CLOUDIFY_REMOTE_USER=root CLOUDIFY_REMOTE_PWD="" cloudify --no-input --no-defaults --on obsidian install docker` on a fresh Ubuntu 24.04 container failed (controller log `/tmp/cloudify/logs/20261214-104520.log`, tool `1509e3e`, register `9f02767`).
Design: Fresh-host setup (ADR-049) in `PRD.md`. Branch `fix/fresh-host-install`. Order is fixed: the jq fix installs through the sudo wrapper, so it needs the empty-password fix first.

- [x] Empty sudo password means passwordless sudo on the target. DONE `c8fac06`: 9/9 new checks (`tests/unit/sudo-empty-password.bats`), gate 156/156 with goldens byte-identical (`results/gate.MOgYzNNl`). When the password is empty, the sudo wrapper, the release installer (`pkg_install_release`) and the hosts-file helper (`cloudify_add_in_hosts`) run `command sudo -n` with their arguments and standard input unchanged, and print the "Password not set for user X on host Y" explanation when sudo still asks for one. A non-empty password keeps its current path, byte for byte.
  Red tests first: piped stdin, `sudo -u`, no recursion from the apt-get wrapper, non-empty password still `-kS` on stdin, the failure message, and the release installer and hosts helper with an empty password.
  Fragile, shadows: every shadow reaches the real binary via `command`; a password travels on stdin only. Both hold. No contract or pinning-test change; `task gate` with all 8 goldens byte-identical.
  Out of scope: `sudo -u` on the password path ([#22](https://github.com/rachidbch/cloudify/issues/22)).
- [x] DONE `1696ba9` (red on the old code, green on the new). The release installer installs jq when missing (`pkg_apt_install jq` replaces the die). Pinning test `package-api.bats` "pkg_install_release fails gracefully when jq missing" becomes "installs jq when missing" (approved 2026-12-14). `yq-dependency.bats` stays unchanged. No register change.
- [x] DONE `11f6d15`: all 8 goldens changed by exactly that line, re-captured with Rachid's go (2026-12-14), gate 156/156 (`results/gate.UbjOQuyW`). A failed host setup stops the payload: `cloudify init </dev/null || exit $?` in the payload template. The bootstrap lines are not gated (ADR-049).
  Fragile, payload bytes: each of the 8 goldens must differ by exactly that one line. Show the diff, then re-capture only after Rachid's go. Prove `$?` survives envsubst.
  Unit test: a failing init stops before the trailing `cloudify` command runs.
  Same step: the yq hint in `lib/vars.sh` says `cloudify install yq`, and the two stale `cloudify add | a` lines leave the router usage.
- [x] DONE: published with Rachid's go as gist revision `658a0ed` (rollback: `793c9a7`). Bootstrap gist, published only after Rachid's go: debug lines test `[[ "${DEBUG:-false}" == true ]]`; the `install -m 755` copy branches and the redundant `rm` lines go (`ln -sfn` replaces a file); the link is created directly as root, with `sudo -n` when the password is empty, and with `sudo -Sk -p ''` on stdin otherwise. The debug fix and the link-only fix ship together.
- [x] DONE. Lint clean (ShellCheck tool + register, plan pointer, `cloudify lint`). Final PICK set on `54a6e4c`: 586/592 (`results/selected.KbrCpYr6/report.tap`), the 6 failures being #23 only. Gate 156/156. Live E2E on throwaway `f1-fresh` (root, empty password, no jq/yq/git): every reported bug fixed, and it found a fifth: the untracked init cookie made a fresh host's first dispatch divergent. Fixed in `54a6e4c` (git-ignored); the re-run with the cookie removed exited 0, docker active, CLI a symlink, deployment `installed`. Records and container deleted. Gates: `task lint`, the test selector's PICK set (on step 1: 578/584, the 6 failures are `remote-bats.bats`, failing identically on untouched `master`, [#23](https://github.com/rachidbch/cloudify/issues/23)), `task gate` with the golden diff proof.
  Live E2E on a throwaway Ubuntu 24.04 container reached as root with an empty password, no jq, yq or git, and the register staged: `install docker` exits 0, `docker --version` works, deployment status is clean. Then delete the container.
- [ ] VERSION 1.0.0 -> 1.0.1 (fixes) DONE; HISTORY DONE; PR open; merge pending Rachid's go. VERSION 1.0.0 -> 1.0.1 (fixes); HISTORY; PR, merged after Rachid's go so `obsidian` pulls the fixed `master`.

### Failure vocabulary and release (S9)

- [ ] Retire runtime `degraded` from worker, runbook completion, derivation, schemas, rendering, fixtures, and pins; retain historical ADR/event evidence unchanged.
- [ ] Prove any failed operation marks failure, passing verify cannot clear it, and successful install/reconfigure can.
- [ ] Re-run full unit, fragile gate, lint, guacamole canary, and the scoped disposable multi-host/recovery E2E on final pushed HEAD.
  Agree any full registry sweep scope before executing it; production deployments are never test fixtures.
- [ ] Verify the planned `0.4.0` pre-1.0 contract release version, bumped at Marker sweep and suffix fallback (S1), including CLI/version override behavior.
- [ ] Close README, runbook/package documentation, schema README, PRD, roadmap, HISTORY, and LOGS; do not edit CHANGELOG or harness files without consent.
- [ ] Remove temporary conversion readers/fixtures only after the approved migration reports zero old artifacts; no permanent runtime dual reader.
- [ ] Finish bounded spec/technical reviews under the project review budgets, address findings, and record final evidence before PR/merge.

### Adoption of the remaining fleet (S10) - PARKED

Rachid parked this on 2026-10-20 (moved to `ROADMAP.md`): finish the redesign slices first, because S3-S5 change how values resolve and are seeded, and adopting now would write state under the old semantics and rewrite it after.
The two-level definition stays as ruled: level 1 writes the recipe and runbook for an app that exists (no state, proven against the live host); level 2 back-fills state with the adoption command, requiring level 1 artifacts, an observable host and a per-app go.
`pi-pocket` level 1 is done (`pkg/pi-pocket/`, `runbooks/pi-pocket/default/`); the remaining targets are listed in the roadmap entry.

## Deferred and protected

No NATS permission broker, ivps path/XDG redesign, Host origin and continuity (ADR-028), automatic guest-generated secret channel (the manual store command is in Secret supply, capture and replay (S3)), secretspec generation/serve, cross-machine vault copying, historical secret cleanup, or unrelated wording sweep.
Do not mutate live affine, youtube-mcp, octop, t3code, or the Guacamole oracle pair; oracle adoption is separate work.
Existing unsafe historical snapshots remain private and unchanged.

## Progress and approvals

- Planning only: fetched `origin`; `master` matched `origin/master` at `1f46d5f`, clean before planning.
- The planning SPEC review passed with no must-fix findings before runtime tests began.
- Rachid approved Plan (G1), Schema (G2), and Fragile contracts (G3), then explicitly required a feature branch before implementation; `feat/state-convergence` was created with no implementation edits on master.
- Live-state approval (G4): pending; no production mutation authorized.
- Fresh-host install fixes (F1), 2026-12-14: Rachid approved the plan corrections. The release installer installs jq itself, and its pinning test changes accordingly. The payload does not gate on the bootstrap exit. An empty-password sudo failure keeps Cloudify's own message. `sudo -u` on the password path is split out to #22.
  Still pending, each asked at its turn: the 8-golden re-capture, publishing the bootstrap gist, and the merge.
- Baseline and prerequisites (S0): COMPLETE; focused checks 7/7, producer/consumer audit complete, Technical verification PASS, unit 804/0, before/after gate 144/0 each, canary 7/0, full lint exit 0.
  S0 closed before implementation; Rachid then authorized Marker sweep and suffix fallback (S1) under the revised classification decision (ADR-042).
- Marker sweep and suffix fallback (S1): COMPLETE at code commit `24a008a`; focused checks, Technical verification, lint, unit 821/821, gate 152/152, and canary 7/7 passed.
- Schema and lean records (S2): COMPLETE.
  Schema evolution (`1c959de`), writer/reader cutover (`04bf366`..`e3845df`) are landed; acceptance batch green (unit 821/821, gate 152/152, canary 7/7, lint 0) after the converter revert.
  Also fixed `cloudify_is_package` to a real exit predicate - three dead exit-code guards now work (adoption guard, recipe printer, install preflight).
  Rachid scrapped the converter command (2026-10-17): conversion is manual, one app at a time, inferring state from the world first.
  Remaining before merge: the live conversion campaign (manual, one application at a time, G4 per app, ADR-043) and the S9 cleanup; Secret supply, capture and replay (S3) is the next implementation slice.
  Technical review found one new-local/input-name collision; isolated classification in a pure helper and passed a regression covering all six new temporary names plus child exports before verification.
  AGENTS.md's classification architecture sentence remains unchanged pending the requested consent; no harness edits were made.
- Full lint found SC2046 on the existing numeric `date +%s` expansion in the remote template; added one localized explanatory shellcheck comment, with no executable change.
  Before-edit fragile gate passed 144/144 with actual task exit 0; before/after `declare -f` payload text is byte-identical by cmp; full task lint now exits 0.
  No golden regeneration occurred; payload body, explicit allow-list, exports, stdin transport, and shadow bytes remain unchanged.
  The detached local owner completed full unit, the after-edit gate, and canary serially with every task and batch exit 0; native reports and actual exits are retained under results and `~/tmp/cloudify-s0`.
- The earlier interrupted attempt planned 797 unit tests and passed through test 426 before its reader received harness cancellation; that attempt produced no complete verdict and is not counted as a pass.
  Preserved partial TAP at `~/tmp/cloudify-s0/interrupted-unit.tap`; do not count it as a baseline pass.
- Rachid confirmed cloudify is dedicated to tests and authorized preparation; Tailscale SSH from the laptop works, while same-host self-connections are refused.
  The unrun conventional-SSH preparation scripts were discarded; no SSH daemon, keys, second host, or copied inventory were introduced.
- Removed only the old Compose project guacamole: two containers and its network; no project volumes remained.
  Bats 1.13.0, libraries, Docker, jq, envsubst, git, curl, and trash-put are present; clean-state checks pass.
- Target-side ivps is not required by the local stack canary; do not claim that canary proves inventory recording.
  The earlier extra-host/inventory recommendation was withdrawn; all tests stay on cloudai:cloudify.
- The recovered transport regression now lives in the unit suite and passed red/green checks on the target; no runtime, recipe, schema, or production changes yet.
