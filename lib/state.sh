#!/usr/bin/env bash
# lib/state.sh - the Cloudify state root and the deployment manifest (Phase 3).
#
# Two things live here, and nothing else:
#   1. the ONE state-root helper (PRD "Data homes"):
#      ${XDG_STATE_HOME:-$HOME/.local/state}/cloudify. Desired inputs and
#      defaults stay under the existing Cloudify configuration helper
#      (lib/vars.sh:cloudify_vars_config_dir); current state routes here.
#      The manifest uses it today; the Phase 4/6 runs, events and external-host
#      state get their path helpers here now so no later phase invents a root.
#   2. the deployment manifest: one local flock per manifest, atomic creation
#      before the first mutating step, and the fields of
#      schemas/v1/deployment-manifest.schema.json exactly (schema_version 1).
#      Identity, application commit, deployment name, target bindings,
#      lifecycle status, created_at, last run and event IDs. Never an applied
#      package value.
#
# Validation. `jq` is a hard prerequisite of this module: the manifest is
# rendered with `jq -n` and validated against schemas/v1/deployment-manifest.schema.json
# with the one schema checker, schemas/v1/lib/schema-check.jq, before the atomic
# rename. There is no shell fallback and no second copy of the schema rules, so a
# jq-less host fails loudly before any mutation instead of silently skipping
# validation.
#
# Run and event IDs stay null here: Phase 6 owns run and event records, and this
# slice must not fabricate a run record. A run killed before its first event
# leaves `status: null` in the manifest - recorded, nothing proved; classifying
# a stale run as stale is Phase 6's job.
#
# Interface:
#   cloudify_state_root                              print the state root
#   cloudify_state_path <relative...>                print a path under it
#   cloudify_state_ensure_dir <dir>                  mkdir -p with mode 0700
#   cloudify_state_deployment_dir <app> <flavor> <name>
#   cloudify_state_manifest_file <app> <flavor> <name>
#   cloudify_state_lock_file <app> <flavor> <name>
#   cloudify_state_runs_dir <app> <flavor> <name>    (Phase 6)
#   cloudify_state_events_dir <year-month>           (Phase 6)
#   cloudify_state_external_host_dir <host-id>       (later phase)
#   cloudify_state_list_manifests                    one app<TAB>flavor<TAB>name<TAB>path
#   cloudify_commit_of <dir>                         print a 40-hex commit, else nothing
#   cloudify_tree_unreproducible <dir>               rc 0 when dirty or unidentified
#   cloudify_manifest_write <app> <flavor> <name> <status> <commit> <dev> <bindings-file>
#   cloudify_manifest_exists <app> <flavor> <name>
#   cloudify_manifest_field <app> <flavor> <name> <key>
#   cloudify_manifest_bindings <app> <flavor> <name>
#     one slot<TAB>address<TAB>node<TAB>instance<TAB>ssh_host per binding
#   cloudify_manifest_validate_file <file>
#   cloudify_manifest_describe <app> <flavor> <name>
#
# A bindings file is one `slot<TAB>address<TAB>node<TAB>instance<TAB>ssh_host`
# line per target slot, exactly the shape lib/runbooks.sh derives from
# cloudify_runbook_bind_targets.
set -Eeuo pipefail

[[ -n "${_CLOUDIFY_STATE_LOADED:-}" ]] && return 0
_CLOUDIFY_STATE_LOADED=1

# How Cloudify runs ivps: script mode, errors shown, refusals relayed (ADR-047).
if [[ -z "${_CLOUDIFY_IVPS_LOADED:-}" ]]; then
    # shellcheck source=/dev/null
    source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/ivps.sh"
fi

# shellcheck source=/dev/null
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/vars.sh"

_CLOUDIFY_LOCK_TIMEOUT_DEFAULT=30

# The one schema directory, anchored at this module so the checker is found no
# matter what CLOUDIFY_DIR points at (a scratch tree in tests, the repo in a real
# run). CLOUDIFY_SCHEMA_DIR overrides it.
if [[ -z "${CLOUDIFY_SCHEMA_DIR:-}" ]]; then
    CLOUDIFY_SCHEMA_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." 2>/dev/null && pwd)/schemas/v1"
fi
export CLOUDIFY_SCHEMA_DIR

#== State root ==

# cloudify_state_root - the one state root. CLOUDIFY_STATE_DIR overrides it
# (tests, and an operator who keeps state somewhere else).
function cloudify_state_root() {
    if [[ -n "${CLOUDIFY_STATE_DIR:-}" ]]; then
        printf '%s\n' "$CLOUDIFY_STATE_DIR"
        return 0
    fi
    printf '%s\n' "${XDG_STATE_HOME:-$HOME/.local/state}/cloudify"
}

# cloudify_state_path <relative...> - join a path under the state root.
function cloudify_state_path() {
    local root rel
    root=$(cloudify_state_root)
    rel=$(printf '/%s' "$@" | paste -sd/ -)
    printf '%s\n' "${root%/}${rel}"
}

# cloudify_state_ensure_dir <dir> - mkdir -p, then mode 0700.
function cloudify_state_ensure_dir() {
    local dir="${1:-}"
    [[ -n "$dir" ]] || die "cloudify_state_ensure_dir: missing directory."
    (umask 077; mkdir -p "$dir")
    chmod 700 "$dir" 2>/dev/null || true
}

# _cloudify_state_ensure_file_dir <file> - the 0700 parent of a state file.
function _cloudify_state_ensure_file_dir() {
    cloudify_state_ensure_dir "$(dirname "$1")"
}

#== Locks ==

# _cloudify_state_run_locked <lockfile> <cmd...> - run a command under one flock.
# The lock is per file and released when the subshell exits, so no process holds
# it longer than one manifest write (PRD "Write protocol": manifest changes
# use one local per-deployment lock, never held together with a host lock).
function _cloudify_state_run_locked() {
    local lockfile="${1:-}"
    shift || true
    [[ -n "$lockfile" && $# -gt 0 ]] || die "Usage: _cloudify_state_run_locked <lockfile> <cmd...>"
    command -v flock >/dev/null 2>&1 ||
        die "cloudify state: 'flock' is required (util-linux) but not installed."
    # Test-only invariant assertion: the host lock (fd 200) and the manifest
    # lock are never held together (design: one host lock section). Off in
    # production; worker tests run with it on.
    if [[ "${CLOUDIFY_ASSERT_NO_HOST_LOCK:-}" == "1" && -e "/proc/$$/fd/200" ]]; then
        die "state: the manifest lock must never be taken while the host lock (fd 200) is held."
    fi
    _cloudify_state_ensure_file_dir "$lockfile"
    local timeout="${CLOUDIFY_LOCK_TIMEOUT:-$_CLOUDIFY_LOCK_TIMEOUT_DEFAULT}"
    (
        umask 077
        if ! flock -w "$timeout" 200; then
            die "cloudify state: lock '$lockfile' is held by another process (waited ${timeout}s)."
        fi
        "$@"
    ) 200>>"$lockfile"
}

#== Source identity: the commit in use ==

# cloudify_commit_of <dir> - the 40-hex HEAD commit of the repository at <dir>,
# or nothing when git is absent or <dir> is not a repository.
function cloudify_commit_of() {
    local dir="${1:-}"
    [[ -n "$dir" && -d "$dir" ]] || return 0
    command -v git >/dev/null 2>&1 || return 0
    git -C "$dir" rev-parse --verify HEAD 2>/dev/null || return 0
}

# cloudify_tree_unreproducible <dir> - rc 0 when <dir> is not a clean, identified
# git tree (dirty, untracked-only, or not a repository at all). rc 1 otherwise.
function cloudify_tree_unreproducible() {
    local dir="${1:-}" porcelain
    [[ -n "$dir" && -d "$dir" ]] || return 0
    command -v git >/dev/null 2>&1 || return 0
    git -C "$dir" rev-parse --verify HEAD >/dev/null 2>&1 || return 0
    porcelain=$(git -C "$dir" status --porcelain 2>/dev/null) || return 0
    [[ -z "$porcelain" ]] || return 0
    return 1
}

#== Paths and their validation ==

# cloudify_state_deployment_dir <app> <flavor> <name> - validates all three
# components before printing; a rejected component creates nothing.
function cloudify_state_deployment_dir() {
    _cloudify_identity_check_component "application" "${1:-}"
    _cloudify_identity_check_component "flavor" "${2:-}"
    _cloudify_identity_check_component "deployment name" "${3:-}"
    printf '%s\n' "$(cloudify_state_root)/deployments/${1}/${2}/${3}"
}

# cloudify_state_manifest_file <app> <flavor> <name>
function cloudify_state_manifest_file() {
    printf '%s\n' "$(cloudify_state_deployment_dir "${1:-}" "${2:-}" "${3:-}")/manifest.json"
}

# cloudify_state_lock_file <app> <flavor> <name> - the one lock per manifest.
function cloudify_state_lock_file() {
    printf '%s\n' "$(cloudify_state_deployment_dir "${1:-}" "${2:-}" "${3:-}")/.manifest.lock"
}

# cloudify_state_binding_add <app> <flavor> <name> <slot> <ssh-host> [node] [instance]
# ADR-032: a bare multi-host invocation accumulates one binding per host
# under its ONE synthesized deployment - add-if-absent under the manifest
# lock, so per-host workers merge instead of clobbering. The manifest is
# created unproved when absent (status null under the uniform commit rule);
# an existing manifest keeps its status, commit and word. An already-bound
# slot is left untouched (its host's own worker wrote it).
_cloudify_state_binding_add_locked() {
    local app="$1" flavor="$2" name="$3" slot="$4" ssh_host="$5"
    local node="${6:-}" inst="${7:-}"
    local dir manifest status="" commit="" dev=true bindings_file
    dir=$(cloudify_state_deployment_dir "$app" "$flavor" "$name")
    manifest="$dir/manifest.json"
    cloudify_state_ensure_dir "$dir"
    if [[ -f "$manifest" ]]; then
        if cloudify_manifest_bindings "$app" "$flavor" "$name" 2>/dev/null \
            | awk -F'\t' -v s="$slot" '$1 == s { found=1 } END { exit !found }'; then
            return 0
        fi
        status=$(_cloudify_manifest_field_file "$manifest" status) || status=""
        [[ "$status" == "null" ]] && status=""
        commit=$(_cloudify_manifest_field_file "$manifest" application_commit) || commit=""
        [[ "$commit" == "null" ]] && commit=""
        dev=$(_cloudify_manifest_field_file "$manifest" development_override) || dev=true
        [[ "$dev" == "true" ]] || dev=false
    else
        IFS=$'\t' read -r dev commit <<< "$(_cloudify_state_commit_rule)"
    fi
    bindings_file=$(mktemp "${CLOUDIFY_TMP:-/tmp}/binding-add-XXXXXX") \
        || die "binding add: cannot create a bindings file."
    {
        [[ -f "$manifest" ]] && cloudify_manifest_bindings "$app" "$flavor" "$name" 2>/dev/null
        printf '%s\t%s\t%s\t%s\t%s\n' "$slot" "$ssh_host" "$node" "$inst" "$ssh_host"
    } > "$bindings_file"
    # No nested lock: the caller holds the manifest lock, so the inner writer
    # is the unlocked render (the same one cloudify_manifest_write uses).
    _cloudify_manifest_render_write "$dir" "$manifest" "$app" "$flavor" "$name" \
        "$status" "$commit" "$dev" "$bindings_file" ""
    rm -f "$bindings_file"
}

function cloudify_state_binding_add() {
    local app="${1:?}" flavor="${2:?}" name="${3:?}" slot="${4:?}" ssh_host="${5:?}"
    local node="${6:-}" inst="${7:-}"
    _cloudify_manifest_require_tools
    local dir lock
    dir=$(cloudify_state_deployment_dir "$app" "$flavor" "$name")
    lock="$dir/.manifest.lock"
    _cloudify_state_run_locked "$lock" _cloudify_state_binding_add_locked \
        "$app" "$flavor" "$name" "$slot" "$ssh_host" "$node" "$inst"
}

# cloudify_state_runs_dir <app> <flavor> <name> - Phase 6 run records.
function cloudify_state_runs_dir() {
    printf '%s\n' "$(cloudify_state_deployment_dir "${1:-}" "${2:-}" "${3:-}")/runs"
}

# cloudify_state_events_dir <year-month> - Phase 6 event records.
function cloudify_state_events_dir() {
    _cloudify_identity_check_component "event month" "${1:-}"
    printf '%s\n' "$(cloudify_state_root)/events/${1}"
}

# cloudify_state_external_host_dir <host-id> - later-phase external-host state.
function cloudify_state_external_host_dir() {
    _cloudify_identity_check_component "external host id" "${1:-}"
    printf '%s\n' "$(cloudify_state_root)/external-hosts/${1}"
}

# cloudify_state_list_manifests - one `app<TAB>flavor<TAB>name<TAB>path` per
# existing manifest, sorted. Reads only; creates nothing.
function cloudify_state_list_manifests() {
    local root manifest app flavor name
    root=$(cloudify_state_root)
    [[ -d "$root/deployments" ]] || return 0
    while IFS= read -r manifest; do
        [[ -n "$manifest" ]] || continue
        name="${manifest%/manifest.json}"
        name="${name##*/}"
        flavor="${manifest%/manifest.json}"
        flavor="${flavor%/*}"
        flavor="${flavor##*/}"
        app="${manifest%/manifest.json}"
        app="${app%/*}"
        app="${app%/*}"
        app="${app##*/}"
        printf '%s\t%s\t%s\t%s\n' "$app" "$flavor" "$name" "$manifest"
    done < <(find "$root/deployments" -mindepth 4 -maxdepth 4 -type f -name manifest.json 2>/dev/null | sort)
}

#== Manifest rendering and validation ==

# _cloudify_manifest_field_file <file> <key> - one top-level scalar field, read
# with jq. rc 1 when the file or the field is absent. A JSON null prints as
# `null`, a boolean as `true`/`false`.
function _cloudify_manifest_field_file() {
    local file="${1:-}" key="${2:-}" out
    [[ -f "$file" && -n "$key" ]] || return 1
    out=$(jq -r --arg k "$key" \
        'if has($k) then .[$k] else error("no such field: " + $k) end' "$file" 2>/dev/null) ||
        return 1
    printf '%s\n' "$out"
}

# _cloudify_manifest_parse_bindings <file> - one
# `slot<TAB>address<TAB>node<TAB>instance<TAB>ssh_host` per binding, read with jq.
# `join` (not `@tsv`) keeps the bytes exact: the schema forbids tabs, newlines and
# other control characters in these tokens, but it allows a backslash, which
# `@tsv` would escape. A null node, instance or ssh_host prints empty.
function _cloudify_manifest_parse_bindings() {
    local file="${1:-}"
    [[ -f "$file" ]] || return 1
    jq -r '.bindings | to_entries[]
        | [.key, .value.address,
           (.value.node // ""), (.value.instance // ""), (.value.ssh_host // "")]
        | join("\t")' "$file" 2>/dev/null
}

# _cloudify_manifest_render ... - print the manifest on stdout with jq, the one
# encoder. An empty commit prints as JSON null (`development_override` true is
# what the schema requires beside it); empty last run/event IDs print as null.
function _cloudify_manifest_render() {
    local app="$1" flavor="$2" name="$3" status="$4" commit="$5" dev="$6"
    local created="$7" last_run="$8" last_event="$9" bindings="${10}"
    jq -n \
        --arg app "$app" --arg flavor "$flavor" --arg name "$name" \
        --arg status "$status" --arg commit "$commit" --argjson dev "$dev" \
        --arg created "$created" --arg last_run "$last_run" --arg last_event "$last_event" \
        --rawfile bindings "$bindings" '
        ($bindings
         | split("\n")
         | map(select(length > 0) | split("\t"))
         | map(if length != 5 then error("a binding line must have 5 tab-separated fields") else . end)
         | (. as $rows | ($rows | map(.[0])) as $keys
            | if ($keys | length) != ($keys | unique | length)
              then error("duplicate binding slot") else $rows end)
         | map({key: .[0], value: {
                  address: .[1],
                  node:     (if (.[2] // "") == "" then null else .[2] end),
                  instance: (if (.[3] // "") == "" then null else .[3] end),
                  ssh_host: (if (.[4] // "") == "" then null else .[4] end)}})
         | from_entries) as $b
        | {
            schema_version: 1,
            application: $app,
            flavor: $flavor,
            deployment: $name,
            application_commit: (if $commit == "" then null else $commit end),
            development_override: $dev,
            status: (if $status == "" then null else $status end),
            created_at: $created,
            bindings: $b,
            last_run_id: (if $last_run == "" then null else $last_run end),
            last_event_id: (if $last_event == "" then null else $last_event end)
          }'
}

# --- inventory paths (ADR-026): the tree lives on the host, under the
# id-keyed directory ivps hands back; the host lock sits beside it. ---

# cloudify_state_inventory_root <node> [<instance>] - the per-node inventory
# root: the id-keyed directory ivps hands back for the host. A host the local
# ivps inventory cannot resolve is a named error before anything is created
# (the local-inventory prerequisite).
function cloudify_state_inventory_root() {
    local node="${1:?}" inst="${2:-}"
    local _cache_key="${node}:${inst}"
    declare -p _CLOUDIFY_INV_ROOT_CACHE >/dev/null 2>&1 || declare -gA _CLOUDIFY_INV_ROOT_CACHE=()
    if [[ -n "${_CLOUDIFY_INV_ROOT_CACHE[$_cache_key]:-}" ]]; then
        printf '%s\n' "${_CLOUDIFY_INV_ROOT_CACHE[$_cache_key]}"
        return 0
    fi
    command -v ivps >/dev/null 2>&1 ||
        die "inventory: 'ivps' is required to resolve the node path (the local-inventory prerequisite)."
    local d
    d=$(cloudify_ivps node path "$node${inst:+:$inst}") ||
        die "inventory: the local ivps inventory cannot resolve '$node${inst:+:$inst}' (host unknown or node path failed)."
    [[ -n "$d" ]] || die "inventory: 'ivps node path $node${inst:+:$inst}' returned nothing."
    _CLOUDIFY_INV_ROOT_CACHE[$_cache_key]="$d/deployments"
    printf '%s/deployments\n' "$d"
}

# cloudify_state_host_lock_path <node> [<instance>] - the one host mutation
# lock, keyed by the host only (never by package or instance).
function cloudify_state_host_lock_path() {
    local node="${1:?}" inst="${2:-}"
    local root
    root=$(cloudify_state_inventory_root "$node" "${inst:-}")
    printf '%s/cloudify/.host-mutation.lock\n' "$(dirname "$root")"
}

# _cloudify_state_check_package <name> - the package-name shape from the
# inventory schema.
_cloudify_state_check_package() {
    [[ "${1:-}" =~ ^[a-z0-9][a-z0-9._-]*$ ]] ||
        die "Invalid package name '${1:-}' (leading alphanumeric, then lowercase, digits, '.' '_' '-')."
}

# cloudify_state_record_candidates <package> <node> [<instance>]
# Print one `app<TAB>flavor<TAB>deployment` per deployment holding a record for
# that package on that host. Used to resolve an unnamed verification: a verdict
# needs recorded state (ADR-046), so the caller names the deployment that owns
# the record instead of judging a live deployment against recipe defaults.
function cloudify_state_record_candidates() {
    local pkg="${1:?}" node="${2:?}" inst="${3:-}" root rec rel
    root=$(cloudify_state_inventory_root "$node" "$inst")
    [[ -d "$root" ]] || return 0
    while IFS= read -r rec; do
        [[ -f "$rec" ]] || continue
        rel="${rec#"$root"/}"
        # app/flavor/deployment/packages/<pkg>/<instance>/state.json
        printf '%s\t%s\t%s\n' "${rel%%/*}" \
            "$(printf '%s' "$rel" | cut -d/ -f2)" \
            "$(printf '%s' "$rel" | cut -d/ -f3)"
    done < <(find "$root" -mindepth 6 -maxdepth 6 -name state.json -path "*/packages/${pkg}/*" 2>/dev/null | sort)
    return 0
}

# cloudify_state_record_dir <node> [<instance>] <app> <flavor> <deployment>
#   <package> <instance> - the per-deployment inventory record directory on
# the host; every component is validated before anything is printed.
function cloudify_state_record_dir() {
    local node="${1:?}" inst="${2:-}" app="${3:?}" flavor="${4:?}" dep="${5:?}" pkg="${6:?}" key="${7:?}"
    _cloudify_identity_check_component "application" "$app"
    _cloudify_identity_check_component "flavor" "$flavor"
    _cloudify_identity_check_component "deployment name" "$dep"
    _cloudify_state_check_package "$pkg"
    _cloudify_identity_check_instance "package instance" "$key"
    printf '%s/%s/%s/%s/packages/%s/%s\n' \
        "$(cloudify_state_inventory_root "$node" "${inst:-}")" "$app" "$flavor" "$dep" "$pkg" "$key"
}

# cloudify_state_host_baseline_path <capture-root> - the ADR-028 host record:
# origin (image, created_at; discovered/asserted/unknown) beside the
# continuity anchor, written once at first inventory write.
function cloudify_state_host_baseline_path() {
    printf '%s/cloudify/host.json\n' "${1:?}"
}

# cloudify_state_host_baseline_init <capture-root> <discovered|asserted|unknown> [origin-json]
# - create-if-absent (hard link), never overwriting: the origin is recorded
# once; `discovered` reads the engine-sourced record through the local ivps
# inventory, `asserted` takes the operator's origin JSON, `unknown` records
# that nothing could answer. Idempotent: an existing record is a no-op.
function cloudify_state_host_baseline_init() {
    local root="${1:?}" mode="${2:-}"
    local bp
    bp=$(cloudify_state_host_baseline_path "$root")
    [[ -f "$bp" ]] && return 0
    _cloudify_state_event_require_tools
    local host_id origin_json="null"
    host_id=$(basename "$root")
    if [[ "$mode" == discovered ]]; then
        if command -v ivps >/dev/null 2>&1 && \
            origin_json=$(cloudify_ivps_probe node show "${CLOUDIFY_BASELINE_TARGET:-$host_id}" --json); then
            : # engine-sourced facts captured below
        else
            origin_json="null"
            mode="unknown"
        fi
    fi
    mkdir -p "$(dirname "$bp")"
    [[ -n "$origin_json" ]] || origin_json="null"
    local tmp="$bp.tmp$$"
    jq -n --arg host_id "$host_id" --arg mode "$mode" \
        --argjson origin "$origin_json" --arg ts "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" '
        {schema_version: 1,
         origin: {mode: $mode,
                  image: ($origin.image // null),
                  created_at: ($origin.created_at // null),
                  engine: ($origin.engine // null)},
         continuity: {host_id: $host_id, boot_id: null},
         recorded_at: $ts}' > "$tmp" \
        || { rm -f "$tmp"; die "baseline: cannot render the host origin."; }
    mkdir -p "$(dirname "$bp")"
    chmod 600 "$tmp"
    sync "$tmp" 2>/dev/null || true
    if ! ln "$tmp" "$bp" 2>/dev/null; then
        rm -f "$tmp"
        [[ -f "$bp" ]] && return 0
        die "baseline: could not commit '$bp'."
    fi
    rm -f "$tmp"
    sync -d "$(dirname "$bp")" 2>/dev/null || true
    return 0
}

# cloudify_state_host_baseline_check <capture-root> <observed-boot-id> - the
# ADR-028 continuity comparison: the machine present must be the machine the
# baseline describes. Same boot id: refreshes last-seen and passes. A changed
# boot id on the same host id means the machine was rewound or replaced: a
# named refusal, never a silent mutation. No baseline: rc 1 (caller inits).
function cloudify_state_host_baseline_check() {
    local root="${1:?}" boot="${2:?}" bp
    bp=$(cloudify_state_host_baseline_path "$root")
    [[ -f "$bp" ]] || { printf 'baseline: none at %s\n' "$bp"; return 1; }
    local last
    last=$(jq -r '.continuity.boot_id // empty' "$bp")
    if [[ -n "$last" && "$last" != "$boot" ]]; then
        printf 'baseline: host %s was rewound or replaced (last-seen boot %s, now %s); verify or re-adopt.\n' \
            "$(jq -r .continuity.host_id "$bp")" "$last" "$boot"
        return 2
    fi
    local tmp="$bp.tmp$$"
    if ! jq --arg boot "$boot" '.continuity.boot_id = $boot' "$bp" > "$tmp" \
            || ! mv "$tmp" "$bp"; then
        rm -f "$tmp"
        die "baseline: cannot record last-seen boot id."
    fi
    return 0
}

# cloudify_state_host_key_of <node> [<instance>] - the durable host identity
# (schema host_key shape): ivps:<node-id> or ivps:<node-id>:<instance-id>,
# derived from the id-keyed directory ivps hands back (nodes/<nid>[/instances
# /<iid>]).
cloudify_state_host_key_of() {
    local node="${1:?}" inst="${2:-}" root base iid nid
    root=$(cloudify_state_inventory_root "$node" "$inst")   # <id-dir>/deployments
    base=$(dirname "$root")                                  # the id-keyed dir
    if [[ "$base" == */instances/* ]]; then
        iid="${base##*/}"
        nid=$(basename "$(dirname "$(dirname "$base")")")
        printf 'ivps:%s:%s\n' "$nid" "$iid"
    else
        printf 'ivps:%s\n' "${base##*/}"
    fi
}

# cloudify_state_host_lock <node> [<instance>] - the one bounded host mutation
# lock (flock, descriptor 200): acquired before any scan or remote execution,
# held through every write, never nested. Holder metadata (writer host, boot
# id, pid with start ticks, acquired time, host key) is written into the lock
# file under the held flock; a timeout prints it.
function cloudify_state_host_lock() {
    local node="${1:?}" inst="${2:-}"
    local lp timeout holder
    lp=$(cloudify_state_host_lock_path "$node" "${inst:-}")
    mkdir -p "$(dirname "$lp")"
    timeout=${CLOUDIFY_LOCK_TIMEOUT:-$_CLOUDIFY_LOCK_TIMEOUT_DEFAULT}
    exec 200>>"$lp"
    flock -w "$timeout" 200 || {
        holder=$(cat "$lp" 2>/dev/null || printf '(no holder metadata)')
        die "host lock: '$lp' is held by: $holder"
    }
    cloudify_state_writer_identity | jq -c \
        --arg ts "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" --arg hk "$node${inst:+:$inst}" \
        '{host: .host, boot_id: .boot_id, pid: .pid, process_start_ticks: .process_start_ticks,
          acquired_at: $ts, host_key: $hk}' > "$lp"
}

# cloudify_state_host_unlock <node> [<instance>] - release descriptor 200.
function cloudify_state_host_unlock() {
    flock -u 200 2>/dev/null || true
    # Never `exec 200>&- 2>/dev/null`: redirections on exec persist in the
    # shell, so that form permanently silenced every later message. Guard the
    # close instead - a plain exec with a bad fd exits a non-interactive shell.
    if [[ -e "/proc/$BASHPID/fd/200" ]]; then
        exec 200>&-
    fi
}

# cloudify_state_event_id - UTC second plus an 8-hex suffix that is strictly
# increasing within the writer's second: 4 hex of per-second randomness, then
# a 4-hex counter. The counter is file-backed under one flock because ids are
# minted inside command substitution (a subshell) - process globals cannot
# carry them across calls. The log's path order then recovers write order (a
# same-second batch - line events, then their worker-level degraded event -
# sorts as it happened); a new second redraws the random half. Collision
# handling stays with the event writer's create-if-absent link, which
# regenerates; this generator never overwrites a landed event.
function cloudify_state_event_id() {
    local sec root
    sec=$(date -u '+%Y%m%dT%H%M%SZ')
    root=$(cloudify_state_root)
    ( umask 077; mkdir -p "$root" )
    # shellcheck disable=SC2016
    flock "$root/.event-seq" sh -c '
        s=""; r=""; n=0
        read -r s r n < "$1" 2>/dev/null || true
        if [ "$s" != "$2" ] || [ -z "$r" ] || [ -z "$n" ] || [ "$n" -le 0 ]; then
            r=$(od -An -N2 -tx1 /dev/urandom | tr -d " \n")
            n=0
        fi
        n=$(( n + 1 ))
        printf "%s %s %s\n" "$2" "$r" "$n" > "$1"
        printf "%s-%s%04x\n" "$2" "$r" "$n"
    ' event-seq "$root/.event-seq" "$sec"
}

# cloudify_state_writer_identity - who is writing, read once per worker:
# hostname, kernel boot id, pid, process start ticks (proc stat field 22 -
# what distinguishes a reused pid) and the cloudify tool version. Cached in
# the worker so every event of one dispatch carries identical identity.
_CLOUDIFY_STATE_WRITER=""
function cloudify_state_writer_identity() {
    if [[ -z "$_CLOUDIFY_STATE_WRITER" ]]; then
        local ticks
        ticks=$(cut -d' ' -f22 /proc/$$/stat)
        # Strict SemVer, single-sourced: the env override wins (tests), then
        # the repo's VERSION file, then git describe, else unknown.
        local version="${CLOUDIFY_VERSION:-}"
        if [[ -z "$version" ]]; then
            version=$(head -n 1 "${CLOUDIFY_SCHEMA_DIR%/schemas/v1}/VERSION" 2>/dev/null || true)
        fi
        if [[ -z "$version" ]]; then
            version=$(git -C "${CLOUDIFY_SCHEMA_DIR%/schemas/v1}" describe --always --dirty 2>/dev/null || echo unknown)
        fi
        _CLOUDIFY_STATE_WRITER=$(jq -n \
            --arg host "$(hostname)" \
            --arg boot "$(cat /proc/sys/kernel/random/boot_id)" \
            --argjson pid "$$" \
            --argjson ticks "$ticks" \
            --arg tool "$version" \
            '{host: $host, boot_id: $boot, pid: $pid, process_start_ticks: $ticks, tool_version: $tool}')
    fi
    printf '%s\n' "$_CLOUDIFY_STATE_WRITER"
}

# cloudify_state_operator_writer <name> - the adoption writer: names who
# inferred the adopted state, not which process ran (GLOSSARY deployment
# adoption). The name comes from the caller, or CLOUDIFY_OPERATOR when unset
# (tests, scripted adoption); the schema pins the shape and the event writer
# validates it at create time.
function cloudify_state_operator_writer() {
    local name="${1:-${CLOUDIFY_OPERATOR:-}}"
    [[ -n "$name" ]] || die "operator writer: a name is required (argument or CLOUDIFY_OPERATOR)."
    jq -cn --arg name "$name" '{kind: "operator", name: $name}'
}

# cloudify_state_events_root - the event root under the Cloudify state root:
# audit records are per-run history, not node architecture (ADR-026).
function cloudify_state_events_root() {
    printf '%s\n' "${XDG_STATE_HOME:-$HOME/.local/state}/cloudify/events"
}

function _cloudify_state_event_require_tools() {
    command -v jq >/dev/null 2>&1 ||
        die "event: 'jq' is required to write events (install it: apt-get install -y jq)."
    [[ -f "$CLOUDIFY_SCHEMA_DIR/event.schema.json" && -f "$CLOUDIFY_SCHEMA_DIR/lib/schema-check.jq" ]] ||
        die "event: the schema checker is missing under '$CLOUDIFY_SCHEMA_DIR'."
}

# cloudify_state_event_create <body-file> [event-id] - the one immutable event
# writer. Renders body + event_id (+ `at` when the body has none) into a 0600
# temporary in the destination, validates against event.schema.json, flushes,
# then hard-links create-if-absent and flushes the directory. An existing name
# is never overwritten: generated ids regenerate (bounded at three), a pinned
# id fails loudly. Prints the committed event id.
function cloudify_state_event_create() {
    local body="${1:-}" id="${2:-}"
    [[ -f "$body" ]] || die "event: body file '$body' missing."
    _cloudify_state_event_require_tools
    local root final tmp tries=0 body_json
    while :; do
        [[ -n "$id" ]] || id=$(cloudify_state_event_id)
        root=$(cloudify_state_events_root)
        final="$root/${id:0:4}-${id:4:2}/$id.json"
        if [[ -e "$final" ]]; then
            if [[ -n "${2:-}" ]]; then
                die "event: '$final' already exists; refusing to overwrite a pinned event id."
            fi
            id=""
            tries=$((tries + 1))
            (( tries < 3 )) || die "event: no free event id after 3 attempts."
            continue
        fi
        mkdir -p "$(dirname "$final")"
        body_json=$(jq -c --arg id "$id" --arg now "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" '
            .event_id = $id
            | if (has("at") and .at != null) then . else .at = $now end' "$body") \
            || die "event: body '$body' is not valid JSON."
        tmp=$(mktemp "$(dirname "$final")/.event-XXXXXX.json")
        printf '%s\n' "$body_json" > "$tmp"
        chmod 600 "$tmp"
        if ! cloudify_state_validate_file "$CLOUDIFY_SCHEMA_DIR/event.schema.json" "$tmp" >/dev/null; then
            rm -f "$tmp"
            die "event: the rendered event failed schema validation."
        fi
        sync "$tmp" 2>/dev/null || true
        if ln "$tmp" "$final" 2>/dev/null; then
            rm -f "$tmp"
            sync -d "$(dirname "$final")" 2>/dev/null || true
            printf '%s\n' "$id"
            return 0
        fi
        rm -f "$tmp"
        if [[ -e "$final" ]]; then
            if [[ -n "${2:-}" ]]; then
                die "event: '$final' already exists; refusing to overwrite a pinned event id."
            fi
            id=""
            tries=$((tries + 1))
            (( tries < 3 )) || die "event: no free event id after 3 attempts."
            continue
        fi
        die "event: could not hard-link the event into '$final'."
    done
}

# cloudify_state_inventory_check <record> - subject-level gap check: rc 0
# when the record is schema-valid; rc 1 when the record is missing or
# invalid. Read-only. (Record-to-event linkage lives in the event stream's
# revisions, not in the lean record; a state-check command compares them.)
function cloudify_state_inventory_check() {
    local record="${1:?}"
    [[ -f "$record" ]] || { printf 'inventory check: no record at %s\n' "$record"; return 1; }
    cloudify_state_validate_file "$CLOUDIFY_SCHEMA_DIR/package-state.schema.json" "$record" >/dev/null \
        || { printf 'inventory check: %s is not a valid record\n' "$record"; return 1; }
    return 0
}

# cloudify_state_inventory_apply <record-path> <event-body> <next-capture> -
# the event-first inventory transition. Validates the current record
# (conceptual revision 0 when absent), stamps the next capture (revision +1),
# validates event and capture, hard-links the event, then atomically replaces
# the record and re-reads it before reporting success. Prints the committed
# event id. The lean record carries no event ids: the event stream's
# previous/resulting revisions tie events to records.
function cloudify_state_inventory_apply() {
    local record="${1:?}" event_body="${2:?}" next="${3:?}"
    command -v jq >/dev/null 2>&1 ||
        die "inventory: 'jq' is required to write state."
    [[ -f "$CLOUDIFY_SCHEMA_DIR/package-state.schema.json" && -f "$CLOUDIFY_SCHEMA_DIR/event.schema.json" && -f "$CLOUDIFY_SCHEMA_DIR/lib/schema-check.jq" ]] ||
        die "inventory: the schema tree is missing under '$CLOUDIFY_SCHEMA_DIR'."
    [[ -f "$event_body" && -f "$next" ]] || die "inventory: event body or next capture missing."

    local cur_rev=0
    if [[ -f "$record" ]]; then
        cloudify_state_validate_file "$CLOUDIFY_SCHEMA_DIR/package-state.schema.json" "$record" >/dev/null \
            || die "inventory: '$record' is not a valid record; refusing to mutate."
        cur_rev=$(jq -r '.revision' "$record")
    fi
    local next_rev=$((cur_rev + 1))

    local id workdir
    workdir=$(dirname "$record")
    id=$(cloudify_state_event_id)
    mkdir -p "$workdir"
    local cap_tmp ev_dir ev_tmp
    cap_tmp=$(mktemp "$workdir/.inventory-XXXXXX.json")
    ev_dir=$(cloudify_state_events_root)/${id:0:4}-${id:4:2}
    mkdir -p "$ev_dir"
    ev_tmp=$(mktemp "$ev_dir/.event-XXXXXX.json")

    jq --argjson rev "$next_rev" '.revision = $rev' "$next" > "$cap_tmp" \
        || { rm -f "$cap_tmp" "$ev_tmp"; die "inventory: the next capture is not valid JSON."; }
    if ! cloudify_state_validate_file "$CLOUDIFY_SCHEMA_DIR/package-state.schema.json" "$cap_tmp" >/dev/null; then
        rm -f "$cap_tmp" "$ev_tmp"
        die "inventory: the next capture failed schema validation; nothing written."
    fi

    jq --arg id "$id" --argjson prev "$cur_rev" --argjson result "$next_rev" '
        .event_id = $id
        | .state = {previous_revision: $prev, resulting_revision: $result}' "$event_body" > "$ev_tmp" \
        || { rm -f "$cap_tmp" "$ev_tmp"; die "inventory: the event body is not valid JSON."; }
    if ! cloudify_state_validate_file "$CLOUDIFY_SCHEMA_DIR/event.schema.json" "$ev_tmp" >/dev/null; then
        rm -f "$cap_tmp" "$ev_tmp"
        die "inventory: the rendered event failed schema validation; nothing written."
    fi

    chmod 600 "$cap_tmp" "$ev_tmp"
    sync "$cap_tmp" "$ev_tmp" 2>/dev/null || true
    if ! ln "$ev_tmp" "$ev_dir/$id.json" 2>/dev/null; then
        rm -f "$cap_tmp" "$ev_tmp"
        die "inventory: could not commit event '$id'."
    fi
    rm -f "$ev_tmp"
    sync -d "$ev_dir" 2>/dev/null || true
    if ! mv "$cap_tmp" "$record" 2>/dev/null; then
        die "inventory: the event '$id' is committed but the capture replace failed; repair before mutating (state check)."
    fi
    sync -d "$workdir" 2>/dev/null || true

    local got_rev
    got_rev=$(jq -r '.revision' "$record")
    [[ "$got_rev" == "$next_rev" && -f "$(cloudify_state_events_root)/${id:0:4}-${id:4:2}/$id.json" ]] \
        || die "inventory: the committed record does not read back revision $next_rev with event $id."
    printf '%s\n' "$id"
}

# _cloudify_manifest_require_tools - jq and the schema tree, checked before any
# write. A host that cannot validate a manifest must not create one.
function _cloudify_manifest_require_tools() {
    command -v jq >/dev/null 2>&1 ||
        die "manifest: 'jq' is required to write deployment state (install it: apt-get install -y jq)."
    [[ -f "$CLOUDIFY_SCHEMA_DIR/lib/schema-check.jq" && -f "$CLOUDIFY_SCHEMA_DIR/deployment-manifest.schema.json" ]] ||
        die "manifest: the schema checker is missing under '$CLOUDIFY_SCHEMA_DIR'."
}

# _cloudify_manifest_shape_hint <file> - name the missing and unexpected
# top-level fields, read from the schema's own `required` and `properties` (not a
# second copy of the rules). Prints nothing when the shape is fine.
function _cloudify_manifest_shape_hint() {
    local file="${1:-}" schema="$CLOUDIFY_SCHEMA_DIR/deployment-manifest.schema.json"
    jq -nr --slurpfile s "$schema" --slurpfile i "$file" '
        ($s[0].required // []) as $req
        | ($i[0] | keys) as $keys
        | (($req - $keys) | if length > 0 then "missing: " + join(", ") else empty end),
          (($keys - (($s[0].properties // {}) | keys))
           | if length > 0 then "unexpected: " + join(", ") else empty end)
    ' 2>/dev/null
}

# cloudify_state_validate_file <schema> <file> - the one generic schema
# validator: any schema in the tree, any file. Prints the rejection reason.
# rc 0 accepted, 1 the checker is unusable (jq or a missing input), 2 rejected.
function cloudify_state_validate_file() {
    local schema="${1:-}" file="${2:-}"
    [[ -f "$schema" && -f "$file" ]] || return 1
    command -v jq >/dev/null 2>&1 || return 1
    [[ -f "$CLOUDIFY_SCHEMA_DIR/lib/schema-check.jq" ]] || return 1
    if ! jq -e . "$file" >/dev/null 2>&1; then
        printf '%s\n' 'not valid JSON'
        return 2
    fi
    if jq -e --slurpfile schema "$schema" -f "$CLOUDIFY_SCHEMA_DIR/lib/schema-check.jq" "$file" >/dev/null 2>&1; then
        return 0
    fi
    printf '%s\n' "rejected by the schema"
    return 2
}

# _cloudify_manifest_reference_check <file> - the manifest validation front:
# delegates to cloudify_state_validate_file and enriches the rejection with the
# manifest shape hint (missing/unexpected fields from the schema itself).
# rc 0 accepted, 1 the checker is unusable (jq or the schema tree is missing), 2 rejected.
function _cloudify_manifest_reference_check() {
    local file="${1:-}" schema="$CLOUDIFY_SCHEMA_DIR/deployment-manifest.schema.json" rc=0
    command -v jq >/dev/null 2>&1 || return 1
    [[ -f "$CLOUDIFY_SCHEMA_DIR/lib/schema-check.jq" && -f "$schema" ]] || return 1
    cloudify_state_validate_file "$schema" "$file" && return 0
    rc=$?
    [[ $rc -eq 2 ]] || return $rc
    local hint
    hint=$(_cloudify_manifest_shape_hint "$file")
    printf '%s\n' "rejected by the schema${hint:+ ($(printf '%s' "$hint" | paste -sd'; ' -))}"
    return 2
}

# cloudify_manifest_validate_file <file> - the one validator. Fail closed:
# prints the reason on stderr and rc 1. It never exits, so the writer can remove
# its temporary file before aborting.
function cloudify_manifest_validate_file() {
    local file="${1:-}" rc=0 reason=""
    [[ -f "$file" ]] || { printf "manifest: '%s' not found.\n" "$file" >&2; return 1; }
    reason=$(_cloudify_manifest_reference_check "$file") || rc=$?
    if [[ "$rc" == "1" ]]; then
        printf "manifest '%s': validation needs jq and the schema checker under '%s' (install it: apt-get install -y jq).\n" "$file" "$CLOUDIFY_SCHEMA_DIR" >&2
        return 1
    fi
    if [[ "$rc" == "2" ]]; then
        printf "manifest '%s': %s.\n" "$file" "$reason" >&2
        return 1
    fi
    return 0
}

#== Manifest writes ==

# _cloudify_manifest_render_write <dir> <manifest> <app> <flavor> <name> <status> <commit> <dev> <bindings-file> [last-event-id]
# Runs inside the lock: carry created_at and the last IDs over, render, validate,
# then move into place (atomic rename; the lock is what serializes writers).
# A non-empty 10th argument pins last_event_id explicitly (the worker's
# projection); empty keeps the carry-over behavior.
function _cloudify_manifest_render_write() {
    local dir="$1" manifest="$2" app="$3" flavor="$4" name="$5" status="$6"
    local commit="$7" dev="$8" bindings="$9" last_event_override="${10:-}"
    local created last_run last_event tmp
    created=""
    last_run=""
    last_event=""
    if [[ -f "$manifest" ]]; then
        created=$(_cloudify_manifest_field_file "$manifest" created_at) || created=""
        last_run=$(_cloudify_manifest_field_file "$manifest" last_run_id) || last_run=""
        last_event=$(_cloudify_manifest_field_file "$manifest" last_event_id) || last_event=""
        [[ "$last_run" == "null" ]] && last_run=""
        [[ "$last_event" == "null" ]] && last_event=""
    fi
    [[ -n "$created" ]] || created=$(date -u +%Y-%m-%dT%H:%M:%SZ)
    [[ -n "$last_event_override" ]] && last_event="$last_event_override"

    tmp=$(mktemp "$dir/.manifest.XXXXXX") || die "manifest: cannot create a temporary file under '$dir'."
    chmod 600 "$tmp" 2>/dev/null || true
    if ! _cloudify_manifest_render "$app" "$flavor" "$name" "$status" "$commit" "$dev" \
        "$created" "$last_run" "$last_event" "$bindings" > "$tmp"; then
        rm -f "$tmp"
        die "manifest: cannot render the manifest under '$dir'."
    fi
    if ! cloudify_manifest_validate_file "$tmp"; then
        rm -f "$tmp"
        die "manifest: the rendered manifest under '$dir' did not validate."
    fi
    mv "$tmp" "$manifest" || die "manifest: cannot move '$tmp' into place."
}

# cloudify_manifest_write <app> <flavor> <name> <status> <commit> <dev> <bindings-file> [last-event-id]
# One manifest writer. Every write takes the manifest lock (PRD: the lock is
# taken before the first manifest writer lands) and lands by atomic rename.
# The optional 8th argument pins last_event_id (the dispatch worker's
# projection); omitted, the previously recorded value is carried over.
# cloudify_state_bindings_render <app> <flavor> <name> <out-file> - the
# manifest's recorded bindings as the TSV the manifest writer and the worker
# take: slot\taddress\tnode\tinstance\tssh_host, declaration order.
function cloudify_state_bindings_render() {
    local app="$1" flavor="$2" name="$3" out="$4" manifest
    manifest=$(cloudify_state_manifest_file "$app" "$flavor" "$name")
    [[ -f "$manifest" ]] || die "bindings render: manifest '$manifest' not found."
    jq -r '.bindings | to_entries[] | [.key, .value.address, .value.node, .value.instance, .value.ssh_host] | @tsv' \
        "$manifest" > "$out" || die "bindings render: cannot read '$manifest'."
    [[ -s "$out" ]] || die "bindings render: '$manifest' carries no bindings."
}

function cloudify_manifest_write() {
    local app="${1:-}" flavor="${2:-}" name="${3:-}" status="${4:-}"
    local commit="${5:-}" dev="${6:-}" bindings="${7:-}" last_event="${8:-}"
    local dir manifest lock
    # The tools and the schema tree are checked BEFORE anything is created, so a
    # host that cannot validate never gets a deployment directory or a lock file.
    _cloudify_manifest_require_tools
    [[ -n "${app}${flavor}${name}" ]] || die "manifest: application, flavor and deployment name are all required."
    [[ "$dev" == "true" || "$dev" == "false" ]] ||
        die "manifest: development_override '$dev' is not a boolean."
    [[ -f "$bindings" ]] || die "manifest: bindings file '$bindings' not found."
    # Everything else (identity components, the status enum, the commit shape and
    # the null-commit rule) is the schema's job, checked before the atomic rename.

    dir=$(cloudify_state_deployment_dir "$app" "$flavor" "$name")
    manifest="$dir/manifest.json"
    lock="$dir/.manifest.lock"
    cloudify_state_ensure_dir "$dir"
    _cloudify_state_run_locked "$lock" _cloudify_manifest_render_write \
        "$dir" "$manifest" "$app" "$flavor" "$name" "$status" "$commit" "$dev" "$bindings" "$last_event"
}

# cloudify_manifest_update_status <app> <flavor> <name> <status> <commit> <dev>
#                            [last-event-id]
# Rewrite the recorded manifest with a new status and commit, keeping its
# created_at, its bindings, and its last run ID. An optional 7th argument pins
# last_event_id (the adoption command's derived-field update); an empty status
# writes null (nothing proved).
function cloudify_manifest_update_status() {
    local app="${1:-}" flavor="${2:-}" name="${3:-}" status="${4:-}"
    local commit="${5:-}" dev="${6:-}" last_event="${7:-}" file bindings_file rc=0
    file=$(cloudify_state_manifest_file "$app" "$flavor" "$name")
    [[ -f "$file" ]] || die "manifest: '$file' not found; refusing to update a manifest that was never created."
    bindings_file=$(mktemp) || die "manifest: cannot create a bindings file."
    chmod 600 "$bindings_file" 2>/dev/null || true
    cloudify_manifest_bindings "$app" "$flavor" "$name" > "$bindings_file" || {
        rm -f "$bindings_file"
        die "manifest '$file': no bindings recorded."
    }
    cloudify_manifest_write "$app" "$flavor" "$name" "$status" "$commit" "$dev" "$bindings_file" "$last_event" || rc=$?
    rm -f "$bindings_file"
    return "$rc"
}

# cloudify_manifest_exists <app> <flavor> <name>
function cloudify_manifest_exists() {
    local file
    file=$(cloudify_state_manifest_file "${1:-}" "${2:-}" "${3:-}") || return 1
    [[ -f "$file" ]]
}

# _cloudify_state_event_scan <app> <flavor> <name> - one newest-first pass over
# the deployment's event log; prints "HEAD<TAB>COMMIT<TAB>HOST": the newest
# event id (any kind), the newest proved application commit (the manifest
# caches the latest such commit), and the newest package event's host key
# (what a rebuild can still bind). Empty fields where the log proves nothing.
function _cloudify_state_event_scan() {
    local app="${1:?}" flavor="${2:?}" name="${3:?}"
    local root f head="" commit="" host="" row
    local id c kind hk
    root=$(cloudify_state_events_root)
    [[ -d "$root" ]] || { printf '\x1f\x1f\n'; return 0; }
    while IFS= read -r f; do
        row=$(jq -r --arg app "$app" --arg flavor "$flavor" --arg name "$name" '
            select(.application == $app and .flavor == $flavor and .deployment == $name)
            | [.event_id, (.application_commit // ""), (.subject.kind // ""),
               (.subject.host_key // ""), (.command_kind // "")]
            | join("\u001f")' "$f" 2>/dev/null) || continue
        [[ -n "$row" ]] || continue
        local id c kind hk cmd
        IFS=$'\x1f' read -r id c kind hk cmd <<< "$row"
        [[ -n "$head" ]] || head="$id"
        # The commit cache comes from dispatch events only: an adoption event
        # never proves one (GLOSSARY deployment adoption), not even a legacy
        # fog-era adopt event that carries a commit claim.
        [[ -n "$commit" || "$cmd" == "adopt" ]] || commit="$c"
        if [[ -z "$host" && "$kind" == "package" ]]; then
            host="$hk"
        fi
        [[ -n "$head" && -n "$commit" && -n "$host" ]] && break
    done < <(find "$root" -type f -name '*.json' -printf '%p\n' 2>/dev/null | sort -r)
    printf '%s\x1f%s\x1f%s\n' "$head" "$commit" "$host"
}

# cloudify_state_manifest_rebuild <app> <flavor> <name>
# The manifest is a rebuildable cache outside the projection path (PRD):
# declared fields carried from the readable manifest when one exists, derived
# fields (status, last event id, the cached commit) recomputed from the event
# log. A lost manifest is recovered: bindings come from the runbook's one slot
# bound to the host the newest package event proves - nothing is invented; a
# log that proves no host is a named refusal (re-run the application to rebind).
function cloudify_state_manifest_rebuild() {
    local app="${1:?}" flavor="${2:?}" name="${3:?}"
    cloudify_state_deployment_dir "$app" "$flavor" "$name" >/dev/null ||
        die "rebuild: '$app/$flavor/$name' is not a valid deployment identity."
    local scan head commit host
    scan=$(_cloudify_state_event_scan "$app" "$flavor" "$name")
    IFS=$'\x1f' read -r head commit host <<< "$scan"
    [[ -n "$head" ]] || die "rebuild: the event log proves nothing for '$app/$flavor/$name' - a manifest without events cannot be rebuilt; re-run the application to rebind."

    local bindings_file dev word
    bindings_file=$(mktemp "$CLOUDIFY_TMP/rebuild-bindings-XXXXXX") ||
        die "rebuild: cannot create a bindings file."
    if cloudify_manifest_exists "$app" "$flavor" "$name" &&
        cloudify_manifest_bindings "$app" "$flavor" "$name" > "$bindings_file" 2>/dev/null && [[ -s "$bindings_file" ]]; then
        : # the readable manifest carries its bindings over
    else
        local rb slot node inst
        rb="$(_cloudify_runbook_root)/$app/$flavor/runbook.md"
        [[ -f "$rb" ]] || die "rebuild: no manifest to carry bindings and no runbook at runbooks/$app/$flavor/runbook.md - re-run the application to rebind."
        slot=$(_cloudify_runbook_fm_value "$rb" targets)
        [[ -n "$slot" && "$slot" != *,* ]] || die "rebuild: the runbook declares no single slot to bind - re-run the application to rebind."
        [[ "$host" =~ ^ivps:([^:]+)(:(.+))?$ ]] || die "rebuild: the event log proves no bindable host for '$app/$flavor/$name' - re-run the application to rebind."
        node="${BASH_REMATCH[1]}"
        inst="${BASH_REMATCH[3]:-}"
        printf '%s\t%s\t%s\t%s\t%s\n' "$slot" "${inst:-$node}" "$node" "$inst" "${inst:-$node}" > "$bindings_file"
    fi

    # development_override is true whenever no commit is proved - the schema's
    # encoding for "not exactly replayable" - or when the proving dispatch
    # itself ran under the override.
    dev=false
    if [[ -z "$commit" ]]; then
        dev=true
    else
        dev=$(jq -r 'select(.application == $app and .flavor == $flavor and .deployment == $name and .application_commit != null) |
              .development_override // false' \
              "$(cloudify_state_events_root)/${head:0:4}-${head:4:2}/$head.json" 2>/dev/null || true)
        [[ "$dev" == "true" ]] || dev=false
    fi
    word=$(cloudify_state_status_from_events "$app" "$flavor" "$name")
    [[ "$word" == "null" ]] && word=""
    cloudify_manifest_write "$app" "$flavor" "$name" "$word" "$commit" "$dev" "$bindings_file" "$head"
    rm -f "$bindings_file"
}

# cloudify_state_status_from_events <app> <flavor> <name>
# The derived status: the kind of the last successful state-relevant event
# (GLOSSARY manifest status), read from the event log - never from the
# manifest. Newest first (paths sort chronologically); the first event that
# decides wins:
#   - install/configure/verify/adopt with exit_status 0 -> the kind's word;
#   - anything else -> degraded: a failed attempt (its line event carries the
#     non-zero exit), a failed verify dispatch (drift observed - the check
#     exists to catch it), or a worker-level event (exit_status null).
#     Only the install-line verify-stage observation keeps its word, and it
#     does so by carrying exit 0 on the line (written-but-unverified).
# Non-state-relevant kinds never decide. No deciding event prints null.
function cloudify_state_status_from_events() {
    local app="${1:?}" flavor="${2:?}" name="${3:?}"
    local root f word
    root=$(cloudify_state_events_root)
    [[ -d "$root" ]] || { printf 'null\n'; return 0; }
    while IFS= read -r f; do
        word=$(jq -r --arg app "$app" --arg flavor "$flavor" --arg name "$name" '
            select(.application == $app and .flavor == $flavor and .deployment == $name)
            | .command_kind as $k | (.outcome.exit_status // "null") as $e |
            select($k == "install" or $k == "configure" or $k == "verify" or $k == "adopt") |
            if $e == 0 then
                {install: "installed", configure: "reconfigured", verify: "verified", adopt: "adopted"}[$k]
            else
                "degraded"
            end' "$f" 2>/dev/null) || continue
        [[ -n "$word" ]] || continue
        printf '%s\n' "$word"
        return 0
    done < <(find "$root" -type f -name '*.json' -printf '%p\n' 2>/dev/null | sort -r)
    printf 'null\n'
    return 0
}

# cloudify_state_deployment_regrade_status <app> <flavor> <name>
# Migration (plan: adoption-honesty item 3): regrade a manifest written with
# the retired words (applying/active) by event-log inspection. No deciding
# event regrades to null - recorded, nothing proved; the rebuild surface
# (manifest as cache) recomputes the same derivation.
function cloudify_state_deployment_regrade_status() {
    local app="${1:?}" flavor="${2:?}" name="${3:?}" word dev commit
    cloudify_manifest_exists "$app" "$flavor" "$name" ||
        die "regrade: no manifest for '$app/$flavor --name $name'."
    dev=$(cloudify_manifest_field "$app" "$flavor" "$name" development_override) || dev=false
    commit=$(cloudify_manifest_field "$app" "$flavor" "$name" application_commit) || commit=""
    [[ "$commit" == "null" ]] && commit=""
    word=$(cloudify_state_status_from_events "$app" "$flavor" "$name")
    [[ "$word" == "null" ]] && word=""
    cloudify_manifest_update_status "$app" "$flavor" "$name" "$word" "$commit" "$dev"
}

# cloudify_state_status_read <app> <flavor> <name> - the manifest status word,
# self-healing against the retired vocabulary (plan item 3: the words die): a
# manifest still carrying `applying`/`active` (pre-vocabulary writes that no
# dispatch has touched since) is regraded from the event log on read - the
# manifest is a rebuildable cache, this recomputes the cached word. Read paths
# (`deployment show`/`list`) use this, never a raw manifest_field status read.
function cloudify_state_status_read() {
    local app="${1:?}" flavor="${2:?}" name="${3:?}" word
    word=$(cloudify_manifest_field "$app" "$flavor" "$name" status 2>/dev/null) || word=""
    if [[ "$word" == "applying" || "$word" == "active" ]]; then
        cloudify_state_deployment_regrade_status "$app" "$flavor" "$name" >/dev/null 2>&1 || true
    fi
    cloudify_manifest_field "$app" "$flavor" "$name" status 2>/dev/null || printf 'null\n'
}

# cloudify_manifest_field <app> <flavor> <name> <key>
function cloudify_manifest_field() {
    local file
    file=$(cloudify_state_manifest_file "${1:-}" "${2:-}" "${3:-}")
    _cloudify_manifest_field_file "$file" "${4:-}"
}

# cloudify_manifest_bindings <app> <flavor> <name> - print one
# `slot<TAB>address<TAB>node<TAB>instance<TAB>ssh_host` per binding. rc 1 when
# the manifest or any binding is absent.
function cloudify_manifest_bindings() {
    local file
    file=$(cloudify_state_manifest_file "${1:-}" "${2:-}" "${3:-}")
    [[ -f "$file" ]] || return 1
    _cloudify_manifest_parse_bindings "$file"
}

# cloudify_manifest_describe <app> <flavor> <name> - the human read surface (no
# values). Reveals an unproved record: a null status is printed with its meaning.
function cloudify_manifest_describe() {
    local app="${1:-}" flavor="${2:-}" name="${3:-}" file status dev created commit
    local line slot address node instance ssh_host rest recorded=""
    file=$(cloudify_state_manifest_file "$app" "$flavor" "$name")
    [[ -f "$file" ]] || return 1
    status=$(cloudify_state_status_read "$app" "$flavor" "$name")
    dev=$(_cloudify_manifest_field_file "$file" development_override)
    created=$(_cloudify_manifest_field_file "$file" created_at)
    commit=$(_cloudify_manifest_field_file "$file" application_commit)
    printf 'manifest: %s\n' "$file"
    printf 'status: %s\n' "$status"
    printf 'created_at: %s\n' "$created"
    printf 'application_commit: %s\n' "$commit"
    printf 'development_override: %s\n' "$dev"
    if [[ "$dev" == "true" ]]; then
        printf 'replayable: no\n'
        printf 'note: recorded from a dirty or unidentified tree; not exactly replayable\n'
    else
        printf 'replayable: yes\n'
    fi
    # Parse the row by hand: `read` with IFS=$'\t' collapses consecutive tabs, so
    # an external binding (node and instance null) would shift ssh_host into a
    # neighbouring field.
    recorded=$(cloudify_manifest_bindings "$app" "$flavor" "$name") ||
        die "manifest '$file': cannot read the recorded bindings."
    while IFS= read -r line; do
        [[ -n "$line" ]] || continue
        slot="${line%%$'\t'*}"; rest="${line#*$'\t'}"
        address="${rest%%$'\t'*}"; rest="${rest#*$'\t'}"
        node="${rest%%$'\t'*}"; rest="${rest#*$'\t'}"
        instance="${rest%%$'\t'*}"; rest="${rest#*$'\t'}"
        ssh_host="$rest"
        printf 'binding %s: %s (node=%s instance=%s ssh=%s)\n' \
            "$slot" "$address" "${node:-<none>}" "${instance:-<none>}" "${ssh_host:-<none>}"
    done <<< "$recorded"
    if [[ "$status" == "null" || -z "$status" ]]; then
        printf '%s\n' 'state: no state-relevant event yet - the deployment is recorded but nothing has proved it; a run may be in flight, or it was interrupted before its first event (run and event records classify a stale run)'
    fi
    return 0
}

#== `_direct` synthesis (state-model-v2 4.3; ADR-027) ==
#
# A bare `cloudify install <pkg>` with no --name synthesizes an ordinary
# deployment under the reserved application namespace `_direct`: generated
# name `<pkg>-<UTC-timestamp>[-suffix]`, virtual one-step runbook whose stable
# step ID is `direct` (nothing is written for it; the worker knows the step),
# and a manifest under the uniform commit rule - the proved current commit, or
# a null commit with development_override when the tree is unreproducible.
# Bare installs never match; an explicit --name is that deployment, every time.

_DIRECT_APP="_direct"
_DIRECT_FLAVOR="direct"

# _cloudify_state_unique_name <base> <app> <flavor> - a deployment name unique
# against existing deployments: <base>, or <base>-<4hex> (bounded retries,
# then a named death - never a silent reuse). Shared by the `_direct`
# synthesis and application matching.
_cloudify_state_unique_name() {
    local base="${1:?}" app="${2:?}" flavor="${3:?}" name dir attempt
    name="$base"
    for attempt in 1 2 3 4 5; do
        dir=$(cloudify_state_deployment_dir "$app" "$flavor" "$name") \
            || die "state: generated deployment name '$name' is not a valid component."
        [[ -d "$dir" ]] || { printf '%s\n' "$name"; return 0; }
        name="${base}-$(head -c 2 /dev/urandom | od -An -tx1 | tr -d ' \n')"
    done
    die "state: could not generate a unique deployment name from '$base' after $attempt attempts."
}

# _cloudify_state_commit_rule - the uniform commit rule, one `dev<TAB>commit`
# line: a proved current commit when the tree is identified and clean, else a
# null commit with the development override. Shared by every deployment
# synthesis (direct and application matching).
_cloudify_state_commit_rule() {
    # The dev-push ruling (first-class for runbook deployments) extends to
    # bare dispatches: a forced override records the deployment as a
    # development push, never pinning a commit the child cannot attest.
    if [[ "${CLOUDIFY_DEVELOPMENT_OVERRIDE:-}" == "1" ]]; then
        printf 'true\t\n'
    elif cloudify_tree_unreproducible "${CLOUDIFY_SCRIPT_DIR:-$PWD}"; then
        printf 'true\t\n'
    else
        printf 'false\t%s\n' "$(cloudify_commit_of "${CLOUDIFY_SCRIPT_DIR:-$PWD}")"
    fi
}

# cloudify_state_deployment_create <app> <flavor> <name> <bindings-file>
# The created deployment: manifest status null (no state-relevant event yet -
# recorded, nothing proved; the worker or the run projects the word) under the
# uniform commit rule, bindings exactly as given.
cloudify_state_deployment_create() {
    local app="${1:?}" flavor="${2:?}" name="${3:?}" bindings="${4:?}"
    local dev commit
    IFS=$'\t' read -r dev commit <<< "$(_cloudify_state_commit_rule)"
    cloudify_manifest_write "$app" "$flavor" "$name" "" "$commit" "$dev" "$bindings"
}

# cloudify_state_direct_generated_name <pkg>
# Allocate the deployment name for a bare dispatch (ADR-045): the package word,
# then -2, -3 ... The allocation IS the mkdir - atomic, so two parallel
# dispatches never pick the same name - and values never participate, so a
# reconfigure keeps its identity. The package segment is truncated under the
# 255-byte component cap; exhaustion is a named death, never a silent reuse.
function cloudify_state_direct_generated_name() {
    local pkg="${1:?cloudify_state_direct_generated_name: package required}"
    local cap=255 base name dir n
    base="${pkg:0:cap}"
    mkdir -p "$(dirname "$(cloudify_state_deployment_dir "$_DIRECT_APP" "$_DIRECT_FLAVOR" "$base")")" 2>/dev/null || true
    name="$base"
    for n in $(seq 1 99); do
        dir=$(cloudify_state_deployment_dir "$_DIRECT_APP" "$_DIRECT_FLAVOR" "$name") \
            || die "state: generated deployment name '$name' is not a valid component."
        if mkdir "$dir" 2>/dev/null; then
            printf '%s\n' "$name"
            return 0
        fi
        name="${base}-$((n + 1))"
    done
    die "state: no free direct deployment name from '$base' after 99 attempts."
}

# cloudify_state_direct_synthesize <pkg> <node> <instance> <ssh-host>
# Create the synthesized deployment: directory, one binding for the host the
# direct command runs on (slot `direct` - a direct deployment is an ordinary
# one: guard, reliance, teardown all read this binding), manifest (status
# manifest (status null: no state-relevant event yet, uniform commit rule);
# prints the generated name. The virtual
# `direct` step exists in the worker, not on disk.
function cloudify_state_direct_synthesize() {
    local pkg="${1:?cloudify_state_direct_synthesize: package required}"
    local node="${2:-}" instance="${3:-}" ssh_host="${4:-}"
    local name dev commit bindings address
    name=$(cloudify_state_direct_generated_name "$pkg")
    IFS=$'\t' read -r dev commit <<< "$(_cloudify_state_commit_rule)"
    if [[ -n "$ssh_host" ]]; then
        address="$ssh_host"
    else
        address="$node${instance:+:$instance}"
    fi
    bindings=$(mktemp "$CLOUDIFY_TMP/direct-bindings-XXXXXX")
    printf 'direct\t%s\t%s\t%s\t%s\n' "$address" "$node" "$instance" "$ssh_host" > "$bindings"
    cloudify_manifest_write "$_DIRECT_APP" "$_DIRECT_FLAVOR" "$name" "" "$commit" "$dev" "$bindings"
    rm -f "$bindings"
    printf '%s\n' "$name"
}

# cloudify_state_direct_resolve <name> <pkg>
# Resolution is identity: an explicit --name names that deployment every time
# and creates nothing (creation happens at the first commit, like any other
# deployment). Prints app<TAB>flavor<TAB>name. Bare installs never resolve -
# the caller synthesizes instead.
function cloudify_state_direct_resolve() {
    local name="${1:-}" pkg="${2:-}"
    [[ -n "$name" ]] || die "cloudify_state_direct_resolve: bare installs synthesize; do not resolve."
    printf '%s\t%s\t%s\n' "$_DIRECT_APP" "$_DIRECT_FLAVOR" "$name"
}
