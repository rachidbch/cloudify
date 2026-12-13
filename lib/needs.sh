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

# _cloudify_needs_working <word> <remote|local> [file] - working-secret needs for
# one command, one `KEY\x1fwhy\x1foptional` line each. Without [file]:
# Cloudify's own (secret-needs.yaml beside the script, which must exist). With
# it: a package's pkg/<pkg>/secret-needs.yaml (same format; absent means none),
# where a package declares the working secrets it uses, such as the git token
# of a private repository it clones. A malformed file dies naming it.
_cloudify_needs_working() {
    local word="$1" where="$2" file="${3:-}" json rows
    if [[ -n "$file" ]]; then
        [[ -f "$file" ]] || return 0
    else
        file=$(cloudify_needs_file)
        [[ -f "$file" ]] || die "needs: $file is missing (Cloudify's working-secret declarations)."
    fi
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

# _cloudify_needs_packages <pkg> - the package and all its dependencies,
# depth-first, first-seen order: the same static `pkg_depends` walk as the
# context build, but every package counts, declared variables or not (a
# dependency may declare only working secrets, such as a git token).
_cloudify_needs_packages() {
    local -A _seen=()
    _cloudify_needs_walk "$1"
}

_cloudify_needs_walk() {
    local pkg="$1" recipe dep
    [[ -n "$pkg" && -z "${_seen[$pkg]:-}" ]] || return 0
    _seen[$pkg]=1
    printf '%s\n' "$pkg"
    recipe=$(cloudify_package_recipe_path "$pkg" 2>/dev/null) || return 0
    # `|| true`: a recipe with no pkg_depends line is not an error.
    for dep in $(grep '^[[:space:]]*pkg_depends ' "$recipe" 2>/dev/null | sed 's/.*pkg_depends //' || true); do
        _cloudify_needs_walk "$dep"
    done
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

# cloudify_needs_steps_declare_secrets <steps-file> - true when a step's package
# (or one of its dependencies) declares a secret for that step's command. Only
# then do the recorded names matter, so the records (and the inventory that
# locates them) are read only then.
cloudify_needs_steps_declare_secrets() {
    local word pkg where pkgs p decls name kind kwhy ops
    while IFS=$'\x1f' read -r word pkg where; do
        [[ -n "$word" && -n "$pkg" ]] || continue
        word=$(cloudify_needs_word "$word") || continue
        pkgs=$(_cloudify_needs_packages "$pkg") || exit 1
        while IFS= read -r p; do
            [[ -n "$p" ]] || continue
            decls=$(cloudify_vars_secret_decls "$p") || exit 1
            while IFS=$'\x1f' read -r name kind kwhy ops; do
                [[ -n "$name" && ",$ops," == *",$word,"* ]] && return 0
            done <<< "$decls"
        done <<< "$pkgs"
    done < "$1"
    return 1
}

# cloudify_needs_compute <app> <flavor> <deployment> <map> <recorded-file> <steps-file>
# A run's needs, one `NAME\x1fwhy\x1foptional\x1fsupply\x1fpath` line per name,
# first-need order.
#   steps-file   one `word\x1fpackage\x1fremote|local` per step (package
#                may be empty: shell, exec)
#   map          the runbook map, `PACKAGE_VAR=INPUT[,...]`: a mapped package
#                secret becomes a need on the input
#   recorded     `PKG<TAB>NAME` lines (cloudify_needs_recorded); a name in
#                CLOUDIFY_NEEDS_REPLAY_NAMES (a replayed snapshot's **** lines)
#                counts as recorded too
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
        cloudify_require_package_register || return 1
        local pkgs
        pkgs=$(_cloudify_needs_packages "$pkg") || exit 1
        while IFS= read -r p; do
            [[ -n "$p" ]] || continue
            # The working secrets the package itself uses (a git token).
            working=$(_cloudify_needs_working "$word" "$where" "$CLOUDIFY_PKGS_REGISTRY_DIR/$p/secret-needs.yaml") || exit 1
            while IFS=$'\x1f' read -r key kwhy kopt; do
                [[ -n "$key" ]] && _add "$key" "$kwhy" "$kopt" working "CLOUDIFY/credentials/$key"
            done <<< "$working"
            decls=$(cloudify_vars_secret_decls "$p") || exit 1
            while IFS=$'\x1f' read -r name kind kwhy ops; do
                [[ -n "$name" ]] || continue
                [[ ",$ops," == *",$word,"* ]] || continue
                input="${mapped[$name]:-$name}"
                if [[ -n "${recorded["$p/$name"]:-}" ||
                    " ${CLOUDIFY_NEEDS_REPLAY_NAMES:-} " == *" $name "* ||
                    " ${CLOUDIFY_NEEDS_REPLAY_NAMES:-} " == *" $input "* ]]; then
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

    local parse_out steps_out
    parse_out=$(cloudify_runbook_parse "$runbook") || exit 1
    steps_out=$(_cloudify_runbook_select_steps "$runbook" "$parse_out" ${phases[@]+"${phases[@]}"}) || exit 1
    _NEEDS_MAP=$(cloudify_needs_runbook_map "$runbook") || exit 1
    cloudify_needs_runbook_steps "$steps_out" "$steps" ${local_targets[@]+"${local_targets[@]}"}
    if cloudify_needs_steps_declare_secrets "$steps" &&
        cloudify_manifest_exists "$_NEEDS_APP" "$_NEEDS_FLAVOR" "$_NEEDS_DEP"; then
        cloudify_needs_manifest_recorded "$_NEEDS_APP" "$_NEEDS_FLAVOR" "$_NEEDS_DEP" "$recorded"
    fi
}

# cloudify_needs_runbook_map <runbook> - the map as `PACKAGE_VAR=INPUT[,...]`.
cloudify_needs_runbook_map() {
    local map_out pkgvar input map=""
    map_out=$(cloudify_runbook_map "$1") || exit 1
    while IFS=$'\t' read -r pkgvar input; do
        [[ -n "$pkgvar" ]] && map="${map:+$map,}$pkgvar=$input"
    done <<< "$map_out"
    printf '%s' "$map"
}

# cloudify_needs_runbook_steps <selected-steps> <steps-file> [local-target...]
# One steps-file line per selected runbook step (type, package, remote unless
# its target is bound to localhost).
cloudify_needs_runbook_steps() {
    local steps_out="$1" steps="$2" line type rest tgt pkg t where
    shift 2
    while IFS= read -r line; do
        [[ -n "$line" ]] || continue
        type="${line%%$'\t'*}"; rest="${line#*$'\t'}"
        rest="${rest#*$'\t'}"                   # drop id
        tgt="${rest%%$'\t'*}"; rest="${rest#*$'\t'}"
        pkg="${rest%%$'\t'*}"
        where=remote
        for t in "$@"; do [[ "$t" == "$tgt" ]] && where=local; done
        printf '%s\x1f%s\x1f%s\n' "$type" "$pkg" "$where" >> "$steps"
    done <<< "$steps_out"
}

# cloudify_needs_manifest_recorded <app> <flavor> <deployment> <recorded-file>
# The recorded names on every host the deployment's manifest binds.
cloudify_needs_manifest_recorded() {
    local app="$1" flavor="$2" dep="$3" recorded="$4" bindings bline node inst root
    bindings=$(cloudify_manifest_bindings "$app" "$flavor" "$dep") || exit 1
    # Split by hand: a tab is IFS whitespace, so `read` would collapse an
    # empty node or instance field.
    while IFS= read -r bline; do
        [[ -n "$bline" ]] || continue
        bline="${bline#*$'\t'}"; bline="${bline#*$'\t'}"   # drop slot, address
        node="${bline%%$'\t'*}"; bline="${bline#*$'\t'}"
        inst="${bline%%$'\t'*}"
        [[ -n "$node" ]] || continue
        root=$(cloudify_state_inventory_root "$node" "$inst") || exit 1
        cloudify_needs_recorded "$root" "$app" "$flavor" "$dep" >> "$recorded"
    done <<< "$bindings"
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
    fi
    if [[ -n "$_NEEDS_DEP" ]] && cloudify_needs_steps_declare_secrets "$steps"; then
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

# --- the needs check: read what is missing, wait or refuse (once per run) ---

# _cloudify_needs_tmp <label> - a temporary file in the run's swept context
# directory (created 0700 when the run has not made it yet), else /tmp.
_cloudify_needs_tmp() {
    local dir="${CLOUDIFY_CONTEXT_DIR:-/tmp}"
    if [[ ! -d "$dir" ]]; then
        mkdir -p "$dir" && chmod 700 "$dir" || return 1
    fi
    mktemp "$dir/.needs-$1-XXXXXX"
}


# The grant wait in seconds, ivps's default; CLOUDIFY_GRANT_WAIT overrides.
_CLOUDIFY_NEEDS_WAIT=${CLOUDIFY_GRANT_WAIT:-600}
# The provider Cloudify reads through: securevault's grants, never the vault.
_CLOUDIFY_NEEDS_PROVIDER="securevault://grants"

# cloudify_needs_tokens_file - Cloudify's grant token file (SV_TOKENS_FILE). A
# caller-set SV_TOKENS_FILE wins; it is exported to the ivps Cloudify runs, so
# one pasted token serves both.
cloudify_needs_tokens_file() {
    printf '%s\n' "${SV_TOKENS_FILE:-${XDG_RUNTIME_DIR:+$XDG_RUNTIME_DIR/securevault/cloudify-tokens}}"
}

# _cloudify_needs_can_wait - a terminal can be opened and input is allowed
# (ivps's rule: stderr is a terminal and /dev/tty opens; --no-input or
# CLOUDIFY_NO_INPUT=1 turns it off). CLOUDIFY_GRANT_INPUT (tests) names a file
# to read the answers from instead.
_cloudify_needs_can_wait() {
    [[ -z "${CLOUDIFY_NO_INPUT:-}" ]] || return 1
    [[ -z "${CLOUDIFY_GRANT_INPUT:-}" ]] || return 0
    [[ -t 2 ]] && (exec </dev/tty) 2>/dev/null
}

# _cloudify_needs_spec <file> <NAME>\x1f<path>... - the per-run secretspec file:
# each NAME declared with a `ref` to its vault path (secretspec names must be
# identifiers; the path carries the `/`).
_cloudify_needs_spec() {
    local file="$1" e
    shift
    {
        printf '[project]\nname = "cloudify"\nrevision = "1.0"\n\n[profiles.default]\n'
        for e in "$@"; do
            printf '%s = { description = "cloudify", required = false, ref = { item = "%s" } }\n' \
                "${e%%$'\x1f'*}" "${e#*$'\x1f'}"
        done
    } > "$file"
}

# _cloudify_needs_fetch <NAME> <spec> <errors-file> - one `secretspec get`;
# exports NAME on success. On failure appends secretspec's own text, verbatim,
# to the errors file under the name.
_cloudify_needs_fetch() {
    local name="$1" spec="$2" errs="$3" value errf
    if ! command -v secretspec > /dev/null 2>&1; then
        printf '%s\x1f%s\n' "$name" "secretspec is not installed (https://secretspec.dev); Cloudify reads the vault through it." >> "$errs"
        return 1
    fi
    errf=$(_cloudify_needs_tmp err) || return 1
    if value=$(secretspec get "$name" -f "$spec" --provider "$_CLOUDIFY_NEEDS_PROVIDER" \
            --reason "cloudify ${_CLOUDIFY_NEEDS_CMD:-run}" --caller cloudify </dev/null 2>"$errf") \
        && [[ -n "$value" ]]; then
        rm -f "$errf"
        export "$name=$value"
        return 0
    fi
    [[ -s "$errf" ]] || printf 'secretspec get printed no value\n' > "$errf"
    { printf '%s\x1f' "$name"; grep -v '^[[:space:]]*$' "$errf" | head -6 | paste -sd$'\x1e' -; } >> "$errs"
    rm -f "$errf"
    return 1
}

# _cloudify_needs_block <waiting:0|1> <errors-file> <entry>... - the block
# printed when secrets are missing (ivps's shape). Entries are
# `NAME\x1fwhy\x1fsupply\x1fpath`.
_cloudify_needs_block() {
    local waiting="$1" errs="$2" e name why supply path err rerun tok
    shift 2
    local -a vault=()
    if [[ -n "${_CLOUDIFY_ARGV[0]+x}" ]]; then
        rerun="cloudify$(printf ' %q' "${_CLOUDIFY_ARGV[@]}")"
    else
        rerun="cloudify $_CLOUDIFY_NEEDS_CMD"
    fi
    tok=$(cloudify_needs_tokens_file)
    if [[ "$waiting" == 1 ]]; then
        printf 'cloudify %s is waiting for secrets from the vault.\n' "$_CLOUDIFY_NEEDS_CMD"
    else
        printf 'cloudify %s needs secrets it could not get. Nothing was changed.\n' "$_CLOUDIFY_NEEDS_CMD"
    fi
    for e in "$@"; do
        IFS=$'\x1f' read -r name why supply path <<< "$e"
        printf '  %s - to %s\n' "$name" "${why:-(no reason declared)}"
        if [[ "$supply" == first ]]; then
            printf '    First supply: set %s and re-run.\n' "$name"
            continue
        fi
        vault+=("$path")
        [[ "$waiting" == 1 ]] && continue
        err=$(grep -a "^$name"$'\x1f' "$errs" 2>/dev/null | tail -1 | cut -d$'\x1f' -f2- | tr $'\x1e' '\n')
        printf '    Could not get %s from the vault at %s:\n' "$name" "$path"
        printf '%s\n' "${err:-(no message)}" | sed 's/^/      /'
    done
    ((${#vault[@]})) || return 0
    printf 'To grant, the owner runs:\n'
    for path in "${vault[@]}"; do printf '  sudo sv grant %s -t %s\n' "$path" "$_CLOUDIFY_NEEDS_GRANT_SECONDS"; done
    if [[ "$waiting" == 1 ]]; then
        printf 'then pastes each printed SV_TOKEN=... line here%s, or types q to abort.\n' "${tok:+ (or puts it in $tok)}"
        return 0
    fi
    if [[ -n "$tok" ]]; then
        printf 'then puts each printed SV_TOKEN=... line in %s (mode 0600) and reruns:\n  %s\nor reruns with the token(s):\n' "$tok" "$rerun"
    else
        printf 'then reruns with the token(s):\n'
    fi
    if ((${#vault[@]} > 1)); then printf '  SV_TOKENS="<token> <token>" %s\n' "$rerun"; else printf '  SV_TOKEN=<token> %s\n' "$rerun"; fi
}

# _cloudify_needs_wait <spec> <errors-file> <entry>... - ivps's bounded wait:
# show what is missing, read one line per round (a pasted sv_ token joins
# SV_TOKENS for this run), fetch again only what is still missing; `q` aborts.
# Leaves the entries still missing in _CLOUDIFY_NEEDS_STILL.
_cloudify_needs_wait() {
    local spec="$1" errs="$2" e line tok left fd deadline=$((SECONDS + _CLOUDIFY_NEEDS_WAIT)) tf
    shift 2
    _CLOUDIFY_NEEDS_STILL=("$@")
    # The token file exists before the user needs it, with the mode the
    # provider accepts (an editor would create it world-readable).
    tf=$(cloudify_needs_tokens_file)
    if [[ -n "$tf" ]]; then
        install -d -m 700 "$(dirname "$tf")" 2>/dev/null || true
        [[ -f "$tf" ]] || (umask 077; : > "$tf") 2>/dev/null || true
    fi
    exec {fd}<"${CLOUDIFY_GRANT_INPUT:-/dev/tty}" || return 0
    while ((${#_CLOUDIFY_NEEDS_STILL[@]})); do
        printf '%s[WAIT]%s %s\n' "${YELLOW:-}" "${RESET:-}" "$(_cloudify_needs_block 1 "$errs" "${_CLOUDIFY_NEEDS_STILL[@]}")" >&2
        left=$((deadline - SECONDS))
        ((left > 0)) || break
        IFS= read -r -t "$left" -u "$fd" line || break
        case "$line" in q | Q) exec {fd}<&-; die "Aborted. Nothing was changed." ;; esac
        tok=$(grep -oE 'sv_[A-Za-z0-9_-]+' <<< "$line" | tr '\n' ' ' || true)
        tok="${tok% }"
        [[ -z "$tok" ]] || export SV_TOKENS="${SV_TOKENS:+$SV_TOKENS }$tok"
        local -a still=()
        for e in "${_CLOUDIFY_NEEDS_STILL[@]}"; do
            _cloudify_needs_fetch "${e%%$'\x1f'*}" "$spec" "$errs" || still+=("$e")
        done
        _CLOUDIFY_NEEDS_STILL=(${still[@]+"${still[@]}"})
    done
    exec {fd}<&-
    return 0
}

# cloudify_needs_check <cmd-text> <app> <flavor> <deployment> <map> <recorded-file> <steps-file>
# The needs check (PRD.md "Computing a run's needs"), once per run before its
# first side effect: a name already in the environment is used as is; a
# missing working or replay secret is read with one `secretspec get` each
# through a per-run 0600 spec of `ref`s; a missing required first-supply input
# cannot be read from anywhere yet. With a terminal the vault reads wait for a
# grant; otherwise, or when anything is still missing, the run refuses with the
# needs block. Found values are exported, and CLOUDIFY_NEEDS_CHECKED=1 tells
# the child commands of this run not to check again.
function cloudify_needs_check() {
    [[ -z "${CLOUDIFY_NEEDS_CHECKED:-}" ]] || return 0
    local cmd="$1" rows name why optional supply path spec errs
    shift
    rows=$(cloudify_needs_compute "$@") || exit 1
    export _CLOUDIFY_NEEDS_CMD="$cmd"
    local tf
    tf=$(cloudify_needs_tokens_file)
    [[ -z "$tf" ]] || export SV_TOKENS_FILE="$tf"

    local -a vault=() first=() refs=() capture=()
    while IFS=$'\x1f' read -r name why optional supply path; do
        [[ -n "$name" ]] || continue
        # A deployment input Cloudify is given (not read from the vault) is
        # captured: a first supply, or a new value for a recorded one.
        if [[ -n "${!name:-}" ]]; then
            [[ "$supply" == working ]] || capture+=("$name")
            continue
        fi
        # A working secret set to empty is supplied: an empty sudo password
        # means passwordless sudo, as the router has always accepted.
        [[ "$supply" == working && -n "${!name+x}" ]] && continue
        if [[ "$supply" == first ]]; then
            [[ "$optional" == true ]] || first+=("$name"$'\x1f'"$why"$'\x1f'first$'\x1f')
        else
            vault+=("$name"$'\x1f'"$why"$'\x1f'"$supply"$'\x1f'"$path")
            refs+=("$name"$'\x1f'"$path")
            [[ "$optional" == true ]] && vault[-1]+=$'\x1f'optional
        fi
    done <<< "$rows"

    local -a missing=()
    if ((${#vault[@]})); then
        spec=$(_cloudify_needs_tmp spec) || die "needs: cannot create the secretspec file."
        errs=$(_cloudify_needs_tmp errs) || { rm -f "$spec"; die "needs: cannot create a temporary file."; }
        chmod 600 "$spec" "$errs"
        _cloudify_needs_spec "$spec" "${refs[@]}"
        local e opt_flag
        for e in "${vault[@]}"; do
            _cloudify_needs_fetch "${e%%$'\x1f'*}" "$spec" "$errs" && continue
            opt_flag="${e##*$'\x1f'}"
            [[ "$opt_flag" == optional ]] || missing+=("$e")
        done
        if ((${#missing[@]})) && _cloudify_needs_can_wait; then
            _cloudify_needs_wait "$spec" "$errs" "${missing[@]}"
            missing=(${_CLOUDIFY_NEEDS_STILL[@]+"${_CLOUDIFY_NEEDS_STILL[@]}"})
        fi
    fi
    # First-supply inputs are asked for only once the vault reads are settled:
    # a run that will refuse anyway never makes the user type.
    if ((${#first[@]} && ${#missing[@]} == 0)) && _cloudify_needs_can_wait; then
        local -a unanswered=()
        local e
        for e in "${first[@]}"; do
            name="${e%%$'\x1f'*}"
            if _cloudify_needs_prompt "$e"; then capture+=("$name"); else unanswered+=("$e"); fi
        done
        first=(${unanswered[@]+"${unanswered[@]}"})
    fi
    missing+=(${first[@]+"${first[@]}"})
    if ((${#missing[@]})); then
        local block
        block=$(_cloudify_needs_block 0 "${errs:-/dev/null}" "${missing[@]}")
        rm -f "${spec:-}" "${errs:-}"
        printf '%s[ERROR]%s %s\n' "${RED:-}" "${RESET:-}" "$block" >&2
        exit 1
    fi
    rm -f "${spec:-}" "${errs:-}"
    if ((${#capture[@]})); then
        export CLOUDIFY_NEEDS_CAPTURE="${capture[*]}"
    else
        unset CLOUDIFY_NEEDS_CAPTURE
    fi
    export CLOUDIFY_NEEDS_CHECKED=1
    return 0
}

# _cloudify_needs_prompt <NAME\x1fwhy...> - a hidden prompt typed twice (three
# tries); exports NAME on a match. Nothing typed is no answer.
_cloudify_needs_prompt() {
    local name why rest a b fd
    IFS=$'\x1f' read -r name why rest <<< "$1"
    exec {fd}<"${CLOUDIFY_GRANT_INPUT:-/dev/tty}" || return 1
    printf 'cloudify %s needs %s - to %s\n' "$_CLOUDIFY_NEEDS_CMD" "$name" "${why:-(no reason declared)}" >&2
    for _ in 1 2 3; do
        printf '  %s (hidden, empty to skip): ' "$name" >&2
        IFS= read -rs -u "$fd" a || a=""
        printf '\n' >&2
        [[ -n "$a" ]] || break
        printf '  %s again: ' "$name" >&2
        IFS= read -rs -u "$fd" b || b=""
        printf '\n' >&2
        if [[ "$a" == "$b" ]]; then
            exec {fd}<&-
            export "$name=$a"
            return 0
        fi
        printf '  The two entries differ; type it again.\n' >&2
    done
    exec {fd}<&-
    return 1
}

# The store commands a run without a terminal leaves to the owner, one
# `app/flavor/dep\x1fNAME` per entry; printed by cloudify_needs_store_block.
declare -ga _CLOUDIFY_NEEDS_STORE=()

# _cloudify_needs_sv_args <path> <description> - the one `sv add` form Cloudify
# uses: the value on stdin, an existing entry overwritten.
_CLOUDIFY_NEEDS_SV_ADD="--value-stdin --force --no-prompt --tag cloudify --description"

# cloudify_needs_capture <app> <flavor> <deployment> - store the inputs the
# needs check was given (CLOUDIFY_NEEDS_CAPTURE) at their vault paths, once the
# deployment is named and before the first side effect. With a terminal: one
# `sudo sv add` per input, the value on stdin (the owner types the sudo and
# vault passwords); a failed write stops the run, nothing changed. Without one:
# the store commands are printed at the end of the run. The list is cleared,
# so a step's child command never captures again.
cloudify_needs_capture() {
    local app="$1" flavor="$2" dep="$3" name path
    [[ -n "${CLOUDIFY_NEEDS_CAPTURE:-}" ]] || return 0
    local -a names
    read -ra names <<< "$CLOUDIFY_NEEDS_CAPTURE"
    unset CLOUDIFY_NEEDS_CAPTURE
    [[ -n "$dep" ]] || return 0
    if ! _cloudify_needs_can_wait; then
        for name in "${names[@]}"; do _CLOUDIFY_NEEDS_STORE+=("$app/$flavor/$dep"$'\x1f'"$name"); done
        return 0
    fi
    for name in "${names[@]}"; do
        path="CLOUDIFY/$app/$flavor/$dep/$name"
        msg "Storing $name in the vault at $path (sudo and the vault password are asked on the terminal)."
        # shellcheck disable=SC2086 # the fixed option words split on purpose
        printf '%s' "${!name}" | sudo sv add "$path" $_CLOUDIFY_NEEDS_SV_ADD "cloudify $app/$flavor/$dep" ||
            die "Could not store $name in the vault at $path. Nothing was changed; a replay needs it stored."
    done
}

# cloudify_needs_store_block - the end-of-run block of a run without a
# terminal: the exact commands that store what it used (values by name only).
cloudify_needs_store_block() {
    ((${#_CLOUDIFY_NEEDS_STORE[@]})) || return 0
    local e id name last=""
    for e in "${_CLOUDIFY_NEEDS_STORE[@]}"; do
        id="${e%%$'\x1f'*}"; name="${e#*$'\x1f'}"
        if [[ "$id" != "$last" ]]; then
            printf 'A replay of %s refuses until the owner stores these secrets in the vault, in a terminal with them set:\n' "$id"
            last="$id"
        fi
        printf "  printf %%s \"\$%s\" | sudo sv add CLOUDIFY/%s/%s %s 'cloudify %s'\n" "$name" "$id" "$name" "$_CLOUDIFY_NEEDS_SV_ADD" "$id"
    done
}

# cloudify_needs_vault_delete <app> <flavor> <deployment> <NAME>... - delete a
# deployment's vault entries: with a terminal one `sudo sv delete` each (a
# failure is reported, the rest go on); without one the commands are printed.
cloudify_needs_vault_delete() {
    local app="$1" flavor="$2" dep="$3" name path
    shift 3
    (($#)) || return 0
    if ! _cloudify_needs_can_wait; then
        printf 'The vault still holds the secrets of %s/%s/%s; the owner deletes them in a terminal:\n' "$app" "$flavor" "$dep"
        for name in "$@"; do printf '  sudo sv delete CLOUDIFY/%s/%s/%s/%s --force\n' "$app" "$flavor" "$dep" "$name"; done
        return 0
    fi
    for name in "$@"; do
        path="CLOUDIFY/$app/$flavor/$dep/$name"
        sudo sv delete "$path" --force ||
            log_warn "delete: could not delete $path from the vault; the owner runs: sudo sv delete $path --force"
    done
    return 0
}

# cloudify_needs_dispatch_check <action> <hosts> <packages> - the needs check of
# a bare package command, called by the router's dispatch before the deployment
# name is allocated. <packages> is the router's `--action pkg... [--action
# pkg...]` string. Recorded names are read only for an explicitly named direct
# deployment (--name). Skipped inside a run already checked (a runbook step's
# child command).
cloudify_needs_dispatch_check() {
    [[ -z "${CLOUDIFY_NEEDS_CHECKED:-}" ]] || return 0
    local action="$1" hosts="$2" packages="$3" word where=local tokn steps recorded dep="" t node rest inst root cmd=""
    [[ "$hosts" == localhost ]] || where=remote
    steps=$(_cloudify_needs_tmp steps) || die "needs: cannot create a temporary file."
    recorded=$(_cloudify_needs_tmp rec) || { rm -f "$steps"; die "needs: cannot create a temporary file."; }
    word="$action"
    for tokn in $packages; do
        if [[ "$tokn" == --* ]]; then
            word="${tokn#--}"
            [[ "${CLOUDIFY_VERIFY_ONLY:-}" == true ]] && word=verify
            cmd+="${cmd:+ }$word"
            continue
        fi
        cmd+=" $tokn"
        printf '%s\x1f%s\x1f%s\n' "$word" "$tokn" "$where" >> "$steps"
    done
    [[ -s "$steps" ]] || printf '%s\x1f\x1f%s\n' "$word" "$where" >> "$steps"
    if [[ -z "${CLOUDIFY_APPLICATION:-}" && -n "${CLOUDIFY_DEPLOYMENT_NAME:-}" ]]; then
        dep="$CLOUDIFY_DEPLOYMENT_NAME"
    fi
    if [[ -n "$dep" ]] && cloudify_needs_steps_declare_secrets "$steps"; then
        for t in ${_CLOUDIFY_TARGETS[@]+"${_CLOUDIFY_TARGETS[@]}"}; do
            node="${t%%$'\t'*}"; rest="${t#*$'\t'}"; inst="${rest%%$'\t'*}"
            # Localhost keeps no inventory records here (the named localhost
            # arm is not wired); only a remote target can hold them.
            [[ -n "$node" && "${t##*$'\t'}" != localhost ]] || continue
            root=$(cloudify_state_inventory_root "$node" "$inst") || exit 1
            cloudify_needs_recorded "$root" "$_DIRECT_APP" "$_DIRECT_FLAVOR" "$dep" >> "$recorded"
        done
    fi
    cloudify_needs_check "${cmd:-$word}" "$_DIRECT_APP" "$_DIRECT_FLAVOR" "$dep" "" "$recorded" "$steps"
    rm -f "$steps" "$recorded"
}

# cloudify_needs_simple_check <word> - the needs check of a command that has no
# package: `shell` and a remote `exec`, which need the remote sudo password
# like a remote dispatch. Skipped inside a run already checked.
cloudify_needs_simple_check() {
    [[ -z "${CLOUDIFY_NEEDS_CHECKED:-}" ]] || return 0
    local word="$1" steps recorded
    steps=$(_cloudify_needs_tmp steps) || die "needs: cannot create a temporary file."
    recorded=$(_cloudify_needs_tmp rec) || { rm -f "$steps"; die "needs: cannot create a temporary file."; }
    printf '%s\x1f\x1f%s\n' "$word" remote >> "$steps"
    cloudify_needs_check "$word" "$_DIRECT_APP" "$_DIRECT_FLAVOR" "" "" "$recorded" "$steps"
    rm -f "$steps" "$recorded"
}
