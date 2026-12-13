#!/usr/bin/env bash
# lib/deployments.sh — Deployment-wide state (ADR-011)
# The application reference (CLOUDIFY_APPLICATION, CLOUDIFY_FLAVOR,
# CLOUDIFY_DEPLOYMENT_NAME) names the desired-inputs store;
# CLOUDIFY_DEPLOYMENT stays the run id, kept per shell (parallel-safe, no shared
# file).
# Precedence: caller-env > per-(node,pkg) > deployment-wide.

[[ -n "${_CLOUDIFY_DEPLOYMENTS_LOADED:-}" ]] && return 0
_CLOUDIFY_DEPLOYMENTS_LOADED=1

# How Cloudify runs ivps: script mode, errors shown, refusals relayed (ADR-047).
if [[ -z "${_CLOUDIFY_IVPS_LOADED:-}" ]]; then
    # shellcheck source=/dev/null
    source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/ivps.sh"
fi

# Deployment-store var read/write helpers live in lib/vars.sh.
# shellcheck source=/dev/null
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/vars.sh"
# Deleting a deployment deletes its vault entries (ADR-047).
if [[ -z "${_CLOUDIFY_NEEDS_LOADED:-}" ]]; then
    # shellcheck source=/dev/null
    source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/needs.sh"
fi

CLOUDIFY_DEPLOYMENTS_DIR="${CLOUDIFY_CREDENTIALS_DIR:-$HOME/.config/cloudify}/deployments"

# --- Internal helpers ---

# _cloudify_deployment_dir <id> - the single-ID deployment directory (run
# snapshots, and the migration source). Rejects unsafe ids.
_cloudify_deployment_dir() {
    local id="$1"
    [[ -z "$id" ]] && die "Deployment id is required"
    [[ "$id" == *"/"* || "$id" == ".." || "$id" == "." ]] && die "Invalid deployment id: $id (no path separators)"
    echo "${CLOUDIFY_DEPLOYMENTS_DIR}/${id}"
}

# _cloudify_deployment_id_config <id> - the single-ID store
# <config-root>/deployments/<id>/config.yaml. It is not a live store: the only
# reader is `cloudify deployment migrate`, which copies it once into the nested
# path.
_cloudify_deployment_id_config() {
    echo "$(_cloudify_deployment_dir "$1")/config.yaml"
}

# cloudify_deployment_values_file <application> <flavor> <deployment>
# The nested desired-inputs store (PRD "Defaults and desired inputs"):
# <deployments-root>/<application>/<flavor>/<deployment>/values.yaml. Every
# component is validated before the path is built; a rejected component creates
# no directory and no file.
function cloudify_deployment_values_file() {
    _cloudify_identity_check_component "application" "${1:-}"
    _cloudify_identity_check_component "flavor" "${2:-}"
    _cloudify_identity_check_component "deployment name" "${3:-}"
    printf '%s\n' "${CLOUDIFY_DEPLOYMENTS_DIR}/${1}/${2}/${3}/values.yaml"
}

# _cloudify_deployment_tuple_active — rc 0 when the calling process carries an
# explicit application reference (cloudify app run, or the three exports). It
# names both the application identity and the store.
function _cloudify_deployment_tuple_active() {
    [[ -n "${CLOUDIFY_APPLICATION:-}" && -n "${CLOUDIFY_FLAVOR:-}" && -n "${CLOUDIFY_DEPLOYMENT_NAME:-}" ]]
}

# _cloudify_deployment_config - the ONE desired-inputs store this process reads
# and writes: the nested values.yaml of the active application reference. rc 1
# with no output when no reference is active; the single-ID
# <id>/config.yaml is not a store, only the migration source.
function _cloudify_deployment_config() {
    _cloudify_deployment_tuple_active || return 1
    cloudify_deployment_values_file "$CLOUDIFY_APPLICATION" "$CLOUDIFY_FLAVOR" "$CLOUDIFY_DEPLOYMENT_NAME"
}

# _cloudify_deployment_require <id> - fail closed in the calling shell when no
# application reference is active, naming the command that supplies one.
function _cloudify_deployment_require() {
    _cloudify_deployment_tuple_active ||
        die "deployment '${1:-}': desired inputs live at deployments/<application>/<flavor>/<name>/values.yaml; no application reference is active (use 'cloudify app run <application>[/<flavor>]', or export CLOUDIFY_APPLICATION, CLOUDIFY_FLAVOR and CLOUDIFY_DEPLOYMENT_NAME)."
}

# _cloudify_deployment_ensure <id> — create the store dir + empty file if
# absent. Idempotent. Fails closed when no application reference is active.
_cloudify_deployment_ensure() {
    local id="$1"
    local dir config
    _cloudify_deployment_require "$id"
    config=$(_cloudify_deployment_config) || return 1
    dir=$(dirname "$config")
    mkdir -p "$dir"
    [[ -f "$config" ]] || touch "$config"
    chmod 700 "$dir"
    chmod 600 "$config" 2>/dev/null || true
}

# --- Public API (called by router) ---

# cloudify_deployment_list - the current manifests. A legacy single-ID run
# directory or a desired-inputs directory is not a deployment on its own; only
# the manifest the run wrote is (PRD: list current manifests, not
# historical run files).
cloudify_deployment_list() {
    local include_direct="${1:-0}"
    local app flavor dep _path count=0
    local status sdisp slot node instance rest bline rec n uv hosts pkgs hplural uvplural uvdisp
    local -A seen_uv
    if declare -F cloudify_state_list_manifests >/dev/null; then
        while IFS=$'\t' read -r app flavor dep _path; do
            [[ -n "$app" ]] || continue
            # Named deployments are the default view; direct state is opt-in
            # (ADR-044): an audit of bare dispatches is not a deployment list.
            [[ "$app" == _direct && "$include_direct" != 1 ]] && continue
            count=$((count + 1))
            status=$(cloudify_state_status_read "$app" "$flavor" "$dep" 2>/dev/null) || status="-"
            [[ "$status" == "null" || -z "$status" ]] && status="-"
            sdisp="$status"
            [[ "$status" == verified ]] && sdisp="${GREEN}verified${RESET}"
            [[ "$status" == degraded ]] && sdisp="${RED}degraded${RESET}"
            hosts=0 pkgs=0 uv=0
            seen_uv=()
            local bf
            bf=$(mktemp "$CLOUDIFY_TMP/list-bindings-XXXXXX")
            cloudify_manifest_bindings "$app" "$flavor" "$dep" > "$bf" 2>/dev/null || true
            while IFS= read -r bline; do
                [[ -n "$bline" ]] || continue
                hosts=$((hosts + 1))
                slot="${bline%%$'\t'*}"
                rest="${bline#*$'\t'}"          # address TAB node TAB instance TAB ssh
                rest="${rest#*$'\t'}"           # skip the address field
                node="${rest%%$'\t'*}"; rest="${rest#*$'\t'}"
                instance="${rest%%$'\t'*}"
                local root
                root=$(cloudify_state_inventory_root "$node" "$instance" 2>/dev/null) || continue
                while IFS= read -r rec; do
                    [[ -f "$rec" ]] || continue
                    pkgs=$((pkgs + 1))
                    while IFS= read -r n; do
                        [[ -n "$n" ]] && seen_uv["$n"]=1
                    done < <(jq -r '.user_forced // [] | .[]' "$rec" 2>/dev/null)
                done < <(find "$root/$app/$flavor/$dep/packages" -mindepth 3 -maxdepth 3 -name state.json 2>/dev/null | sort)
            done < "$bf"
            rm -f "$bf"
            for n in "${!seen_uv[@]}"; do uv=$((uv + 1)); done
            hplural="s"; (( hosts == 1 )) && hplural=""
            uvdisp="-"
            if (( uv > 0 )); then
                uvplural="s"; (( uv == 1 )) && uvplural=""
                uvdisp="$uv user value$uvplural"
                [[ -n "${YELLOW:-}" ]] && uvdisp="${YELLOW}$uv user value$uvplural${RESET}"
            fi
            printf '%s/%s/%s\t%s\t%d pkgs\t%d host%s\t%s\n' \
                "$app" "$flavor" "$dep" "$sdisp" "$pkgs" "$hosts" "$hplural" "$uvdisp"
        done < <(cloudify_state_list_manifests)
    fi
    [[ $count -gt 0 ]] || echo "(no deployments)"
}

# --- Var management lives in lib/vars.sh ---

#== Current state read surface ==

# _cloudify_deployment_tuple_of <id> — print "application\tflavor\tname" for the
# deployment this process refers to, or rc 1 when no application identity is
# available. An explicit application reference wins; otherwise the tuple comes
# from the runbook that declares <id> (the path is the identity), never from
# splitting the deployment ID.
function _cloudify_deployment_tuple_of() {
    local id="${1:-}" name="${2:-default}" runbook
    if _cloudify_deployment_tuple_active; then
        printf '%s\t%s\t%s\n' "$CLOUDIFY_APPLICATION" "$CLOUDIFY_FLAVOR" "$CLOUDIFY_DEPLOYMENT_NAME"
        return 0
    fi
    declare -F cloudify_runbook_find_app >/dev/null 2>&1 || return 1
    declare -F _cloudify_runbook_tuple_for >/dev/null 2>&1 || return 1
    local app="" flavor=""
    case "$id" in
        */*) app="${id%%/*}"; flavor="${id#*/}" ;;
        *) app="$id"; flavor="default" ;;
    esac
    runbook=$(cloudify_runbook_find_app "$app" "$flavor" 2>/dev/null) || return 1
    _cloudify_runbook_tuple_for "$runbook" "$name"
}

# cloudify_deployment_show <id> — the read surface for one deployment. Prints
# the manifest (identity, status, bindings, commit, replayability) when one
# exists, and always lists the run snapshots. Never a value.
function cloudify_deployment_show() {
    local id="${1:-}" user_only="${2:-}" name="${3:-default}" tuple app flavor dname runs_dir snapshots newest
    # The router passes 0 for the absent flag; only a real 1 means user-only.
    [[ "$user_only" == "1" ]] || user_only=""
    [[ -n "$id" ]] || die "Usage: cloudify deployment show <application>[/<flavor>] [--name <name>] [--user-values]"
    printf 'deployment: %s\n' "$id"

    if tuple=$(_cloudify_deployment_tuple_of "$id" "$name"); then
        IFS=$'\t' read -r app flavor dname <<< "$tuple"
        printf 'application: %s/%s\n' "$app" "$flavor"
        printf 'deployment_name: %s\n' "$dname"
        if ! cloudify_manifest_describe "$app" "$flavor" "$dname"; then
            printf 'manifest: <none>\n'
            printf 'status: <no manifest>\n'
        fi
        if [[ -n "$user_only" ]]; then
            printf 'values in effect (user only):\n'
        else
            printf 'values in effect:\n'
        fi
        cloudify_deployment_applied_screen "$app" "$flavor" "$dname" "$user_only"
    else
        printf 'application: <unknown: no canonical runbook declares this deployment>\n'
    fi

    runs_dir=$(cloudify_state_runs_dir "${app:-}" "${flavor:-}" "${dname:-$name}" 2>/dev/null) || runs_dir=""
    if [[ -n "$runs_dir" && -d "$runs_dir" ]]; then
        snapshots=$(find "$runs_dir" -maxdepth 1 -type f -name '*.yaml' 2>/dev/null | grep -c . || true)
        newest=$(find "$runs_dir" -maxdepth 1 -type f -name '*.yaml' -printf '%T@ %p\n' 2>/dev/null | sort -rn | head -1 | cut -d' ' -f2-)
        printf 'snapshots: %s (newest: %s)\n' "$snapshots" "${newest:-<none>}"
    else
        printf 'snapshots: 0\n'
    fi
    local inputs
    if inputs=$(_cloudify_deployment_config); then
        printf 'inputs: %s\n' "$inputs"
    else
        printf 'inputs: <none: no application reference>\n'
    fi
    return 0
}

#== Migration ==

# _cloudify_deployment_values_merge <source> <target>
# Print the migration plan for one desired-inputs store; write nothing. Stdout:
# `add<TAB>NAME` for a key the target lacks, `conflict<TAB>NAME` for a key whose
# value differs, `same<TAB>NAME` for an identical key. Names only, never a value.
function _cloudify_deployment_values_merge() {
    local source="${1:-}" target="${2:-}" line key value existing
    [[ -f "$source" ]] || die "deployment migrate: source '$source' not found."
    while IFS= read -r line; do
        [[ -n "$line" && "$line" != \#* && "$line" == *:* ]] || continue
        key="${line%%:*}"
        key="${key## }"
        key="${key%% }"
        [[ -n "$key" ]] || continue
        value="${line#*: }"
        if [[ -f "$target" ]]; then
            existing=$(grep "^${key}:" "$target" 2>/dev/null | head -1 || true)
            if [[ -n "$existing" ]]; then
                if [[ "${existing#*: }" == "$value" ]]; then
                    printf 'same\t%s\n' "$key"
                else
                    printf 'conflict\t%s\n' "$key"
                fi
                continue
            fi
        fi
        printf 'add\t%s\n' "$key"
    done < "$source"
}

# _cloudify_deployment_values_apply <source> <target> <force>
# Merge the source keys into the target: a missing key is appended, a conflicting
# key is kept unless --force replaces it from the source. Never deletes a key.
# Atomic (temp + rename) under 0700/0600.
function _cloudify_deployment_values_apply() {
    local source="${1:-}" target="${2:-}" force="${3:-0}" line key value existing
    local dir tmp
    dir=$(dirname "$target")
    mkdir -p "$dir"
    chmod 700 "$dir" 2>/dev/null || true
    tmp=$(mktemp "$dir/.values.XXXXXX") || die "deployment migrate: cannot create a temporary file under '$dir'."
    chmod 600 "$tmp" 2>/dev/null || true
    [[ -f "$target" ]] && cat "$target" > "$tmp"
    # --force rewrites a conflicting key in place; otherwise the existing line stays.
    if ((force)) && [[ -f "$target" ]]; then
        while IFS= read -r line; do
            [[ -n "$line" && "$line" != \#* && "$line" == *:* ]] || continue
            key="${line%%:*}"
            key="${key## }"
            key="${key%% }"
            [[ -n "$key" ]] || continue
            value="${line#*: }"
            existing=$(grep "^${key}:" "$tmp" 2>/dev/null | head -1 || true)
            [[ -n "$existing" && "${existing#*: }" != "$value" ]] || continue
            grep -v "^${key}:" "$tmp" > "$tmp.new" 2>/dev/null || true
            printf '%s\n' "$line" >> "$tmp.new"
            mv "$tmp.new" "$tmp"
        done < "$source"
    fi
    while IFS= read -r line; do
        [[ -n "$line" && "$line" != \#* && "$line" == *:* ]] || continue
        key="${line%%:*}"
        key="${key## }"
        key="${key%% }"
        [[ -n "$key" ]] || continue
        grep -q "^${key}:" "$tmp" 2>/dev/null && continue
        printf '%s\n' "$line" >> "$tmp"
    done < "$source"
    mv "$tmp" "$target"
    chmod 600 "$target" 2>/dev/null || true
}

# _cloudify_deployment_migrate_report <deployments-root> — the inventory-only
# migration report. It calls the reference implementation in
# schemas/v1/validate.sh (report mode: names and paths, never a value) rather
# than growing a second report. A missing script is reported, never fatal: the
# copy plan below is the load-bearing part.
function _cloudify_deployment_migrate_report() {
    local config_dir="${1:-}" nodes_dir script
    script="${CLOUDIFY_SCRIPT_DIR:-}/schemas/v1/validate.sh"
    if [[ ! -f "$script" ]]; then
        printf 'report: %s not found; inventory report skipped\n' "$script"
        return 0
    fi
    nodes_dir="${IVPS_CONFIG_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/ivps}/nodes"
    bash "$script" report --config-dir "$config_dir" --nodes-dir "$nodes_dir"
}

# _cloudify_deployment_input_keys <file> — the KEY of every `KEY: value` line,
# one per line. Never a value.
function _cloudify_deployment_input_keys() {
    local file="${1:-}" line key
    [[ -f "$file" ]] || return 0
    while IFS= read -r line; do
        [[ -n "$line" && "$line" != \#* && "$line" == *:* ]] || continue
        key="${line%%:*}"
        key="${key## }"
        key="${key%% }"
        [[ "$key" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || continue
        printf '%s\n' "$key"
    done < "$file"
}

# cloudify_deployment_migrate <id> --application <app> [--flavor <flavor>]
#                                 [--name <deployment>] [--dry-run] [--force]
# One-shot bridge, deleted after the existing stores are moved: copy the
# single-ID desired-inputs store into the nested path. This is the ONLY reader
# of <config-root>/deployments/<id>/config.yaml. The application and flavor must
# be stated by the operator: the deployment ID is never split or guessed.
# Idempotent: an identical destination is a no-op; a different one is refused
# unless --force. The single-ID store is never deleted.
function cloudify_deployment_migrate() {
    local id="" app="" flavor="default" name="default" dry=0 force=0
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --application) shift; app="${1:-}" ;;
            --flavor) shift; flavor="${1:-}" ;;
            --name) shift; name="${1:-}" ;;
            --dry-run) dry=1 ;;
            --force) force=1 ;;
            -*) die "deployment migrate: unknown flag '$1'." ;;
            *)
                [[ -z "$id" ]] || die "deployment migrate: unexpected argument '$1'."
                id="$1"
                ;;
        esac
        shift
    done
    [[ -n "$id" ]] ||
        die "Usage: cloudify deployment migrate <id> --application <application> [--flavor <flavor>] [--name <deployment>] [--dry-run] [--force]"
    [[ -n "$app" ]] ||
        die "deployment migrate: --application is required (the deployment ID '$id' is never split to guess the tuple)."
    _cloudify_identity_check_component "application" "$app"
    _cloudify_identity_check_component "flavor" "$flavor"
    _cloudify_identity_check_component "deployment name" "$name"

    local source target keys count plan adds conflicts add_count conflict_count
    source=$(_cloudify_deployment_id_config "$id")
    target=$(cloudify_deployment_values_file "$app" "$flavor" "$name")
    [[ -f "$source" ]] || die "deployment migrate '$id': no single-ID inputs at '$source'."

    printf 'application: %s/%s\n' "$app" "$flavor"
    printf 'deployment_name: %s\n' "$name"
    _cloudify_deployment_migrate_report "$(dirname "$CLOUDIFY_DEPLOYMENTS_DIR")"
    printf 'source: %s\n' "$source"
    printf 'destination: %s\n' "$target"
    keys=$(_cloudify_deployment_input_keys "$source")
    count=$(printf '%s\n' "$keys" | grep -c . || true)
    printf 'input keys (names only, %s): %s\n' "$count" "$(printf '%s' "$keys" | paste -sd, -)"

    plan=$(_cloudify_deployment_values_merge "$source" "$target")
    adds=$(printf '%s\n' "$plan" | awk -F'\t' '$1 == "add" { print $2 }' | paste -sd, -)
    conflicts=$(printf '%s\n' "$plan" | awk -F'\t' '$1 == "conflict" { print $2 }' | paste -sd, -)
    add_count=$(printf '%s\n' "$plan" | grep -c $'^add\t' || true)
    conflict_count=$(printf '%s\n' "$plan" | grep -c $'^conflict\t' || true)
    printf 'add (names only): %s\n' "${adds:-<none>}"
    printf 'conflict (names only): %s\n' "${conflicts:-<none>}"

    if [[ "$add_count" -eq 0 && "$conflict_count" -eq 0 ]]; then
        printf 'result: already migrated (%s key names present and identical); nothing to do\n' "$count"
        return 0
    fi

    if [[ "$conflict_count" -gt 0 ]] && ((!force)); then
        die "deployment migrate '$id': the destination '$target' already holds different values for: $conflicts. Refusing to overwrite them; re-run with --force to take the single-ID store's values for those keys."
    fi

    if ((dry)); then
        printf 'result: dry run, nothing written\n'
        return 0
    fi

    _cloudify_deployment_values_apply "$source" "$target" "$force"
    printf 'result: migrated (%s key names added%s)\n' "$add_count" \
        "${conflicts:+; $conflicts overwritten from the single-ID store}"
    return 0
}

#== Applied-state read surface and the unset escape (4.4, ADR-030) ==

# _cloudify_deployment_value_line <name> <recorded-form> <forced> - one screen
# line of a recorded setting: a "****" marker renders as the purple secret
# marker, an ordinary value as its capped text. The USER marker column prints
# only for user-forced names - the yellow stripe against blank is the
# screen's staple.
_cloudify_deployment_value_line() {
    local name="$1" v="$2" forced="${3:-}"
    local display usercol
    if [[ "$v" == "****" ]]; then
        display="${PURPLE}********${RESET}"
    else
        (( ${#v} > 24 )) && v="${v:0:24}…"
        display="$v"
    fi
    usercol=""
    [[ "$forced" == "1" ]] && usercol="${YELLOW}USER${RESET}"
    printf '      %-18s %-32s %b\n' "$name" "$display" "$usercol"
}

# cloudify_deployment_applied_screen <app> <flavor> <name> [user-only]
# The applied-state block: one host section per manifest binding, each
# package with its values in effect nested under it. User values carry the
# yellow USER marker; the footer names the exact release commands.
cloudify_deployment_applied_screen() {
    local app="$1" flavor="$2" name="$3" user_only="${4:-}"
    local bf bline slot node instance rest display
    local -A user_pkg=() user_seen=()
    bf=$(mktemp "$CLOUDIFY_TMP/depl-bindings-XXXXXX")
    cloudify_manifest_bindings "$app" "$flavor" "$name" > "$bf" || {
        rm -f "$bf"
        printf 'values in effect: no hosts bound\n'
        return 0
    }
    local total_hosts=0
    while IFS= read -r bline; do [[ -n "$bline" ]] && total_hosts=$((total_hosts + 1)); done < "$bf"

    while IFS= read -r bline; do
        [[ -n "$bline" ]] || continue
        slot="${bline%%$'\t'*}"
        rest="${bline#*$'\t'}"          # address TAB node TAB instance TAB ssh
        rest="${rest#*$'\t'}"           # skip the address field
        node="${rest%%$'\t'*}"; rest="${rest#*$'\t'}"
        instance="${rest%%$'\t'*}"
        display="${node}${instance:+:$instance}"
        if (( total_hosts > 1 )); then
            printf '  %s -> %s\n' "$slot" "$display"
        else
            printf '  %s\n' "$display"
        fi
        local root rec pkg inst version status line v
        root=$(cloudify_state_inventory_root "$node" "$instance")
        local -a recs=()
        while IFS= read -r rec; do
            [[ -n "$rec" ]] || continue
            recs+=("$rec")
        done < <(find "$root/$app/$flavor/$name/packages" -mindepth 3 -maxdepth 3 -name state.json 2>/dev/null | sort)
        if (( ${#recs[@]} == 0 )); then
            printf '    (no packages recorded on %s)\n' "$display"
            continue
        fi
        for rec in "${recs[@]}"; do
            pkg="$(basename "$(dirname "$(dirname "$rec")")")"
            inst="$(basename "$(dirname "$rec")")"
            # user-only mode: a package with no pinned values drops out whole.
            if [[ -n "$user_only" ]]; then
                local caller_count
                caller_count=$(jq -r '(.user_forced // []) | length' "$rec" 2>/dev/null) || caller_count=0
                (( ${caller_count:-0} > 0 )) || continue
            fi
            version=$(jq -r '.version // "-"' "$rec" 2>/dev/null)
            status=$(jq -r 'if .failed == true then "failed" else "recorded" end' "$rec" 2>/dev/null)
            local rev
            rev=$(jq -r '.revision // ""' "$rec" 2>/dev/null)
            local sdisp="$status" failinfo=""
            [[ "$status" == recorded ]] && sdisp="${GREEN}recorded${RESET}"
            [[ "$status" == failed ]] && sdisp="${RED}failed${RESET}"
            printf '    %-14s %-10s %-9s rev %s%s\n' "$pkg" "$version" "$sdisp" "$rev" "$failinfo"
            while IFS= read -r line; do
                [[ -n "$line" ]] || continue
                local vname="${line%%$'\t'*}" vval forced=0
                vval=$(jq -r --arg k "${line%%$'\t'*}" '.[$k] // empty' "$rec" 2>/dev/null)
                jq -e --arg k "$vname" '(.user_forced // [] | index($k)) != null' "$rec" >/dev/null 2>&1 && forced=1
                [[ -n "$user_only" && "$forced" == 0 ]] && continue
                _cloudify_deployment_value_line "$vname" "$vval" "$forced"
                if (( forced )); then
                    user_seen[$vname]=1
                    user_pkg[$vname]="$pkg"
                fi
            done < <(jq -r 'to_entries | map(select(.key | test("^[A-Z_]"))) | sort_by(.key)[] | "\(.key)\t\(.value)"' "$rec" 2>/dev/null)
        done
    done < "$bf"
    rm -f "$bf"

    local n=0 vname
    for vname in "${!user_seen[@]}"; do n=$((n + 1)); done
    if (( n == 1 )); then
        printf '  1 user value outranks the store - release it:\n'
    elif (( n > 1 )); then
        printf '  %d user values outrank the store - release one:\n' "$n"
    fi
    if (( n > 0 )); then
        for vname in "${!user_seen[@]}"; do
            printf '  cloudify deployment unset %s/%s/%s %s %s\n' "$app" "$flavor" "$name" "${user_pkg[$vname]}" "$vname"
        done
    fi
    return 0
}

# cloudify_deployment_unset <id> <package> <VAR>...
# Release user pins: every applied record of this deployment+package that
# holds one of the named values as caller-sourced transitions it to source
# `applied` - the value stays in effect on the machine, but the ladder (the
# store, then the recipe default) governs the next reconfigure. One
# event-backed transition per record, under the host lock; a named error when
# a requested var is not a user value anywhere.
cloudify_deployment_unset() {
    local id="${1:-}" pkg="${2:-}"
    [[ -n "$id" && -n "$pkg" && $# -ge 3 ]] ||
        die "Usage: cloudify deployment unset <app>/<flavor>/<name> <package> <VAR>..."
    shift 2
    local -a vars=("$@")
    local tuple app flavor name
    tuple=$(_cloudify_deployment_tuple_of "$id") ||
        die "unset: cannot resolve the deployment '$id' (use cloudify app run <application>, or the three exports)."
    IFS=$'\t' read -r app flavor name <<< "$tuple"
    cloudify_manifest_exists "$app" "$flavor" "$name" ||
        die "unset: no manifest for $app/$flavor/$name."
    local commit dev
    commit=$(cloudify_manifest_field "$app" "$flavor" "$name" application_commit) || commit=""
    [[ "$commit" == "null" ]] && commit=""
    dev=$(cloudify_manifest_field "$app" "$flavor" "$name" development_override) || dev=false

    local bf bline slot node instance rest root rec
    local -A released=()
    bf=$(mktemp "$CLOUDIFY_TMP/unset-bindings-XXXXXX")
    cloudify_manifest_bindings "$app" "$flavor" "$name" > "$bf" ||
        { rm -f "$bf"; die "unset: no hosts bound to $app/$flavor/$name."; }
    while IFS= read -r bline; do
        [[ -n "$bline" ]] || continue
        slot="${bline%%$'\t'*}"
        rest="${bline#*$'\t'}"          # address TAB node TAB instance TAB ssh
        rest="${rest#*$'\t'}"           # skip the address field
        node="${rest%%$'\t'*}"; rest="${rest#*$'\t'}"
        instance="${rest%%$'\t'*}"
        root=$(cloudify_state_inventory_root "$node" "$instance")
        cloudify_state_host_lock "$node" "$instance"
        while IFS= read -r rec; do
            [[ -f "$rec" ]] || continue
            local -a hits=()
            local vname
            for vname in "${vars[@]}"; do
                jq -e --arg k "$vname" '(.user_forced // [] | index($k)) != null' "$rec" >/dev/null 2>&1 \
                    && hits+=("$vname")
            done
            (( ${#hits[@]} > 0 )) || continue
            local pkgname instname
            pkgname="$(basename "$(dirname "$(dirname "$rec")")")"
            instname="$(basename "$(dirname "$rec")")"
            _cloudify_deployment_unset_record "$rec" "$app" "$flavor" "$name" \
                "$pkgname" "$instname" "$node" "$instance" "$commit" "$dev" "${hits[@]}" \
                || { cloudify_state_host_unlock "$node" "$instance"; return 1; }
            for vname in "${hits[@]}"; do released[$vname]=1; done
        done < <(find "$root/$app/$flavor/$name/packages/$pkg" -mindepth 2 -maxdepth 2 -name state.json 2>/dev/null | sort)
        cloudify_state_host_unlock "$node" "$instance"
    done < "$bf"
    rm -f "$bf"

    local -a missed=()
    local vname
    for vname in "${vars[@]}"; do
        [[ -n "${released[$vname]+x}" ]] || missed+=("$vname")
    done
    if (( ${#missed[@]} > 0 )); then
        local joined=""
        for vname in "${missed[@]}"; do joined+="${joined:+, }$vname"; done
        die "unset: not user values anywhere in $app/$flavor/$name/$pkg: $joined (a user value is one you supplied at apply time - USER on the show screen)."
    fi
    for vname in "${vars[@]}"; do
        msg "unset: $vname released - the store (or the recipe default) governs the next reconfigure."
    done
    return 0
}

# _cloudify_deployment_unset_record <record> <app> <flavor> <name> <pkg>
#   <instance> <node> <inst> <commit> <dev> <VAR>...
# One event-backed transition: the named values lose the caller pin
# (source -> applied); the value text itself is untouched.
_cloudify_deployment_unset_record() {
    local rec="$1"
    local -a ids=("${@:2:9}")
    shift 10
    local -a names=("$@")
    local joined="" n names_json next values
    for n in "${names[@]}"; do joined+="${joined:+, }$n"; done
    names_json=$(printf '%s\n' "${names[@]}" | jq -R . | jq -s .)
    # The unset removes the forced bit only: the recorded value text stays
    # exactly what the machine holds.
    next=$(jq --argjson names "$names_json" '
        .user_forced = ((.user_forced // []) - $names)' "$rec") || return 1
    values=$(jq --argjson names "$names_json" '
        with_entries(select(.key as $k | $names | index($k) != null))' \
        <(jq -c 'del(.schema_version, .target, .revision, .version, .user_forced, .failed)' "$rec")) || return 1
    _cloudify_deployment_record_transition "$rec" "${ids[@]}" unset \
        "unset $joined: caller pin(s) released" "$next" "$values"
}

# _cloudify_deployment_record_transition <record> <app> <flavor> <name> <pkg>
#   <instance> <node> <inst> <commit> <dev> <kind> <summary> <next> <values>
# One event-backed, phase-less record transition (unset, secret-set): the
# event carries <values> (recorded forms only) and the record becomes <next>.
_cloudify_deployment_record_transition() {
    local rec="$1" app="$2" flavor="$3" name="$4" pkg="$5" inst="$6"
    local node="$7" ninst="$8" commit="$9" dev="${10}" kind="${11}" summary="${12}"
    local next="${13}" values="${14}"
    local ev ev_file next_file
    ev=$(jq -cn \
        --arg tool_version "$(cloudify_state_writer_identity | jq -r .tool_version)" \
        --argjson writer "$(cloudify_state_writer_identity | jq -c 'del(.tool_version)')" \
        --arg app "$app" --arg flavor "$flavor" --arg name "$name" \
        --arg commit "$commit" --argjson dev "$dev" \
        --arg host "${node}${ninst:+:$ninst}" \
        --arg host_key "$(cloudify_state_host_key_of "$node" "$ninst")" \
        --arg pkg "$pkg" --arg inst "$inst" \
        --arg kind "$kind" \
        --argjson values "$values" \
        --arg summary "$summary" \
        --arg now "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" \
        '{schema_version: 1, tool: "cloudify", tool_version: $tool_version, writer: $writer,
          at: $now, run_id: null, step_id: $kind,
          application: $app, flavor: $flavor, deployment: $name,
          application_commit: (if $commit == "" then null else $commit end),
          subject: {kind: "package", host: $host, host_key: $host_key,
                    package: $pkg, package_instance: $inst},
          phase: null, command_kind: $kind, values: $values,
          outcome: {exit_status: 0, summary: $summary}}
        | . + (if $dev then {development_override: true} else {} end)') || return 1

    mkdir -p "$(dirname "$rec")"
    ev_file=$(mktemp "$(dirname "$rec")/.$kind-ev-XXXXXX") || return 1
    next_file=$(mktemp "$(dirname "$rec")/.$kind-next-XXXXXX") || { rm -f "$ev_file"; return 1; }
    chmod 600 "$ev_file" "$next_file" 2>/dev/null || true
    printf '%s\n' "$ev" > "$ev_file"
    printf '%s\n' "$next" > "$next_file"
    cloudify_state_inventory_apply "$rec" "$ev_file" "$next_file" || {
        rm -f "$ev_file" "$next_file"
        return 1
    }
    rm -f "$ev_file" "$next_file"
    return 0
}

# cloudify_deployment_secret_set <app>/<flavor>/<name> <NAME> - store a secret
# generated on the target host (ADR-047): the value comes from the environment
# or a hidden prompt typed twice, goes to the vault at
# CLOUDIFY/<app>/<flavor>/<name>/<NAME> (value on stdin; printed as a command
# without a terminal), and the name is recorded as **** - one secret-set event
# per record - on every record of a package that declares it secret, so a
# replay asks the vault for it. NAME is a runbook input or, through the
# runbook map, the package variables it feeds; it may also be the package
# variable itself. Refused before any write when no record's package declares it.
cloudify_deployment_secret_set() {
    local id="${1:-}" var="${2:-}"
    [[ "$id" =~ ^[^/]+/[^/]+/[^/]+$ && "$var" =~ ^[A-Z_][A-Z0-9_]*$ ]] ||
        die "Usage: cloudify deployment secret set <app>/<flavor>/<name> <NAME>"
    local app flavor name
    IFS='/' read -r app flavor name <<< "$id"
    cloudify_manifest_exists "$app" "$flavor" "$name" ||
        die "secret set: no manifest for $app/$flavor/$name."

    # The package variables NAME stands for: itself, and those the runbook map
    # feeds from it.
    local -A pvars=(["$var"]=1)
    local rb map pair
    if [[ "$app" != "$_DIRECT_APP" ]] && rb=$(cloudify_runbook_find_app "$app" "$flavor" 2>/dev/null); then
        map=$(cloudify_needs_runbook_map "$rb") || exit 1
        local -a _pairs=()
        IFS=',' read -ra _pairs <<< "$map" || true
        for pair in ${_pairs[@]+"${_pairs[@]}"}; do
            [[ "${pair#*=}" == "$var" ]] && pvars[${pair%%=*}]=1
        done
    fi

    # Every record to mark: `node\tinstance\trecord\tpkg\tpkg-instance\tVARS`.
    local bf bline rest node instance root rec pkg pinst decls dname hits plan=""
    bf=$(cloudify_manifest_bindings "$app" "$flavor" "$name") ||
        die "secret set: no hosts bound to $app/$flavor/$name."
    while IFS= read -r bline; do
        [[ -n "$bline" ]] || continue
        rest="${bline#*$'\t'}"; rest="${rest#*$'\t'}"
        node="${rest%%$'\t'*}"; rest="${rest#*$'\t'}"
        instance="${rest%%$'\t'*}"
        [[ -n "$node" ]] || continue
        root=$(cloudify_state_inventory_root "$node" "$instance") || exit 1
        while IFS= read -r rec; do
            [[ -f "$rec" ]] || continue
            pkg="$(basename "$(dirname "$(dirname "$rec")")")"
            pinst="$(basename "$(dirname "$rec")")"
            decls=$(cloudify_vars_secret_decls "$pkg") || exit 1
            hits=""
            while IFS=$'\x1f' read -r dname _; do
                [[ -n "$dname" && -n "${pvars[$dname]:-}" ]] && hits+="${hits:+ }$dname"
            done <<< "$decls"
            [[ -n "$hits" ]] && plan+="$node"$'\t'"$instance"$'\t'"$rec"$'\t'"$pkg"$'\t'"$pinst"$'\t'"$hits"$'\n'
        done < <(find "$root/$app/$flavor/$name/packages" -mindepth 3 -maxdepth 3 -name state.json 2>/dev/null | sort)
    done <<< "$bf"
    [[ -n "$plan" ]] ||
        die "secret set: no package of $app/$flavor/$name declares $var as a secret; nothing was written."

    # The value: environment, else a hidden prompt typed twice.
    export _CLOUDIFY_NEEDS_CMD="deployment secret set $id $var"
    if [[ -z "${!var:-}" ]]; then
        { _cloudify_needs_can_wait && _cloudify_needs_prompt "$var"$'\x1f'"store it for $app/$flavor/$name"; } ||
            die "secret set: no value for $var - set $var and re-run (or run it in a terminal to type it)."
    fi
    # The vault first: a failed write stops before any record changes.
    export CLOUDIFY_NEEDS_CAPTURE="$var"
    cloudify_needs_capture "$app" "$flavor" "$name"

    local commit dev line vars_json next values
    commit=$(cloudify_manifest_field "$app" "$flavor" "$name" application_commit) || commit=""
    [[ "$commit" == "null" ]] && commit=""
    dev=$(cloudify_manifest_field "$app" "$flavor" "$name" development_override) || dev=false
    while IFS=$'\t' read -r node instance rec pkg pinst hits; do
        [[ -n "$rec" ]] || continue
        vars_json=$(tr ' ' '\n' <<< "$hits" | jq -R . | jq -sc .)
        next=$(jq --argjson v "$vars_json" 'reduce $v[] as $k (.; .[$k] = "****")' "$rec") || exit 1
        values=$(jq -cn --argjson v "$vars_json" 'reduce $v[] as $k ({}; .[$k] = "****")')
        cloudify_state_host_lock "$node" "$instance"
        _cloudify_deployment_record_transition "$rec" "$app" "$flavor" "$name" "$pkg" "$pinst" \
            "$node" "$instance" "$commit" "$dev" secret-set \
            "secret set ${hits// /, }: stored in the vault, recorded as ****" "$next" "$values" ||
            { cloudify_state_host_unlock "$node" "$instance"; die "secret set: could not record $hits on $rec."; }
        cloudify_state_host_unlock "$node" "$instance"
        msg "secret set: $pkg ($node${instance:+:$instance}) records ${hits// /, } as ****."
    done <<< "$plan"
    return 0
}

#== State-tree hygiene (plan: adoption-honesty item 8) ==

# _cloudify_hygiene_nodes_root - the local ivps inventory tree.
_cloudify_hygiene_nodes_root() {
    printf '%s\n' "${IVPS_CONFIG_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/ivps}/nodes"
}

# cloudify_deployment_delete <app> <flavor> <name>
# Remove one deployment's records: the state-tree manifest dir (manifest +
# runs) and its package records across every ivps inventory tree. The event
# log stays (the global audit); desired inputs stay (operator data). A
# physical installation another deployment still records is a reliance: the
# delete refuses, naming it.
function cloudify_deployment_delete() {
    local app="${1:-}" flavor="${2:-}" name="${3:-}"
    [[ -n "$app" && -n "$flavor" && -n "$name" ]] ||
        die "Usage: cloudify deployment delete <app>/<flavor>/<name>"
    cloudify_state_deployment_dir "$app" "$flavor" "$name" >/dev/null ||
        die "delete: '$app/$flavor/$name' is not a valid deployment identity."
    cloudify_manifest_exists "$app" "$flavor" "$name" ||
        die "delete: no manifest for '$app/$flavor/$name'."

    # Every record tree of this deployment, across all ivps inventories.
    local -a mine=()
    while IFS= read -r d; do
        [[ -d "$d" ]] && mine+=("$d")
    done < <(find "$(_cloudify_hygiene_nodes_root)" -type d -path "*/deployments/$app/$flavor/$name" 2>/dev/null)

    # The reliance check: another deployment recording the same physical
    # installation (same inventory host dir, same package, same instance).
    local d pkg inst parent relied=""
    for d in ${mine[@]+"${mine[@]}"}; do
        parent="$(dirname "$(dirname "$(dirname "$d")")")"   # the deployments root
        while IFS= read -r sib; do
            [[ -f "$sib" ]] || continue
            pkg="$(basename "$(dirname "$(dirname "$sib")")")"
            inst="$(basename "$(dirname "$sib")")"
            relied+="${relied:+ }$pkg@$inst"
        done < <(find "$parent" -path "*/packages/*/*/state.json" \
                    -not -path "$d/*" 2>/dev/null)
    done
    if [[ -n "$relied" ]]; then
        die "delete: '$app/$flavor/$name' would leave a reliance: another deployment records the same physical installation(s) ($relied) - release or delete that deployment first."
    fi

    # The vault entries go with the records: their names are the records'
    # **** markers (ADR-047), read before the records are removed.
    local -a secret_names=()
    local sn
    while IFS= read -r sn; do
        [[ -n "$sn" ]] && secret_names+=("$sn")
    done < <(for d in ${mine[@]+"${mine[@]}"}; do
                cloudify_needs_recorded "${d%/"$app/$flavor/$name"}" "$app" "$flavor" "$name"
            done | cut -f2 | sort -u)

    for d in ${mine[@]+"${mine[@]}"}; do
        rm -rf "$d"
        msg "delete: records removed ($d)"
        # Prune the emptied identity parents, never climbing past deployments/.
        local p
        p="$(dirname "$d")"
        while [[ "$(basename "$p")" != deployments && "$p" != "/" ]]; do
            rmdir "$p" 2>/dev/null || break
            p="$(dirname "$p")"
        done
    done
    rm -rf "$(cloudify_state_deployment_dir "$app" "$flavor" "$name")"
    msg "delete: manifest removed ($(cloudify_state_manifest_file "$app" "$flavor" "$name"))"
    msg "delete: the event log and the desired inputs stay."
    cloudify_needs_vault_delete "$app" "$flavor" "$name" ${secret_names[@]+"${secret_names[@]}"}
    return 0
}

# cloudify_deployment_sweep [--dry-run] [--retention-days N]
# Two maintenance sweeps: (a) cloudify records under instance directories of
# instances the live ivps inventory no longer lists - liveness is ivps's
# word, so an incomplete list (timed-out nodes) refuses outright; (b) `_direct`
# deployments (bare-dispatch accumulations) past the retention age, manifests
# and records together. Events are never swept.
function cloudify_deployment_sweep() {
    local retention="${CLOUDIFY_DIRECT_RETENTION_DAYS:-30}" dry=0
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --dry-run) dry=1 ;;
            --retention-days) shift; retention="${1:-}" ;;
            *) die "deployment sweep: unknown argument '$1'." ;;
        esac
        shift
    done
    [[ "$retention" =~ ^[0-9]+$ ]] || die "deployment sweep: --retention-days needs a number."

    # (a) The live list, or nothing: an incomplete inventory never sweeps.
    local listed
    listed=$(cloudify_ivps list) ||
        die "deployment sweep: 'ivps list' failed - never sweep a blind inventory."
    local timedout
    timedout=$(awk '$1 !~ /:/ && $2 == "TIMEOUT" { print $1 }' <<<"$listed")
    if [[ -n "$timedout" ]]; then
        die "deployment sweep: the ivps list shows timed-out node(s) $(tr '\n' ' ' <<<"$timedout")- the inventory is incomplete; retry when it settles."
    fi

    local root d idir iname nname row
    root=$(_cloudify_hygiene_nodes_root)
    while IFS= read -r d; do
        [[ -d "$d" ]] || continue
        idir="${d%/deployments}"
        iname=$(jq -r .name "$idir/instance.json" 2>/dev/null) || iname=""
        # idir is nodes/<node-id>/instances/<inst-id>: the node metadata sits
        # two levels up from the instance dir.
        nname=$(jq -r .name "$(dirname "$(dirname "$idir")")/node.json" 2>/dev/null) \
            || nname="$(basename "$(dirname "$(dirname "$idir")")")"
        # No readable metadata means liveness is unprovable: leave it alone and
        # say so. Never let an empty instance name substring-match a live row.
        if [[ -z "$iname" ]]; then
            msg "sweep: instance dir '$d' has no readable instance metadata - left in place (cannot prove the host is gone)"
            continue
        fi
        row="$nname:$iname"
        # Exact token match against the live list, never a substring.
        awk '{print $1}' <<<"$listed" | grep -qxF "$row" && continue
        # Debris leaves with its host; state does not (ADR-044). A named
        # deployment on a gone instance is reported and left for the operator:
        # a host dropping out of the inventory list is not proof the host is gone.
        local named=0 p
        for p in "$d"/*/; do
            [[ -d "$p" ]] || continue
            [[ "$(basename "${p%/}")" == "_direct" ]] && continue
            named=$((named + 1))
        done
        if (( named > 0 )); then
            msg "sweep: instance '$row' is not in the live inventory but holds $named named deployment(s) - left in place (never deleted without the operator)"
            continue
        fi
        if ((dry)); then
            msg "sweep (dry run): instance '$row' is not in the live inventory - would remove its direct debris at $d"
            continue
        fi
        rm -rf "$d"
        msg "sweep: instance '$row' is not in the live inventory - removed its direct debris at $d"
    done < <(find "$root" -mindepth 4 -maxdepth 4 -type d -path '*/instances/*/deployments' 2>/dev/null)

    # (b) _direct accumulations past the retention age.
    local sroot mf depname
    sroot=$(cloudify_state_root)
    while IFS= read -r mf; do
        depname="$(basename "$(dirname "$mf")")"
        if ((dry)); then
            msg "sweep (dry run): _direct '$depname' is past ${retention}d - would remove its manifest and records"
            continue
        fi
        # The record trees, by name, across all ivps inventories.
        while IFS= read -r d; do
            [[ -d "$d" ]] || continue
            rm -rf "$d"
            msg "sweep: _direct '$depname' records removed ($d)"
        done < <(find "$root" -type d -path "*/deployments/_direct/direct/$depname" 2>/dev/null)
        rm -rf "$(dirname "$mf")"
        msg "sweep: _direct '$depname' past ${retention}d - manifest removed"
    done < <(find "$sroot/deployments/_direct" -name manifest.json -mmin +$((retention * 1440)) 2>/dev/null)
    return 0
}
