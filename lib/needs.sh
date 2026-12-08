#!/usr/bin/env bash
# lib/needs.sh - the secrets a run needs (Secret supply, capture and replay,
# ADR-047; PRD.md "Computing a run's needs").
#
# One controller function computes a run's needs once, from its steps (command
# word and package, with dependencies), the runbook map and the deployment's
# recorded `****` names. `cloudify --needed-secrets` prints them and contacts
# no secret store. Reading, waiting and refusing come later (the needs check).
set -Eeuo pipefail

[[ -n "${_CLOUDIFY_NEEDS_LOADED:-}" ]] && return 0
_CLOUDIFY_NEEDS_LOADED=1

# The grant lifetime printed in grant lines, ivps's value.
_CLOUDIFY_NEEDS_GRANT_SECONDS=300

# cloudify_needs_file - Cloudify's working-secret declarations, beside the script.
cloudify_needs_file() {
    printf '%s\n' "${CLOUDIFY_SECRET_NEEDS_FILE:-${CLOUDIFY_SCRIPT_DIR:-.}/secret-needs.yaml}"
}

# cloudify_needs_word <word> - the command word a declaration's `needed_for`
# uses: install, configure, uninstall, verify, shell, exec. Runbook step types
# and phases map onto them; probe uses verify's list. rc 1 for anything else.
cloudify_needs_word() {
    case "${1:-}" in
        install | inst | i | launch) printf 'install\n' ;;
        configure | reconfigure) printf 'configure\n' ;;
        uninstall | u | remove | rem | r | teardown) printf 'uninstall\n' ;;
        verify | probe) printf 'verify\n' ;;
        shell | exec) printf '%s\n' "$1" ;;
        *) return 1 ;;
    esac
}

# _cloudify_needs_working <word> <remote|local> - Cloudify's own needs for one
# command, one `KEY\x1fwhy\x1foptional` line each. A malformed file dies naming it.
_cloudify_needs_working() {
    local word="$1" where="$2" file json rows
    file=$(cloudify_needs_file)
    [[ -f "$file" ]] || die "needs: $file is missing (Cloudify's working-secret declarations)."
    _cloudify_vars_yq_check
    json=$(yq -o=json '.' "$file" 2>&1) || die "needs: $file is not valid YAML: ${json%%$'\n'*}"
    # shellcheck disable=SC2016 # a jq program
    rows=$(printf '%s' "$json" | jq -r --arg c "$word" --arg w "$where" '
        (.commands[$c] // [])[]
        | if (.key | type) != "string" or (.key | test("^[A-Z_][A-Z0-9_]*$") | not)
          then error("\($c): invalid key \(.key | tojson)") else . end
        | select(.when == null or .when == $w)
        | [.key, (.why // ""), (if .optional == true then "true" else "false" end)]
        | join("\u001f")' 2>&1) || die "needs: $file: ${rows##*: }"
    [[ -n "$rows" ]] && printf '%s\n' "$rows"
    return 0
}

# _cloudify_needs_packages <pkg> - the package and its dependencies that
# declare variables, first-seen order (the static dependency walk).
_cloudify_needs_packages() {
    local walk name pkg kind
    local -A seen=()
    walk=$(cloudify_context_candidate_names "$1") || exit 1
    printf '%s\n' "$1"
    seen[$1]=1
    while IFS=$'\t' read -r name pkg kind; do
        [[ -n "$pkg" && -z "${seen[$pkg]:-}" ]] || continue
        seen[$pkg]=1
        printf '%s\n' "$pkg"
    done <<< "$walk"
}

# cloudify_needs_recorded <inventory-root> <app> <flavor> <deployment> - the
# secret names a deployment has recorded on one host, one `PKG<TAB>NAME` per
# `****` value in its package records. Reads local files only.
cloudify_needs_recorded() {
    local root="$1" app="$2" flavor="$3" dep="$4" rec rel pkg
    [[ -d "$root/$app/$flavor/$dep/packages" ]] || return 0
    while IFS= read -r rec; do
        [[ -f "$rec" ]] || continue
        rel="${rec#"$root/$app/$flavor/$dep/packages/"}"
        pkg="${rel%%/*}"
        jq -r --arg p "$pkg" 'to_entries[] | select(.value == "****") | "\($p)\t\(.key)"' "$rec" ||
            die "needs: cannot read the record $rec."
    done < <(find "$root/$app/$flavor/$dep/packages" -mindepth 3 -maxdepth 3 -name state.json | sort)
}

# cloudify_needs_compute <app> <flavor> <deployment> <map> <recorded-file> <steps-file>
# A run's needs, one `NAME\x1fwhy\x1foptional\x1fsupply\x1fpath` line per name,
# first-need order.
#   steps-file   one `word\x1fpackage\x1fremote|local` per step (package
#                may be empty: shell, exec)
#   map          the runbook map, `PACKAGE_VAR=INPUT[,...]`: a mapped package
#                secret becomes a need on the input
#   recorded     `PKG<TAB>NAME` lines (cloudify_needs_recorded)
#   deployment   empty when the name is not allocated yet
# supply: working (environment, then CLOUDIFY/credentials/<NAME>), first (a
# deployment input not recorded yet: environment, then a prompt; optional when
# neither required nor defaulted) or replay (recorded: environment, then the
# deployment's vault path; always required). Package secrets count only for the
# command words in their `needed_for`.
function cloudify_needs_compute() {
    local app="$1" flavor="$2" dep="$3" map="$4" recorded_file="$5" steps_file="$6"
    local -a order=()
    local -A why=() opt=() supply=() path=() mapped=() recorded=()
    local pair line word pkg where key kwhy kopt p decls name kind ops input sup o
    local -a _pairs=()

    IFS=',' read -ra _pairs <<< "$map" || true
    for pair in ${_pairs[@]+"${_pairs[@]}"}; do
        [[ "$pair" == *=* ]] && mapped[${pair%%=*}]="${pair#*=}"
    done
    if [[ -n "$recorded_file" && -f "$recorded_file" ]]; then
        while IFS=$'\t' read -r pkg name; do
            [[ -n "$name" ]] && recorded["$pkg/$name"]=1
        done < "$recorded_file"
    fi

    _add() { # name why optional supply path
        if [[ -z "${supply[$1]:-}" ]]; then
            order+=("$1"); why[$1]="$2"; opt[$1]="$3"; supply[$1]="$4"; path[$1]="$5"
            return 0
        fi
        [[ "$3" == false ]] && opt[$1]=false
        if [[ "$4" == replay ]]; then supply[$1]=replay; opt[$1]=false; fi
        return 0
    }

    while IFS=$'\x1f' read -r word pkg where; do
        [[ -n "$word" ]] || continue
        word=$(cloudify_needs_word "$word") || continue
        [[ "$where" == local ]] || where=remote
        local working
        working=$(_cloudify_needs_working "$word" "$where") || exit 1
        while IFS=$'\x1f' read -r key kwhy kopt; do
            [[ -n "$key" ]] && _add "$key" "$kwhy" "$kopt" working "CLOUDIFY/credentials/$key"
        done <<< "$working"
        [[ -n "$pkg" ]] || continue
        local pkgs
        pkgs=$(_cloudify_needs_packages "$pkg") || exit 1
        while IFS= read -r p; do
            [[ -n "$p" ]] || continue
            decls=$(cloudify_vars_secret_decls "$p") || exit 1
            while IFS=$'\x1f' read -r name kind kwhy ops; do
                [[ -n "$name" ]] || continue
                [[ ",$ops," == *",$word,"* ]] || continue
                input="${mapped[$name]:-$name}"
                if [[ -n "${recorded["$p/$name"]:-}" ]]; then
                    sup=replay; o=false
                else
                    sup=first; o=false
                    [[ "$kind" == optional ]] && o=true
                fi
                _add "$input" "$kwhy" "$o" "$sup" "${dep:+CLOUDIFY/$app/$flavor/$dep/$input}"
            done <<< "$decls"
        done <<< "$pkgs"
    done < "$steps_file"
    unset -f _add

    for name in ${order[@]+"${order[@]}"}; do
        printf '%s\x1f%s\x1f%s\x1f%s\x1f%s\n' "$name" "${why[$name]}" "${opt[$name]}" "${supply[$name]}" "${path[$name]}"
    done
}

# cloudify_needs_print <command-text> <json:true|false> <rows> - the
# --needed-secrets report: names, reasons, where each comes from, and one grant
# line for the required vault reads.
cloudify_needs_print() {
    local cmd="$1" json="$2" rows="$3" name why optional supply path grant="" line src
    local -a keys=()
    while IFS=$'\x1f' read -r name why optional supply path; do
        [[ -n "$name" && "$optional" == false && -n "$path" && "$supply" != first ]] && keys+=("$path")
    done <<< "$rows"
    ((${#keys[@]})) && grant="sudo sv grant ${keys[*]} -t $_CLOUDIFY_NEEDS_GRANT_SECONDS"
    if [[ "$json" == true ]]; then
        while IFS=$'\x1f' read -r name why optional supply path; do
            [[ -n "$name" ]] || continue
            jq -cn --arg n "$name" --arg w "$why" --argjson o "$optional" --arg s "$supply" --arg p "$path" \
                '{name: $n, why: $w, optional: $o, supply: $s, path: (if $p == "" then null else $p end)}'
        done <<< "$rows" | jq -s --arg c "$cmd" --arg g "$grant" \
            '{command: $c, secrets: ., grant: (if $g == "" then null else $g end)}'
        return 0
    fi
    if [[ -z "$rows" ]]; then
        printf 'cloudify %s needs no secrets.\n' "$cmd"
        return 0
    fi
    printf 'cloudify %s needs:\n' "$cmd"
    while IFS=$'\x1f' read -r name why optional supply path; do
        [[ -n "$name" ]] || continue
        case "$supply" in
            working) src="environment, then the vault at $path" ;;
            replay) src="recorded: environment, then the vault at $path" ;;
            *) src="first supply: environment, then a prompt${path:+; stored at $path}" ;;
        esac
        line="  $name - to ${why:-(no reason declared)}"
        [[ "$optional" == true ]] && line+=" (optional)"
        printf '%s [%s]\n' "$line" "$src"
    done <<< "$rows"
    [[ -z "$grant" ]] || printf 'Grant: %s\n' "$grant"
}

# cloudify_needed_secrets [--json] <the arguments of a cloudify command>
# `cloudify --needed-secrets ...`: what that command would need. Reads only
# local files (declarations, runbooks, local records); makes no secretspec or
# sv call, opens no log, writes nothing. Bare package commands and
# `app run` / `deployment run` are understood.
function cloudify_needed_secrets() {
    local json=false a
    local -a args=()
    for a in "$@"; do
        if [[ "$a" == --json ]]; then json=true; else args+=("$a"); fi
    done
    ((${#args[@]})) || die "Usage: cloudify --needed-secrets <command> [args] [--json]"
    local steps recorded rows app="" flavor="" dep="" map="" cmd="${args[*]}"
    steps=$(mktemp) || die "needs: cannot create a temporary file."
    recorded=$(mktemp) || { rm -f "$steps"; die "needs: cannot create a temporary file."; }
    # shellcheck disable=SC2064 # expand now: the paths are this call's
    trap "rm -f '$steps' '$recorded'" RETURN

    if [[ "${args[0]}" == app || "${args[0]}" == deployment ]] && [[ "${args[1]:-}" == run ]]; then
        _cloudify_needs_runbook_args "$steps" "$recorded" "${args[@]:2}"
        app="$_NEEDS_APP" flavor="$_NEEDS_FLAVOR" dep="$_NEEDS_DEP" map="$_NEEDS_MAP"
    else
        _cloudify_needs_bare_args "$steps" "$recorded" "${args[@]}"
        app="$_NEEDS_APP" flavor="$_NEEDS_FLAVOR" dep="$_NEEDS_DEP"
    fi
    rows=$(cloudify_needs_compute "$app" "$flavor" "$dep" "$map" "$recorded" "$steps") || exit 1
    cloudify_needs_print "$cmd" "$json" "$rows"
}

# _cloudify_needs_runbook_args <steps> <recorded> <ref> [run flags] - the steps
# and recorded names of `app run` / `deployment run`. Sets _NEEDS_APP,
# _NEEDS_FLAVOR, _NEEDS_DEP, _NEEDS_MAP.
_cloudify_needs_runbook_args() {
    local steps="$1" recorded="$2" ref="" runbook="" name="${CLOUDIFY_DEPLOYMENT_NAME:-default}"
    shift 2
    local -a phases=() local_targets=()
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --name) shift; name="${1:-}" ;;
            --runbook) shift; runbook="${1:-}" ;;
            --phase) shift; phases+=("${1:-}") ;;
            --target) shift; [[ "${1:-}" == *=localhost ]] && local_targets+=("${1%%=*}") ;;
            --from | --at) shift ;;
            -*) ;;
            *) [[ -z "$ref" ]] && ref="$1" ;;
        esac
        shift
    done
    [[ -n "$ref" ]] || die "Usage: cloudify --needed-secrets app run <application>[/<flavor>] [--name <name>] [--phase <phase>]..."
    case "$ref" in
        */*) _NEEDS_APP="${ref%%/*}" _NEEDS_FLAVOR="${ref#*/}" ;;
        *) _NEEDS_APP="$ref" _NEEDS_FLAVOR=default ;;
    esac
    _NEEDS_DEP="$name"
    _cloudify_identity_check_component "application" "$_NEEDS_APP"
    _cloudify_identity_check_component "flavor" "$_NEEDS_FLAVOR"
    _cloudify_identity_check_component "deployment name" "$_NEEDS_DEP"
    [[ -n "$runbook" ]] || runbook=$(cloudify_runbook_find_app "$_NEEDS_APP" "$_NEEDS_FLAVOR") || exit 1

    local parse_out steps_out map_out pkgvar input line type rest tgt pkg t where
    parse_out=$(cloudify_runbook_parse "$runbook") || exit 1
    steps_out=$(_cloudify_runbook_select_steps "$runbook" "$parse_out" ${phases[@]+"${phases[@]}"}) || exit 1
    map_out=$(cloudify_runbook_map "$runbook") || exit 1
    _NEEDS_MAP=""
    while IFS=$'\t' read -r pkgvar input; do
        [[ -n "$pkgvar" ]] && _NEEDS_MAP="${_NEEDS_MAP:+$_NEEDS_MAP,}$pkgvar=$input"
    done <<< "$map_out"
    while IFS= read -r line; do
        [[ -n "$line" ]] || continue
        type="${line%%$'\t'*}"; rest="${line#*$'\t'}"
        rest="${rest#*$'\t'}"                   # drop id
        tgt="${rest%%$'\t'*}"; rest="${rest#*$'\t'}"
        pkg="${rest%%$'\t'*}"
        where=remote
        for t in ${local_targets[@]+"${local_targets[@]}"}; do [[ "$t" == "$tgt" ]] && where=local; done
        printf '%s\x1f%s\x1f%s\n' "$type" "$pkg" "$where" >> "$steps"
    done <<< "$steps_out"

    # Recorded names: on every host the deployment's manifest binds.
    if cloudify_manifest_exists "$_NEEDS_APP" "$_NEEDS_FLAVOR" "$_NEEDS_DEP"; then
        local bindings bline node inst root
        bindings=$(cloudify_manifest_bindings "$_NEEDS_APP" "$_NEEDS_FLAVOR" "$_NEEDS_DEP") || exit 1
        # Split by hand: a tab is IFS whitespace, so `read` would collapse an
        # empty node or instance field.
        while IFS= read -r bline; do
            bline="${bline#*$'\t'}"; bline="${bline#*$'\t'}"   # drop slot, address
            node="${bline%%$'\t'*}"; bline="${bline#*$'\t'}"
            inst="${bline%%$'\t'*}"
            [[ -n "$node" ]] || continue
            root=$(cloudify_state_inventory_root "$node" "$inst") || exit 1
            cloudify_needs_recorded "$root" "$_NEEDS_APP" "$_NEEDS_FLAVOR" "$_NEEDS_DEP" >> "$recorded"
        done <<< "$bindings"
    fi
}

# _cloudify_needs_bare_args <steps> <recorded> [--name N] [--on <targets>...]
# <action> <pkg>... - the steps of a bare package command (or shell/exec).
# Sets _NEEDS_APP/_NEEDS_FLAVOR (the _direct deployment) and _NEEDS_DEP (only
# with an explicit --name; a new name is allocated later). Recorded names are
# read only for an explicitly named deployment.
_cloudify_needs_bare_args() {
    local steps="$1" recorded="$2" word="" mode="" t
    shift 2
    local -a targets=() pkgs=()
    _NEEDS_APP="$_DIRECT_APP" _NEEDS_FLAVOR="$_DIRECT_FLAVOR" _NEEDS_DEP="${CLOUDIFY_DEPLOYMENT_NAME:-}"
    _flush() {
        [[ -n "$word" ]] || return 0
        local where=local p
        for t in ${targets[@]+"${targets[@]}"}; do [[ "$t" == localhost ]] || where=remote; done
        if ((${#pkgs[@]})); then
            for p in "${pkgs[@]}"; do printf '%s\x1f%s\x1f%s\n' "$word" "$p" "$where" >> "$steps"; done
        else
            printf '%s\x1f\x1f%s\n' "$word" "$where" >> "$steps"
        fi
        word="" pkgs=()
    }
    while [[ $# -gt 0 ]]; do
        if [[ "$1" == --name ]]; then
            shift; _NEEDS_DEP="${1:-}"
        elif [[ "$1" == --on || "$1" == on || "$1" == o ]]; then
            _flush; targets=(); mode=targets
        elif cloudify_needs_word "$1" > /dev/null; then
            _flush; word="$1"; mode=pkgs
        elif [[ "$1" == -* ]]; then
            :
        elif [[ "$mode" == targets ]]; then
            targets+=("$1")
        elif [[ "$mode" == pkgs ]]; then
            pkgs+=("$1")
        fi
        shift
    done
    _flush
    unset -f _flush
    [[ -s "$steps" ]] || die "Usage: cloudify --needed-secrets [--name <name>] [--on <target>...] <install|configure|uninstall|verify|shell|exec> [<pkg>...]"

    if [[ -n "$_NEEDS_DEP" ]]; then
        _cloudify_identity_check_component "deployment name" "$_NEEDS_DEP"
        local line node inst root
        for t in ${targets[@]+"${targets[@]}"} ; do
            line=$(_cloudify_target_resolve "$t") || exit 1
            node="${line%%$'\t'*}"; inst="${line#*$'\t'}"; inst="${inst%%$'\t'*}"
            [[ -n "$node" ]] || continue
            root=$(cloudify_state_inventory_root "$node" "$inst") || exit 1
            cloudify_needs_recorded "$root" "$_NEEDS_APP" "$_NEEDS_FLAVOR" "$_NEEDS_DEP" >> "$recorded"
        done
    fi
}
