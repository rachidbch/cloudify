#!/usr/bin/env bats
# Tests for lib/context.sh - one resolved dispatch context (state model v2,
# Phase 2 slice 2A). It IS the wired path: the payload, the registry writer and
# the run snapshot all read the one resolution it performs.
#
# The build and the dispatch path (`_collect`) both export into the CALLING
# shell, so tests invoke them directly in the bats shell (never inside
# `$(...)`) and assert the export survived, exactly like remote-vars.bats.

setup() {
    source tests/helpers/common.bash
    setup_test_env

    source lib/colors.sh && cloudify_setup_colors
    source lib/utils.sh
    source lib/os.sh
    source lib/pkg-config.sh
    source lib/package-api.sh
    source lib/packages.sh
    source lib/deployments.sh
    source lib/vars.sh
    source lib/remote.sh
    source lib/registry.sh
    source lib/context.sh

    unset _CLOUDIFY_VARS_LEDGER _CLOUDIFY_VARS_DECLARED
    unset SPEC A_ONLY B_ONLY DEP_ONLY PLAIN_NAME
    unset AMBIENT_UNDECLARED FIXTURE_SECRET CLOUDIFY_FORCE CLOUDIFY_CONTEXT_TARGET

    export DEP="ctx-dep"
    export CLOUDIFY_DEPLOYMENT="$DEP"
    export CLOUDIFY_APPLICATION="ctxapp" CLOUDIFY_FLAVOR="default" CLOUDIFY_DEPLOYMENT_NAME="default"
    export CLOUDIFY_CONTEXT_TARGET=$'local\t\tlocalhost'
    cloudify_init_log

    CTX="$CLOUDIFY_TMP/context.yaml"
    export CLOUDIFY_CONTEXT_FILE="$CTX"
}

teardown() {
    teardown_test_env
}

# _collect <action> [pkg...] - the surviving dispatch entry point. Prints the
# forwarded names on stdout and the warnings on stderr, exactly as the retired
# walker did. Called in the parent shell (never `$(...)`): the resolved
# literals are exported into THIS shell.
_collect() {
    local action="$1" phase=verify
    shift
    case "$action" in
        install | --install | configure | --configure | uninstall | --uninstall | u) phase=install ;;
    esac
    local names ctx_own=""
    names=$(mktemp)
    if [[ -z "${CLOUDIFY_CONTEXT_FILE:-}" ]]; then
        _cloudify_context_file_init
        ctx_own="$CLOUDIFY_CONTEXT_FILE"
    fi
    if [[ "$phase" == "install" ]]; then
        _cloudify_dispatch_vars "$names" "$action" "${CLOUDIFY_DEPLOYMENT:-}" install "$@"
    else
        _cloudify_dispatch_vars "$names" "$action" "" verify
    fi
    cat "$names"
    rm -f "$names"
    if [[ -n "$ctx_own" ]]; then
        rm -f "$ctx_own"
        unset CLOUDIFY_CONTEXT_FILE
    fi
}

# --- fixtures ---------------------------------------------------------------

# declare_pkg <pkg> <names...> - bare (required) declarations, the shape the
# dispatch and the registry both enumerate.
declare_pkg() {
    local pkg="$1"
    shift
    mkdir -p "$CLOUDIFY_PKGS_REGISTRY_DIR/$pkg"
    decl_write "$pkg" "$@"
}

# recipe_for <pkg> <dep...> - an install recipe whose only content is pkg_depends.
recipe_for() {
    local pkg="$1"
    shift
    printf 'pkg_depends %s\n' "$*" > "$CLOUDIFY_PKGS_REGISTRY_DIR/$pkg/install.sh"
}

set_deployment() { _cloudify_vars_file_set "$(_cloudify_deployment_config)" "$1" "$2"; }
set_pkg() { cloudify_vars_pkg_write "$1" "$2" "$3"; }
set_global() { cloudify_vars_global_write "$1" "$2"; }

reset_stores() {
    rm -f "$CLOUDIFY_CREDENTIALS_DIR/remote-vars.yaml"
    rm -rf "$CLOUDIFY_CREDENTIALS_DIR/pkgs"
    local store
    store=$(_cloudify_deployment_config)
    mkdir -p "$(dirname "$store")"
    : > "$store"
}

# candidate_file <pkg...> - the candidate name set the build consumes.
candidate_file() {
    cloudify_context_candidate_names "$@" > "$CLOUDIFY_TMP/candidates"
    printf '%s\n' "$CLOUDIFY_TMP/candidates"
}

# --- module surface ---------------------------------------------------------

@test "module guard prevents double-sourcing lib/context.sh" {
    source lib/context.sh
    source lib/context.sh
    [ "$_CLOUDIFY_CONTEXT_LOADED" = "1" ]
    [ "$(type -t cloudify_context_build)" = "function" ]
    [ "$(type -t cloudify_context_source_of)" = "function" ]
    [ "$(type -t cloudify_context_read)" = "function" ]
    [ "$(type -t cloudify_context_candidate_names)" = "function" ]
}

@test "missing CLOUDIFY_CONTEXT_FILE is a hard error" {
    declare_pkg foo SPEC
    local cand
    cand=$(candidate_file foo)
    unset CLOUDIFY_CONTEXT_FILE
    run cloudify_context_build install "$DEP" install "$cand" foo
    [ "$status" -ne 0 ]
    [[ "$output" == *"CLOUDIFY_CONTEXT_FILE"* ]]
}

@test "context build covers declared dependencies with instance keys" {
    rubric "the dispatch context's package set is the WALKED graph (requested + declared deps), not just the argument words - the worker's off-graph rule depends on it"
    declare_pkg foo SPEC
    declare_pkg bar OTHER
    reset_stores
    printf 'pkg_depends bar\n' > "$CLOUDIFY_PKGS_REGISTRY_DIR/foo/init.sh"
    cand=$(candidate_file foo)
    export CLOUDIFY_CONTEXT_FILE="$CLOUDIFY_TMP/ctx-$BATS_TEST_NUMBER"
    : > "$CLOUDIFY_CONTEXT_FILE"
    run cloudify_context_build install "" install "$cand" foo
    [ "$status" -eq 0 ]
    grep -q '^package\.foo\.instance: default$' "$CLOUDIFY_CONTEXT_FILE"
    grep -q '^package\.bar\.instance: default$' "$CLOUDIFY_CONTEXT_FILE"
}

@test "context build prints nothing on stdout" {
    declare_pkg foo SPEC
    reset_stores
    set_deployment SPEC deployment-value
    unset SPEC
    local cand
    cand=$(candidate_file foo)
    # Invoked in the parent shell (exports survive), stdout captured to a file.
    cloudify_context_build install "$DEP" install "$cand" foo \
        > "$CLOUDIFY_TMP/build-stdout" 2> /dev/null
    [ ! -s "$CLOUDIFY_TMP/build-stdout" ]
    [ "$SPEC" = "deployment-value" ]
}

# --- the ladder -------------------------------------------------------------

@test "context build exports the expected value for every source combination" {
    rubric "one declared name (SPEC) against 9 source combinations"
    declare_pkg foo SPEC
    local cand
    cand=$(candidate_file foo)
    [ "$(wc -l < "$cand")" -eq 1 ]

    local -a cases=(env deployment package global all file_only package_global none empty_env)
    local case expected context

    # apply_case re-creates the case's stores and caller env.
    apply_case() {
        reset_stores
        unset SPEC
        case "$1" in
            env) export SPEC=env-value ;;
            deployment) set_deployment SPEC deployment-value ;;
            package) set_pkg foo SPEC package-value ;;
            global) set_global SPEC global-value ;;
            all)
                export SPEC=env-value
                set_deployment SPEC deployment-value
                set_pkg foo SPEC package-value
                set_global SPEC global-value
                ;;
            file_only)
                set_deployment SPEC deployment-value
                set_pkg foo SPEC package-value
                set_global SPEC global-value
                ;;
            package_global)
                set_pkg foo SPEC package-value
                set_global SPEC global-value
                ;;
            none) : ;;
            empty_env)
                export SPEC=""
                set_deployment SPEC deployment-value
                ;;
        esac
    }

    # expected_for is the ladder's declared winner for the case: recipe default
    # < global < package < application < deployment < environment.
    expected_for() {
        case "$1" in
            env | all) printf 'env-value\n' ;;
            deployment | file_only | empty_env) printf 'deployment-value\n' ;;
            package | package_global) printf 'package-value\n' ;;
            global) printf 'global-value\n' ;;
            none) printf '\n' ;;
        esac
    }

    for case in "${cases[@]}"; do
        subrubric "case=$case"
        apply_case "$case"
        expected="$(expected_for "$case")"
        cloudify_context_build install "$DEP" install "$cand" foo > /dev/null
        context="${SPEC:-}"
        step "expected='$expected' context='$context'"
        [ "$context" = "$expected" ]
        unset SPEC
    done
}

@test "context build records the first-providing source label" {
    declare_pkg foo SPEC
    local cand
    cand=$(candidate_file foo)

    reset_stores
    set_global SPEC global-value
    unset SPEC
    cloudify_context_build install "$DEP" install "$cand" foo > /dev/null
    [ "$(cloudify_context_read "$CTX" value.SPEC.source)" = "global" ]

    reset_stores
    set_pkg foo SPEC package-value
    unset SPEC
    cloudify_context_build install "$DEP" install "$cand" foo > /dev/null
    [ "$(cloudify_context_read "$CTX" value.SPEC.source)" = "package" ]

    reset_stores
    set_deployment SPEC deployment-value
    set_pkg foo SPEC package-value
    unset SPEC
    cloudify_context_build install "$DEP" install "$cand" foo > /dev/null
    [ "$(cloudify_context_read "$CTX" value.SPEC.source)" = "deployment" ]

    export SPEC=env-value
    cloudify_context_build install "$DEP" install "$cand" foo > /dev/null
    [ "$(cloudify_context_read "$CTX" value.SPEC.source)" = "environment" ]
}

# --- inv 5: the declaration/name gate ---------------------------------------

@test "an ambient undeclared env var is never exported nor written to the context (inv 5)" {
    declare_pkg foo SPEC
    local cand
    cand=$(candidate_file foo)
    reset_stores
    set_deployment SPEC deployment-value
    export AMBIENT_UNDECLARED=do-not-forward
    unset SPEC

    # The declaration/name gate this must preserve: the claimed name list.
    _collect install foo > "$CLOUDIFY_TMP/names" 2>/dev/null
    grep -q '^SPEC$' "$CLOUDIFY_TMP/names"
    ! grep -q 'AMBIENT_UNDECLARED' "$CLOUDIFY_TMP/names"
    unset SPEC

    cloudify_context_build install "$DEP" install "$cand" foo > /dev/null
    grep -q '^value.SPEC.source:' "$CTX"
    ! grep -q 'AMBIENT_UNDECLARED' "$CTX"
}

# --- inv 6: file-store references resolve, caller env passes through --------

@test "store references arrive decoded while the same text in the caller env arrives verbatim (inv 6)" {
    declare_pkg foo SPEC
    local cand b64="YWRtaW4tc2VjcmV0" # admin-secret
    cand=$(candidate_file foo)

    reset_stores
    set_deployment SPEC "@base64:$b64"
    unset SPEC
    cloudify_context_build install "$DEP" install "$cand" foo > /dev/null
    [ "$SPEC" = "admin-secret" ]
    [ "$(cloudify_context_read "$CTX" value.SPEC.form)" = "reference" ]
    [ "$(cloudify_context_read "$CTX" value.SPEC.reference)" = "@base64:$b64" ]
    [ "$(cloudify_context_read "$CTX" value.SPEC.secret)" = "true" ]
    run cloudify_context_read "$CTX" value.SPEC.digest
    [ "$status" -ne 0 ]

    reset_stores
    export SPEC="@base64:$b64"
    cloudify_context_build install "$DEP" install "$cand" foo > /dev/null
    [ "$SPEC" = "@base64:$b64" ]
    [ "$(cloudify_context_read "$CTX" value.SPEC.form)" = "literal" ]
    [ "$(cloudify_context_read "$CTX" value.SPEC.reference)" = "" ]
    [ "$(cloudify_context_read "$CTX" value.SPEC.source)" = "environment" ]
    [ "$(cloudify_context_read "$CTX" value.SPEC.secret)" = "false" ]
    unset SPEC
}

# --- inv 7: unresolvable reference fails, writes nothing --------------------

@test "an unresolvable reference dies and writes no context file (inv 7)" {
    declare_pkg foo SPEC
    local cand
    cand=$(candidate_file foo)
    reset_stores
    printf 'SPEC: @nosuch:locator\n' >> "$(_cloudify_deployment_config)"
    unset SPEC
    rm -f "$CTX"

    run cloudify_context_build install "$DEP" install "$cand" foo
    [ "$status" -ne 0 ]
    step "no context file written at $CTX"
    [ ! -e "$CTX" ]
}

# --- inv 8: reserved names --------------------------------------------------

@test "a reserved name coming from a file store is skipped (inv 8)" {
    declare_pkg foo CLOUDIFY_FORCE
    reset_stores
    set_pkg foo CLOUDIFY_FORCE true
    unset CLOUDIFY_FORCE
    local cand
    cand=$(candidate_file foo)

    _collect install foo > "$CLOUDIFY_TMP/names" 2> "$CLOUDIFY_TMP/warn"
    ! grep -q '^CLOUDIFY_FORCE$' "$CLOUDIFY_TMP/names"
    grep -q 'framework-owned' "$CLOUDIFY_TMP/warn"

    cloudify_context_build install "$DEP" install "$cand" foo > /dev/null
    ! grep -q 'value.CLOUDIFY_FORCE' "$CTX"
    [ "${CLOUDIFY_FORCE:-}" = "" ]
}

# --- source_of equivalence --------------------------------------------------

@test "cloudify_context_source_of agrees with _cloudify_vars_source_of" {
    declare_pkg foo SPEC
    local -a cases=(env deployment package global none)
    local case spelling mapped ctx
    map_source() {
        case "$1" in
            env) printf 'environment\n' ;;
            recipe-default) printf 'recipe\n' ;;
            *) printf '%s\n' "$1" ;;
        esac
    }
    for case in "${cases[@]}"; do
        reset_stores
        unset SPEC
        case "$case" in
            env) export SPEC=env-value ;;
            deployment) set_deployment SPEC deployment-value ;;
            package) set_pkg foo SPEC package-value ;;
            global) set_global SPEC global-value ;;
            none) : ;;
        esac
        spelling="$(_cloudify_vars_source_of SPEC foo)"
        mapped="$(map_source "$spelling")"
        ctx="$(cloudify_context_source_of SPEC foo)"
        step "case=$case vars_spelling=$spelling mapped=$mapped context=$ctx"
        [ "$mapped" = "$ctx" ]
        unset SPEC
    done
}

# --- dependency walk --------------------------------------------------------

@test "an unresolvable dependency is reported, never given an invented name" {
    declare_pkg alpha A_ONLY
    recipe_for alpha phantom-pkg
    cloudify_context_candidate_names alpha > "$CLOUDIFY_TMP/candidates" 2> "$CLOUDIFY_TMP/report"
    subrubric "only the real declaration is emitted"
    [ "$(wc -l < "$CLOUDIFY_TMP/candidates")" -eq 1 ]
    grep -q '^A_ONLY' "$CLOUDIFY_TMP/candidates"
    ! grep -q 'phantom' "$CLOUDIFY_TMP/candidates"

    subrubric "the unresolved dependency is reported at debug level"
    DEBUG=true CLOUDIFY_LOG_LEVEL=DEBUG cloudify_context_candidate_names alpha \
        > /dev/null 2> "$CLOUDIFY_TMP/report"
    grep -q 'phantom-pkg' "$CLOUDIFY_TMP/report"
}

# --- rightmost package + dependency recursion -------------------------------

@test "rightmost package wins and dependency recursion resolves through the context" {
    declare_pkg alpha SHARED A_ONLY
    declare_pkg beta SHARED B_ONLY
    declare_pkg dep SHARED DEP_ONLY
    recipe_for alpha dep
    recipe_for beta dep
    reset_stores
    set_pkg alpha SHARED from-alpha
    set_pkg alpha A_ONLY a-val
    set_pkg beta SHARED from-beta
    set_pkg beta B_ONLY b-val
    set_pkg dep SHARED from-dep
    set_pkg dep DEP_ONLY dep-val
    unset SHARED A_ONLY B_ONLY DEP_ONLY

    local cand
    cand=$(candidate_file alpha beta)
    subrubric "the shared dependency is visited once"
    [ "$(grep -c '^DEP_ONLY' "$cand")" -eq 1 ]

    cloudify_context_build install "$DEP" install "$cand" alpha beta > /dev/null
    subrubric "values"
    [ "$SHARED" = "from-beta" ]
    [ "$A_ONLY" = "a-val" ]
    [ "$B_ONLY" = "b-val" ]
    [ "$DEP_ONLY" = "dep-val" ]

    subrubric "resolved value names are exactly the four claimed names"
    local -a ctx_names
    mapfile -t ctx_names < <(sed -n 's/^value\.\([A-Z_][A-Z0-9_]*\)\.source:.*$/\1/p' "$CTX" | sort -u)
    step "context=${ctx_names[*]}"
    [ "${ctx_names[*]}" = "A_ONLY B_ONLY DEP_ONLY SHARED" ]
}

# --- secrets: raw form in the context, plaintext out of the log ------------

@test "a literal secret's raw form is carried in the context, absent from the log, and swept on cleanup" {
    declare_pkg foo FIXTURE_SECRET
    reset_stores
    set_deployment FIXTURE_SECRET "fixture-secret-value-xyz"
    unset FIXTURE_SECRET
    local cand
    cand=$(candidate_file foo)

    cloudify_context_build install "$DEP" install "$cand" foo > /dev/null
    [ "$FIXTURE_SECRET" = "fixture-secret-value-xyz" ]
    [ "$(cloudify_context_read "$CTX" value.FIXTURE_SECRET.secret)" = "true" ]
    subrubric "no digest field: the unused secret digest is gone (ADR-047)"
    run cloudify_context_read "$CTX" value.FIXTURE_SECRET.digest
    [ "$status" -ne 0 ]
    run grep -c '\.digest:' "$CTX"
    [ "$output" = "0" ]

    subrubric "the raw source form IS the plaintext and lives in the context (the record needs it)"
    [ "$(cloudify_context_read "$CTX" value.FIXTURE_SECRET.raw)" = "t:fixture-secret-value-xyz" ]

    subrubric "the log never carries the plaintext"
    ! grep -rq "fixture-secret-value-xyz" "$CLOUDIFY_TMP/logs"

    subrubric "the dispatch context does not survive cleanup, even with DEBUG"
    declare -gA _CLOUDIFY_BG_CONTEXT=()
    _CLOUDIFY_BG_CONTEXT[999]="$CTX"
    CLOUDIFY_LOG_LEVEL=DEBUG cleanup
    [ ! -e "$CTX" ]
}

@test "a malformed declaration stops the context build, naming the file" {
    rubric "secret markers are never silently dropped: a broken .remote-vars.yaml is an error"
    declare_pkg foo PLAIN_NAME
    reset_stores
    local cand
    cand=$(candidate_file foo)
    printf 'PLAIN_NAME: {secrett: true}\n' > "$CLOUDIFY_PKGS_REGISTRY_DIR/foo/.remote-vars.yaml"
    run cloudify_context_build install "$DEP" install "$cand" foo
    [ "$status" -ne 0 ]
    [[ "$output" == *".remote-vars.yaml"*"unknown field"* ]]
}

@test "an explicit secret declaration marker classifies a non-heuristic name" {
    declare_pkg foo PLAIN_NAME
    decl_mark_secret foo PLAIN_NAME
    reset_stores
    set_deployment PLAIN_NAME "plain-looking-value"
    unset PLAIN_NAME
    local cand
    cand=$(candidate_file foo)
    [ "$(grep -c '^PLAIN_NAME' "$cand")" -eq 1 ]

    cloudify_context_build install "$DEP" install "$cand" foo > /dev/null
    [ "$(cloudify_context_read "$CTX" value.PLAIN_NAME.secret)" = "true" ]
    run cloudify_context_read "$CTX" value.PLAIN_NAME.digest
    [ "$status" -ne 0 ]
}

# --- the read surface -------------------------------------------------------

@test "cloudify_context_read round-trips each field" {
    declare_pkg foo SPEC
    reset_stores
    set_deployment SPEC deployment-value
    unset SPEC
    local cand
    cand=$(candidate_file foo)

    cloudify_context_build install "$DEP" install "$cand" foo > /dev/null

    [ "$(cloudify_context_read "$CTX" context_version)" = "1" ]
    [ "$(cloudify_context_read "$CTX" action)" = "install" ]
    [ "$(cloudify_context_read "$CTX" deployment)" = "$DEP" ]
    [ "$(cloudify_context_read "$CTX" phase)" = "install" ]
    [ "$(cloudify_context_read "$CTX" target)" = "$CLOUDIFY_CONTEXT_TARGET" ]
    [ "$(cloudify_context_read "$CTX" top_kind)" = "package" ]
    [ "$(cloudify_context_read "$CTX" value.SPEC.source)" = "deployment" ]
    [ "$(cloudify_context_read "$CTX" value.SPEC.form)" = "literal" ]
    [ "$(cloudify_context_read "$CTX" value.SPEC.secret)" = "false" ]
    [ "$(cloudify_context_read "$CTX" value.SPEC.reference)" = "" ]
    run cloudify_context_read "$CTX" value.SPEC.digest
    [ "$status" -ne 0 ]

    subrubric "absent fields are non-zero, never empty success"
    run cloudify_context_read "$CTX" value.NOPE.source
    [ "$status" -ne 0 ]
    run cloudify_context_read "$CLOUDIFY_TMP/missing.yaml" action
    [ "$status" -ne 0 ]

    subrubric "mode 0600"
    [ "$(stat -c '%a' "$CTX")" = "600" ]
}

@test "verify dispatches record top_kind verified" {
    declare_pkg foo SPEC
    reset_stores
    set_deployment SPEC deployment-value
    unset SPEC
    local cand
    cand=$(candidate_file foo)

    cloudify_context_build verify "$DEP" verify "$cand" foo > /dev/null
    [ "$(cloudify_context_read "$CTX" top_kind)" = "verified" ]
    [ "$(cloudify_context_read "$CTX" action)" = "verify" ]
}

# --- single resolution: the label and the value cannot disagree -------------

@test "the recorded label and raw form follow the one resolution, never a second store read" {
    rubric "one secret name (MATRIX_SECRET) through each single source"
    declare_pkg foo MATRIX_SECRET
    local cand
    cand=$(candidate_file foo)

    # Builds, then asserts the label names the source that provably supplied the
    # exported literal and the raw form is that literal's.
    check_case() {
        local case="$1" exported="$2" label="$3"
        subrubric "case=$case"
        cloudify_context_build install "$DEP" install "$cand" foo > /dev/null
        step "exported='${MATRIX_SECRET:-}' label=$label"
        [ "${MATRIX_SECRET:-}" = "$exported" ]
        [ "$(cloudify_context_read "$CTX" value.MATRIX_SECRET.source)" = "$label" ]
        [ "$(cloudify_context_read "$CTX" value.MATRIX_SECRET.secret)" = "true" ]
        [ "$(cloudify_context_read "$CTX" value.MATRIX_SECRET.raw)" = "t:$exported" ]
    }

    subrubric "environment only"
    reset_stores
    unset MATRIX_SECRET
    export MATRIX_SECRET=env-value
    check_case env env-value environment

    subrubric "deployment only"
    reset_stores
    unset MATRIX_SECRET
    set_deployment MATRIX_SECRET deployment-value
    check_case deployment deployment-value deployment

    subrubric "package only"
    reset_stores
    unset MATRIX_SECRET
    set_pkg foo MATRIX_SECRET package-value
    check_case package package-value package

    subrubric "global only"
    reset_stores
    unset MATRIX_SECRET
    set_global MATRIX_SECRET global-value
    check_case global global-value global

    subrubric "all four present: the label and the raw form follow the same winner (env)"
    reset_stores
    unset MATRIX_SECRET
    set_deployment MATRIX_SECRET deployment-value
    set_pkg foo MATRIX_SECRET package-value
    set_global MATRIX_SECRET global-value
    export MATRIX_SECRET=env-value
    check_case all env-value environment
    ! grep -q "sha256:$(printf '%s' deployment-value | sha256sum | cut -d' ' -f1)" "$CTX"

    subrubric "recipe default: cloudify supplies no value, so it records no label"
    reset_stores
    unset MATRIX_SECRET
    decl_write foo 'MATRIX_SECRET=recipe-default'
    cloudify_context_build install "$DEP" install "$cand" foo > /dev/null
    [ -z "${MATRIX_SECRET:-}" ]
    ! grep -q '^value\.MATRIX_SECRET\.' "$CTX"
    [ "$(cloudify_context_source_of MATRIX_SECRET foo)" = "recipe" ]
    [ "$(_cloudify_vars_source_of MATRIX_SECRET foo)" = "recipe-default" ]
    unset MATRIX_SECRET
}

@test "the build cannot re-read a store to label a name (single-resolution structural guard)" {
    local ctx="$BATS_TEST_DIRNAME/../../lib/context.sh"
    local vars="$BATS_TEST_DIRNAME/../../lib/vars.sh"
    [ -f "$ctx" ]
    subrubric "the second-pass helpers are gone"
    ! grep -q '_cloudify_context_store_raw' "$ctx"
    ! grep -q 'compgen -v' "$ctx"
    ! grep -q '_ctx_env' "$ctx"
    subrubric "provenance comes from the single export decision, not from context.sh"
    grep -q '_CLOUDIFY_VARS_SOURCES' "$ctx"
    grep -q '_CLOUDIFY_VARS_SOURCES' "$vars"
    grep -q '_cloudify_vars_sources_record' "$vars"
}

@test "cloudify_context_source_of and _cloudify_vars_source_of share one label implementation" {
    declare_pkg foo SPEC
    subrubric "both spellings delegate to lib/vars.sh:_cloudify_vars_source_label"
    local ctx_src vars_src
    ctx_src="$(declare -f cloudify_context_source_of)"
    vars_src="$(declare -f _cloudify_vars_source_of)"
    [[ "$ctx_src" == *'_cloudify_vars_source_label'* ]]
    [[ "$vars_src" == *'_cloudify_vars_source_label'* ]]

    subrubric "a recipe-default name: each caller keeps the spelling it pins"
    reset_stores
    unset SPEC
    [ "$(_cloudify_vars_source_of SPEC foo)" = "recipe-default" ]
    [ "$(cloudify_context_source_of SPEC foo)" = "recipe" ]

    subrubric "replacing the shared core moves BOTH callers"
    local saved
    saved="$(declare -f _cloudify_vars_source_label)"
    _cloudify_vars_source_label() { printf 'package\n'; }
    [ "$(_cloudify_vars_source_of SPEC foo)" = "package" ]
    [ "$(cloudify_context_source_of SPEC foo)" = "package" ]
    eval "$saved"

    subrubric "a discriminating case: caller env outranks a file store, for both"
    reset_stores
    set_deployment SPEC deployment-value
    export SPEC=env-value
    [ "$(_cloudify_vars_source_of SPEC foo)" = "env" ]
    [ "$(cloudify_context_source_of SPEC foo)" = "environment" ]
    unset SPEC
}

# --- application inputs (state model v2 Phase 3) ----------------------------

@test "application inputs: a mapped package variable resolves at the application rank" {
    rubric "recipe < global < package < application < deployment < environment"
    declare_pkg foo SPEC
    local cand
    cand=$(candidate_file foo)

    _cloudify_vars_file_set "$(cloudify_vars_app_file myapp default)" APP_IN app-default
    export CLOUDIFY_APPLICATION=myapp CLOUDIFY_FLAVOR=default
    export CLOUDIFY_APP_MAP="SPEC=APP_IN"

    # (a) the application default supplies the mapped variable.
    reset_stores
    unset SPEC APP_IN
    cloudify_context_build install "$DEP" install "$cand" foo > /dev/null
    [ "$SPEC" = "app-default" ]
    [ "$(cloudify_context_read "$CTX" value.SPEC.source)" = "application" ]

    # (b) the application rank outranks a package value.
    reset_stores
    unset SPEC APP_IN
    set_pkg foo SPEC package-value
    cloudify_context_build install "$DEP" install "$cand" foo > /dev/null
    [ "$SPEC" = "app-default" ]

    # (c) the deployment value for the package variable itself wins.
    reset_stores
    unset SPEC APP_IN
    set_deployment SPEC deployment-value
    cloudify_context_build install "$DEP" install "$cand" foo > /dev/null
    [ "$SPEC" = "deployment-value" ]
    [ "$(cloudify_context_read "$CTX" value.SPEC.source)" = "deployment" ]

    # (d) the caller environment for the package variable itself wins.
    reset_stores
    unset SPEC APP_IN
    export SPEC=env-value
    cloudify_context_build install "$DEP" install "$cand" foo > /dev/null
    [ "$SPEC" = "env-value" ]
    [ "$(cloudify_context_read "$CTX" value.SPEC.source)" = "environment" ]
    unset SPEC

    # (e) the input's own deployment value feeds the mapped variable.
    reset_stores
    unset SPEC APP_IN
    set_deployment APP_IN dep-input
    cloudify_context_build install "$DEP" install "$cand" foo > /dev/null
    [ "$SPEC" = "dep-input" ]
    [ "$(cloudify_context_read "$CTX" value.SPEC.source)" = "application" ]

    unset SPEC APP_IN CLOUDIFY_APP_MAP CLOUDIFY_APPLICATION CLOUDIFY_FLAVOR
}

@test "application inputs: a mapping is names only, so an unmapped package variable is untouched" {
    declare_pkg foo A B
    local cand
    cand=$(candidate_file foo)
    _cloudify_vars_file_set "$(cloudify_vars_app_file myapp default)" APP_IN shared
    export CLOUDIFY_APPLICATION=myapp CLOUDIFY_FLAVOR=default CLOUDIFY_APP_MAP="A=APP_IN"
    unset A B APP_IN

    cloudify_context_build install "$DEP" install "$cand" foo > /dev/null
    [ "$A" = "shared" ]
    [ "${B:-}" = "" ]
    [[ "$(cloudify_context_read "$CTX" value.A.source)" == "application" ]]

    unset A B APP_IN CLOUDIFY_APP_MAP CLOUDIFY_APPLICATION CLOUDIFY_FLAVOR
}

@test "nested inputs: the deployment source reads the nested store" {
    rubric "one file, one label, one value: the nested store of the active application reference"
    declare_pkg nestedpkg DEP_ONLY

    set_deployment DEP_ONLY from-nested
    unset DEP_ONLY
    cloudify_context_build install "$DEP" install "$(candidate_file nestedpkg)" nestedpkg > /dev/null
    [ "$DEP_ONLY" = "from-nested" ]
    # The build exported the value; the label is read with it unset, so the
    # environment rank cannot mask the store that provided it.
    unset DEP_ONLY
    [ "$(cloudify_context_source_of DEP_ONLY nestedpkg)" = "deployment" ]
    [ "$(cloudify_context_read "$CTX" value.DEP_ONLY.source)" = "deployment" ]

    # The registry record's deployment-source read resolves the same file, so the
    # payload and the record cannot disagree.
    [ "$(_cloudify_vars_store_get "$(_cloudify_deployment_config)" DEP_ONLY)" = "from-nested" ]

    unset DEP_ONLY
}

@test "every value carries a declaration field surfacing the classification origin" {
    declare_pkg foo \
        "SPEC=value" \
        "API_TOKEN=abc" \
        "secret MARKERED" \
        "MARKERED=x"
    reset_stores
    set_deployment SPEC deployment-value
    set_deployment API_TOKEN heuristic-supplied
    set_deployment MARKERED marker-supplied
    set_deployment REF '@base64:YWRtaW4tc2VjcmV0'
    unset SPEC API_TOKEN MARKERED REF
    local cand
    cand=$(candidate_file foo)

    cloudify_context_build install "$DEP" install "$cand" foo > /dev/null

    [ "$(cloudify_context_read "$CTX" value.SPEC.declaration)" = "none" ]
    [ "$(cloudify_context_read "$CTX" value.API_TOKEN.declaration)" = "heuristic" ]
    [ "$(cloudify_context_read "$CTX" value.MARKERED.declaration)" = "explicit" ]
    subrubric "a reference is explicit"
    [ "$(cloudify_context_read "$CTX" value.REF.form)" = "reference" ]
    [ "$(cloudify_context_read "$CTX" value.REF.declaration)" = "explicit" ]
}

@test "an explicit marker wins over the name heuristic" {
    declare_pkg foo "secret API_TOKEN" "API_TOKEN=abc"
    reset_stores
    export API_TOKEN=abc-supplied
    local cand
    cand=$(candidate_file foo)

    cloudify_context_build install "$DEP" install "$cand" foo > /dev/null

    [ "$(cloudify_context_read "$CTX" value.API_TOKEN.declaration)" = "explicit" ]
    [ "$(cloudify_context_read "$CTX" value.API_TOKEN.secret)" = "true" ]
}

@test "context records one sorted package.<PACKAGE>.instance field per precomputed package" {
    declare_pkg zebra "Z=z"
    declare_pkg alpha "A=a"
    reset_stores
    unset Z A
    local cand
    cand=$(candidate_file zebra alpha)

    cloudify_context_build install "$DEP" install "$cand" zebra alpha > /dev/null

    [ "$(cloudify_context_read "$CTX" package.alpha.instance)" = "default" ]
    [ "$(cloudify_context_read "$CTX" package.zebra.instance)" = "default" ]
    subrubric "lines are sorted by package and never enter the value allow-list"
    local line_a line_z
    line_a=$(grep -n '^package\.alpha\.instance:' "$CTX" | cut -d: -f1)
    line_z=$(grep -n '^package\.zebra\.instance:' "$CTX" | cut -d: -f1)
    [ "$line_a" -lt "$line_z" ]
    [ "$(grep -c '^package\.' "$CTX")" -eq 2 ]
}

@test "cloudify_context_validate accepts the extended shape and rejects a bad instance value" {
    declare_pkg foo "SPEC=value"
    reset_stores
    set_deployment SPEC deployment-value
    unset SPEC
    local cand
    cand=$(candidate_file foo)

    cloudify_context_build install "$DEP" install "$cand" foo > /dev/null
    run cloudify_context_validate "$CTX"
    [ "$status" -eq 0 ]

    subrubric "an instance value off the result-line charset fails loudly"
    local bad="$CLOUDIFY_TMP/bad-context.yaml"
    cp "$CTX" "$bad"
    printf 'package.foo.instance: has spaces\n' >> "$bad"
    run cloudify_context_validate "$bad"
    [ "$status" -ne 0 ]
}

@test "package instance: the .package-instance marker selects the variable's resolved value" {
    declare_pkg foo "API_HOST=eu-1"
    echo "API_HOST" > "$CLOUDIFY_PKGS_REGISTRY_DIR/foo/.package-instance"
    reset_stores
    export API_HOST=eu-west-3
    local cand
    cand=$(candidate_file foo)
    cloudify_context_build install "$DEP" install "$cand" foo > /dev/null
    [ "$(cloudify_context_read "$CTX" package.foo.instance)" = "eu-west-3" ]
}

@test "package instance: a marker whose variable is not declared fails the build" {
    declare_pkg foo "API_HOST=eu-1"
    echo "GHOST_VAR" > "$CLOUDIFY_PKGS_REGISTRY_DIR/foo/.package-instance"
    reset_stores
    unset API_HOST GHOST_VAR
    local cand
    cand=$(candidate_file foo)
    run cloudify_context_build install "$DEP" install "$cand" foo
    [ "$status" -ne 0 ]
}

@test "package instance: a declared but unsupplied marker variable fails before mutation" {
    declare_pkg foo "API_HOST="
    echo "API_HOST" > "$CLOUDIFY_PKGS_REGISTRY_DIR/foo/.package-instance"
    reset_stores
    unset API_HOST
    local cand
    cand=$(candidate_file foo)
    run cloudify_context_build install "$DEP" install "$cand" foo
    [ "$status" -ne 0 ]
}

@test "package instance: a secret-declared marker variable is refused as the instance key" {
    rubric "the instance key lands in paths and result lines - a secret value can never be it"
    declare_pkg foo "SECRET_SEL=eu-1"
    decl_mark_secret foo SECRET_SEL
    echo "SECRET_SEL" > "$CLOUDIFY_PKGS_REGISTRY_DIR/foo/.package-instance"
    reset_stores
    export SECRET_SEL=eu-west-3
    local cand
    cand=$(candidate_file foo)
    run cloudify_context_build install "$DEP" install "$cand" foo
    [ "$status" -ne 0 ]
    [[ "$output" == *"secret-classified"* ]]
}

@test "package instance: a heuristic secret name is refused as the instance key" {
    rubric "whatever the walker would mask anywhere else must not become a path component"
    declare_pkg foo "API_TOKEN=eu-1"
    echo "API_TOKEN" > "$CLOUDIFY_PKGS_REGISTRY_DIR/foo/.package-instance"
    reset_stores
    export API_TOKEN=eu-west-3
    local cand
    cand=$(candidate_file foo)
    run cloudify_context_build install "$DEP" install "$cand" foo
    [ "$status" -ne 0 ]
    [[ "$output" == *"secret-classified"* ]]
}

@test "context value json: the applied label is legal and projects the recorded form" {
    rubric "a seeded verify re-reads a recorded value; the lean projection keeps only the form"
    local ctx="$CLOUDIFY_TMP/applied-ctx"
    export CLOUDIFY_CONTEXT_FILE="$ctx"
    {
        printf 'context_version: 1\n'
        printf 'action: verify\n'
        printf 'deployment: \n'
        printf 'phase: verify\n'
        printf 'top_kind: package\n'
        printf 'value.AFFINE_PORT.source: applied\n'
        printf 'value.AFFINE_PORT.form: literal\n'
        printf 'value.AFFINE_PORT.secret: false\n'
        printf 'value.AFFINE_PORT.declaration: none\n'
        printf 'value.AFFINE_PORT.reference: \n'
        printf 'value.AFFINE_PORT.raw: t:8787\n'
    } > "$ctx"
    cloudify_context_load "$ctx"
    run cloudify_context_value_json AFFINE_PORT
    [ "$status" -eq 0 ]
    [ "$output" = '"8787"' ]
}

@test "context values json: several secrets in a row stay one valid object" {
    rubric "a secret printed as \"****\" is newline-terminated like every other value, so the next name never glues onto it"
    local ctx="$CLOUDIFY_TMP/multi-secret-ctx" n
    export CLOUDIFY_CONTEXT_FILE="$ctx"
    {
        printf 'context_version: 1\naction: install\ndeployment: \nphase: install\ntop_kind: package\n'
        for n in A_PASSWORD B_TOKEN C_SECRET; do
            printf 'value.%s.source: environment\nvalue.%s.form: literal\nvalue.%s.secret: true\n' "$n" "$n" "$n"
            printf 'value.%s.declaration: explicit\nvalue.%s.reference: \nvalue.%s.raw: t:hidden\n' "$n" "$n" "$n"
        done
        printf 'value.PLAIN.source: environment\nvalue.PLAIN.form: literal\nvalue.PLAIN.secret: false\n'
        printf 'value.PLAIN.declaration: none\nvalue.PLAIN.reference: \nvalue.PLAIN.raw: t:plain-ok\n'
    } > "$ctx"
    cloudify_context_load "$ctx"
    run cloudify_context_values_json A_PASSWORD B_TOKEN C_SECRET PLAIN
    [ "$status" -eq 0 ]
    [ "$output" = '{"A_PASSWORD":"****","B_TOKEN":"****","C_SECRET":"****","PLAIN":"plain-ok"}' ]
    subrubric "a secret last in the list is fine too"
    run cloudify_context_values_json PLAIN A_PASSWORD
    [ "$output" = '{"PLAIN":"plain-ok","A_PASSWORD":"****"}' ]
}

@test "secret-mapping-input: explicit input marker protects an ordinary package alias" {
    rubric "classification crosses a mapping without adding payload exports"
    declare_pkg foo SPEC
    reset_stores
    export LICENSE=fixture-private
    export CLOUDIFY_APP_MAP='SPEC=LICENSE' CLOUDIFY_APP_SECRET_INPUTS=LICENSE
    unset SPEC
    cloudify_context_build install "$DEP" install "$(candidate_file foo)" foo
    [ "$SPEC" = fixture-private ]
    [ "$(cloudify_context_read "$CTX" value.SPEC.source)" = application ]
    [ "$(cloudify_context_read "$CTX" value.SPEC.secret)" = true ]
    [ "$(cloudify_context_read "$CTX" value.SPEC.declaration)" = explicit ]
    [ "$(cloudify_context_read "$CTX" value.SPEC.raw)" = t:fixture-private ]
    ! grep -q '^value\.LICENSE\.source:' "$CTX"
}

@test "secret-mapping-fanout: dependency marker protects aliases despite a caller override" {
    rubric "one marked destination protects the input and its other aliases"
    declare_pkg top SPEC PEER
    declare_pkg dep 'secret SPEC' 'SPEC='
    recipe_for top dep
    recipe_for dep
    reset_stores
    export LICENSE=fixture-private SPEC=caller-override
    export CLOUDIFY_APP_MAP='SPEC=LICENSE,PEER=LICENSE' CLOUDIFY_APP_SECRET_INPUTS=''
    unset PEER
    cloudify_context_build install "$DEP" install "$(candidate_file top)" top
    [ "$SPEC" = caller-override ]
    [ "$PEER" = fixture-private ]
    [ "$(cloudify_context_read "$CTX" value.SPEC.source)" = environment ]
    [ "$(cloudify_context_read "$CTX" value.PEER.source)" = application ]
    local name
    for name in SPEC PEER; do
        [ "$(cloudify_context_read "$CTX" "value.$name.secret")" = true ]
        [ "$(cloudify_context_read "$CTX" "value.$name.declaration")" = explicit ]
    done
}

@test "secret-mapping-suffixes: either side protects fanout and ordinary names stay ordinary" {
    rubric "suffix-only mappings retain heuristic origin, without substring guessing"
    local variant primary input expected origin
    for variant in input destination neither; do
        reset_stores
        unset SPEC PEER API_TOKEN LICENSE APP_TOKEN
        case "$variant" in
            input) primary=SPEC; input=APP_TOKEN; expected=true; origin=heuristic ;;
            destination) primary=API_TOKEN; input=LICENSE; expected=true; origin=heuristic ;;
            neither) primary=SPEC; input=LICENSE; expected=false; origin=none ;;
        esac
        declare_pkg foo "$primary" PEER
        export "$input=fixture-value"
        export CLOUDIFY_APP_MAP="$primary=$input,PEER=$input" CLOUDIFY_APP_SECRET_INPUTS=''
        cloudify_context_build install "$DEP" install "$(candidate_file foo)" foo
        [ "${!primary}" = fixture-value ]
        [ "$PEER" = fixture-value ]
        [ "$(cloudify_context_read "$CTX" "value.$primary.secret")" = "$expected" ]
        [ "$(cloudify_context_read "$CTX" value.PEER.secret)" = "$expected" ]
        [ "$(cloudify_context_read "$CTX" value.PEER.declaration)" = "$origin" ]
    done
}

@test "secret-mapping-instance: inherited markers suffixes and references cannot become paths" {
    rubric "instance-key rejection uses the same effective classification as records"
    local variant
    for variant in marker suffix reference; do
        reset_stores
        unset SPEC LICENSE APP_TOKEN
        declare_pkg foo SPEC
        printf 'SPEC\n' > "$CLOUDIFY_PKGS_REGISTRY_DIR/foo/.package-instance"
        export CLOUDIFY_APP_MAP='' CLOUDIFY_APP_SECRET_INPUTS=''
        case "$variant" in
            marker)
                export LICENSE=eu-west-1 CLOUDIFY_APP_MAP='SPEC=LICENSE' CLOUDIFY_APP_SECRET_INPUTS=LICENSE ;;
            suffix)
                export APP_TOKEN=eu-west-1 CLOUDIFY_APP_MAP='SPEC=APP_TOKEN' ;;
            reference)
                set_pkg foo SPEC '@base64:ZXUtd2VzdC0x' ;;
        esac
        run cloudify_context_build install "$DEP" install "$(candidate_file foo)" foo
        [ "$status" -ne 0 ]
        [[ "$output" == *secret-classified* ]]
    done
}
