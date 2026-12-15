# Cloudify — Architecture Decision Records

Concluded decisions only. Each: Status / Context / Decision / Consequences.
Never edit a past body; supersede via a new ADR. One-liner per decision lives in HISTORY.md with its ADR ref.

---

## ADR-001: Shadow command system for transparent injection

**Status:** Accepted
**Context:** Package recipes (init.sh) run on remote hosts over SSH and need sudo (passwords), apt-get (idempotency), git (auth), add-apt-repository. Forcing every recipe to plumb credentials/idempotency into every call would bloat all 75+ recipes and couple them to the credential store.
**Decision:** Recipes call bare commands (`sudo`, `apt-get`, `git`, `add-apt-repository`). A shadow layer (`lib/shadows/*.sh`, each guarded by `_CLOUDIFY_*_LOADED`) intercepts these via PATH ordering and injects passwords, dedupes installs, handles auth — transparently. Recipes stay clean and declarative.
**Consequences:** Recipes are portable and short. The shadow layer is load-bearing core; a broken shadow breaks every package. Shadows must stay idempotent (verified by apt-get cache pre-pass, HISTORY 2026-06-20).

## ADR-002: Per-package config — repo declares names, user provides values

**Status:** Accepted (superseded in part by ADR-006)
**Context:** Packages need per-deployment values (API keys, ports, emails). Early design hardcoded exports in `lib/remote.sh` core (HISTORY 2026-06-12 "Refactor remote var forwarding"), forcing a core edit per new var. Did not scale.
**Decision:** Split interface from value. Repo-side file declares which vars a package needs; user-side `~/.config/cloudify/pkgs/<pkg>.yaml` holds the values. `_cloudify_pkg_remote_vars` (lib/remote.sh) reads names + values, builds the envsubst allow-list dynamically. First-write-wins priority resolves conflicts across deps.
**Consequences:** Adding a package no longer touches core. But one file keyed by package name holds one value — parallel multi-deployment of the same package races (the gap ADR-006 closes). Secrets land on disk (acceptable for MVP; vault model deferred, ADR-007).

## ADR-003: Install guards — FORCE / CLEAR_DATA convention

**Status:** Accepted
**Context:** Stateful packages (docker, mariadb, fzf, wezterm...) re-running init.sh would reinstall or wipe data. 16 packages had ad-hoc skip checks of varying shapes (HISTORY 2026-05-19 "Document and apply install guard convention").
**Decision:** One convention. `CLOUDIFY_FORCE` set for explicit dispatches; `CLOUDIFY_CLEAR_DATA` (implies FORCE) wipes persistent data. Recipes place a single guard block after `pkg_depends`: skip if already-installed AND no force/clear. Thin packages (bat, jq) need no guard.
**Consequences:** Idempotent re-runs are safe by default; explicit reinstall and data-wipe are intentional acts. `pkg_depends` unsets both before sourcing dependency recipes (subshell isolation) so a parent's force never cascades into reinstalling deps.

## ADR-004: Verification hook — separate verify.sh, clean subshell, deep verify

**Status:** Accepted
**Context:** `cloudify install` returned before the service was actually up; operators had to `ssh`/`curl` manually after every install (HISTORY 2026-06-14, Issue #2).
**Decision:** Optional `pkg/<name>/verify.sh` defining `pkg_verify()`, sourced in a clean subshell by `_cloudify_run_verify` (retry loop, `${PKG_VERIFY_TIMEOUT:-30}s`). Deep verify runs after every package including deps. `--verify` (verify-only) / `--no-verify` (skip) / `cloudify verify` subcommand. Per-host failure reporting; exit non-zero if any host fails.
**Consequences:** Install blocks until healthy or fails clearly. Authoring contract enforced: verify reads env or on-disk config, never recipe-local vars or hardcoded endpoints (constraint a/b). Moved hermes-openwebui health checks from non-fatal `log_warn` to fatal verify — behavior change, intentional.

## ADR-005: Separate-containers topology for multi-service hosts

**Status:** Accepted
**Context:** One container running hermes + dashboard + open-webui hit routing limits: path-based tailscale serve breaks SPAs (absolute `/api/*`), subdomain certs unavailable (tailscale#7081), central Caddy can't get certs for other machines' FQDNs (HISTORY 2026-06-11).
**Decision:** One service per container. Each container gets its own MagicDNS hostname + root HTTPS + auto-TLS. Hyphenated names (`openwebui-hermes`) are first-class machine identities, not subdomains. No central Caddy for MagicDNS routing.
**Consequences:** Cleaner isolation, zero infra changes per service. More containers (resource cost). Inter-container reachability goes through Tailscale VIP services with `svc:` grants (the pattern proven in Hermes Unified Services, HISTORY 2026-06-13).

## ADR-006: Node-keyed state registry under ivps (k3s-driven)

**Status:** Accepted (to implement)
**Context:** k3s needs parallel multi-cluster: many deployments of the same package (k3s-server, k3s-agent) with different secrets simultaneously. ADR-002's single `~/.config/cloudify/pkgs/<pkg>.yaml` is keyed by package name → one value per package → parallel races, silent wrong-token joins. A cloud solution that accepts one deployment of anything is broken by design.
**Decision:** ivps owns node identity and is the registry of deployments-on-node. Tree: `~/.config/ivps/nodes/<node>/pkgs/<pkg>/deployments/<id>/config.yaml` (MVP `<id>` = default; the deployments level avoids an artificial one-pkg-per-node constraint). Opacity contract: `ivps node path <name>` prints the dir; cloudify writes `pkgs/<pkg>/...` there; ivps never parses pkg contents; `ivps delete <node>` nukes the dir so deployments die with the node. cloudify → ivps is a hard dependency; ivps stays clean of cloudify.
**Consequences:** Parallel multi-deployment works — values keyed by (node, pkg, deployment). Secrets land in ivps's tree (already a secret store via config.env; no new trust boundary). Cloudify's old `~/.config/cloudify/pkgs/` is retired (back-compat read during migration). Supersedes ADR-002's storage location; ADR-002's names-vs-values split holds.

## ADR-007: Per-package .remote-vars — names in repo, values from caller env

**Status:** Accepted (to implement)
**Context:** ADR-002 reads values from disk. The registry (ADR-006) stores state, but the *forwarding* path at install time must take values from the caller's environment so two parallel subshells each exporting their own token both forward correctly. Existing global `remote-vars.yaml` (remote.sh:124) is one shared file → same race.
**Decision:** `pkg/<name>/.remote-vars` declares var names (repo, static, version-controlled). `_try_claim` (remote.sh:103) gains: a name in `.remote-vars` takes its value from caller env (`"${!key}"`), not disk; warn if a declared name is unset so a missing value surfaces rather than forwarding empty.
**Consequences:** Names are a package property (repo); values are a deployment property (caller). Parallel-safe by construction. Pairs with ADR-006: cloudify persists caller env into the node registry at install time, so reuse across a cluster's nodes reads from registry, not re-entry. Existing per-pkg values-yaml stays for back-compat.

## ADR-008: install/run separation — configure verb, init.sh back-compat

**Status:** Accepted (to implement)
**Context:** init.sh conflates installing bits (idempotent, no secrets) with running a service (systemd unit, secrets, cluster membership). Verified in hermes-openwebui (apt install + systemctl in one file) and docker. The conflation blocks cheap secret rotation: re-running for a new token trips the install guard and bails or force-reinstalls the binary.
**Decision:** Optional split: `install.sh` (idempotent bits + install guard) and `configure.sh` (no install guard; rewrite unit, restart, resolve secrets). Backward compatible: if neither exists, `init.sh` runs as today. `cloudify install <pkg>` = install + configure for split pkgs. New `cloudify configure <pkg>` = run-phase only (cheap restart, secret rotation). k3s is the first split package and validates the design.
**Consequences:** Secret rotation and config change become cheap ops without binary re-fetch. The split earns its place when a package has a real run-phase concern (k3s token rotation). No forced migration; existing pkgs keep working until they want the benefit.

## ADR-009: k3s isolation via per-cluster tailnet tags

**Status:** Accepted (to implement)
**Context:** k3s inter-node traffic is a mesh (UDP 8472 VXLAN, TCP 10250/6443 — all-to-all per docs.k3s.io). The tailnet ACL has no container-to-container reachability except via VIP services (verified live on komodo-everest.ts.net; ROADBLOCK.md 2026-06-22). Multi-cluster needs both token isolation (free, k3s-enforced) and network isolation (ACL's job).
**Decision:** Per-cluster tag derived from cluster name: `tag:k3s-<cluster>`. ACL grant scoped to itself (`tag:k3s-prod -> tag:k3s-prod:*`) + `tag:workstation -> tag:k3s-<cluster>:*`. A tagged authkey (minted per cluster) routes nodes into their tag. ivps deltas: `tag create/delete/list`, `launch --tag` (strictly additive — no tag = today's `tag:incus` path).
**Consequences:** Clusters are network-invisible to each other regardless of tokens. Isolation is named and automatic. Tag lifecycle managed by ivps; cloudify stays cluster-unaware (the tag is the cluster identity, held by ivps).

---

## ADR-010: k3s spike outcomes (Phase 0 GREEN)

**Status:** Accepted
**Context:** The Phase 0 spike (2026-07-31) ran the k3s multi-cluster design against the live tailnet — 2 throwaway incus nodes registered as `tag:k3s-spike`, k3s v1.33.3+k3s1 server + agent. The cluster reached both-nodes-Ready with working cross-node pod traffic (ping 3/3, 8MB TCP in 3s). After teardown the ACL was restored to its pristine state (incl. comments), nodes deleted, authkey revoked. This ADR records the corrections and recipe requirements the spike forced; it supersedes the grant-syntax and operator-reach wording of ADR-009 (whose per-cluster-tag isolation intent holds — validated green). Item 1 was further corrected post-spike (atomic create) after the ivps agent's independent probe — see item 1 text.
**Decision:**
1. **`ivps tag create` is atomic (one POST), not a 3-phase lifecycle.** A grant referencing a tag resolves against `tagOwners` alone — **no node needs to carry the tag** (verified non-mutating via `/acl/validate` 2026-07-31: a host-only grant on a tagOwners-declared, node-less tag returns `{}`). One POST carries tagOwners + ssh.dst + grants. *(Correction of an earlier draft of this item: the spike's 400 "tag not found" was the port-wildcard grants syntax `tag:X:*`, then misattributed to "tag not on a node yet" — wrong. The ivps agent's independent live probe caught it; re-verified independently here.)*
2. **`grants` dst is host-only; ports go in the `ip` field.** `dst:["tag:k3s-spike:*"]` is invalid in grants (the misleading "tag not found" is really "port wildcard not allowed in grants.dst"). Correct: `{"src":["tag:k3s-spike"],"dst":["tag:k3s-spike"],"ip":["*"]}`. Legacy `acls` uses the `tag:X:*` form (port in the dst string); the two sections differ. Corrects ADR-009/F1.
3. **Operator-reach grant src is `autogroup:member`, not `tag:workstation`.** The live tailnet authorizes operator reach via `autogroup:member` (matches the existing hermes grants). Corrects ADR-009 wording.
4. **k3s recipe MUST set `--flannel-iface=tailscale0`.** Without it flannel's VXLAN VTEP defaults to the default-route interface (the incus bridge 10.47.x), not the tailscale 100.x — cross-node pod traffic shows 100% loss. `--node-ip`/`--node-external-ip` alone are insufficient (they do not move the VTEP). With the flag, pod ping + 8MB TCP succeed.
5. **k3s recipe MUST set `--kubelet-arg=feature-gates=KubeletInUserNamespace=true` (server + agent) in unprivileged incus.** Otherwise the kubelet crashes on `open /dev/kmsg: no such file or directory` (user namespace).
6. **MTU 1230 is optional hardening, not a requirement.** Path PMTU is 1280 (confirmed via `ping -M do`); flannel's default inner MTU is 1450. An 8MB TCP pod-to-pod transfer completes in 3s at the default — PMTUD absorbs the mismatch. Set 1230 defensively in the recipe, but it is not a gate.
7. **ACL `If-Match` is opt-in but enforced; validate is reliable if you read the body.** Omitting `If-Match` = unconditional write (200); a garbage etag = 412. The etag must be captured via GET-with-`-D` (HEAD / `-sSI` returns empty — that silently produced an unconditional write). `/acl/validate`: HTTP 200 + empty body `{}` = will POST clean; HTTP 200 + message body = will POST-fail (400).
**Consequences:** Phase 3 k3s recipes carry `--flannel-iface=tailscale0` + the `KubeletInUserNamespace` feature gate + (optional) flannel MTU 1230. F1 implements the 3-phase tag lifecycle idempotently (declare is a no-op if the tag exists; grants are safe because nodes register under the tag in F2 before any cluster uses them). The `cloudify-hermes` skill's ACL block had a latent `jq`-on-huJSON bug (jq cannot parse the `//` comments) — fixed 2026-07-31 to GET strict-JSON. Supersedes ADR-009's grant-syntax and operator-reach wording; ADR-009's isolation intent is validated.

## ADR-011: Deployments are applications — cloudify-owned, deployment-first state shape

**Status:** Accepted (to implement); points 3, 6 and 7 superseded by ADR-020.
**Context:** Two prior threads converge. First, the node-keyed registry (ADR-006) keyed state as `nodes/<node>/pkgs/<pkg>/deployments/<id>/config.yaml` — packages-first, answering "what landed on this node". Second, the k3s cluster choreography needs a state layer for a unit that spans nodes (a cluster is more than one node's inventory). A deployment is the missing first-class unit: an application, distributed across nodes or not. A k3s cluster is an application and therefore a deployment. The packages-first shape asks the wrong question ("inventory") and scopes the deployment id inside (node, pkg), which forbids the real use case: one application spanning many nodes.
**Decision:**
1. A deployment is a first-class, cloud-global entity: an application composed of interrelated packages across nodes. A k3s cluster is a deployment (first tenant). Deployment ids are globally unique on the cloud; membership is derived by scanning node trees — there is no central index file (a shared index would reintroduce the parallel-write race).
2. Ownership split: cloudify owns applications (deployments). ivps owns resources (nodes, tags, network) and stays opaque to deployments, as it is to pkg contents. Cloudify delegates resource work to ivps (launch tagged nodes) but the application lifecycle is cloudify's.
3. State shape, deployment-first: per-node slices at `~/.config/ivps/nodes/<node>/deployments/<id>/pkgs/<pkg>/config.yaml` (supersedes ADR-006's `pkgs/<pkg>/deployments/<id>` ordering; the node level, `node path`, and the opacity contract hold unchanged, and the ivps side is shape-agnostic — only cloudify writes inside). Deployment-wide state at `~/.config/cloudify/deployments/<id>/` — a fixed-path convention, cloudify-owned, no ivps command needed, ivps never looks. `ivps delete <node>` nukes only the node's slices; deployment-wide state outlives nodes (cluster identity is durable) and dies only via `cloudify deployment delete <id>`, which never touches nodes. Teardown is three explicit acts: delete deployment, delete nodes, delete tag.
4. Current-deployment context is a per-shell env var (`CLOUDIFY_DEPLOYMENT`). No open/close commands, no shared context file (a shared file holding "which deployment am I in" races between concurrent shells — same class as the secrets file ADR-007 eliminated). `unset` is the close.
5. Command surface: `cloudify vars set/delete/list` (deployment-wide store; `--stdin`/`--file` for secret values so they never hit shell history) and `cloudify deployment list/delete`.
6. Value precedence, "closer to the machine wins": caller env at command time > per-(node, pkg) config (the record of what landed + node-specific values) > deployment-wide store.
7. Secrets are config: persisted in the deployment store and per-node config, plaintext for MVP under the existing `~/.config` trust boundary. Security model + a secrets backend (Secrets V2 plugin architecture) are a tracked follow-on, not this decision.
8. Payload debug masking must extend to `TOKEN`/`KEY` (today only `PWD`/`PASSWORD`/`SECRET` — `K3S_TOKEN` would print in cleartext in a DEBUG payload dump).
**Consequences:** The deployment registry is the state layer for application choreography; the k3s cluster's "dance" collapses into "a deployment" (open by env, install, rotate via `vars set` + configure). Deployment-wide state is buildable immediately — it needs zero ivps work; per-node slices wait on the node-registry branch (ivps PR #14) and the install-side registry write. The ivps-side work (node-as-dir, `node path`) is unaffected by the shape change. Open follow-ons: cluster-create flow shape (skill SOP vs a future cloudify flow verb), secrets backend design, per-deployment audit/review UX.

## ADR-012: CLOUDIFY_GITHUB_READONLY_TOKEN — canonical read-only clone credential

**Status:** Accepted
**Context:** GitHub removed password authentication for Git operations in 2021, but the cloudify git shadow authenticated clones with `CLOUDIFY_GITHUBPWD` (a password slot) — private clones (e.g. affine) failed with "Invalid username or token". Clone-time auth needs a token, and a fine-grained read-only PAT is a different secret class than the password slot.
**Decision:** New credential `CLOUDIFY_GITHUB_READONLY_TOKEN` (fine-grained PAT, Contents: read-only) is the canonical credential for clones. Wired at every hop (or it is inert): the credentials section (ask/save/status — the token alone satisfies the github check), the remote payload export + envsubst allow-list, and the git shadow, which prefers it over `CLOUDIFY_GITHUBPWD` (`GIT_TOKEN="${CLOUDIFY_GITHUB_READONLY_TOKEN:-${CLOUDIFY_GITHUBPWD:-}}"`). Purely additive: empty var → previous behavior.
**Consequences:** Private-repo clones authenticate with a least-privilege token instead of a password. The status check no longer requires user+password when the token is set. Existing setups with only the password slot keep working unchanged. README "Credentials" documents it.

## ADR-013: dsh remote-settings gate — accessor-based plugin pin (dsh-loopback-pin)

**Status:** Accepted
**Context:** Remote browsers (tailnet) hit two dsh gates: the `/api` loopback fence and a client gate where the settings UI refuses to load unless `connection.isLoopback` is true (the settings mirror then picks 'memory' persistence). dsh-full-remote solves the fence via an authenticated loopback proxy; its client gate relies on a page-bootstrap that wraps `loader.load` once. Live diagnosis (2026-08-20) proved the shipped runtime reassigns `loader.load` to a thin `registration => this.register(registration)` arrow after the wrap, clobbering it silently — the marker (`__dshFullRemoteTrusted`) survives, the wrapper does not, so the pin never runs.
**Decision:** Ship our own plugin, `dsh-loopback-pin`, inside the deepseek-harness package. It installs an accessor on `loader.load` (getter always returns the intercepting function; setter captures reassignments as the new delegate) and wraps the connection module's factory to pin `connection.isLoopback = true` on the handle right after its apply — the settings plugin injects connection, so Cordis orders it after. Replaces the sed patch on the served bundle (removed; bundle stays pristine). Version-drift resistance comes from the accessor re-wrapping whatever loader/load rc.N ships.
**Consequences:** Settings → Models works from remote browsers with a pristine bundle, verified live end-to-end (console markers + provider directory renders). Recipe copies the plugin to `/opt/dsh-loopback-pin` and registers it via `dsh plugin --profile web add` (local path); re-running install after a dsh bump re-applies it. Third-party dsh-full-remote still owns auth + fence; our plugin is ~90 lines, no deps, and inert if the connection module ever stops loading that way (console-warn only).

## ADR-014: deepseek-harness lifecycle — split package, configure = update verb

**Status:** Accepted
**Context:** dsh ships fast (new rc every few days) but the package had no update path: the install guard made `cloudify install` a no-op once running, and `--force` regenerated the remote-access token (killing every device session). ADR-008's split existed (k3s) but its "no re-fetch" phrasing described the k3s validation case (token rotation), not a mechanism prohibition.
**Decision:** Apply the split to deepseek-harness. `install.sh` = guarded first install (renamed from init.sh), generating `reverse-proxy.json` only if missing (CLEAR_DATA still regenerates+wipes). `configure.sh` = the unguarded update phase — `cloudify configure deepseek-harness` bumps npm latest (idempotent), re-applies both plugins, refreshes the unit (stable `ExecStart=/usr/local/bin/dsh` — a mise node-version move can never dangle it), restarts, prints old→new + a rollback one-liner. For fast-moving packages, the npm re-fetch IS the run-phase action; the verify hook (ADR-004) runs after configure and gates the update.
**Consequences:** Update = one command, sessions/token/state survive by construction (npm + recipe never touch `~/.dsh`, `~/.config/dsh`, `~/.local/share/dsh`). verify.sh hardened to assert the served composition (both plugin bootstraps) + token file — drift that silently drops a plugin fails the gate loudly. Rollback is a printed one-liner (no auto-rollback: a bump may migrate the profile format). The "no re-fetch in configure" reading of ADR-008 is refined for this class of package.

## ADR-015: Omarchy deployment uses an Incus VM and unattended ISO

**Status:** Accepted

**Context:** The official Omarchy manual documents an ISO installation path and an unattended mode that consumes a second `cidata` configuration disk; the existing ivps launch command creates containers, while cloudstation's Incus server supports virtual machines.

**Decision:** Deploy Omarchy only as an Incus VM using the official pinned ISO, a generated `cidata` disk, and no disk encryption for the first unattended remote test; download and verify the ISO on cloudstation, use ivps for Tailscale tagging, and configure Guacamole after the guest reaches RDP.

**Consequences:** Omarchy is not an Ubuntu or container package; the first implementation uses Incus VM operations until ivps gains an explicit VM workflow; the VM must be sized against cloudstation's 8 GiB host memory and all credentials remain secret inputs rather than SOP literals.

## ADR-016: Omarchy deployment deferred until a container path is community-proven

**Status:** Accepted (supersedes ADR-015)

**Context:** ADR-015 chose an Incus VM. Execution review found QEMU VM overhead unacceptable on cloudstation's 8 GiB/4-core host (double memory, disk image, KVM contention with the running Guacamole stack). The alternative, running Omarchy's desktop as an Incus container, has no precedent: Omarchy is Arch + Hyprland (Wayland) + Quickshell, xrdp cannot serve Wayland (maintainer-confirmed), and no community project runs the full Hyprland desktop in LXC/Incus (domarchy wraps QEMU in Docker; devmarchy containerizes only the CLI toolchain).

**Decision:** Park Omarchy GUI automation. No VM, no container experiment. Revisit when the community produces a proven container path (headless Hyprland + wayvnc in LXC/Incus with software rendering, or equivalent). Keep the ivps `tag:incus` authkey machinery warm for that day.

**Consequences:** No cloudify Omarchy package yet; ADR-015's VM plan is not executed; the Guacamole stack and `guac-gui` oracle remain the reference for future GUI guests; the RDP assumption for Omarchy is dropped in favor of VNC (wayvnc) when the topic reopens.

## ADR-017: xfce GUI account password — env-passed preserved, auto-generate as fallback

Status: accepted 2026-09-07.
Context: pkg/xfce creates a GUI login account whose password doubles as the RDP
password (xrdp auths via PAM) and must reach the guacamole connection record.
Original SOP draft required the password from env; a pure auto-generate design
was also proposed.
Decision: CLOUDIFY_XFCE_USER_PASSWORD, when provided (env/yaml/deployment via
.remote-vars), is used at user creation, preserved, never printed. When unset,
the recipe auto-generates a 24+ char URL-safe password on the guest and prints
it once. Password is set/changed ONLY at user creation; reruns never alter an
existing password (rotation is an explicit documented operation). Active
password persisted mode 600 at /etc/cloudify/xfce-user.env on the guest.
Consequences: standalone installs are zero-input (generate+print); glued
deployments generate once in the deployment store and pass env to both pkgs;
the xfce generate+print path is the fallback, not the primary flow.

## ADR-018: no framework errexit restore — recipes contract is explicit `|| die`

Status: accepted 2026-09-07 (CRITICAL GATE; the proposal was rejected after an end-to-end description of the affected code).
Context: recipes are sourced inside pkg_depends' `if ! ( ... )` subshell, so
errexit is suspended and bare failing commands continue silently (root cause of
a silent chrome-install failure). A proposal to restore real errexit by
restructuring pkg_depends was evaluated end to end.
Decision: the restructure is rejected. Grounds: rc bookkeeping unreachable in
active paths; @default path stays masked (not pierceable); ERR-trap cleanup
would rm shared temp mid-recipe; audit found ~150 unguarded failure-prone
commands across 84/97 recipes that would false-abort working installs.
Consequences: silent-continuation is handled by recipe discipline - explicit
`|| die` on every failure-prone command + postcondition asserts after shadowed
installers (verified: the apt-get shadow can swallow failure exit codes). The
verify retry loop now emits heartbeats (~20s) so its retries are visible.

## ADR-019: xfce + guacamole stay independent; glue = deployment store + runbook

Status: accepted 2026-09-07 (E2E acceptance passed).
Context: two packages each proved independently; wiring them end to end needed
shared config (user, password, RDP target) plus a sequence spanning container
creation, two hosts, and human render acceptance.
Decision: no orchestration package and no pkg coupling (SOP boundary). Config
glue lives in the cloudify deployment store (ADR-011), one source of truth,
read by both pkgs via .remote-vars names. Sequence glue is a pure runbook of
ivps + cloudify commands plus one orchestrator-side password generation; no
custom scripts. Reachability policy is the
tailnet ACL (ivps), proven by the human browser session - the only
unautomatable acceptance step.
Consequences: any future GUI deployment = same runbook with new targets; a
cloudify "runbook" concept does not exist yet (deployment is config-only) -
the runbook is a plain documented sequence until repetition justifies a
feature.

## ADR-020: Deployment state is observation; replay is runbook + values; targets are named

Status: accepted 2026-09-10 (supersedes ADR-011 points 3, 6, 7).
Context: ADR-011 put the per-node record inside the precedence ladder as a value
source (point 6), keyed the path by node only (point 3), and left secrets
plaintext (point 7). Implementation and design review showed three concerns were
conflated - what landed (observation), what to do (a plan), and which values to
use (data) - and that a host is not a node: `--on` targets can be a node, an
instance on a node, or a plain host, and the local host is a node too.
Decision:
1. Registry = observation. One record per (deployment, target, package): status,
   installed/configured/removed timestamps, version, and a value snapshot. Storage
   under the ivps node dir: `$(ivps node path <node>)/[<instance>/]deployments/<id>/pkgs/<pkg>/config.yaml`,
   with a cloudify-owned fallback bucket when no node resolves. Dirs 700, file
   600, atomic writes. Never a plan, never a source in the precedence ladder.
2. Replay = runbook + values. A playable runbook (the plan) declares the
   deployment and its targets; each step addresses targets by name; values come
   from the deployment store plus the run snapshot. `deployment run` converges
   from current values, `deployment replay` reproduces a snapshot. Reproduction
   never passes through the precedence ladder; only recipe defaults, upstream
   versions and generate-once guards limit exactness.
3. Targets are named slots bound at run time to a node, an instance on a node, or
   a plain host. `--on` grammar: `X` (must exist; kind discovered; node+instance
   collision is an error), `X:` (node), `X:Y` (instance on X), `:Y` (instance on
   the active node, else the ivps default). Active node = per-shell
   `CLOUDIFY_NODE`. No localhost fallback; localhost is a node like any other.
   Commands never provision; only explicit runbook `launch` steps do.
4. Secrets in the record: a reference where the source was a reference, else the
   raw value, 600, never logged, never committed to git (git is not a backup).
Consequences: `CLOUDIFY_DEPLOYMENT` stays a per-shell env var; deployment-wide
state stays under `~/.config/cloudify/deployments/<id>/`. `cloudify deployment
delete` sweeps the record dirs; uninstall marks `removed` (the record is kept for
observation). Registry distribution/backup (secret-aware, never git) is ROADMAP
non-urgent. Target addressing landed in branch 7 T1; the registry in T2-T5.

## ADR-021: The application is the runbook; the state is now; the log is history

Status: accepted 2026-09-11 (supersedes ADR-019's glue, ADR-020 and the remaining points of
ADR-011). Details: `GLOSSARY.md` (concepts) and `REDESIGN.md` (changes).

Context: the state model grew by accretion. The same values were computed twice by two different
walks, the snapshot's `value.*` from the deployment store only, the registry record's `var.*` from
env, deployment, package and global, and written to two places that were never compared. The
registry lived inside the ivps tree while its shape was cloudify's. A deployment was a cloudify
entity whose only content was a per-deployment defaults file and a name for the plan the runbook
already named. And the runbook could not carry an application's lifecycle, so teardown had to be a
separate phase bolted on later.

Decision:

1. An application is a runbook, one file at `runbooks/<app>/<flavor>/runbook.md`. It declares its
target names, its version and its legs: install, reconfigure, verify, teardown. Nothing about it is
state. A deployment is the outcome of running one, named by the operator at run time (`--name`,
`default` when omitted). The deployment entity goes: no per-deployment defaults file, no write
subcommands. Its identity is the application plus that name, and its state sits per host.
2. Values: names and defaults live in cloudify, mirroring the repo tree (global, per package, per
application). Applied values live in the state. The walk is the step's environment, then the
package state record, then the defaults. One value that two packages must agree on is one name,
declared by both.
3. State: a package state record per host, deployment and package, holding the current status, the
version, the applied values, the stamps and the last event. The state describes now. What is no
longer current leaves it, a deleted host or a deleted deployment; the log keeps the story.
4. Events: an append-only log in the ivps inventory, one file per event, recording every mutation
with the command, the application, the deployment, the host, the values used, the commit and the
outcome. ivps records its own actions in the same shape. A run state record (application,
deployment, start, status, end) is written before the first event. The per-run snapshot file goes.
5. Legs: a step declares `phase=install|reconfigure|verify|teardown`, defaulted from its type. A
bare run executes install then verify. Reconfigure is deliberate, requires the state to exist, and
is seeded from the package state record. It provisions nothing, removes nothing and compares
nothing; the author's contract is that each leg is idempotent.
6. Rebuild is the exceptional repair path: fold the log to a time and converge, or replay the
commands. It is mostly the same, not exact: recipes are bash on remote hosts, secrets are
references, and upstreams move.
7. Read surface: `cloudify --on <target> show overlay-name`, `cloudify --on <target> state
[--deployment <name>]`, `cloudify deployments`, `cloudify deployments show <name>`. The walk never
reads the state on its own.
8. ivps: a node carries an immutable id beside its mutable name; provider says where it lives and
`adopted` says ivps did not create it; the node record gains the declared spec; addresses become
six lists, overlay, internal and public, IPv4 and IPv6, used in that order; dispatch moves to
provider id. An instance gains an id, an engine is named, hosts are created only through ivps, and
an external host's state record carries the machine's ssh host key fingerprint.
9. Ownership: ivps owns the inventory folder and its lifecycle, cloudify owns the state records'
fields and meaning, and the event shape is shared by both tools and versioned.

Consequences: the snapshot file, the per-deployment defaults file and the duplicated `var.*` walk
go. Implementation is gated: a written description of the bash mechanisms at risk, then a plan
arguing non-breakage, then explicit consent, before anything under `lib/` is touched. Tests, docs
and skills follow the rename from deployment to application. Multi-instance applications, two
k3s clusters included, now have a home for their per-instance values: the package state record.

## ADR-022: One dispatch context, desired inputs, physical package state, and claims

Status: accepted 2026-09-12 (supersedes ADR-021 as the implementation contract; when implemented, narrows ADR-020's never-source rule only for the v2 explicit reconfigure, verify, and teardown seed).

Context: adversarial review of ADR-021 found that removing deployment inputs makes first installs
and cross-host values impossible, per-deployment package records let one deployment uninstall a
physical package another still uses, the proposed application-derived deployment id conflicts with
current path validation and name-only reads, target bindings have no current home, and event output
capture can persist generated secrets. ADR-021 also bundled the proved duplicate-value-walk defect
with unrelated ivps identity and inventory redesigns.

Decision:

1. An application remains a runbook, identified by `(application, flavor)`. A deployment is one
   named application instance, identified by `(application, flavor, deployment name)`. Each field
   is a separate validated path component and the CLI always carries the application reference.
2. Deployment desired inputs remain under Cloudify configuration. They supply first installs and
   cross-host wiring but never claim that an operation succeeded. A current deployment manifest
   stores the pinned application commit, target bindings, lifecycle status, and last run and event.
3. One dispatch resolves values once into a private context. Preflight, the remote payload,
   package state, compatibility snapshots, and event metadata consume that context. No writer
   performs another value walk.
4. Resolution is phase-specific. Install uses explicit inputs then defaults; reconfigure inserts
   last successful applied values below explicit inputs; verify and teardown use applied values by
   default. A failed attempt never replaces applied state. Existing-claim install is a no-op plus
   verify and fails on conflicting explicit inputs rather than reinterpreting defaults.
5. One physical package instance has one state record per host. Active deployment claims live in
   that record. Compatible deployments may share it; conflicting claims fail before mutation.
   Teardown releases every claim owned by the deployment, including dependency claims, while the
   pinned teardown phase chooses which unclaimed physical packages to uninstall.
6. Secret classification is explicit. Events and run records contain no literal secrets, rendered
   payloads, raw stdout, raw stderr, or automatic persisted step outputs. The in-run output channel
   stays private and ephemeral.
7. Runs are written before execution. Events are immutable audit records. One local host mutation
   lock covers remote execution plus every top-level and dependency result commit; per-subject
   revisions remain independent. Each event is created before its state is replaced, so an
   interrupted commit is detectable. Events are not executable commands.
8. Claims choose the physical package subjects owned by a deployment. The pinned runbook teardown
   phase supplies actions and order. Commit drift requires an explicit upgrade or migration and
   fails loudly until pinned remote execution is available.
9. Rebuild, log folding, multi-operator writes, event replication, and the ivps identity, provider,
   address, role, gateway, and engine redesigns are deferred to separate decisions.

Consequences: the existing deployment store and run snapshots remain during compatibility. The
proved defect is fixed first by one dispatch context. Application identity, manifests, claims,
events, teardown, and migration land in gated phases. Cloudify owns Cloudify global state and its
event directory; ivps remains the owner of node inventory and node lifecycle. Full behavior,
layouts, safety rules, and acceptance criteria are in `REDESIGN.md`; implementation is tracked through
`PLAN.md`.

## ADR-023: One v2 runtime path and temporary migration bridges

Status: accepted 2026-09-13 (supersedes ADR-022 only where ADR-022 retained compatibility readers, writers, aliases, paths or command spellings that cannot express tuple identity).

Context: the attempted compatibility period duplicated source readers, runbook discovery, desired-input paths, router verbs and tests.
That duplication increased core size, left contradictory completed tasks, and recreated the second-read failure class the redesign exists to remove.
Rachid directed that Cloudify stay focused and trim dead weight rather than ship backward-compatibility layers.
Existing desired inputs and observations still need one explicit bridge into v2 without becoming runtime precedence sources.

Decision:

1. Cloudify runtime reads and writes only v2 paths, identities and schemas.
2. No compatibility switch, dual reader, dual writer, fallback precedence path, legacy runbook discovery or superseded command alias ships in the completed implementation.
3. Temporary one-shot migration commands are the sole readers of old desired-input files, registry records and snapshots.
4. Migration is dry-run first, idempotent, prints names and paths without values, preserves only facts the old artifact proves, and removes an old source file only after its v2 copy verifies.
5. After every old source file is migrated or removed and the inventory reports zero old artifacts, migration commands, old readers and migration fixtures are deleted.
6. Byte-exact golden fixtures and contract tests replace runtime parity code as the non-breakage safety net.
7. Direct package function signatures and shadow command behavior remain stable; claim protection is the deliberate lifecycle change.
8. Command surface: reads are `cloudify deployments`, `cloudify deployment show <application>[/<flavor>] --name <name>`, `cloudify --on <target> state [--application <application>[/<flavor>]] [--name <name>]`, `cloudify runs`, `cloudify run show <run-id>` and `cloudify state check`.
   Desired inputs are written by `cloudify vars set|delete|list` scoped with `--application` and `--name`, so the deployment-wide store survives as the v2 input writer.
   Removal is owned by `cloudify app teardown`; `cloudify deployment delete` and `cloudify deployments show` from ADR-022 point 7 do not exist because a bare name cannot express the tuple.

Consequences: operators must migrate known old artifacts before relying on v2 state.
Rollback is a Git revert plus restoration from a pre-migration backup, not a permanent runtime switch.
`REDESIGN.md` and the live plan use this decision; ADR-022 remains authoritative for the state model itself.

## ADR-024: Values are dispatch-global; a package scopes a name by prefixing it

Status: accepted 2026-09-14 (corrects the per-package value-view wording in `REDESIGN.md`; ADR-022 point 3 stands unchanged).

Context: `REDESIGN.md` described the dispatch context as holding "a separate declared-value view for each top-level package and every dependency that may execute". That reads as per-package resolution, which is neither implemented nor desirable. One dispatch resolves every package's values into one set of names, and the first source to provide a name keeps it. Global scope is a feature: a configuration-only package declares a value and depends on the package it configures, so installing the configuration package forwards its value and the software package's recipe reads it. Per-package resolution would break that override, and the forwarded payload is one set of environment variables on the host, so it cannot carry two values for one name.

Decision:

1. One dispatch resolves its top-level packages and every dependency that may execute into one namespace, one value per name. There is no per-package value view.
2. The named package is resolved before the packages it pulls in, so its value wins. That is the configuration-package pattern, pinned by `tests/unit/context.bats` ("rightmost package wins and dependency recursion resolves through the context").
3. A package that needs a name no other package shares scopes it by prefixing the name with the package name in upper case, for example `CLOUDIFY_GUACAMOLE_DB_PASSWORD` or `CLOUDIFY_XFCE_RDP_PORT`.
4. The context records resolved values and their provenance, not a per-package structure.

Consequences: configuration-only packages keep working by depending on what they configure. Two packages that declare the same name share one value, and the one resolved first wins; a collision is prevented by prefixing. The plan and the context contract no longer require per-package views.

## ADR-025: A claim compares only the values its package declares

Status: accepted 2026-09-15 (implements the compatibility sentence in `REDESIGN.md` "Physical package state and claims"; ADR-024's one global value namespace stands unchanged).

Context: REDESIGN requires claims to match on "every configuration-affecting declared value" without defining which dispatch values those are. One dispatch resolves one global namespace, so comparing a claim against the whole namespace makes sharing impossible: two deployments using the same dependency would conflict whenever any unrelated value in their dispatches differs, such as one deployment's RDP password while both share docker.

Decision:

1. A claim's compared value set is exactly the values the claimed package declares in its own `.remote-vars`, resolved from the one dispatch context. No second resolution and no per-package value view exist.
2. A value declared only by another package (the configuration-package pattern) is claimed by that other package's own state subject, so a conflict on it surfaces there.
3. The state record's `applied` and `last_attempt` sections keep the full dispatch projection as observation; only claim compatibility uses the restricted set.

Consequences: compatible deployments can share a dependency whose own declared values match, even when the rest of their dispatches differ. A software package that reads a value it does not declare is protected through the configuration package that declares it; an operator who changes such a value without the declaring package in the dispatch gets no claim conflict and must rely on verify to detect drift.

## ADR-026: Deployment-first per-node capture in the ivps tree

Status: accepted 2026-09-15 (supersedes the geometry of ADR-022 - the physical-state-first arrangement and the data-homes split; aligns ADR-023's surface where it depended on them; ADR-021 point 8's immutable ivps ids become now-work; ADR-024 and ADR-025 stand).

Context: the Phase 4 design (revision 9) followed the newest normative files into a physical-state-first geometry - one state record per package instance per host with deployment claims inside - and moved deployment artefacts into Cloudify sibling trees. That departed from standing agreements: architectural information (what application runs where) must be human-readable and live primarily in the ivps node tree; Cloudify's own trees fragment the machine's story; immutable ivps ids were deferred although they are now work. Rachid directed the geometry be redone under the original constraints: a runbook may span many packages and hosts; one runbook may run multiple times producing parallel deployments; a package may serve deployments as a shared runtime or as several separate runtimes; and Cloudify cannot know how many runtimes the installed software actually produces.

Decision:

1. Deployment-first, per-node capture. Under each node's ivps directory, one human-readable directory per deployment running on that node. Walking a node's tree answers what runs where.
2. The deployment id is the deployment name: human-set through `--name`, else generated as `<application>-<flavor>-<UTC-timestamp>` with a short suffix on collision. The same name is the same deployment; it is chosen at first run, recorded in the deployment manifest, and reused unchanged on every host.
3. Same configuration is the same capture. With an explicit name, the run converges that deployment and changed inputs update it in place. Without a name, the run matches an existing deployment of the same runbook by resolved value source forms and bindings; a match converges it, and a run matching nothing creates a new deployment with a generated id, printed clearly.
4. Package instances are keyed by configuration: `default`, or the value of the recipe-declared instance variable. The same configuration is the same installation; a different configuration is a different installation. Instance ids are never time-generated.
5. Capture units are not runtime counts. The software decides how many runtimes exist; capture is a naming discipline that never merges what the operator separated by name and never forks what the operator left identical.
6. The shared-installation guard stands: two deployments relying on one installation cannot silently break or remove each other's. Installations record which deployments rely on them; conflicts fail before mutation and name the deployments.
7. Immutable identity is now work: ivps carries an immutable id per node and instance; durable state follows the immutable id, so renames are safe. The adapter seam for infra tools other than ivps stays future.
8. Cross-host deployment glue (manifest, desired inputs) stays minimal in Cloudify's own trees; the per-node capture is the primary record.

Consequences: REDESIGN's data-homes and physical-state sections are aligned in this commit; the revision-9 Phase 4 design and its review rounds are superseded and redone under this geometry; schemas and writers land only with the redone design; ADR-025's comparison rules carry into the guard mechanism.

## ADR-027: Cloudify inventory - naming, layout, event content, and direct-deployment synthesis

Status: accepted (Rachid, 2026-09-17)

Context: the per-node state tree under ADR-026 was named "capture". Design discussion on audit and reproducibility showed four gaps: the name invited confusion with the ivps inventory and with the deleted registry; the deployment directory left no room for future non-package facts; events carried no value content, so the per-node tree was not derivable from the event log and historical values were unrecoverable once overwritten; and bare direct installs mutated hosts outside any deployment, contradicting the "nothing out-of-band" contract.

Decision:

- The per-node tree is named the **cloudify inventory** (ivps inventory: the hosts tree; cloudify inventories: what cloudify configured on each host, plugged into the ivps tree). The term "capture" is retired; "registry" stays reserved for the deleted old format and its migration command.
- The deployment directory gains a `packages/` segment: `deployments/<application>/<flavor>/<deployment-name>/packages/<package>/<package-instance>/state.json`, reserving the deployment directory for future non-package facts.
- Every event records the writing cloudify tool version, and every non-secret event value carries its `source_form`; secrets carry only a reference or a digest, never both, never a source form. Consequence: the inventory is derivable from the event log; reproduction of historical values rests on these recorded forms, never on the availability of a git commit.
- The commit remains a provenance and drift guard only (executed-code check, commit-drift gate); reproduction is anchored on recorded package versions plus value source forms.
- The application namespace `_direct` is reserved. A bare direct install with no `--name` synthesizes an ordinary deployment under it: generated name, virtual one-step runbook with reserved stable step ID `direct`, manifest under the uniform commit rule, full inventory, events, guard, reliance, and teardown. Bare installs never match; explicit `--name` reuses that deployment. Direct mutation outside a deployment no longer exists.
- Native (non-cloudify) dependencies pulled by a recipe stay report-only result subjects; reproducing them is the machine package manager's own ledger.

Consequences: schemas gain `tool_version`, conditional non-secret `source_form`, the `packages/` layout, and the reserved step ID `direct`; docs and GLOSSARY rename capture to cloudify inventory; direct commands gain deployment lifecycle semantics; no compatibility shims are introduced (one v2 path).

## ADR-028: Host origin and continuity anchor

Status: accepted (Rachid, 2026-09-18)

Context: ivps and the engine can mutate hosts (restore, recreate, move), so a cloudify inventory can never claim "the machine is in this state". A host baseline is the machine's origin identity, not a system scan: an os-release-style probe cannot distinguish a pristine image from a sophisticated custom base.

Decision:

- Each host's inventory binds two facts, written once at first inventory write with the same immutable create-if-absent discipline as events, in the framework `cloudify/` directory beside `deployments/`:
  - `origin`: base image fingerprint and created-at from the engine or ivps inventory (provider and image for created nodes), marked `discovered` (engine answered), `asserted` (operator supplied `--baseline <ref>`), or `unknown`;
  - `continuity`: the immutable ivps host id plus the last-seen boot id.
- Every dispatch compares the observed pair (host id, boot id) against the recorded continuity before any mutation. A replaced machine (new instance id) or a rewound one (same id, new boot id) fails before mutation with a named message - verify or re-adoption is the operator's next move. Cloudify never silently mutates on top of an ivps or engine act.
- Prerequisite: ivps instance records (`nodes/<node-id>/instances/<instance-id>/instance.json`: immutable id, name, engine, base image fingerprint, created-at, engine uuid; approved by Rachid, human scanability first for both tools). Until they exist, instance hosts have no durable identity and external hosts stay suspended (Phase 5).

Consequences: design gains a "Host origin and continuity" section with tests; the ivps instance-record follow-up unlocks instance inventory roots (`ivps node path <node>:<instance>`), cloudify `ivps:<node-id>:<instance-id>` keys, and the baseline fingerprint in one feature.

## ADR-029: The recipe default is the recipe's own on-host fallback, never a cloudify-sourced value

Status: accepted (Rachid, 2026-09-18)

Context: the precedence ladder names `recipe default` as its weakest rung, and `.remote-vars` carries `NAME=value` defaulted stanzas. Read carelessly, the stanza looks like a value source cloudify should export when nothing else supplies the name. The implementation does the opposite: `cloudify_vars_pkg_read` claims a declared name only from the caller env, `_cloudify_vars_decl_line` states the mirror text is "never a value", and a declared-but-unsupplied name is simply absent from the dispatch context - the recipe's own `${NAME:-default}` then applies on the host (for example `pkg/guacamole/configure.sh:44` vs the `CLOUDIFY_GUACAMOLE_ADMIN_USER=guacadmin` stanza).

Decision: the recipe default is the recipe's own shell fallback, evaluated by the recipe on the host. Cloudify never exports the `.remote-vars` mirror text; the mirror is declaration metadata (kind, preflight, `cloudify vars declared` display) and must mirror the recipe's fallback text. The dispatch context carries only supplied values; a declared-but-unsupplied name has no context entry. Effective host values are identical under this model and under stanza-as-source; what differs is that cloudify's context and captures record only what was actually supplied.

Rejected alternative: exporting the mirror text as a `recipe`-sourced value when nothing supplies the name. It would make captures carry the full effective configuration and make matching see defaults explicitly, but it would also put repo-stored mirror text into the forwarding path - breaking the "values live in the caller env or a store, never in the repo" rule for any secret-named defaulted stanza, unless a heuristic/marker guard were added. Rejected for Phase 4; revisiting requires a new ADR.

Consequences: REDESIGN's ladder sentences carry the clarification; `lib/vars.sh`'s header names the on-host fallback; the README value-source list states the non-forwarding consequence. Captures record supplied values only; recipe-internal defaults remain the recipe's private fallback. Diagnostics note: this exact confusion was resolved by reading the code path plus one localhost shell-semantics repro, not by improvising diagnostics.

## ADR-030: Reconfigure seeds from applied set values - a value you set outranks the store until you unset it

Status: accepted (Rachid, 2026-09-21)

Context: The reconfigure ladder needed a seeding rule for previously applied values. Trace the shadow case: install with the deployment store holding PORT=8080 and the caller environment PORT=4000 applies 4000 and records applied=4000. An unscoped ladder fails both ways: applied below the deployment store resurrects 8080 at reconfigure (a never-applied value silently applied because nobody re-supplied the env), and applied above the store freezes it (store edits never land - the door install's refusal points to is dead).

Decision:

- The discriminator is provenance, not application. A value whose resolution source at apply time was the caller environment is "set"; a store-supplied value is not. The applied record and its events carry each value's resolution source (the event enum: caller, deployment, application, package, global, recipe, migration); the interface renders source=caller as "set".
- Reconfigure resolves, strongest first: caller environment > applied set values > deployment desired inputs > application defaults > package defaults > global defaults > recipe defaults.
- Applied non-set values never seed: the store re-supplies them when present, and when the store entry is gone the recipe's on-host default is the honest state - the operator deleted the declaration.
- `cloudify deployment show` gains an applied-inputs section (names, source forms, set/store, secrets masked to reference or digest), and `cloudify deployment unset <id> <NAME>` clears the set-mark through an event-backed inventory transition (host lock, one event, revision bump). The operator's model: a value you set outranks everything until you unset it; a value the store supplied stays the store's to change.
- A set literal secret is digest-only in applied and cannot seed: reconfigure fails before mutation demanding resupply, digest-checked. Only an explicit environment act changes a set secret.
- Install is unchanged - same rungs, same order, same exports; only the commit writes the provenance field.

Consequences: no silent resurrection and no dead store-edit door, so no divergence gate is needed; the package-state value object gains the required source field (schema plus fixtures); the comparable value objects that matching consumes carry source; README documents the set/unset model. Rejected: applied above deployment for all values (freezes the store), applied below deployment for all values (resurrects shadowed values), applied non-set as a rung (store redundancy that buffers deliberate deletion).

## ADR-031: An unnamed run creates only the first deployment of an application; a second deployment requires a name

Status: accepted (Rachid, 2026-09-21)

Context: matching had to decide converge-or-fork by comparing a run's resolved values against each candidate deployment's recorded requested values. Literal secrets are stored as digests only, so an unnamed run that did not resupply a recorded secret could not be proven identical - the planned "matching resupply" machinery (demand the plaintext, digest-check it) was growing a third comparison outcome and a silent-fork hazard: a second deployment created because a secret could not be compared, then installing with a recipe fallback secret.

Decision: deploy the same application twice and at least one deployment must be named. An unnamed run with zero existing deployments of that application and flavor creates the first one (generated id, printed). An unnamed run facing existing deployments converges only on proven identity; a differing - or unprovable - configuration refuses with a named error listing the deployments. The matching-resupply machinery is not built; nothing forks silently.

Consequences: matching's comparison survives unchanged for convergence detection; its create path only runs at zero deployments; the fork cases (differing values, differing bindings, differing covered set, interrupted candidate, unprovable secret) all end in the same named refusal directing the operator to --name. REDESIGN's matching sentence is amended in the same commit.

## ADR-032: A bare multi-host invocation synthesizes one _direct deployment spanning its hosts

Status: accepted (Rachid's ruling, 2026-09-30) - implemented 2026-09-30 (unit 790/0; two-host e2e 9/9).

Context: ADR-027 made bare direct installs synthesize ordinary deployments under the reserved `_direct` application so no mutation happens out-of-band. The synthesis today happens per dispatch: `cloudify --on h1 --on h2 install a b c` leaves one deployment per host (each named `<first-package>-<utc>`, one `direct` slot), because the worker synthesizes after each host's child finishes. Deployments are natively multi-host (a runbook binds one slot per target), `deployment delete` already sweeps every inventory tree for the deployment's records, and Rachid ruled that the per-host split is the wrong granularity for one invocation.

Decision: one invocation with no runbook and no explicit `--name` synthesizes ONE `_direct` deployment spanning every host the invocation targeted: one manifest, one binding per host (slot per host word; the single-host case keeps the `direct` slot), all package records of the invocation under that one identity. The name is generated once per invocation (first-package word + UTC timestamp, unchanged shape), not once per host.

Consequences: `deployment delete`/teardown on a synthesized bucket spans hosts - the same semantics as any multi-slot deployment, which is the point. The synthesis moves from the per-dispatch worker hook to invocation level in the router (the name is computed once and carried by every dispatch of the invocation); manifest binding writes gain add-if-absent merge semantics so concurrent host workers accumulate bindings instead of clobbering. ADR-027's synthesis rule is amended; nothing else changes.

## ADR-033: Omarchy is a standing wait, not a rejection; GUI keyboard capture gets canonical evasions

**Status:** Accepted (amends ADR-016's revisit clause; ADR-016 otherwise stands)

**Context:** Rachid ruled (2026-10-12) that Omarchy is a dead end as a flat rejection - wrong verdict shape. Hyprland is actively averse to VPS/containers, and we are *waiting for the community* to offer a container path (headless Hyprland + wayvnc in LXC/Incus, software rendering, or equivalent), not closing the door. Separately, the same review surfaced that the i3 rejection (2026-08-31) rested on the browser key-capture pit - Super/Alt/Ctrl combos are eaten by the Windows host before the browser - and that this pit has canonical evasions we had not evaluated: dedicated clients bypassing the browser entirely (xrdp:3389 via mstsc), Guacamole's post-1.6.0 mitigations (on-screen keyboard GUACAMOLE-2277, meta-to-ctrl GUACAMOLE-2229), and streaming stacks (Sunshine/Moonlight) if full-keys-in-browser ever becomes a requirement.

**Decision:** Omarchy status = **waiting**, not rejected. The trigger to reopen stays ADR-016's community-proven container path; no timeline, no experiment until then. Keyboard capture is treated as an engineering problem with the evasion ladder above (native client first, Guacamole upgrade second, streaming last), not as a reason to avoid keyboard-driven tooling on GUI guests.

**Consequences:** No Omarchy package or experiment now; ADR-016's park remains in force. Future GUI-guest work evaluates the keyboard evasion ladder when keyboard-driven WMs are candidates; the i3 rejection is understood as Cortile-vs-i3 under browser constraints, not tiling-vs-tiling.

## ADR-034: Secret capture is opt-in; MVP capture target is secretspec (file provider)

**Status:** Accepted 2026-10-13 (supersedes ADR-011 point 7 - unconditional plaintext capture). Design in REDESIGN.md "Secret capture". No plan, no implementation until Rachid's go; implementation will touch the replay/value path - gate applies.

**Context:** The ivps inventory folder is becoming a GitHub-synced fleet state. Registry value snapshots (ADR-020) hold plaintext secrets, so the sync would publish them. ADR-011 point 7 deferred a secrets backend. Evaluated: placeholder/env-reference snapshots (rejected - redundant with declarations, breaks replay self-containment), relocate registry (unblocks ivps but keeps plaintext), @backend:locator now (post-MVP scope). Rachid's ruling: capture is opt-in policy; the capture target must keep replay self-contained; secretspec (declarative CLI, pluggable providers) is the MVP store - its `file` provider only, later backends follow.

**Decision:**
1. `.remote-vars` `secret NAME` declarations classify vars (existing marker). Name-pattern masking stays for payload debug only.
2. Capture policy is per-deployment, default **off**: secret-declared values are never written to the registry snapshot. Replay without supply fails closed, naming the var and the supply commands (helpful error reads the declaration, not the snapshot).
3. Opt-in modes: **plaintext** (today: value in the registry snapshot; inventory then carries secrets - operator's choice, documented) and **secretspec** (value captured into secretspec; snapshot records mode + key only, never the value).
4. MVP secretspec support = the **file provider only**, per-product layout: a self-contained `~/.config/secretspec/cloudify/` (spec + store side by side; survives cloudify becoming a binary with no checkout). Discovery is production-style: operator `SECRETSPEC_FILE` overrides, else cloudify pins its own product spec - never the working directory. All secretspec access through the CLI verbs (`set`/`get`/`check`), never by writing secretspec's store directly. Cloudify refuses capture with a job-to-be-done error when the pinned spec's chain is not the file provider.
5. Capture targets implement two operations (store, fetch) behind one interface; new backends (keyring next, then others) extend the allowlist + target, not the design.

**Consequences:** Default inventories are sync-safe by construction (secrets never captured). Replays of uncaptured secret deployments need env supply or a capture mode - failure is loud and names the fix. Existing snapshots with captured secrets stay as-is (no retro scrub; a scrub verb is future work). secretspec becomes a runtime dependency only when capture=secretspec. The ivps inventory push remains gated on an audit of what else the folder carries (config.env must stay out).

## ADR-035: Keep simple package secret classification for the MVP

**Status:** Accepted 2026-10-16; supersedes Secret capture (ADR-034) point 1 only where it makes explicit declarations the sole classification source.

**Context:** Existing package variables are also classified by name, while several shipped password declarations have no explicit secret marker.
Requiring new declaration syntax for every secret would increase package-author work before the secret workflow is settled.
Rachid chose to retain the simple current package syntax for the MVP and discuss alternatives separately.

**Decision:** Keep existing explicit secret markers and reference classification, and retain package-value name recognition for `PWD`, `PASSWORD`, `SECRET`, `TOKEN`, and `KEY`.
Name recognition is allowed to classify persisted package values, not only mask debug output.
Do not require package authors to add markers as part of the secretspec MVP.
The application-input classification rule, propagation through mappings, secretspec selection, and secret-location record format remain open design questions.
This decision changes neither capture policy nor the default-off rule.

**Consequences:** Current package classification remains unchanged, including its possible false positives and missed names.
Compare explicit markers, name conventions, and secretspec declarations before replacing it.
The design in REDESIGN.md distinguishes this accepted package rule from the still-unsettled application-input rule.

## ADR-036: Inventory owns current state; the manifest is a read cache

**Status:** Accepted 2026-10-17; records the standing inventory self-sufficiency agreement and the confirmed target-field requirement.

**Context:** Local manifest and event requirements made the current implementation unable to continue reliably from a synchronized inventory alone.
That is a departure from the agreed model, not a new feature to postpone indefinitely.
A target name cannot generally be recovered from directory identity or a reserved adoption step.

**Decision:** Cloudify current state must be reconstructible from the ivps inventory, with runbooks/recipes available and required secret values supplied separately.
History is not required for current-state reconstruction.
Persist the target name in inventory beside the applied package facts.
Treat the manifest solely as a read cache: use it when valid and current, otherwise recreate it from inventory.
Do not make missing local events a prerequisite for reading or continuing current state.
Derive identities already carried by inventory paths and parent identity records instead of keeping independent copies without a demonstrated need.
The exact lean package-record shape remains to be settled.

**Consequences:** Current recovery behavior, record schemas, and captured records must be brought into compliance during implementation after the remaining specification gaps are closed.
A fresh-controller proof must recover target bindings and applied settings without local manifests or history.
History may still answer audit questions and support explicit repair; losing it does not erase current state.
REDESIGN.md carries this contract.

## ADR-037: Secrets enter Cloudify through the environment; secret providers stay outside the MVP

**Status:** Accepted 2026-10-17; supersedes Secret capture (ADR-034)'s Cloudify-managed storage/retrieval, capture modes, provider allowlist, and backend-location recording for the MVP.
It also replaces the secret reference/digest persistence requirement from One dispatch context (ADR-022) and Inventory event content (ADR-027) with secret-name-only recording.

**Context:** Making Cloudify select, write, fetch, and remember secret-provider addresses expanded a provisioning tool into a secret-manager client.
Secretspec already provides a wrapper that supplies environment variables to otherwise unaware commands.
Rachid chose that separation for the MVP; optional aware-consumer UX belongs to later discussion.

**Decision:** Secret values reach Cloudify through the caller's environment.
Cloudify does not invoke secretspec, select its project/profile/provider, write its store, or depend on it being installed.
Secretspec is the recommended external wrapper, not a required supplier; another caller may provide the same environment contract.
Use one secretspec profile per named deployment as the external setup convention, without encoding that convention in Cloudify runtime or inventory.
Persist secret names, never their values, digests, or provider addresses, in normal inventory and future safe snapshots.
Replay retains ordinary recorded settings but takes required secret values from the new invocation's environment, after runbook mappings, never from snapshot literals or provider metadata.
Missing required secret supply must fail before mutation.
The exact classification suffixes, optional-secret behavior, flat record encoding, non-secret set/store behavior, and secret compatibility for shared installations remain open; this decision does not silently replace those contracts.

**Consequences:** Cloudify needs no secret-location policy file, manager-selection hierarchy, provider adapter, or automatic secret capture for the MVP.
Changing an external provider does not change Cloudify records.
Historical replay is replay with newly supplied secrets, not proof of the historical credential identity.
Safe snapshots still need implementation; existing unsafe snapshots are not made safe by this decision.
Cloudify cannot prove secret equality between deployments from secret names alone, so shared-installation behavior needs an explicit conservative rule before implementation.
The classification retained by Simple package secret classification (ADR-035) remains in force until a replacement rule accounts for existing token/key variables.
REDESIGN.md records the new boundary; implementation waits for the remaining specification decisions.

## ADR-038: Defaults ladder, the user-forced bit, and one failure word

**Status:** Accepted 2026-10-17 (Rachid go). Retires the stored desired-inputs clause of One dispatch context (ADR-022) point 2 and the desired-inputs half of Deployment-first inventory (ADR-026) point 8; simplifies Reconfigure seeds from applied set values (ADR-030) to one provenance bit; amends the manifest status vocabulary. Implementation waits for specification convergence.

**Context:** the per-deployment desired-input file duplicated persistence that applied values in inventory already provide once a value can be marked user-forced. The vocabulary called file entries "values" when they are defaults at different scopes. `degraded` and the failure marker used two words for one fact, and a rebuilt manifest inherited an unbounded status enum.

**Decision:**

1. Defaults ladder, weakest to strongest: recipe default < global defaults (`~/.config/cloudify/remote-vars.yaml`) < package defaults (`pkgs/<pkg>.yaml`) < application defaults (`apps/<app>/defaults.yaml`) < application-flavor defaults (`apps/<app>/<flavor>/defaults.yaml`) < environment. Files hold defaults; the environment supplies values; inventory records applied values. The per-deployment values file and the stored "desired inputs" concept are retired; more specific scope wins, and the environment is "right now".
2. User-forced bit: an environment-supplied value that is applied is recorded in the ivps inventory record with a user-forced mark beside the value. Reconfigure resolves environment > applied user-forced values > file defaults > recipe default. Non-forced applied values never seed; their default re-supplies each reconfigure, and a deleted default entry is honored. `deployment unset` removes the bit so defaults govern again. ADR-030's rule survives with one bit instead of six source labels.
3. Application-level defaults hold preferences across all flavors of an application; the flavor file wins on collision (more specific wins).
4. One failure word: `failed` replaces `degraded` in every status surface. Inventory stores no status; it stores the `failed: <phase>` marker, cleared only by a successful install or reconfigure, never by a passing read-only verify. A rebuilt manifest derives exactly: applied settings present -> `installed`; marker -> `failed`; neither -> no word. Local observations keep `adopted`/`installed`/`reconfigured`/`verified`/`failed`. Adopted deployments rebuild to `installed`.
5. Command-surface consequences: the per-deployment `vars` scope is retired; target bindings come from `--target` and recorded bindings in the manifest cache (fed by the inventory target field, Inventory owns current state, ADR-036), never from stored `TARGET_*` entries. Migration: the only live per-deployment values file is octop's, already mirrored in its inventory record.

**Consequences:** first installs are fed by the environment or defaults files; persistence across invocations is inventory state. Docs, schemas, CLI surface and captured records realign during the queued implementation; until then current behavior stands and this ADR is the target contract. Secrets remain environment-only (Secrets enter through the environment, ADR-037) with `****` name markers.

## ADR-039: Marker-only secret classification; `failed: true`

**Status:** Accepted 2026-10-17 (Rachid). Supersedes Simple package secret classification (ADR-035); corrects one detail of Defaults ladder, the user-forced bit, and one failure word (ADR-038).

**Context:** the classification debate ended where it started: the explicit `secret NAME` marker already exists in the code (parsed by `lib/context.sh`, used by `pkg/affine`), so name rules - substring or suffix - are extra machinery. Separately, ADR-038 illustrated the failure marker as `failed: <phase>`; Rachid ruled it a boolean.

**Decision:**
1. Classification is marker-only: a name is secret when its declaration marks it with `secret NAME` in the package's `.remote-vars`. The name-recognition heuristic (`PWD|PASSWORD|SECRET|TOKEN|KEY`) is retired; ADR-035's interim keep-rule is superseded.
2. Runbook `inputs:` entries carry the same spelling: `secret NAME` entries in the comma list. A mapping is secret when either side is marked.
3. Implementation adds one sweep over every `pkg/*/.remote-vars` and shipped runbook, retiring the heuristic in the same change.
4. The failure marker is `"failed": true`, set by any failed operation and cleared only by a successful install or reconfigure (correcting ADR-038's `<phase>` illustration).

**Consequences:** classification needs no name rules; secret status is visible in one place per package and one list per runbook. Misclassification surfaces during the sweep audit or as failed hooks, not silently. Schemas and records land with implementation.

## ADR-040: Evolve schema v1 in place for state convergence

**Status:** Accepted 2026-10-17 (Rachid's approval of the State convergence plan).

**Context:** Inventory authority (ADR-036), Environment-only secrets (ADR-037), Defaults ladder (ADR-038), and Marker-only classification (ADR-039) replace nested package records with root settings and minimal metadata.
The existing closed version-1 schemas reject that shape.
The implementation proposal reported no external consumers; the prerequisite audit must check that assumption before schema edits.

**Decision:** Change the existing version-1 schemas, validator, and fixtures in place, retaining `schema_version: 1`, rather than creating schema v2.
Cut over all readers and writers together and explicitly convert existing records with a dry run, restricted backup, validated atomic writes, and rollback by Git revert plus backup restoration.
Keep this work on feature branch `feat/state-convergence`; any live inventory conversion requires separate approval of its dry run.
If the consumer audit finds an external compatibility obligation, surface it before changing schemas rather than silently breaking it.

**Consequences:** The package record contract is incompatible despite the retained schema-version number; version alone cannot distinguish old and new records.
The pre-1.0 tool release moves to `0.4.0`, and runtime must not retain a permanent dual reader.
REDESIGN.md and PLAN.md carry the approved implementation and migration gates.

## ADR-041: Run the Guacamole canary inside the dedicated test host

**Status:** Accepted 2026-10-17 during the authorized test-host preparation and transport correction.

**Context:** The old canary ran Bats on the laptop, reset snapshots through Incus, changed host keys, and hid product output.
Tests must instead execute inside the dedicated cloudify host through one Tailscale SSH session.
The host is reachable through Tailscale SSH, but a connection from that host back to itself is refused; that does not make the host inaccessible or require a conventional SSH server.

**Decision:** Stream the test tree into cloudify over the existing plain SSH transport, which uses Tailscale identity and MagicDNS, and run all seven real Guacamole lifecycle checks locally inside that host.
Use the streamed CLI and real Docker stack, isolated test configuration/state, and raw product output; refuse leftover workload state rather than silently cleaning during a test run.
Preserve payload forwarding coverage separately through the focused transport tests, byte-exact payload gate, and batch-exit remote E2E.
Prepare or discard old test workloads explicitly before the ladder; do not add another test host, a conventional SSH server, copied credentials, or a fabricated ivps inventory.

**Consequences:** The canary proves real package install/configure/reinstall/uninstall/verify behavior, not end-to-end remote dispatch or inventory recording.
Those claims need their separate tests; a passing canary cannot substitute for them.
Retain complete reports across reruns, include VERSION in the streamed tree, preserve argument boundaries and failure exits, and stop on staging failure.
PLAN.md records this testing split and the remaining acceptance gates.

## ADR-042: Secret markers with an anchored suffix safety net

**Status:** Accepted 2026-10-17 (Rachid's design change and go for Marker sweep, S1).
Supersedes the marker-only classification clauses of ADR-039; its `failed: true` decision remains unchanged.

**Context:** Removing name recognition immediately risks exposing a secret whose explicit marker was missed.
Substring matching is too broad: names such as `TOKEN_FILE` or `MONKEY` are not credentials merely because they contain a matching word.

**Decision:** Keep explicit `secret NAME` markers in package declarations and runbook inputs, and replace substring matching with the fixed suffix list `_PASSWORD`, `_SECRET`, `_TOKEN`, `_KEY`, `_PWD`.
Match the literal underscore and end of name, case-sensitively; no substring or bare-name match, and no automatic expansion of the list.
A marker remains sufficient for non-obvious names such as `CLOUDIFY_ZITADEL_MASTERKEY`.
Either a marker or a suffix match on either mapping side makes that mapped input secret; fan-out must not expose the same input through another alias.
Use the same suffix rule for context classification and display masking.
Keep the planned explicit-marker sweep; suffix recognition is a safety net, not a replacement for declarations.
Put complete removal of name-based secret recognition on the roadmap, requiring a later explicit decision after marker coverage and migration risks are checked.

**Consequences:** Fewer ordinary names are misclassified, while conventional secret endings remain protected if their markers are missing.
A public name ending in `_KEY` can still be conservatively masked; this rule does not infer whether key material is public or private.
Marker-only classification is deferred, not implemented in S1.
This changes classification only; secret-source, record, preflight, snapshot, and replay changes keep their existing implementation slices.
REDESIGN.md and PLAN.md carry the revised contract.

## ADR-043: Convert live records per application, not by bulk dry run

**Status:** Accepted 2026-10-17. Supersedes only the dry-run clause of Evolve schema v1 in place for state convergence (ADR-040); its in-place evolution, idempotence, restricted backup, validated atomic writes, coordinated reader/writer cutover, and rollback clauses remain in force.

**Context:** The state convergence plan must convert existing live records (one record per package instance per host, plus legacy registry records) to the evolved schema. ADR-040 gated any live conversion behind approval of a reviewed dry run. Rachid ruled instead that conversion must follow the same pattern as the earlier adoption of existing deployed but undocumented packages and applications into the ivps inventory and cloudify manifests: one application at a time, validating the approach on each and fixing in real time before harm spreads cloud-wide. A converter bug silently corrupts the only copy of an instance's applied values, so the safety net shifts from a pre-conversion dry run to a per-application blast radius with backup before every write and rollback ready.

**Decision:** Live conversion runs in production one application at a time. Each application's conversion is its own event: convert that application's records (backup before every write, idempotent, value-free reports), verify the application still resolves variables and behaves correctly, then move to the next. Any deviation found on one application is fixed before the next begins. No bulk dry-run review gates production; a dry-run mode may exist in the converter but is not the gate. Deleting octop's deployment defaults file remains a separately surfaced decision.

**Consequences:** The first application conversion needs an explicit go, and each subsequent application reports its result before the next starts. A bad conversion is bounded to one application and reversible by backup restoration. Bulk cutover disappears; the campaign becomes a sequence of small reviewed steps - slower overall, but damage cannot spread cloud-wide.

## ADR-044: Direct state is state with a mechanical lifecycle

**Status:** Accepted 2026-10-18 (Rachid's ruling). Supersedes: the "observation bucket, never seeds applied values" clause and the unnamed-verify-records-nothing clause where a state is resolved (already-known ADRs, original wording retained).

**Context:** A bare package command with no runbook and no `--name` must not mutate out of band, so it synthesizes a deployment under the reserved `_direct` application. That synthesis named every invocation with a UTC timestamp and treated the result as an observation bucket: nothing read it back, no operation deleted it, and an age-based retention sweep was the only bound. Months of tests and ad-hoc work left 286 such deployments against four real ones, one package owning twelve "deployments" that all described the same installation, and a listing that pays an inventory lookup per binding. The bucket framing also meant the recorded values were never reused, so a repeat bare command could not recognise its own earlier state.

**Decision:** A direct deployment is state of the same weight as a named deployment. It exists exactly while its payload is deployed. A bare install creates or updates it; a successful teardown deletes the package's record mechanically inside the worker, and the deployment's manifest once no records or bindings remain. Its recorded applied values seed later dispatches, with the caller environment still winning per the defaults ladder. A nameless verify that resolves to a direct state records its outcome under it; with no state it stays an ad-hoc observation and records nothing. Retention sweeps are a debris backstop, never the lifecycle. A liveness sweep may delete only debris and must never delete a named deployment's records because a host dropped out of the live inventory.

**Consequences:** Test and audit runs stop polluting the inventory by construction, not by discipline. Repeating a bare command is idempotent against its own state. The already-accumulated timestamp-named direct states are discarded in one deliberate live operation that keeps only deployments whose installations exist in the world. `deployment list` distinguishes named deployments from direct state.

## ADR-045: Direct deployment naming and nameless resolution

**Status:** Accepted 2026-10-18 (Rachid's ruling). Supersedes only the per-invocation timestamp-naming clause of the earlier decision that a bare multi-host invocation synthesizes one `_direct` deployment spanning its hosts; that decision's core stands.

**Context:** A state's name must survive a reconfigure, which changes values, so a name derived from values would orphan the state at the moment it is updated. But two dispatches of one package that differ in at least one non-secret value are two installations and must receive distinct names, including when they run in parallel. A timestamp per invocation makes every repeat a new deployment instead of an update.

**Decision:** An explicit `--name` wins. Otherwise the name is allocated under the host mutation lock as the first free of the invocation's first package word and its numbered suffixes (`bat`, `bat-2`, ...); one name per invocation, carried to every host it targets. Values never participate in naming. A nameless command that is not an install resolves by candidates: the deployments holding a record for that package on that host. Exactly one candidate whose recorded values equal this invocation's resolved values proceeds silently, which is the idempotent reapply. Otherwise the candidates are listed and the command stops; forcing proceeds on the single-candidate case as a reconfigure. Duplicate protection compares package, host and non-secret applied values, never the package name alone.

**Consequences:** Names are stable identities; values are mutable properties. Parallel differing installs cannot collide, and repeats converge instead of multiplying. A one-off migration matches the accumulated timestamp-named direct states to real installations before discarding the rest. The plan's Unnamed deployment matching item gains this resolver.

## ADR-046: Verification owns only Cloudify's own actions, and never compares a deployment against defaults

**Status:** Accepted 2026-10-20 (Rachid's ruling).

**Context:** A verify hook reads environment values. For a recorded deployment those values are the record's; for an unnamed dispatch there is no record, so the hook falls back to recipe defaults and file defaults. The same command therefore produced two different meanings - a verdict against recorded state, and a probe against whatever defaults happened to exist - while both printed the same word. Adopting pi-pocket showed it plainly: the hook verified a live app against its own `${PI_POCKET_PORT:-8787}` fallback. A real deployment checked against defaults is a category error, not a weak check: a default-driven pass is indistinguishable from a real verdict, and a default-driven failure says nothing about the deployment.

Packages are opaque to the framework: a recipe writes its own units, its own config files and its own sockets, so the framework cannot know what "correct" means for them.

**Decision:** Two rules.

1. **Provenance.** A verification compares a deployment against its own recorded values, never against defaults. With no record there is no verification: an unnamed dispatch is an observation of liveness, it carries its own word and never a convergence verdict.
2. **Ownership.** Cloudify checks only facts about its own actions - the packages it installed, the paths it created, the bindings and records it wrote - and it relays the verdicts that recipe and runbook verifications report. Anything that is package behavior (listening sockets, the units and config files a recipe writes, whether the app's live configuration matches the record) belongs to that recipe's or runbook's own verification, and cloudify neither substitutes for it nor infers it.

**Consequences:** A hook's coverage becomes an explicit property of the hook rather than an assumption about the framework. Framework checks shrink to what the framework actually did, which makes them honest and cheap. The boundary also names where to invest: standardizing what recipes hand-write today (units in particular) is what would let the framework verify more without pretending to know opaque packages.

## ADR-047: Secret capture to securevault - Cloudify reads like ivps and stores what the user types

**Status:** Accepted 2026-12-07 (Rachid's rulings, one question at a time in session). Supersedes, in Secrets enter through the environment (ADR-037): "Cloudify does not invoke secretspec, select its project/profile/provider, write its store, or depend on it being installed", the no-capture consequence, and the "no secret-demand preflight" rule recorded with it. Keeps from it: records, events and snapshots hold secret names only, never values, digests or provider addresses. Secret capture to secretspec (ADR-034) stays history.

**Context:** Environment-only secrets left three gaps. A deployment could not be replayed unless someone remembered and re-supplied every secret by hand. A `verify` or `uninstall` was refused when any recorded secret was missing, even one it never used. Cloudify's own working secrets sat in a plain-text credentials file. Meanwhile ivps proved a secret model on the same machines: declared needs per command, environment first, one `secretspec get` per missing key through the securevault grant provider, a bounded interactive wait with a terminal and a refusal block without one. securevault keeps one root-owned vault per machine; every write needs sudo and the vault master password, which agents never hold, and entry descriptions are owner-only. secretspec accepts only plain identifiers as names but reaches any store path through a declaration's `ref`, and securevault already accepts `/` in keys.

**Decision:**
1. Cloudify reads secrets exactly as ivps does: declared needs, environment first, then one `secretspec get` per missing needed key, all before the first side effect; never a bulk read; secretspec error text printed verbatim, never parsed. secretspec is the only read path; securevault is the only store.
2. A flag prints a command's needed secret names, reasons and grant line without contacting anything, so an outside script can fetch and inject them and run Cloudify, which then calls nothing.
3. Packages declare their variables in a YAML file read with mikefarah yq v4. A secret entry carries `why` and `needed_for`, in the command words the user types (`install`, `configure`, `uninstall`, `verify`); absent, `needed_for` is install and configure. A runbook declares nothing new: its existing input mapping turns package needs into input needs. Cloudify's working secrets are declared per command in a needs file beside the script, like ivps's.
4. Secrets the user supplies when a deployment is first made come from the environment or a hidden prompt, never from the vault, and Cloudify stores them in securevault at `CLOUDIFY/<application>/<flavor>/<deployment>/<NAME>`; working secrets live at `CLOUDIFY/credentials/<NAME>`. Cloudify asks secretspec for the plain name and points a `ref` at the path. The path is computed, never recorded.
5. An optional secret matters only when the deployment is first made: used if present, never asked for. Once recorded it is required on every later run that needs it.
6. Prompts depend on whether a terminal can be opened, not on whether an agent drives the run. With a terminal: ivps's bounded wait for grants, a hidden prompt for new inputs, and Cloudify runs the vault writes and deletes so the user types the passwords. Without one: refusal before any side effect for missing reads, and the exact write or delete commands printed for the user.
7. Stored secrets are overwritten when a new value is supplied and deleted with the deployment. A secret generated on the target host is stored by the user with a dedicated command, which also records its name; a replay missing any recorded secret refuses, including on a machine whose vault lacks it.
8. Cloudify runs ivps in script mode and relays its refusal with Cloudify's own re-run line; both tools share one grant token file chosen by Cloudify.
9. The `@backend:` lookup is removed; `@base64:` stays as an encoding for multi-line values in defaults files. The unused secret digest in the dispatch context and the all-or-nothing resupply check are removed. The plain-text credentials file is retired.

**Consequences:** Deployments become replayable without hand-kept secrets, and secret-free commands stop being blocked. secretspec and securevault's provider become controller dependencies; yq v4 becomes a dependency of the controller and of every target host, because hosts re-read package declarations (amended 2026-12-07 when the build found this; Rachid chose installing yq on hosts through `cloudify init` over a home-made reader). The first deployment with a terminal costs the user the sudo and master passwords, and, until securevault accepts a value on stdin, typing the value twice. Without a terminal a deployment is not replayable until the user runs the printed store commands. Vault copying between machines stays manual. The design is recorded in PRD.md ("Secret supply, capture and replay"); the build is tracked in PLAN.md.

## ADR-048: Read packages from a separate XDG register

**Status:** Accepted for implementation (2026-12-13).

**Context:** The installed CLI may reside outside its usual tool checkout and the package recipes follow their own release cadence.
The package register was seeded from the tool's recipe tree.

**Decision:** Use the register checkout at `$XDG_DATA_HOME/cloudify/pkg`, with `$HOME/.local/share` as the data-home default and `CLOUDIFY_PKGS_REGISTRY_DIR` as the explicit override.
Each visible directory at the register root is one package, including the test fixtures.
Git authenticates when the checkout is cloned.
A missing register produces the authenticated clone instructions.
Tool files are relative to the resolved CLI script.
Package metadata supplies the same declaration and dispatch contracts and ivps continues to own deployment records.

**Consequences:** Stage the register on controllers and targets before upgrading the tool.
The read side was verified on Cloudai before the tool repo stopped shipping recipes.
The test runner archives the committed register alongside the tool in its existing SSH session.
Cloudai uses its existing GitHub access for the private register.
The release is `1.0.0` because existing hosts need a register checkout before upgrading.

## ADR-049: Fresh-host setup - an empty sudo password means passwordless sudo on the target, and a failed setup stops the dispatch

**Status:** Accepted (2026-12-14).

**Context:** A live install on a fresh Ubuntu 24.04 container, reached as root with an empty remote sudo password, failed in four ways.
The controller already treated an empty sudo password as passwordless sudo, but on the target the sudo wrapper, the GitHub release installer and the hosts-file helper refused it.
The release installer requires jq, and host setup had not installed jq yet when it installed yq.
After host setup failed, the remote payload kept going and ran the requested command anyway. That command then failed on the missing yq and suggested `cloudify add yq`, which does not exist.
The bootstrap script tested a debug variable that is never set, so every debug branch ran. Its non-debug branch copied the CLI into the system bin directory, which would break every host because the CLI finds its modules next to its resolved script path. Only the always-true debug test kept hosts on a symbolic link.

**Decision:**
- An empty sudo password means passwordless sudo on the target, as it already does on the controller. Privileged calls then run `sudo -n` with their arguments unchanged and standard input untouched. When sudo still asks for a password, the call fails at once with Cloudify's own message naming the user, the host and the variable to set. A non-empty password keeps the existing path: it travels on standard input only, never in arguments.
- The GitHub release installer installs jq itself when it is missing, through the apt wrapper. Every package installed from a release then works on a fresh host, and host setup needs no ordering trick.
- A failed host setup (`cloudify init`) stops the remote payload with its own exit code, before the requested command runs.
  The payload does not gate on the bootstrap script's exit code: that code is whatever the script's last line returns, and a bootstrap that leaves no CLI already makes host setup fail.
- The bootstrap always links the CLI into the system bin directory and never copies it. Its debug output follows the forwarded `DEBUG` flag.
- The sudo wrapper's password path still flattens its arguments into one shell string, which breaks `sudo -u <user> ...`. That is a separate defect, tracked on its own.

**Consequences:** The payload gains one line, so the eight payload goldens are re-captured once, with the diff shown, after Rachid's go.
The pinning test "the release installer fails gracefully when jq is missing" becomes "the release installer installs jq when missing" (Rachid's go, 2026-12-14).
The bootstrap is a live, always-latest script: an edit reaches every host at its next update window, so publishing it needs Rachid's go, and the debug fix and the link-only fix ship together.
Error hints name `cloudify init`, which installs yq before reading any declaration; `cloudify install yq` would itself need yq (found by the PR review, 2026-12-15).
