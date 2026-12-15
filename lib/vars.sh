#!/usr/bin/env bash
# lib/vars.sh — six-source var helpers (ADR-007 + ADR-011 + ADR-024)
#
# One read/write helper per var source. The collector (lib/context.sh:
# cloudify_context_build, reached through lib/remote.sh:_cloudify_dispatch_vars)
# is a thin precedence walker over these helpers. Target precedence (weakest ->
# strongest), extended by the state model v2 application inputs:
#   recipe default (the recipe's own on-host shell fallback, never exported
#   by cloudify - a declared-but-unsupplied name stays absent from the context)
#   < global < package < application < deployment < caller env
# `application` covers an application default (apps/<app>/<flavor>/defaults.yaml)
# and the mapped application input; its own value resolves as
# application default < deployment value for the input name < caller env for the
# input name. See runbooks/README.md.
#
# Readers export resolved values into the CURRENT shell (their exports are the
# value channel) and must be invoked with a redirect, never `$(...)` (I1).
# A reader called with a claim ledger set (_CLOUDIFY_VARS_LEDGER) is
# non-clobbering: the first source to claim a name wins, so the walker order
# alone decides precedence.
set -Eeuo pipefail

[[ -n "${_CLOUDIFY_VARS_LOADED:-}" ]] && return 0
_CLOUDIFY_VARS_LOADED=1

# Framework-owned names a file store must never set (L5): a rogue
# `DEBUG: true`, `CLOUDIFY_REMOTE_USER: evil` or `CLOUDIFY_FORCE: true` would
# retarget execution or flip the control channel (dispatch flags, target id).
_CLOUDIFY_VARS_RESERVED=(
    CLOUDIFY_REMOTE_USER
    CLOUDIFY_REMOTE_PWD
    DEBUG
    CLOUDIFY_BOOTSTRAP_URL
    CLOUDIFY_UPDATE_DELAY
    CLOUDIFY_GIT_REF
    CLOUDIFY_FORCE
    CLOUDIFY_NO_VERIFY
    CLOUDIFY_DEPLOYMENT
    CLOUDIFY_NODE
    CLOUDIFY_INSTANCE
    CLOUDIFY_APP_MAP
    CLOUDIFY_APP_SECRET_INPUTS
)

_cloudify_vars_reserved() {
    local name="$1" r
    for r in "${_CLOUDIFY_VARS_RESERVED[@]}"; do
        [[ "$name" == "$r" ]] && return 0
    done
    return 1
}

# Claim a name in the walker ledger. Returns 1 when a stronger source already
# claimed it. With no ledger set, always returns 0 (direct-call mode).
_cloudify_vars_claim() {
    local name="$1"
    [[ -n "${_CLOUDIFY_VARS_LEDGER:-}" ]] || return 0
    if grep -qx "$name" "$_CLOUDIFY_VARS_LEDGER" 2>/dev/null; then
        return 1
    fi
    echo "$name" >> "$_CLOUDIFY_VARS_LEDGER"
    return 0
}

# Record the single-pass provenance of a claimed name: which reader supplied it,
# the store's raw `@<backend>:<locator>` text when the value is a reference, and
# the raw source form the registry record and the run snapshot must contain.
# The raw form is the reason no consumer reopens a source.
#
# Fields are separated by 0x1f, never a tab: `read` collapses runs of IFS
# *whitespace*, so a tab-separated record silently shifts every field after an
# empty one. 0x1f is not whitespace, so an empty field keeps its place.
#
# The raw form is carried as `t:<text>` or `b:<base64>`, chosen by
# _cloudify_vars_raw_encode. The prefix makes the choice explicit, so a raw text
# that itself looks encoded is never mistaken for the transport.
#
# No-op unless a caller set _CLOUDIFY_VARS_SOURCES, so every existing call path
# behaves identically. One `printf >>` per claimed name: no subprocess unless
# base64 is genuinely needed, and no store is ever read a second time.
_cloudify_vars_sources_record() {
    [[ -n "${_CLOUDIFY_VARS_SOURCES:-}" ]] || return 0
    printf '%s\x1f%s\x1f%s\x1f%s\n' "$1" "$2" "${3:-}" \
        "$(_cloudify_vars_raw_encode "${4:-}")" >> "$_CLOUDIFY_VARS_SOURCES"
}

# _cloudify_vars_raw_encode <text> - transport form of a raw source value.
# Verbatim when it is a single line holding no field separator; base64 otherwise,
# so the record always stays one line and never splits a field.
_cloudify_vars_raw_encode() {
    local raw="${1:-}"
    if [[ "$raw" == *$'\n'* || "$raw" == *$'\t'* || "$raw" == *$'\x1f'* ]]; then
        printf 'b:%s' "$(printf '%s' "$raw" | base64 -w0)"
    else
        printf 't:%s' "$raw"
    fi
}

# _cloudify_vars_raw_decode <transport form> - the raw source value again.
# A `b:` body that does not decode is an error, not something to echo back: the
# transport marker is unambiguous, so an undecodable body means corruption, and
# passing the base64 text on would write it into the record. Prints the text
# unchanged only when the form carries no marker at all.
_cloudify_vars_raw_decode() {
    local enc="${1:-}"
    case "$enc" in
        b:*) printf '%s' "${enc#b:}" | base64 -d 2>/dev/null ;;
        t:*) printf '%s' "${enc#t:}" ;;
        *) printf '%s' "$enc" ;;
    esac
}

_cloudify_vars_trim() {
    local s="$1"
    s="${s#"${s%%[![:space:]]*}"}"
    s="${s%"${s##*[![:space:]]}"}"
    printf '%s' "$s"
}

# --- identity components (schemas/v1/identity.md) ---

# _cloudify_identity_valid_component <value> - the frozen machine-owned
# identity component rule: non-empty, no '/', no control character, not '.' or
# '..', no leading/trailing whitespace, no leading '-', at most 255 bytes.
# Pure predicate (never dies) so a caller can choose its own message.
function _cloudify_identity_valid_component() {
    local v="${1:-}" LC_ALL=C
    [[ -n "$v" ]] || return 1
    (( ${#v} <= 255 )) || return 1
    [[ "$v" != */* ]] || return 1
    [[ "$v" != "." && "$v" != ".." ]] || return 1
    [[ "$v" != -* ]] || return 1
    [[ "$v" != [[:space:]]* && "$v" != *[[:space:]] ]] || return 1
    [[ "$v" != *[[:cntrl:]]* ]] || return 1
    return 0
}

# _cloudify_identity_check_component <label> <value> - die, naming the component.
function _cloudify_identity_check_component() {
    _cloudify_identity_valid_component "${2:-}" ||
        die "Invalid ${1:-component} '${2:-}' (non-empty, no '/', no control character, not '.' or '..', no leading/trailing whitespace, no leading '-', at most 255 bytes)."
}

# _cloudify_identity_valid_name <value> - a shell/variable name (the runbook step
# ID tightening and the application input / mapped package variable shape).
function _cloudify_identity_valid_name() {
    [[ "${1:-}" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]]
}

function _cloudify_identity_check_instance() {
    _cloudify_identity_valid_instance "${2:-}" ||
        die "Invalid ${1:-instance key} '${2:-}' (space-free result-line charset [A-Za-z0-9._+~:-])."
}

function _cloudify_identity_check_name() {
    _cloudify_identity_valid_name "${2:-}" ||
        die "Invalid ${1:-name} '${2:-}' (expected a letter or '_' followed by letters, digits or '_')."
}

# _cloudify_identity_valid_instance <value> - the space-free result-line
# charset (schemas/v1/identity.md): safe on a result line and in a path.
function _cloudify_identity_valid_instance() {
    [[ "${1:-}" =~ ^[A-Za-z0-9._+~:-]+$ ]]
}

# _cloudify_identity_valid_step_id <value> - the frozen stable runbook step ID
# shape: a leading alphanumeric followed by alphanumerics, '.', '_' or '-'.
function _cloudify_identity_valid_step_id() {
    [[ "${1:-}" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]
}

function _cloudify_identity_check_step_id() {
    if _cloudify_identity_valid_step_id "${2:-}" && _cloudify_identity_valid_component "${2:-}"; then
        return 0
    fi
    die "Invalid ${1:-step id} '${2:-}' (expected a leading alphanumeric followed by alphanumerics, '.', '_' or '-', and no path separator or control character)."
}

# The refusal for an `@<x>:` value other than the `@base64:` encoding: the
# `@backend:` lookup is gone (Secret capture to securevault, ADR-047).
_cloudify_vars_ref_refusal() {
    printf "Var %s: '@%s:' values are no longer read - set %s in the environment, or let Cloudify read it from the vault (securevault through secretspec). Only '@base64:' (an encoding) and the '@@' escape remain." \
        "$1" "$2" "$1"
}

# Resolve a raw value to its literal form (R4).
#   plain         -> identity
#   @@foo         -> @foo (escape a literal leading @)
#   @base64:text  -> the decoded text (an encoding for multi-line values)
# Prints the resolved value; returns non-zero on a malformed value, invalid
# base64 or any other `@x:` form. Callers must die on non-zero (never forward
# empty).
_cloudify_resolve_var_value() {
    local name="$1" raw="$2" ref out
    if [[ "$raw" == @@* ]]; then
        printf '%s' "${raw#@}"
        return 0
    fi
    if [[ "$raw" != @* ]]; then
        printf '%s' "$raw"
        return 0
    fi
    ref="${raw#@}"
    if [[ "$ref" != *:* || "$ref" == :* || "$ref" == *: ]]; then
        log_error "Var $name: malformed value (expected @base64:<text>, or @@ for a literal leading '@')."
        return 1
    fi
    if [[ "${ref%%:*}" != base64 ]]; then
        log_error "$(_cloudify_vars_ref_refusal "$name" "${ref%%:*}")"
        return 1
    fi
    out=$(printf '%s' "${ref#*:}" | base64 -d 2>/dev/null) || {
        log_error "Var $name: invalid @base64: text."
        return 1
    }
    printf '%s' "$out"
}

# Export one value from a file store, honouring the ledger and the reserved guard.
# _cloudify_vars_emit <name> <raw> [no-clobber] [print] [source]
# `source` is the calling reader's label (deployment|package|global|...). It is
# recorded at this, the single export decision, so a caller never has to
# re-derive it by reading the store again. Absent, it is `recipe`: the verify
# path (lib/package-api.sh) passes no label and behaves exactly as before.
_cloudify_vars_emit() {
    local name="$1" raw="$2" mode="${3:-}" print="${4:-}" source="${5:-recipe}"
    if _cloudify_vars_reserved "$name"; then
        log_warn "Var $name is framework-owned — ignored from file store."
        return 0
    fi
    _cloudify_vars_claim "$name" || return 0
    [[ -n "$print" ]] && echo "$name"
    # Non-clobbering only matters in walker mode (ledger set): the caller env is
    # the strongest source and file reads must not overwrite it. With the ledger
    # set, a claimed name that is already set can only have come from the caller
    # env (every file export claims first), so that is the providing source.
    if [[ -n "${_CLOUDIFY_VARS_LEDGER:-}" && "$mode" == "no-clobber" && -n "${!name:-}" ]]; then
        _cloudify_vars_sources_record "$name" environment "" "${!name:-}"
        return 0
    fi
    local value ref="" _ref
    if ! value=$(_cloudify_resolve_var_value "$name" "$raw"); then
        die "Var $name: cannot resolve value — refusing to forward an empty value."
    fi
    export "$name"="$value"
    # Reference text only, same shape _cloudify_resolve_var_value accepts: it
    # decodes `@base64:...` to plaintext, so the exported literal alone cannot
    # reveal the form. The RAW text is recorded separately, and for a literal
    # value that raw text is the plaintext itself; see _cloudify_vars_raw_encode
    # and the context file's own note on why that is deliberate.
    if [[ "$raw" == @* && "$raw" != @@* ]]; then
        _ref="${raw#@}"
        [[ "$_ref" == *:* && "$_ref" != :* && "$_ref" != *: ]] && ref="$raw"
    fi
    _cloudify_vars_sources_record "$name" "$source" "$ref" "$raw"
}

# Parse a flat `KEY: value` file and export each value.
# _cloudify_load_yaml_vars <file> [no-clobber] [print] [source]
# - no ledger: unconditional export (verify path, package-api.sh).
# - ledger set + no-clobber: first source to claim a name wins (walker).
# - `source` is threaded through to _cloudify_vars_emit's provenance label.
function _cloudify_load_yaml_vars() {
    local file="$1"
    local mode="${2:-}"
    local print="${3:-}"
    local source="${4:-}"
    [[ -f "$file" ]] || return 0

    while IFS= read -r line; do
        [[ "$line" =~ ^[[:space:]]*# ]] && continue
        [[ "$line" =~ ^[[:space:]]*$ ]] && continue

        local key="${line%%:*}"
        local value="${line#*:}"
        key="${key## }"; key="${key%% }"
        [[ "$key" =~ ^[A-Z_][A-Z0-9_]*$ ]] || continue

        value="${value## }"; value="${value%% }"
        value="${value#\"}"; value="${value%\"}"
        value="${value#\'}"; value="${value%\'}"

        _cloudify_vars_emit "$key" "$value" "$mode" "$print" "$source"
    done < "$file"
}

# --- path helpers ---

cloudify_vars_config_dir() {
    echo "${CLOUDIFY_CREDENTIALS_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/cloudify}"
}

cloudify_vars_global_file() {
    echo "$(cloudify_vars_config_dir)/remote-vars.yaml"
}

cloudify_vars_pkg_file() {
    echo "$(cloudify_vars_config_dir)/pkgs/$1.yaml"
}

# cloudify_vars_app_file <application> <flavor> - the application defaults file
# (PRD.md "Defaults and desired inputs"). Keyed by application input name.
cloudify_vars_app_file() {
    echo "$(cloudify_vars_config_dir)/apps/$1/$2/defaults.yaml"
}

# --- file writes (0700 dir / 0600 file, I10) ---

_cloudify_vars_chmod() {
    local file="$1"
    chmod 700 "$(dirname "$file")" 2>/dev/null || true
    chmod 600 "$file" 2>/dev/null || true
}

# _cloudify_vars_file_set <file> <key> <value> [strict]
# strict=1 enforces uppercase keys (global/pkg readers are uppercase-only).
# A multi-line value cannot live on one `KEY: value` line, so it is stored as
# a `@base64:` reference the flat reader + resolver round-trip (R6/L4).
# A value starting with `@` must be a valid reference or the `@@` escape (R1b-7).
_cloudify_vars_file_set() {
    local file="$1" key="$2" value="$3" strict="${4:-}" _ref
    [[ -n "$key" ]] || die "Usage: cloudify vars set <key> <value>"
    if [[ -n "$strict" ]]; then
        [[ "$key" =~ ^[A-Z_][A-Z0-9_]*$ ]] || die "Invalid var name: $key (use UPPERCASE_WITH_UNDERSCORES)"
    else
        [[ "$key" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || die "Invalid var name: $key"
    fi
    if [[ "$value" == @* && "$value" != @@* ]]; then
        _ref="${value#@}"
        if [[ "$_ref" != *:* || "$_ref" == :* || "$_ref" == *: ]]; then
            die "Var $key: value starts with '@' — use '@@' for a literal leading '@' or '@base64:<text>' for an encoded value."
        fi
        [[ "${_ref%%:*}" == base64 ]] || die "$(_cloudify_vars_ref_refusal "$key" "${_ref%%:*}")"
    fi
    if [[ "$value" == *$'\n'* ]]; then
        value="@base64:$(printf '%s' "$value" | base64 -w0)"
    fi
    mkdir -p "$(dirname "$file")"
    local tmp
    tmp=$(mktemp)
    grep -v "^${key}:" "$file" > "$tmp" 2>/dev/null || true
    printf '%s: %s\n' "$key" "$value" >> "$tmp"
    mv "$tmp" "$file"
    _cloudify_vars_chmod "$file"
}

# --- global source ---

cloudify_vars_global_read() {
    local file="${1:-$(cloudify_vars_global_file)}"
    local print=""
    [[ -z "${_CLOUDIFY_VARS_LEDGER:-}" ]] && print=1
    _cloudify_load_yaml_vars "$file" no-clobber "$print" global
}

cloudify_vars_global_write() {
    _cloudify_vars_file_set "$(cloudify_vars_global_file)" "$1" "$2" 1
}

# --- package source ---

# cloudify_vars_decl_file <pkg> - the path of a package's declaration file,
# pkg/<pkg>/.remote-vars.yaml. Prints nothing (rc 0) when the package declares
# nothing. A leftover flat .remote-vars (the retired one-line format) dies with
# the conversion hint, never a silent skip: callers run it as
# `decl=$(cloudify_vars_decl_file "$pkg") || exit 1`.
function cloudify_vars_decl_file() {
    local pkg="${1:-}" dir
    cloudify_package_exists "$pkg" || return 0
    dir="$CLOUDIFY_PKGS_REGISTRY_DIR/$pkg"
    [[ -f "$dir/.remote-vars" ]] \
        && die "vars: $dir/.remote-vars uses the retired flat format; convert it to .remote-vars.yaml (see README.md, \".remote-vars.yaml\")."
    [[ -f "$dir/.remote-vars.yaml" ]] && printf '%s\n' "$dir/.remote-vars.yaml"
    return 0
}

# _cloudify_vars_yq_check - mikefarah yq v4 must be on PATH to read package
# declarations (Secret capture to securevault, ADR-047). The controller and every
# target host need it: `cloudify init` installs it on hosts. Checked once per
# shell, like ivps's dependency check.
_cloudify_vars_yq_check() {
    [[ -n "${_CLOUDIFY_VARS_YQ_OK:-}" ]] && return 0
    case "$(yq --version 2>&1)" in
        *mikefarah*" v4."*) _CLOUDIFY_VARS_YQ_OK=1; return 0 ;;
    esac
    die "Missing dependency: mikefarah yq v4 (https://github.com/mikefarah/yq), to read package declarations (.remote-vars.yaml). Install it: cloudify init (it installs yq before reading any declaration)"
}

# The yaml declaration schema, one program so every reader agrees. Input: the
# file as JSON. Output: one record per entry, fields joined by \x1f:
#   NAME, kind (required|defaulted|optional), mirror, secret (true|false),
#   why, needed_for (comma-separated command words).
# Entry fields: required (bool), default (text, a display mirror - never a
# value), secret (bool), why (text), needed_for (list of install, configure,
# uninstall, verify; secrets only; default install,configure). Anything else is
# an error naming the field, never a silent skip.
# shellcheck disable=SC2016 # a jq program: its \(...) and $names are jq's, never the shell's
_CLOUDIFY_VARS_DECL_JQ='
def fail($m): error("\($m)");
(. // {})
| if type != "object" then fail("the file must be a map of NAME: {fields}") else . end
| to_entries[]
| .key as $k
| (.value // {}) as $v
| if ($k | test("^[A-Z_][A-Z0-9_]*$") | not) then fail("invalid variable name \($k | tojson)") else . end
| if ($v | type) != "object" then fail("\($k): fields must be a map") else . end
| ([$v | keys[] | select(IN("required","default","secret","why","needed_for") | not)]) as $bad
| if ($bad | length) > 0 then fail("\($k): unknown field(s) \($bad | join(", "))") else . end
| if ($v | has("required")) and (($v.required | type) != "boolean") then fail("\($k): required must be true or false") else . end
| if ($v | has("secret")) and (($v.secret | type) != "boolean") then fail("\($k): secret must be true or false") else . end
| if ($v.required == true) and ($v | has("default")) then fail("\($k): required and default exclude each other") else . end
| (($v.default // "") | tostring) as $mirror
| if ($mirror | test("[\t\n\u001f]")) then fail("\($k): default must be one line") else . end
| if ($v | has("needed_for")) and ($v.secret != true) then fail("\($k): needed_for applies to secrets only") else . end
| ($v.needed_for // ["install","configure"]) as $ops
| if ($ops | type) != "array" or ($ops | length) == 0 then fail("\($k): needed_for must be a non-empty list") else . end
| ([$ops[] | select(IN("install","configure","uninstall","verify") | not)]) as $badop
| if ($badop | length) > 0 then fail("\($k): needed_for accepts install, configure, uninstall, verify - not \($badop | map(tostring) | join(", "))") else . end
| (($v.why // "") | tostring) as $why
| if ($why | test("[\t\n\u001f]")) then fail("\($k): why must be one line") else . end
| [$k,
   (if $v.required == true then "required" elif $mirror != "" then "defaulted" else "optional" end),
   $mirror,
   (if $v.secret == true then "true" else "false" end),
   $why,
   ($ops | join(","))]
| join("\u001f")'

# _cloudify_vars_yaml_rows <file> - the schema records of one yaml declaration
# file (see _CLOUDIFY_VARS_DECL_JQ). A malformed file dies naming the file and
# the fault; it never prints a partial or empty list.
_cloudify_vars_yaml_rows() {
    local file="${1:-}" json rows err
    _cloudify_vars_yq_check
    json=$(yq -o=json '.' "$file" 2>&1) || die "vars: $file is not valid YAML: ${json%%$'\n'*}"
    rows=$(printf '%s' "$json" | jq -r "$_CLOUDIFY_VARS_DECL_JQ" 2>&1) || {
        err="${rows##*error (at <stdin>:*): }"
        die "vars: $file: ${err%%$'\n'*}"
    }
    [[ -n "$rows" ]] && printf '%s\n' "$rows"
    return 0
}

# _cloudify_vars_yaml_decl <file> - the yaml rows as `name<TAB>kind<TAB>mirror`,
# the same three fields the flat shapes produce.
_cloudify_vars_yaml_decl() {
    local file="${1:-}" rows name kind mirror _rest
    rows=$(_cloudify_vars_yaml_rows "$file") || exit 1
    [[ -n "$rows" ]] || return 0
    while IFS=$'\x1f' read -r name kind mirror _rest; do
        printf '%s\t%s\t%s\n' "$name" "$kind" "$mirror"
    done <<< "$rows"
}

# cloudify_vars_secret_decls <pkg> - the package's explicitly declared secrets,
# declaration order, one `NAME\x1fkind\x1fwhy\x1fneeded_for` line each
# (needed_for comma-separated, defaulted to install,configure).
function cloudify_vars_secret_decls() {
    local pkg="${1:-}" decl rows name kind mirror secret why ops
    decl=$(cloudify_vars_decl_file "$pkg") || exit 1
    [[ -n "$decl" ]] || return 0
    rows=$(_cloudify_vars_yaml_rows "$decl") || exit 1
    [[ -n "$rows" ]] || return 0
    while IFS=$'\x1f' read -r name kind mirror secret why ops; do
        [[ "$secret" == true ]] || continue
        printf '%s\x1f%s\x1f%s\x1f%s\n' "$name" "$kind" "$why" "$ops"
    done <<< "$rows"
    return 0
}

# cloudify_vars_declared_names <pkg> - the declared names of a package's
# declaration file, declaration order, one `name<TAB>kind<TAB>mirror` line each.
# The ONE declaration enumerator: every consumer that needs names or kinds reads
# this, and only cloudify_vars_pkg_read (below) claims and proves provenance.
function cloudify_vars_declared_names() {
    local pkg="${1:-}" decl
    decl=$(cloudify_vars_decl_file "$pkg") || exit 1
    [[ -n "$decl" ]] || return 0
    _cloudify_vars_yaml_decl "$decl"
}

# Explicit markers only; without a package, scan declaration files once for display.
_cloudify_vars_secret_names() {
    local pkg="${1:-}" decl dir rows name _k _m secret _rest
    [[ -n "${CLOUDIFY_PKGS_REGISTRY_DIR:-}" ]] || return 0
    local -a declarations=()
    if [[ -n "$pkg" ]]; then
        decl=$(cloudify_vars_decl_file "$pkg") || exit 1
        declarations=("$decl")
    else
        for dir in "$CLOUDIFY_PKGS_REGISTRY_DIR"/*/; do
            decl=$(cloudify_vars_decl_file "$(basename "$dir")") || exit 1
            declarations+=("$decl")
        done
    fi
    for decl in "${declarations[@]}"; do
        [[ -f "$decl" ]] || continue
        rows=$(_cloudify_vars_yaml_rows "$decl") || exit 1
        [[ -n "$rows" ]] || continue
        while IFS=$'\x1f' read -r name _k _m secret _rest; do
            [[ "$secret" == true ]] && printf '%s\n' "$name"
        done <<< "$rows"
    done
    return 0
}

# A caller listing several names passes its already-read marker list, even empty.
_cloudify_vars_is_secret() {
    local name="${1:-}" markers
    [[ -n "$name" ]] || return 1
    _cloudify_vars_is_secret_name "$name" && return 0
    if (( $# >= 2 )); then
        markers="$2"
    else
        markers=$(_cloudify_vars_display_secret_names) || die "vars: cannot classify secret names."
    fi
    [[ $'\n'"$markers"$'\n' == *$'\n'"$name"$'\n'* ]]
}

# Classify connected mapping names, never values; explicit beats suffix-only.
# Each node can upgrade at most twice, so the queue is O(names + mappings).
_cloudify_vars_mapping_secrets() {
    local map="${1:-}" explicit="${2:-}" pair left right name neighbor rank head=0
    local -a pairs=() queue=()
    local -A adjacent=() levels=()
    IFS=',' read -ra pairs <<< "$map" || true
    for pair in ${pairs[@]+"${pairs[@]}"}; do
        pair="$(_cloudify_vars_trim "$pair")"
        [[ -n "$pair" && "$pair" == *=* ]] || continue
        left="${pair%%=*}"; right="${pair#*=}"
        _cloudify_identity_check_name "mapped package variable" "$left"
        _cloudify_identity_check_name "mapped application input" "$right"
        adjacent[$left]="${adjacent[$left]:-}$right"$'\n'
        adjacent[$right]="${adjacent[$right]:-}$left"$'\n'
    done
    while IFS= read -r name; do
        [[ -n "$name" ]] || continue
        _cloudify_identity_check_name "secret variable" "$name"
        [[ "${levels[$name]:-0}" == 2 ]] && continue
        levels[$name]=2
        queue+=("$name")
    done <<< "$explicit"
    for name in "${!adjacent[@]}"; do
        if _cloudify_vars_is_secret_name "$name" && [[ -z "${levels[$name]:-}" ]]; then
            levels[$name]=1
            queue+=("$name")
        fi
    done
    while (( head < ${#queue[@]} )); do
        name="${queue[head]}"; head=$((head + 1))
        rank="${levels[$name]}"
        while IFS= read -r neighbor; do
            [[ -n "$neighbor" ]] || continue
            (( ${levels[$neighbor]:-0} >= rank )) && continue
            levels[$neighbor]="$rank"
            queue+=("$neighbor")
        done <<< "${adjacent[$name]:-}"
    done
    for name in "${!levels[@]}"; do
        if [[ "${levels[$name]}" == 2 ]]; then rank=explicit; else rank=heuristic; fi
        printf '%s\x1f%s\n' "$name" "$rank"
    done
}

# Display uses declaration markers plus any active runbook's names-only metadata.
_cloudify_vars_display_secret_names() {
    local explicit rows name
    local -a marked_inputs=()
    explicit=$(_cloudify_vars_secret_names "${1:-}")
    IFS=',' read -ra marked_inputs <<< "${CLOUDIFY_APP_SECRET_INPUTS:-}" || true
    for name in ${marked_inputs[@]+"${marked_inputs[@]}"}; do
        [[ -n "$name" ]] && explicit+=$'\n'"$name"
    done
    rows=$(_cloudify_vars_mapping_secrets "${CLOUDIFY_APP_MAP:-}" "$explicit") || return 1
    while IFS=$'\x1f' read -r name _; do
        [[ -n "$name" ]] && printf '%s\n' "$name"
    done <<< "$rows"
    return 0
}

# cloudify_vars_pkg_read <pkg> [yaml-file]
# Declared names come from pkg/<pkg>/.remote-vars.yaml (values from caller env);
# values come from the per-package yaml. Declared names are recorded for the
# walker's deferred warn (L12) via _CLOUDIFY_VARS_DECLARED. This is the only
# declaration reader that claims a name or records provenance.
cloudify_vars_pkg_read() {
    local pkg="$1"
    [[ -n "$pkg" ]] || return 0
    local print=""
    [[ -z "${_CLOUDIFY_VARS_LEDGER:-}" ]] && print=1

    local decl
    decl=$(cloudify_vars_decl_file "$pkg") || exit 1
    if [[ -n "$decl" ]]; then
        local name kind declared
        # Read first: a malformed declaration must stop here, which a process
        # substitution would swallow.
        declared=$(cloudify_vars_declared_names "$pkg") || exit 1
        while IFS=$'\t' read -r name kind _; do
            [[ -n "$name" ]] || continue
            if [[ -n "${_CLOUDIFY_VARS_DECLARED:-}" ]]; then
                printf '%s\t%s\t%s\n' "$name" "$pkg" "$kind" >> "$_CLOUDIFY_VARS_DECLARED"
            fi
            if [[ -n "${!name:-}" ]]; then
                _cloudify_vars_claim "$name" || continue
                [[ -n "$print" ]] && echo "$name"
                export "$name"="${!name}"
                # With a claim ledger set, this branch is reachable only while
                # the name is unclaimed and already set, i.e. from the caller
                # env (nothing else can set a name without claiming it first),
                # so env is the providing source. No-op unless a context build
                # is recording.
                _cloudify_vars_sources_record "$name" environment "" "${!name:-}"
            fi
        done <<< "$declared"
    fi

    _cloudify_load_yaml_vars "${2:-$(cloudify_vars_pkg_file "$pkg")}" no-clobber "$print" package
}

cloudify_vars_pkg_write() {
    local pkg="$1"
    [[ -n "$pkg" ]] || die "Usage: cloudify vars set <key> <value> --pkg <name>"
    _cloudify_vars_file_set "$(cloudify_vars_pkg_file "$pkg")" "$2" "$3" 1
}

# --- deployment source ---

# cloudify_vars_deployment_read [<id>]
# Read the ONE desired-inputs store this process resolves from: the nested
# values.yaml of the active application reference
# (lib/deployments.sh:_cloudify_deployment_config). One file means one label and
# one value, so the payload and the registry record cannot disagree (Phase 2
# one-resolution rule). Without an application reference there is no deployment
# source at all. Nothing is deleted.
cloudify_vars_deployment_read() {
    local id="${1:-${CLOUDIFY_DEPLOYMENT:-}}"
    [[ -n "$id" ]] || return 0
    local config
    config=$(_cloudify_deployment_config) || return 0
    [[ -f "$config" ]] || return 0
    local print=""
    [[ -z "${_CLOUDIFY_VARS_LEDGER:-}" ]] && print=1

    local line key raw
    while IFS= read -r line; do
        [[ "$line" =~ ^[[:space:]]*# ]] && continue
        [[ "$line" =~ ^[[:space:]]*$ ]] && continue
        [[ "$line" == *:* ]] || continue
        key="${line%%:*}"; raw="${line#*:}"
        key="${key## }"; key="${key%% }"
        [[ "$key" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || continue
        raw=$(_cloudify_vars_trim "$raw")
        _cloudify_vars_emit "$key" "$raw" no-clobber "$print" deployment
    done < "$config"
}

cloudify_vars_deployment_write() {
    local key="$1" value="$2" id="${3:-${CLOUDIFY_DEPLOYMENT:-}}"
    [[ -n "$key" ]] || die "Usage: cloudify vars set <key> <value>"
    [[ -n "$id" ]] || die "CLOUDIFY_DEPLOYMENT is not set. Use --deployment <id>."
    _cloudify_deployment_ensure "$id"
    local file
    file=$(_cloudify_deployment_config) || return 1
    _cloudify_vars_file_set "$file" "$key" "$value"
}

cloudify_vars_deployment_delete() {
    local key="$1" id="${2:-${CLOUDIFY_DEPLOYMENT:-}}"
    [[ -n "$key" ]] || die "Usage: cloudify vars delete <key>"
    [[ -n "$id" ]] || die "CLOUDIFY_DEPLOYMENT is not set. Use --deployment <id>."
    _cloudify_deployment_require "$id"
    local file
    file=$(_cloudify_deployment_config) || return 1
    _cloudify_vars_store_delete "$file" "$key"
}

cloudify_vars_deployment_list() {
    local mode="" id
    if [[ "${1:-}" == "--json" ]]; then mode="--json"; shift; fi
    id="${1:-${CLOUDIFY_DEPLOYMENT:-}}"
    [[ -n "$id" ]] || die "CLOUDIFY_DEPLOYMENT is not set. Use --deployment <id>."
    _cloudify_deployment_require "$id"
    local file
    file=$(_cloudify_deployment_config) || return 1
    _cloudify_vars_store_list "$file" "$mode"
}

cloudify_vars_deployment_show() {
    local key="$1" id="${2:-${CLOUDIFY_DEPLOYMENT:-}}"
    [[ -n "$key" ]] || die "Usage: cloudify vars show <key>"
    [[ -n "$id" ]] || die "CLOUDIFY_DEPLOYMENT is not set. Use --deployment <id>."
    _cloudify_deployment_require "$id"
    local file
    file=$(_cloudify_deployment_config) || return 1
    _cloudify_vars_store_get "$file" "$key"
}

# --- env source (strongest; candidate names only — no ambient var enters) ---

# cloudify_vars_env_read <name...> — claim names present in the caller env.
cloudify_vars_env_read() {
    local print="" name
    [[ -z "${_CLOUDIFY_VARS_LEDGER:-}" ]] && print=1
    for name in "$@"; do
        [[ -n "$name" ]] || continue
        [[ -n "${!name:-}" ]] || continue
        _cloudify_vars_claim "$name" || continue
        [[ -n "$print" ]] && echo "$name"
        export "$name"="${!name}"
        _cloudify_vars_sources_record "$name" environment "" "${!name:-}"
    done
}

# --- generic flat-store ops + scope/arg helpers (branch 1b) ---

# Exact uppercase suffix safety net (ADR-042); markers cover other spellings.
_cloudify_vars_is_secret_name() {
    [[ "${1:-}" =~ _(PASSWORD|SECRET|TOKEN|KEY|PWD)$ ]]
}

# _cloudify_vars_store_get <file> <key> — raw stored value; missing key = empty, rc 0.
_cloudify_vars_store_get() {
    local file="$1" key="$2" line
    [[ -f "$file" ]] || return 0
    line=$(grep "^${key}:" "$file" 2>/dev/null | head -1) || true
    [[ -n "$line" ]] || return 0
    printf '%s\n' "$(printf '%s' "$line" | sed "s/^${key}: *//")"
}

# _cloudify_vars_store_list <file> [--json] [mask] — raw by default; mask=1 replaces
# secret-looking values with *** (the router passes it unless --reveal).
_cloudify_vars_store_list() {
    local file="$1" mode="${2:-}" mask="${3:-}" line k v kt markers=""
    if [[ ! -f "$file" || ! -s "$file" ]]; then
        if [[ "$mode" == "--json" ]]; then echo "{}"; else echo "(no vars)"; fi
        return 0
    fi
    if [[ -n "$mask" ]]; then
        markers=$(_cloudify_vars_display_secret_names) || die "vars: cannot classify secret names."
    fi
    if [[ "$mode" == "--json" ]]; then
        # One JSON encoder (jq). The shell only splits the flat lines and masks;
        # a key line and its value are two input lines, so a value may hold any
        # character a single store line can hold.
        jq -R -s '
            split("\n")
            | .[0:length - 1]
            | [range(0; length; 2) as $i | {key: .[$i], value: (.[$i + 1] // "")}]
            | from_entries' < <(
            while IFS= read -r line; do
                line="$(_cloudify_vars_trim "$line")"
                [[ -z "$line" || "$line" == \#* || "$line" != *:* ]] && continue
                k="$(_cloudify_vars_trim "${line%%:*}")"
                v="$(_cloudify_vars_trim "${line#*:}")"
                [[ -n "$k" ]] || continue
                [[ -n "$mask" ]] && _cloudify_vars_is_secret "$k" "$markers" && v="***"
                printf '%s\n%s\n' "$k" "$v"
            done < "$file"
        )
    elif [[ -n "$mask" ]]; then
        while IFS= read -r line; do
            if [[ "$line" == *:* && "$line" != \#* ]]; then
                kt="$(_cloudify_vars_trim "${line%%:*}")"
                if _cloudify_vars_is_secret "$kt" "$markers"; then printf '%s: ***\n' "$kt"; continue; fi
            fi
            printf '%s\n' "$line"
        done < "$file"
    else
        cat "$file"
    fi
}

_cloudify_vars_store_delete() {
    local file="$1" key="$2" tmp
    [[ -f "$file" ]] || return 0
    tmp=$(mktemp)
    grep -v "^${key}:" "$file" > "$tmp" 2>/dev/null || true
    mv "$tmp" "$file"
    chmod 600 "$file" 2>/dev/null || true
}

# _cloudify_vars_scope_file <scope> [arg] — target file for global/pkg/deployment.
_cloudify_vars_scope_file() {
    local scope="$1" arg="${2:-}" id
    case "$scope" in
        global) cloudify_vars_global_file ;;
        pkg)
            [[ -n "$arg" ]] || die "vars: --pkg needs a package name."
            cloudify_vars_pkg_file "$arg" ;;
        deployment | ambient)
            id="${arg:-${CLOUDIFY_DEPLOYMENT:-}}"
            [[ -n "$id" ]] || die "CLOUDIFY_DEPLOYMENT is not set. Use --deployment <id>."
            _cloudify_deployment_require "$id"
            _cloudify_deployment_config ;;
        *) die "vars: unknown scope '$scope'." ;;
    esac
}

# _cloudify_vars_parse_args <args...> — sets _CV_SCOPE/_CV_SCOPE_ARG,
# _CV_VALUE_MODE/_CV_VALUE_ARG, _CV_JSON, _CV_SOURCES, _CV_POS (positionals).
_cloudify_vars_parse_args() {
    _CV_SCOPE=ambient; _CV_SCOPE_ARG=""; _CV_VALUE_MODE=literal; _CV_VALUE_ARG=""
    _CV_JSON=0; _CV_SOURCES=0; _CV_REVEAL=0; _CV_RESOLVE=0; _CV_POS=()
    local stop=false scope_seen=0 value_seen=0
    while [[ $# -gt 0 ]]; do
        if $stop; then _CV_POS+=("$1"); shift; continue; fi
        case "$1" in
            --) stop=true ;;
            --global | --pkg | --deployment)
                [[ $scope_seen -eq 0 ]] || die "vars: --global, --pkg and --deployment are mutually exclusive."
                scope_seen=1; _CV_SCOPE="${1#--}"
                if [[ "$1" != --global ]]; then
                    shift
                    [[ -n "${1:-}" ]] || die "vars: $1 needs a value."
                    _CV_SCOPE_ARG="$1"
                fi ;;
            --stdin | --file)
                [[ $value_seen -eq 0 ]] || die "vars: --stdin and --file are mutually exclusive."
                value_seen=1
                if [[ "$1" == --stdin ]]; then _CV_VALUE_MODE="stdin"; else
                    shift
                    [[ -n "${1:-}" ]] || die "vars: --file needs a path."
                    _CV_VALUE_MODE="file"; _CV_VALUE_ARG="$1"
                fi ;;
            --json) _CV_JSON=1 ;;
            --sources) _CV_SOURCES=1 ;;
            --reveal) _CV_REVEAL=1 ;;
            --resolve) _CV_RESOLVE=1 ;;
            --*) die "vars: unknown flag '$1'." ;;
            *) _CV_POS+=("$1") ;;
        esac
        shift
    done
}

# _cloudify_vars_deployment_has_key <id> <key> — rc 0 when the ONE store this
# process resolves from holds the key. Never a value, never a second walk; the
# label check and the value read therefore see the same file. rc 1 when no
# application reference is active.
function _cloudify_vars_deployment_has_key() {
    local id="${1:-}" key="${2:-}" file
    [[ -n "$id" && -n "$key" ]] || return 1
    file=$(_cloudify_deployment_config) || return 1
    grep -q "^${key}:" "$file" 2>/dev/null
}

# _cloudify_vars_source_label <name> <pkg> — THE first-providing source label,
# read-only and non-mutating. Single implementation: the walker-order spelling
# below and lib/context.sh:cloudify_context_source_of both delegate here, so
# runbook preflight and dispatch cannot select different sources.
_cloudify_vars_source_label() {
    local name="${1:-}" pkg="${2:-}"
    [[ -n "${!name:-}" ]] && { echo environment; return 0; }
    if [[ -n "${CLOUDIFY_DEPLOYMENT:-}" ]] && _cloudify_vars_deployment_has_key "$CLOUDIFY_DEPLOYMENT" "$name"; then
        echo deployment; return 0
    fi
    # Application ranks: the mapped application input (its own value resolved as
    # application default < deployment value for the input name < caller env for
    # the input name) sits above package and global, below the deployment value
    # for the package variable itself (checked above) and its caller env (first).
    local _app_input
    _app_input=$(_cloudify_vars_app_input_for "$name")
    if [[ -n "$_app_input" ]] && _cloudify_vars_app_input_has_value "$_app_input"; then
        echo application; return 0
    fi
    if [[ -n "${CLOUDIFY_APPLICATION:-}" && -n "${CLOUDIFY_FLAVOR:-}" ]] \
        && grep -q "^${name}:" "$(cloudify_vars_app_file "$CLOUDIFY_APPLICATION" "$CLOUDIFY_FLAVOR")" 2>/dev/null; then
        echo application; return 0
    fi
    grep -q "^${name}:" "$(cloudify_vars_pkg_file "$pkg")" 2>/dev/null && { echo package; return 0; }
    grep -q "^${name}:" "$(cloudify_vars_global_file)" 2>/dev/null && { echo global; return 0; }
    echo recipe
}

# _cloudify_vars_app_input_for <package-variable> - print the application input
# that the (names-only) CLOUDIFY_APP_MAP maps this package variable onto, else
# nothing. The map carries no value.
function _cloudify_vars_app_input_for() {
    local name="${1:-}" map="${CLOUDIFY_APP_MAP:-}" pair
    [[ -n "$name" && -n "$map" ]] || return 0
    local IFS=','
    for pair in $map; do
        pair="$(_cloudify_vars_trim "$pair")"
        [[ -n "$pair" && "$pair" == *=* ]] || continue
        [[ "${pair%%=*}" == "$name" ]] && { printf '%s\n' "${pair#*=}"; return 0; }
    done
    return 0
}

# _cloudify_vars_app_input_has_value <input> - a pure check: is there any value
# for this application input (caller env, then the deployment store, then the
# application defaults file)? Never prints the value.
function _cloudify_vars_app_input_has_value() {
    local input="${1:-}"
    [[ -n "$input" ]] || return 1
    [[ -n "${!input:-}" ]] && return 0
    if [[ -n "${CLOUDIFY_DEPLOYMENT:-}" ]] \
        && _cloudify_vars_deployment_has_key "$CLOUDIFY_DEPLOYMENT" "$input"; then
        return 0
    fi
    if [[ -n "${CLOUDIFY_APPLICATION:-}" && -n "${CLOUDIFY_FLAVOR:-}" ]] \
        && grep -q "^${input}:" "$(cloudify_vars_app_file "$CLOUDIFY_APPLICATION" "$CLOUDIFY_FLAVOR")" 2>/dev/null; then
        return 0
    fi
    return 1
}

# _cloudify_vars_source_of <name> <pkg> — walker-order source, read-only, no
# export. Keeps the display spelling (`env`, `recipe-default`) that runbook
# preflight and `cloudify vars declared --sources` pin; only the label
# computation is shared.
_cloudify_vars_source_of() {
    local label
    label=$(_cloudify_vars_source_label "${1:-}" "${2:-}")
    case "$label" in
        environment) echo env ;;
        recipe) echo recipe-default ;;
        *) echo "$label" ;;
    esac
}

# cloudify_vars_declared <pkg> [--sources] — the declaration mirror, three kinds.
cloudify_vars_declared() {
    local pkg="$1" sources="" reveal="" name kind mirror src shown markers secret
    [[ "${2:-}" == "1" || "${2:-}" == "--sources" ]] && sources=1
    [[ "${3:-}" == "1" || "${3:-}" == "--reveal" ]] && reveal=1
    [[ -n "$pkg" ]] || die "Usage: cloudify vars declared <pkg> [--sources]"
    cloudify_package_exists "$pkg" || die "Unknown package '$pkg'."
    local decl
    decl=$(cloudify_vars_decl_file "$pkg") || exit 1
    if [[ -z "$decl" ]]; then echo "(no declared vars)"; return 0; fi
    markers=$(_cloudify_vars_display_secret_names "$pkg") || die "vars: cannot classify secret names."
    while IFS=$'\t' read -r name kind mirror; do
        [[ -n "$name" ]] || continue
        secret=""
        _cloudify_vars_is_secret "$name" "$markers" && secret=1
        case "$kind" in
            required) shown="$name" ;;
            optional) shown="$name=" ;;
            defaulted)
                if [[ -n "$secret" && -z "$reveal" ]]; then shown="$name=***"; else shown="$name=$mirror"; fi ;;
        esac
        if [[ -n "$sources" ]]; then
            src="$(_cloudify_vars_source_of "$name" "$pkg")"
            [[ -n "$secret" ]] && printf 'secret %s\t%s\n' "$name" "$src"
            printf '%s\t%s\n' "$shown" "$src"
        else
            [[ -n "$secret" ]] && printf 'secret %s\n' "$name"
            printf '%s\n' "$shown"
        fi
    done < <(cloudify_vars_declared_names "$pkg")
}
