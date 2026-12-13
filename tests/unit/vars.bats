#!/usr/bin/env bats
# Tests for lib/vars.sh — six-source var helpers (ADR-007/ADR-011),
# the precedence walker, the secret resolver (R4), the reserved-name guard
# (R5) and the deployment reader value parsing (R6).
#
# Note: _collect (the dispatch path) is called in the parent shell (exports
# must survive for envsubst), so its tests call it directly, not via `run`.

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
    source lib/remote.sh
    unset _CLOUDIFY_VARS_LEDGER _CLOUDIFY_VARS_DECLARED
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

# --- Function surface ---

@test "six-source helpers are defined" {
    [ "$(type -t cloudify_vars_global_read)" = "function" ]
    [ "$(type -t cloudify_vars_global_write)" = "function" ]
    [ "$(type -t cloudify_vars_pkg_read)" = "function" ]
    [ "$(type -t cloudify_vars_pkg_write)" = "function" ]
    [ "$(type -t cloudify_vars_deployment_read)" = "function" ]
    [ "$(type -t cloudify_vars_deployment_write)" = "function" ]
    [ "$(type -t cloudify_vars_env_read)" = "function" ]
}

@test "module guard prevents double-sourcing lib/vars.sh" {
    source lib/vars.sh
    source lib/vars.sh
    [ "$(type -t cloudify_vars_global_read)" = "function" ]
}

# --- Resolver (R4) ---

@test "resolver is identity for a plain value" {
    run _cloudify_resolve_var_value MYVAR "plain value"
    [ "$status" -eq 0 ]
    [ "$output" = "plain value" ]
}

@test "resolver @@ escapes a literal leading @" {
    run _cloudify_resolve_var_value MYVAR "@@literal"
    [ "$status" -eq 0 ]
    [ "$output" = "@literal" ]
}

@test "resolver decodes @base64: locator" {
    run _cloudify_resolve_var_value MYVAR "@base64:$(printf 'hello' | base64 -w0)"
    [ "$status" -eq 0 ]
    [ "$output" = "hello" ]
}

@test "resolver base64 round-trips a multi-line value" {
    local encoded
    encoded=$(printf 'line1\nline2' | base64 -w0)
    run _cloudify_resolve_var_value MYVAR "@base64:${encoded}"
    [ "$status" -eq 0 ]
    [ "$output" = "$(printf 'line1\nline2')" ]
}

@test "resolver refuses any @x: value other than @base64:, naming the environment and the vault" {
    rubric "the @backend: lookup is removed; @base64: stays an encoding (ADR-047)"
    local ref
    for ref in "@nope:whatever" "@vault:kv/t" "@secretspec:KEY"; do
        run _cloudify_resolve_var_value MYVAR "$ref"
        [ "$status" -ne 0 ]
        [[ "$output" == *MYVAR* ]]
        [[ "$output" == *environment* ]]
        [[ "$output" == *vault* ]]
    done
    subrubric "no secret-backend loader is left"
    run declare -F cloudify_secret_resolve
    [ "$status" -ne 0 ]
    run declare -F cloudify_secret_backend_base64
    [ "$status" -ne 0 ]
}

@test "resolver dies on a malformed reference" {
    run _cloudify_resolve_var_value MYVAR "@nocolon"
    [ "$status" -ne 0 ]
}

@test "resolver dies when the backend fails (never forwards empty)" {
    run _cloudify_resolve_var_value MYVAR "@base64:not-valid-base64!!!"
    [ "$status" -ne 0 ]
}

@test "resolver value never reaches stdout as empty on backend failure" {
    local out
    out=$(_cloudify_resolve_var_value MYVAR "@base64:not-valid-base64!!!" 2>/dev/null) || true
    [ -z "$out" ]
}

# --- global source ---

@test "cloudify_vars_global_write then read round-trips and enforces perms" {
    cloudify_vars_global_write MY_GLOBAL "global-value"
    local file="$CLOUDIFY_CREDENTIALS_DIR/remote-vars.yaml"
    [ -f "$file" ]
    [ "$(stat -c '%a' "$file")" = "600" ]
    [ "$(stat -c '%a' "$CLOUDIFY_CREDENTIALS_DIR")" = "700" ]
    unset MY_GLOBAL
    cloudify_vars_global_read "$file" > /dev/null
    [ "$MY_GLOBAL" = "global-value" ]
}

@test "global read is back-compat with quoted and colon values" {
    cat > "$CLOUDIFY_CREDENTIALS_DIR/remote-vars.yaml" <<'EOF'
# comment
QUOTED: "a: b"
SINGLE: 'c d'
PLAIN: https://host:6443/path
EOF
    unset QUOTED SINGLE PLAIN
    cloudify_vars_global_read "$CLOUDIFY_CREDENTIALS_DIR/remote-vars.yaml" > /dev/null
    [ "$QUOTED" = "a: b" ]
    [ "$SINGLE" = "c d" ]
    [ "$PLAIN" = "https://host:6443/path" ]
}

@test "global write preserves other keys and replaces the same key" {
    cloudify_vars_global_write KEEP keepme
    cloudify_vars_global_write KEEP replaced
    run cat "$CLOUDIFY_CREDENTIALS_DIR/remote-vars.yaml"
    [ "$(echo "$output" | grep -c '^KEEP:')" -eq 1 ]
    [ "$(echo "$output" | grep -c 'replaced')" -eq 1 ]
}

# --- package source ---

@test "cloudify_vars_pkg_write then read round-trips and enforces perms" {
    cloudify_vars_pkg_write mypkg MY_PKG "pkg-value"
    local file="$CLOUDIFY_CREDENTIALS_DIR/pkgs/mypkg.yaml"
    [ -f "$file" ]
    [ "$(stat -c '%a' "$file")" = "600" ]
    [ "$(stat -c '%a' "$CLOUDIFY_CREDENTIALS_DIR/pkgs")" = "700" ]
    unset MY_PKG
    cloudify_vars_pkg_read mypkg > /dev/null
    [ "$MY_PKG" = "pkg-value" ]
}

@test "pkg read declares names from .remote-vars and takes values from caller env" {
    mkdir -p "$CLOUDIFY_PKGS_REGISTRY_DIR/mypkg"
    decl_write mypkg 'DECLARED_VAR'
    export DECLARED_VAR=fromenv
    cloudify_vars_pkg_read mypkg > /dev/null
    [ "$DECLARED_VAR" = "fromenv" ]
}

@test "declared names: one enumerator pins the three shapes, the trim and the order" {
    rubric "cloudify_vars_declared_names is the single .remote-vars.yaml parser"
    mkdir -p "$CLOUDIFY_PKGS_REGISTRY_DIR/demo"
    {
        printf '# a comment\n\nREQUIRED_ONE: {required: true}\nOPTIONAL_ONE: {}\nDEFAULTED_ONE: {default: mirror-value}\n'
        printf 'DEFAULTED_EQUALS: {default: "a=b"}  # trailing comment\n'
        printf 'REQUIRED_TWO:   {required: true}   \n'
    } > "$CLOUDIFY_PKGS_REGISTRY_DIR/demo/.remote-vars.yaml"
    run cloudify_vars_declared_names demo
    [ "$status" -eq 0 ]
    [ "$(printf '%s\n' "${lines[@]}" | cut -f1)" = "$(printf '%s\n' REQUIRED_ONE OPTIONAL_ONE DEFAULTED_ONE DEFAULTED_EQUALS REQUIRED_TWO)" ]
    [ "$(printf '%s\n' "${lines[@]}" | cut -f2)" = "$(printf '%s\n' required optional defaulted defaulted required)" ]
    [ "$(printf '%s\n' "${lines[@]}" | cut -f3 | sed -n 4p)" = "a=b" ]

    # No declarations is empty output, never an error.
    mkdir -p "$CLOUDIFY_PKGS_REGISTRY_DIR/empty"
    run cloudify_vars_declared_names empty
    [ "$status" -eq 0 ]
    [ -z "$output" ]
    run cloudify_vars_declared_names missing
    [ "$status" -eq 0 ]
    [ -z "$output" ]
}

@test "declared names: the context candidate mirror matches the enumerator" {
    rubric "_cloudify_context_emit_declared reads the one enumerator"
    source lib/context.sh
    mkdir -p "$CLOUDIFY_PKGS_REGISTRY_DIR/demo"
    decl_write demo 'ALPHA' 'BETA=' 'GAMMA=x'
    run _cloudify_context_emit_declared demo
    [ "$status" -eq 0 ]
    [ "$output" = "$(printf 'ALPHA\tdemo\trequired\nBETA\tdemo\toptional\nGAMMA\tdemo\tdefaulted')" ]
}

@test "declared names: a yaml-declared name is declared, with its kind and mirror" {
    rubric ".remote-vars.yaml enumerates identically to the flat shapes"
    mkdir -p "$CLOUDIFY_PKGS_REGISTRY_DIR/demo"
    cat > "$CLOUDIFY_PKGS_REGISTRY_DIR/demo/.remote-vars.yaml" <<'EOF'
REQUIRED_ONE: {required: true}
OPTIONAL_ONE: {}
DEFAULTED_ONE: {default: mirror-value}
DEFAULTED_EQUALS: {default: "a=b"}
API_TOKEN: {secret: true, needed_for: [install], why: "talks to the API"}
EOF
    run cloudify_vars_declared_names demo
    [ "$status" -eq 0 ]
    [ "$(printf '%s\n' "${lines[@]}" | cut -f1)" = "$(printf '%s\n' REQUIRED_ONE OPTIONAL_ONE DEFAULTED_ONE DEFAULTED_EQUALS API_TOKEN)" ]
    [ "$(printf '%s\n' "${lines[@]}" | cut -f2)" = "$(printf '%s\n' required optional defaulted defaulted optional)" ]
    [ "$(printf '%s\n' "${lines[@]}" | cut -f3 | sed -n 4p)" = "a=b" ]

    run _cloudify_vars_secret_names demo
    [ "$status" -eq 0 ]
    [ "$output" = "API_TOKEN" ]
}

@test "declared names: a leftover flat .remote-vars fails loudly with the conversion hint" {
    rubric "the retired one-line format is an error, never silently read or skipped"
    mkdir -p "$CLOUDIFY_PKGS_REGISTRY_DIR/demo"
    printf 'FLAT_ONLY\n' > "$CLOUDIFY_PKGS_REGISTRY_DIR/demo/.remote-vars"
    run cloudify_vars_declared_names demo
    [ "$status" -ne 0 ]
    [[ "$output" == *"convert it to .remote-vars.yaml"* ]]
    printf 'YAML_ONLY: {}\n' > "$CLOUDIFY_PKGS_REGISTRY_DIR/demo/.remote-vars.yaml"
    run cloudify_vars_declared_names demo
    [ "$status" -ne 0 ]
    run _cloudify_vars_secret_names demo
    [ "$status" -ne 0 ]
}

@test "declared names: the fixture helper writes what a hand-written declaration says" {
    rubric "tests keep the one-line fixture shapes; decl_write yields the same three fields and the same secret markers"
    mkdir -p "$CLOUDIFY_PKGS_REGISTRY_DIR/flat" "$CLOUDIFY_PKGS_REGISTRY_DIR/yml"
    decl_write flat 'secret DB_PASSWORD' 'DB_PASSWORD' 'PORT=8080' 'OPT_ONE=' 'secret API_KEY' 'API_KEY='
    cat > "$CLOUDIFY_PKGS_REGISTRY_DIR/yml/.remote-vars.yaml" <<'EOF'
DB_PASSWORD: {required: true, secret: true, why: "open the database"}
PORT: {default: 8080}
OPT_ONE: {}
API_KEY: {secret: true, why: "call the API"}
EOF
    [ "$(cloudify_vars_declared_names flat)" = "$(cloudify_vars_declared_names yml)" ]
    [ "$(_cloudify_vars_secret_names flat)" = "$(_cloudify_vars_secret_names yml)" ]
}

@test "declared secrets: why and needed_for are read; needed_for defaults to install and configure" {
    rubric "secret declarations carry the reason and the commands that need them (ADR-047)"
    mkdir -p "$CLOUDIFY_PKGS_REGISTRY_DIR/demo"
    cat > "$CLOUDIFY_PKGS_REGISTRY_DIR/demo/.remote-vars.yaml" <<'EOF'
PLAIN: {default: x}
ADMIN_PASSWORD: {required: true, secret: true, why: "log in as admin", needed_for: [install, configure, verify]}
API_KEY: {secret: true}
EOF
    run cloudify_vars_secret_decls demo
    [ "$status" -eq 0 ]
    [ "${#lines[@]}" -eq 2 ]
    [ "${lines[0]}" = "$(printf 'ADMIN_PASSWORD\x1frequired\x1flog in as admin\x1finstall,configure,verify')" ]
    [ "${lines[1]}" = "$(printf 'API_KEY\x1foptional\x1f\x1finstall,configure')" ]
}

@test "declared names: a malformed yaml declaration fails loudly, naming the file and the fault" {
    rubric "an invalid name, an unknown field, a bad command word or broken yaml is an error, never a silent skip"
    mkdir -p "$CLOUDIFY_PKGS_REGISTRY_DIR/bad"
    local f="$CLOUDIFY_PKGS_REGISTRY_DIR/bad/.remote-vars.yaml" case
    for case in 'lowercase: {}|invalid variable name' \
                'X: {needed-for: [install]}|unknown field' \
                'X: {secret: true, needed_for: [teardown]}|not teardown' \
                'X: {required: true, default: a}|exclude each other' \
                'X: {needed_for: [install]}|secrets only' \
                'X: [unclosed|not valid YAML'; do
        printf '%s\n' "${case%%|*}" > "$f"
        run cloudify_vars_declared_names bad
        [ "$status" -ne 0 ]
        [[ "$output" == *".remote-vars.yaml"* ]]
        [[ "$output" == *"${case#*|}"* ]]
    done
}

@test "declared names: a yaml declaration needs mikefarah yq v4 and says so" {
    rubric "the yq dependency is checked, never assumed (hosts get it from cloudify init)"
    mkdir -p "$CLOUDIFY_PKGS_REGISTRY_DIR/demo" "$BATS_TEST_TMPDIR/fakebin"
    printf 'A: {}\n' > "$CLOUDIFY_PKGS_REGISTRY_DIR/demo/.remote-vars.yaml"
    printf '#!/usr/bin/env bash\necho "yq 3.4.1"\n' > "$BATS_TEST_TMPDIR/fakebin/yq"
    chmod +x "$BATS_TEST_TMPDIR/fakebin/yq"
    unset _CLOUDIFY_VARS_YQ_OK
    PATH="$BATS_TEST_TMPDIR/fakebin:$PATH" run cloudify_vars_declared_names demo
    [ "$status" -ne 0 ]
    [[ "$output" == *"mikefarah yq v4"* ]]
}

@test "shipped packages: every .remote-vars.yaml in pkg/ is a valid declaration" {
    rubric "a broken shipped declaration is caught here, before a host reads it"
    local real="${CLOUDIFY_TEST_PKGS_DIR:?stage the register via tests/remote-bats.sh}" f pkg n=0
    for f in "$real"/*/.remote-vars.yaml; do
        [[ -f "$f" ]] || continue
        pkg=$(basename "$(dirname "$f")")
        CLOUDIFY_PKGS_REGISTRY_DIR="$real" run cloudify_vars_declared_names "$pkg"
        [ "$status" -eq 0 ] || { echo "$f: $output"; false; }
        n=$((n + 1))
    done
    [ "$n" -gt 0 ]
}

# --- deployment source ---

@test "cloudify_vars_deployment_write then read round-trips" {
    export CLOUDIFY_APPLICATION=varsapp CLOUDIFY_FLAVOR=default CLOUDIFY_DEPLOYMENT_NAME=testdep
    export CLOUDIFY_DEPLOYMENT=testdep
    cloudify_vars_deployment_write DEP_VAR "dep-value"
    unset DEP_VAR
    cloudify_vars_deployment_read testdep > /dev/null
    [ "$DEP_VAR" = "dep-value" ]
}

@test "deployment read preserves single quotes, double quotes, backslashes and spaces (R6)" {
    export CLOUDIFY_APPLICATION=varsapp CLOUDIFY_FLAVOR=default CLOUDIFY_DEPLOYMENT_NAME=testdep
    mkdir -p "$(dirname "$(_cloudify_deployment_config)")"
    cat > "$(_cloudify_deployment_config)" <<'EOF'
QUOTED: it's a "test" \ backslash
SPACED:   lots   of   spaces
EOF
    unset QUOTED SPACED
    cloudify_vars_deployment_read testdep > /dev/null
    [ "$QUOTED" = "it's a \"test\" \\ backslash" ]
    [ "$SPACED" = "lots   of   spaces" ]
}

@test "multi-line write is stored as @base64: and round-trips (L4/R6)" {
    export CLOUDIFY_APPLICATION=varsapp CLOUDIFY_FLAVOR=default CLOUDIFY_DEPLOYMENT_NAME=testdep
    export CLOUDIFY_DEPLOYMENT=testdep
    local pem
    pem=$(printf -- '-----BEGIN KEY-----\nabc\n-----END KEY-----')
    cloudify_vars_deployment_write PEM_VAR "$pem"
    run grep '^PEM_VAR:' "$(_cloudify_deployment_config)"
    [[ "$output" == *'@base64:'* ]]
    unset PEM_VAR
    cloudify_vars_deployment_read testdep > /dev/null
    [ "$PEM_VAR" = "$pem" ]
}

@test "deployment read resolves @base64: multi-line values (R6)" {
    export CLOUDIFY_APPLICATION=varsapp CLOUDIFY_FLAVOR=default CLOUDIFY_DEPLOYMENT_NAME=testdep
    local encoded
    encoded=$(printf 'line1\nline2' | base64 -w0)
    mkdir -p "$(dirname "$(_cloudify_deployment_config)")"
    printf 'MULTI: @base64:%s\n' "$encoded" > "$(_cloudify_deployment_config)"
    unset MULTI
    cloudify_vars_deployment_read testdep > /dev/null
    [ "$MULTI" = "$(printf 'line1\nline2')" ]
}

# --- env source ---

@test "env read claims a set name and skips an unset one" {
    export ENV_SET=yes
    unset ENV_UNSET
    local out
    out=$(cloudify_vars_env_read ENV_SET ENV_UNSET)
    echo "$out" | grep -qx ENV_SET
    ! echo "$out" | grep -qx ENV_UNSET
}

# --- reserved names (R5) ---

@test "reserved name in the global file is warned and skipped" {
    printf 'DEBUG: true\nCLOUDIFY_REMOTE_USER: evil\n' > "$CLOUDIFY_CREDENTIALS_DIR/remote-vars.yaml"
    export DEBUG=false
    export CLOUDIFY_REMOTE_USER=root
    run bash -c 'source lib/colors.sh; source lib/utils.sh; source lib/pkg-config.sh; \
        DEBUG=false; CLOUDIFY_REMOTE_USER=root; \
        cloudify_vars_global_read "$CLOUDIFY_CREDENTIALS_DIR/remote-vars.yaml" >/dev/null 2>&1; \
        echo "DEBUG=$DEBUG USER=$CLOUDIFY_REMOTE_USER"'
    [ "$output" = "DEBUG=false USER=root" ]
}

@test "reserved name in a pkg yaml is skipped" {
    cloudify_vars_pkg_write mypkg CLOUDIFY_REMOTE_PWD evil
    export CLOUDIFY_REMOTE_PWD=good
    cloudify_vars_pkg_read mypkg > /dev/null 2>&1
    [ "$CLOUDIFY_REMOTE_PWD" = "good" ]
}

@test "reserved name in the deployment store is skipped" {
    export CLOUDIFY_APPLICATION=varsapp CLOUDIFY_FLAVOR=default CLOUDIFY_DEPLOYMENT_NAME=testdep
    mkdir -p "$(dirname "$(_cloudify_deployment_config)")"
    printf 'CLOUDIFY_UPDATE_DELAY: 999\n' > "$(_cloudify_deployment_config)"
    export CLOUDIFY_UPDATE_DELAY=30
    cloudify_vars_deployment_read testdep > /dev/null 2>&1
    [ "$CLOUDIFY_UPDATE_DELAY" = "30" ]
}

@test "new control-channel names from a file store are warned and never forwarded" {
    rubric "CLOUDIFY_FORCE/NO_VERIFY/DEPLOYMENT/NODE/INSTANCE are framework-owned (T5)"
    mkdir -p "$CLOUDIFY_PKGS_REGISTRY_DIR/walk"
    local name
    for name in CLOUDIFY_FORCE CLOUDIFY_NO_VERIFY CLOUDIFY_DEPLOYMENT CLOUDIFY_NODE CLOUDIFY_INSTANCE; do
        subrubric "$name"
        printf '%s: evil\n' "$name" > "$CLOUDIFY_CREDENTIALS_DIR/remote-vars.yaml"
        export "$name=good"
        _collect install walk > "$CLOUDIFY_TMP/names" 2> "$CLOUDIFY_TMP/warn"
        step "value untouched: $name=${!name}"
        [ "${!name}" = "good" ]
        grep -q "$name is framework-owned" "$CLOUDIFY_TMP/warn"
        ! grep -qx "$name" "$CLOUDIFY_TMP/names"
    done
}

# --- precedence walker (R1/R2/R3) ---

make_walker_fixture() {
    mkdir -p "$CLOUDIFY_PKGS_REGISTRY_DIR/walk"
    decl_write walk 'WALK_VAR'
}

@test "walker: caller env beats deployment, package and global" {
    make_walker_fixture
    printf 'WALK_VAR: fromglobal\n' > "$CLOUDIFY_CREDENTIALS_DIR/remote-vars.yaml"
    cloudify_vars_pkg_write walk WALK_VAR frompkg
    export CLOUDIFY_APPLICATION=varsapp CLOUDIFY_FLAVOR=default CLOUDIFY_DEPLOYMENT_NAME=dep
    mkdir -p "$(dirname "$(_cloudify_deployment_config)")"
    printf 'WALK_VAR: fromdep\n' > "$(_cloudify_deployment_config)"
    export CLOUDIFY_DEPLOYMENT=dep
    export WALK_VAR=fromenv
    _collect install walk > "$CLOUDIFY_TMP/names" 2>/dev/null
    [ "$WALK_VAR" = "fromenv" ]
    grep -qx WALK_VAR "$CLOUDIFY_TMP/names"
}

@test "walker: deployment beats package and global" {
    make_walker_fixture
    printf 'WALK_VAR: fromglobal\n' > "$CLOUDIFY_CREDENTIALS_DIR/remote-vars.yaml"
    cloudify_vars_pkg_write walk WALK_VAR frompkg
    export CLOUDIFY_APPLICATION=varsapp CLOUDIFY_FLAVOR=default CLOUDIFY_DEPLOYMENT_NAME=dep
    mkdir -p "$(dirname "$(_cloudify_deployment_config)")"
    printf 'WALK_VAR: fromdep\n' > "$(_cloudify_deployment_config)"
    export CLOUDIFY_DEPLOYMENT=dep
    unset WALK_VAR
    _collect install walk > /dev/null 2>&1
    [ "$WALK_VAR" = "fromdep" ]
}

@test "walker: package beats global" {
    make_walker_fixture
    printf 'WALK_VAR: fromglobal\n' > "$CLOUDIFY_CREDENTIALS_DIR/remote-vars.yaml"
    cloudify_vars_pkg_write walk WALK_VAR frompkg
    unset WALK_VAR
    _collect install walk > /dev/null 2>&1
    [ "$WALK_VAR" = "frompkg" ]
}

@test "walker: global alone is forwarded" {
    make_walker_fixture
    printf 'WALK_VAR: fromglobal\n' > "$CLOUDIFY_CREDENTIALS_DIR/remote-vars.yaml"
    unset WALK_VAR
    _collect install walk > /dev/null 2>&1
    [ "$WALK_VAR" = "fromglobal" ]
}

@test "walker: no source leaves the recipe default in charge" {
    make_walker_fixture
    unset WALK_VAR
    _collect install walk > /dev/null 2>&1
    [ -z "${WALK_VAR:-}" ]
}

@test "walker: caller env beats an undeclared per-pkg yaml value (E14/R2)" {
    mkdir -p "$CLOUDIFY_PKGS_REGISTRY_DIR/walk"
    cloudify_vars_pkg_write walk OTHER_VAR fromyaml
    export OTHER_VAR=fromenv
    _collect install walk > /dev/null 2>&1
    [ "$OTHER_VAR" = "fromenv" ]
}

@test "walker: cross-package claim order — rightmost CLI arg wins (E3c)" {
    mkdir -p "$CLOUDIFY_PKGS_REGISTRY_DIR/pkga" "$CLOUDIFY_PKGS_REGISTRY_DIR/pkgb"
    echo '# recipe' > "$CLOUDIFY_PKGS_REGISTRY_DIR/pkga/init.sh"
    echo '# recipe' > "$CLOUDIFY_PKGS_REGISTRY_DIR/pkgb/init.sh"
    cloudify_vars_pkg_write pkga SHARED froma
    cloudify_vars_pkg_write pkgb SHARED fromb
    unset SHARED
    _collect install pkga pkgb > /dev/null 2>&1
    [ "$SHARED" = "fromb" ]
}

@test "walker: cross-package claim order — reversed args reverse the winner (E3c)" {
    mkdir -p "$CLOUDIFY_PKGS_REGISTRY_DIR/pkga" "$CLOUDIFY_PKGS_REGISTRY_DIR/pkgb"
    echo '# recipe' > "$CLOUDIFY_PKGS_REGISTRY_DIR/pkga/init.sh"
    echo '# recipe' > "$CLOUDIFY_PKGS_REGISTRY_DIR/pkgb/init.sh"
    cloudify_vars_pkg_write pkga SHARED froma
    cloudify_vars_pkg_write pkgb SHARED fromb
    unset SHARED
    _collect install pkgb pkga > /dev/null 2>&1
    [ "$SHARED" = "froma" ]
}

@test "walker: an ambient var no source knows is not forwarded (R2)" {
    mkdir -p "$CLOUDIFY_PKGS_REGISTRY_DIR/walk"
    export AMBIENT_SECRET=leak
    _collect install walk > "$CLOUDIFY_TMP/names" 2>/dev/null
    ! grep -qx AMBIENT_SECRET "$CLOUDIFY_TMP/names"
}

@test "walker: no false-positive warn when a file store provides the declared name (L12)" {
    make_walker_fixture
    cloudify_vars_pkg_write walk WALK_VAR frompkg
    unset WALK_VAR
    _collect install walk > /dev/null 2> "$CLOUDIFY_TMP/err"
    [ "$WALK_VAR" = "frompkg" ]
    ! grep -q "unset in caller env" "$CLOUDIFY_TMP/err"
}

@test "walker: genuine warn when nothing provides the declared name (L12)" {
    make_walker_fixture
    unset WALK_VAR
    _collect install walk > /dev/null 2> "$CLOUDIFY_TMP/err"
    grep -q "unset in caller env" "$CLOUDIFY_TMP/err"
}

@test "walker: non-install path forwards only the global source (I11)" {
    mkdir -p "$CLOUDIFY_PKGS_REGISTRY_DIR/walk"
    printf 'GLOBAL_ONLY: g\n' > "$CLOUDIFY_CREDENTIALS_DIR/remote-vars.yaml"
    cloudify_vars_pkg_write walk PKG_ONLY p
    unset GLOBAL_ONLY PKG_ONLY
    _collect verify walk > "$CLOUDIFY_TMP/names" 2>/dev/null
    [ "$GLOBAL_ONLY" = "g" ]
    [ -z "${PKG_ONLY:-}" ]
    ! grep -qx PKG_ONLY "$CLOUDIFY_TMP/names"
}

@test "walker: reserved name from a file store is skipped and not forwarded" {
    mkdir -p "$CLOUDIFY_PKGS_REGISTRY_DIR/walk"
    printf 'DEBUG: true\n' > "$CLOUDIFY_CREDENTIALS_DIR/remote-vars.yaml"
    export DEBUG=false
    _collect install walk > "$CLOUDIFY_TMP/names" 2>/dev/null
    [ "$DEBUG" = "false" ]
    ! grep -qx DEBUG "$CLOUDIFY_TMP/names"
}

@test "walker: a file-store @base64: value is decoded (R4)" {
    mkdir -p "$CLOUDIFY_PKGS_REGISTRY_DIR/walk"
    local encoded
    encoded=$(printf 's3cr3t' | base64 -w0)
    cloudify_vars_pkg_write walk SECRET_REF "@base64:${encoded}"
    unset SECRET_REF
    _collect install walk > /dev/null 2>&1
    [ "$SECRET_REF" = "s3cr3t" ]
}

@test "walker: an unresolvable file-store reference dies (never forwards empty)" {
    mkdir -p "$CLOUDIFY_PKGS_REGISTRY_DIR/walk" "$(dirname "$(cloudify_vars_pkg_file walk)")"
    # Write directly: the write-time guard (branch 1b, R1b-7) rejects an unknown
    # backend, so a read-time die is only reachable from a hand-written file.
    printf 'BAD_REF: @nope:whatever\n' > "$(cloudify_vars_pkg_file walk)"
    unset BAD_REF
    run _collect install walk
    [ "$status" -ne 0 ]
}

# --- local install path parity (R1) ---

@test "local install path runs the dispatch: pkg yaml reaches the recipe (R1)" {
    local home
    home=$(mktemp -d)
    local cfg="$CLOUDIFY_TMP/lp-config"
    mkdir -p "$cfg/pkgs" "$CLOUDIFY_PKGS_REGISTRY_DIR/basics" "$CLOUDIFY_PKGS_REGISTRY_DIR/localtest"
    echo '# no-op basics (test stub)' > "$CLOUDIFY_PKGS_REGISTRY_DIR/basics/init.sh"
    cat > "$CLOUDIFY_PKGS_REGISTRY_DIR/localtest/init.sh" <<EOF
echo "\${LOCAL_VAR:-unset}" > "$CLOUDIFY_TMP/local-var-out"
EOF
    printf 'LOCAL_VAR: fromyaml\n' > "$cfg/pkgs/localtest.yaml"

    run env HOME="$home" \
        CLOUDIFY_CREDENTIALS_DIR="$cfg" \
        CLOUDIFY_CREDENTIALS_FILE="$cfg/credentials" \
        CLOUDIFY_TMP="$CLOUDIFY_TMP" \
        CLOUDIFY_LOCAL_BIN="$CLOUDIFY_TMP/.local/bin" \
        CLOUDIFY_SKIPCREDENTIALS=true CLOUDIFY_DISABLE_COLORS=true DEBUG=false \
        bash "$CLOUDIFY_SCRIPT_DIR/cloudify" --no-defaults --no-verify install localtest
    [ "$status" -eq 0 ]
    [ "$(cat "$CLOUDIFY_TMP/local-var-out")" = "fromyaml" ]
    rm -rf "$home"
}

@test "secret-suffixes: context and display share exact uppercase endings" {
    rubric "markers keep exceptions safe; name fallback matches endings, not substrings"
    local suffix name
    for suffix in PASSWORD SECRET TOKEN KEY PWD; do
        name="APP_$suffix"
        step "secret ending: $name"
        _cloudify_vars_is_secret_name "$name"
        _cloudify_context_name_is_secret "$name"
    done
    for name in PASSWORD SECRET TOKEN KEY PWD MONKEY TOKEN_FILE MY_PASSWORD_FILE APIKEY app_password CLOUDIFY_REMOTE_PWD_HINT; do
        step "ordinary name: $name"
        ! _cloudify_vars_is_secret_name "$name"
        ! _cloudify_context_name_is_secret "$name"
    done
}

@test "secret-metadata: file defaults cannot overwrite mapping controls" {
    rubric "classification metadata is framework-owned, not a file-supplied value"
    export CLOUDIFY_APP_MAP='PLAIN=LICENSE' CLOUDIFY_APP_SECRET_INPUTS=LICENSE
    printf 'CLOUDIFY_APP_MAP: PLAIN=OTHER\nCLOUDIFY_APP_SECRET_INPUTS: OTHER\n' > "$CLOUDIFY_CREDENTIALS_DIR/remote-vars.yaml"
    cloudify_vars_global_read > "$CLOUDIFY_TMP/names"
    [ "$CLOUDIFY_APP_MAP" = 'PLAIN=LICENSE' ]
    [ "$CLOUDIFY_APP_SECRET_INPUTS" = LICENSE ]
    ! grep -qx CLOUDIFY_APP_MAP "$CLOUDIFY_TMP/names"
    ! grep -qx CLOUDIFY_APP_SECRET_INPUTS "$CLOUDIFY_TMP/names"
}

@test "secret-map-closure: cycles terminate and explicit origin dominates suffix origin" {
    rubric "all connected aliases stay secret, once each, even with a mapping cycle"
    run _cloudify_vars_mapping_secrets 'EDGE=INPUT,B=EDGE,INPUT=B,PEER=INPUT,API_TOKEN=PEER' EDGE
    [ "$status" -eq 0 ]
    [ "${#lines[@]}" -eq 5 ]
    local name
    for name in EDGE INPUT B PEER API_TOKEN; do
        [[ $'\n'"$output"$'\n' == *$'\n'"$name"$'\x1fexplicit\n'* ]]
    done
}

@test "secret-declarations: every audited shipped secret has an explicit marker" {
    rubric "suffix fallback does not replace declaration ownership"
    local CLOUDIFY_PKGS_REGISTRY_DIR="${CLOUDIFY_TEST_PKGS_DIR:?stage the register via tests/remote-bats.sh}" entry pkg name markers
    for entry in \
        affine:AFFINE_LINEAR_API_KEY \
        k3s-server:K3S_TOKEN k3s-agent:K3S_TOKEN fixture-split:K3S_TOKEN \
        guacamole:CLOUDIFY_GUACAMOLE_DB_PASSWORD \
        guacamole:CLOUDIFY_GUACAMOLE_ADMIN_PASSWORD \
        guacamole:CLOUDIFY_GUACAMOLE_RDP_PASSWORD \
        xfce:CLOUDIFY_XFCE_USER_PASSWORD \
        youtube-mcp:YT_GOOGLE_CLIENT_SECRET \
        zitadel:CLOUDIFY_ZITADEL_MASTERKEY \
        zitadel:CLOUDIFY_ZITADEL_SESSION_COOKIE_SECRET \
        zitadel:CLOUDIFY_ZITADEL_POSTGRES_PASSWORD; do
        pkg="${entry%%:*}"; name="${entry#*:}"
        step "$pkg: $name"
        markers=$(_cloudify_vars_secret_names "$pkg")
        [[ $'\n'"$markers"$'\n' == *$'\n'"$name"$'\n'* ]]
    done
}
