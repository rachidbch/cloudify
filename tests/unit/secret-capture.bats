#!/usr/bin/env bats
# Capture of deployment inputs into securevault, overwrite, and deletion
# (Secret supply, capture and replay, ADR-047; PRD.md "Capture, overwrite and
# deletion"). sudo, sv and secretspec are stubs: sv keeps what it is given in
# a fake vault that the secretspec stub reads, and every argv lands in $CALLS,
# so a test can prove no value ever reached a command line.

setup() {
    source tests/helpers/common.bash
    setup_test_env
    export HOME="$CLOUDIFY_TMP/home"
    export CLOUDIFY_STATE_DIR="$CLOUDIFY_TMP/state"
    export CLOUDIFY_CREDENTIALS_DIR="$CLOUDIFY_TMP/creds"
    export IVPS_CONFIG_DIR="$CLOUDIFY_TMP/ivps"
    export XDG_RUNTIME_DIR="$CLOUDIFY_TMP/run"
    mkdir -p "$HOME" "$IVPS_CONFIG_DIR"
    source lib/colors.sh && cloudify_setup_colors
    source lib/utils.sh
    source lib/os.sh
    source lib/package-api.sh
    source lib/packages.sh
    source lib/vars.sh
    source lib/deployments.sh
    source lib/state.sh
    source lib/context.sh
    source lib/targets.sh
    source lib/runbooks.sh
    source lib/needs.sh
    export CALLS="$CLOUDIFY_TMP/calls" VAULT="$CLOUDIFY_TMP/vault"
    : > "$CALLS"
    : > "$VAULT"
    local s="$CLOUDIFY_TMP/stubs"
    mkdir -p "$s"
    printf '#!/usr/bin/env bash\necho "sudo $*" >> "$CALLS"\nexec "$@"\n' > "$s/sudo"
    # sv add <path> ... --value-stdin: the value comes on stdin; the fake vault
    # keeps one `path=value` line per entry.
    cat > "$s/sv" <<'STUB'
#!/usr/bin/env bash
echo "sv $*" >> "$CALLS"
case "$1" in
    add) v=$(cat); grep -v "^$2=" "$VAULT" > "$VAULT.n" || true; mv "$VAULT.n" "$VAULT"; printf '%s=%s\n' "$2" "$v" >> "$VAULT" ;;
    delete) grep -v "^$2=" "$VAULT" > "$VAULT.n" || true; mv "$VAULT.n" "$VAULT" ;;
esac
STUB
    # secretspec get NAME -f SPEC ...: the ref path in SPEC is looked up in the vault.
    cat > "$s/secretspec" <<'STUB'
#!/usr/bin/env bash
echo "secretspec $*" >> "$CALLS"
name="$2"; spec="$4"
path=$(grep "^$name = " "$spec" | sed 's/.*item = "\([^"]*\)".*/\1/')
v=$(grep "^$path=" "$VAULT" | cut -d= -f2-)
[[ -n "$v" ]] && { printf '%s' "$v"; exit 0; }
echo "Error: no entry at $path" >&2
exit 1
STUB
    # ivps node path <node>[:<instance>] - the host's directory in the test inventory.
    cat > "$s/ivps" <<'STUB'
#!/usr/bin/env bash
[[ "$1 $2" == "node path" ]] || exit 1
printf '%s/nodes/%s\n' "$IVPS_CONFIG_DIR" "${3/://}"
STUB
    chmod +x "$s"/*
    export PATH="$s:$PATH"
    export CLOUDIFY_LOCAL_PWD=""   # supplied: the optional local sudo read stays out of these tests
    STEPS="$CLOUDIFY_TMP/steps"
    REC="$CLOUDIFY_TMP/recorded"
    : > "$REC"
    mkdir -p "$CLOUDIFY_PKGS_REGISTRY_DIR/web"
    : > "$CLOUDIFY_PKGS_REGISTRY_DIR/web/init.sh"
    printf 'DB_PASSWORD: {required: true, secret: true, why: "open the database"}\n' > "$CLOUDIFY_PKGS_REGISTRY_DIR/web/.remote-vars.yaml"
    printf 'install\x1fweb\x1flocal\n' > "$STEPS"
    # A terminal is simulated by an answers file (empty: nothing typed).
    export CLOUDIFY_GRANT_INPUT="$CLOUDIFY_TMP/answers"
    : > "$CLOUDIFY_GRANT_INPUT"
    unset DB_PASSWORD CLOUDIFY_NO_INPUT CLOUDIFY_NEEDS_CHECKED CLOUDIFY_NEEDS_CAPTURE
}

teardown() {
    teardown_test_env
}

@test "capture: with a terminal a first-supply input is stored with sudo sv add, the value on stdin only" {
    rubric "a deployment input typed or exported once is kept in the vault for replay"
    export DB_PASSWORD=s3cret-first
    cloudify_needs_check "install web" shop default prod "" "$REC" "$STEPS"
    [ "$CLOUDIFY_NEEDS_CAPTURE" = DB_PASSWORD ]
    cloudify_needs_capture shop default prod
    grep -qxF "sudo sv add CLOUDIFY/shop/default/prod/DB_PASSWORD --value-stdin --force --no-prompt --tag cloudify --description cloudify shop/default/prod" "$CALLS"
    grep -qxF "CLOUDIFY/shop/default/prod/DB_PASSWORD=s3cret-first" "$VAULT"
    subrubric "the value is in no argv"
    ! grep -q s3cret "$CALLS" || false
    subrubric "captured once: the list is cleared, so a step's child command never captures again"
    [ -z "${CLOUDIFY_NEEDS_CAPTURE+x}" ]

    subrubric "replay after capture reads from the vault and writes nothing back"
    unset DB_PASSWORD CLOUDIFY_NEEDS_CHECKED
    : > "$CALLS"
    printf 'web\tDB_PASSWORD\n' > "$REC"
    cloudify_needs_check "install web" shop default prod "" "$REC" "$STEPS"
    [ "$DB_PASSWORD" = s3cret-first ]
    [ -z "${CLOUDIFY_NEEDS_CAPTURE:-}" ]
    ! grep -q '^sv add' "$CALLS" || false

    subrubric "a recorded input supplied again from the environment overwrites its entry"
    unset CLOUDIFY_NEEDS_CHECKED
    export DB_PASSWORD=s3cret-new
    cloudify_needs_check "install web" shop default prod "" "$REC" "$STEPS"
    cloudify_needs_capture shop default prod
    grep -qxF "CLOUDIFY/shop/default/prod/DB_PASSWORD=s3cret-new" "$VAULT"
    [ "$(grep -c '^CLOUDIFY/shop/default/prod/DB_PASSWORD=' "$VAULT")" -eq 1 ]
}

@test "capture: a replay whose vault entry is missing refuses, naming it and its path" {
    rubric "until the entry is stored, a replay of that deployment refuses"
    printf 'web\tDB_PASSWORD\n' > "$REC"
    export CLOUDIFY_NO_INPUT=1
    run cloudify_needs_check "install web" shop default prod "" "$REC" "$STEPS"
    [ "$status" -ne 0 ]
    [[ "$output" == *"Could not get DB_PASSWORD from the vault at CLOUDIFY/shop/default/prod/DB_PASSWORD:"* ]]
    [[ "$output" == *"Error: no entry at CLOUDIFY/shop/default/prod/DB_PASSWORD"* ]]
}

@test "capture: without a terminal the run goes on and ends with the store commands, naming no value" {
    rubric "no terminal: no vault write, an exact sudo sv add block at the end"
    export DB_PASSWORD=s3cret-batch CLOUDIFY_NO_INPUT=1
    cloudify_needs_check "install web" shop default prod "" "$REC" "$STEPS"
    cloudify_needs_capture shop default prod
    [ ! -s "$CALLS" ]
    run cloudify_needs_store_block
    [ "$status" -eq 0 ]
    [[ "$output" == *"A replay of shop/default/prod refuses until the owner stores these secrets in the vault"* ]]
    [[ "$output" == *"printf %s \"\$DB_PASSWORD\" | sudo sv add CLOUDIFY/shop/default/prod/DB_PASSWORD --value-stdin --force --no-prompt --tag cloudify --description 'cloudify shop/default/prod'"* ]]
    [[ "$output" != *s3cret* ]]
    subrubric "a run that stored everything prints nothing"
    _CLOUDIFY_NEEDS_STORE=()
    run cloudify_needs_store_block
    [ -z "$output" ]
}

@test "prompt: with a terminal a missing first-supply input is typed twice, hidden, then captured" {
    rubric "first supply is the environment, then a hidden prompt typed twice"
    printf 'typed-1\ntyped-1\n' > "$CLOUDIFY_GRANT_INPUT"
    cloudify_needs_check "install web" shop default prod "" "$REC" "$STEPS" 2> "$CLOUDIFY_TMP/err"
    [ "$DB_PASSWORD" = typed-1 ]
    [ "$CLOUDIFY_NEEDS_CAPTURE" = DB_PASSWORD ]
    grep -q "DB_PASSWORD - to open the database" "$CLOUDIFY_TMP/err"
    ! grep -q typed-1 "$CLOUDIFY_TMP/err" || false

    subrubric "two different entries ask again"
    unset DB_PASSWORD CLOUDIFY_NEEDS_CHECKED CLOUDIFY_NEEDS_CAPTURE
    printf 'a\nb\ntyped-2\ntyped-2\n' > "$CLOUDIFY_GRANT_INPUT"
    cloudify_needs_check "install web" shop default prod "" "$REC" "$STEPS" 2> "$CLOUDIFY_TMP/err"
    [ "$DB_PASSWORD" = typed-2 ]
    grep -q "The two entries differ" "$CLOUDIFY_TMP/err"

    subrubric "nothing typed refuses, nothing changed"
    unset DB_PASSWORD CLOUDIFY_NEEDS_CHECKED CLOUDIFY_NEEDS_CAPTURE
    : > "$CLOUDIFY_GRANT_INPUT"
    run cloudify_needs_check "install web" shop default prod "" "$REC" "$STEPS"
    [ "$status" -ne 0 ]
    [[ "$output" == *"First supply: set DB_PASSWORD and re-run."* ]]
}

@test "capture: an optional first-supply input absent stays absent; a working secret is never captured" {
    rubric "only deployment inputs Cloudify was given are stored"
    printf 'API_KEY: {secret: true, why: "call the API"}\n' > "$CLOUDIFY_PKGS_REGISTRY_DIR/web/.remote-vars.yaml"
    printf 'install\x1fweb\x1fremote\n' > "$STEPS"
    unset API_KEY
    export CLOUDIFY_REMOTE_PWD=sudo-env
    cloudify_needs_check "install web" shop default prod "" "$REC" "$STEPS"
    [ -z "${CLOUDIFY_NEEDS_CAPTURE:-}" ]
}

# deployment <app> <flavor> <name> NAME... - a manifest and one package record
# on host cloudai:box holding NAME... as **** markers.
deployment() {
    local app="$1" flavor="$2" name="$3" n json="{}"
    shift 3
    for n in "$@"; do json=$(jq -c --arg k "$n" '.[$k] = "****"' <<< "$json"); done
    local b="$CLOUDIFY_TMP/b.tsv"
    printf 'server\tcloudai:box\tcloudai\tbox\tbox\n' > "$b"
    cloudify_manifest_write "$app" "$flavor" "$name" "" 0123456789abcdef0123456789abcdef01234567 false "$b"
    local d="$IVPS_CONFIG_DIR/nodes/cloudai/box/deployments/$app/$flavor/$name/packages/web/default"
    mkdir -p "$d"
    jq '{schema_version: 1, target: "server", revision: 1, version: "1.0", user_forced: []} + . + {PORT: "80"}' <<< "$json" > "$d/state.json"
}

@test "delete: deployment delete removes the vault entries of its recorded secret names" {
    rubric "deleting a deployment deletes its entries, enumerated from the records' **** names"
    deployment shop default prod DB_PASSWORD API_KEY
    printf 'CLOUDIFY/shop/default/prod/DB_PASSWORD=x\nCLOUDIFY/other/default/prod/DB_PASSWORD=y\n' > "$VAULT"
    run cloudify_deployment_delete shop default prod
    [ "$status" -eq 0 ]
    grep -qxF "sudo sv delete CLOUDIFY/shop/default/prod/API_KEY --force" "$CALLS"
    grep -qxF "sudo sv delete CLOUDIFY/shop/default/prod/DB_PASSWORD --force" "$CALLS"
    [ "$(cat "$VAULT")" = "CLOUDIFY/other/default/prod/DB_PASSWORD=y" ]
    [ "$(grep -c '^sudo sv delete' "$CALLS")" -eq 2 ]

    subrubric "without a terminal the sudo sv delete commands are printed, nothing is called"
    : > "$CALLS"
    deployment shop default dev DB_PASSWORD
    export CLOUDIFY_NO_INPUT=1
    run cloudify_deployment_delete shop default dev
    [ "$status" -eq 0 ]
    [[ "$output" == *"sudo sv delete CLOUDIFY/shop/default/dev/DB_PASSWORD --force"* ]]
    [ ! -s "$CALLS" ]
}

@test "router: a bare install without a terminal stores nothing, ends with the store block, and logs no value" {
    rubric "the whole bare path: name minted, block at exit, no value in output or log"
    run env HOME="$HOME" CLOUDIFY_STATE_DIR="$CLOUDIFY_STATE_DIR" \
        CLOUDIFY_CREDENTIALS_DIR="$CLOUDIFY_CREDENTIALS_DIR" IVPS_CONFIG_DIR="$IVPS_CONFIG_DIR" \
        CLOUDIFY_TMP_ROOT="$CLOUDIFY_TMP/root" XDG_RUNTIME_DIR="$XDG_RUNTIME_DIR" \
        CLOUDIFY_SKIPCREDENTIALS=true CLOUDIFY_DISABLE_COLORS=true PATH="$PATH" CALLS="$CALLS" VAULT="$VAULT" \
        DB_PASSWORD=s3cret-router \
        bash "$CLOUDIFY_SCRIPT_DIR/cloudify" --no-input install web
    printf 'router output:\n%s\n' "$output"
    [ "$status" -eq 0 ]
    [[ "$output" == *"A replay of _direct/direct/web refuses until the owner stores these secrets in the vault"* ]]
    [[ "$output" == *"sudo sv add CLOUDIFY/_direct/direct/web/DB_PASSWORD --value-stdin"* ]]
    [[ "$output" != *s3cret* ]]
    ! grep -rq s3cret "$CLOUDIFY_TMP/root" || false
    ! grep -q '^sv ' "$CALLS" || false
}

@test "secret set: a host-generated secret is stored in the vault and recorded as **** on the records that declare it" {
    rubric "cloudify deployment secret set writes the entry and records the name, never the value"
    deployment shop default prod
    mkdir -p "$CLOUDIFY_PKGS_REGISTRY_DIR/other"
    : > "$CLOUDIFY_PKGS_REGISTRY_DIR/other/init.sh"
    local d="$IVPS_CONFIG_DIR/nodes/cloudai/box/deployments/shop/default/prod/packages"
    mkdir -p "$d/other/default"
    printf '{"schema_version": 1, "target": "server", "revision": 1, "version": "1.0", "user_forced": [], "PORT": "81"}\n' > "$d/other/default/state.json"
    local before
    before=$(jq -c . "$d/other/default/state.json")
    printf 'gen-s3cret\ngen-s3cret\n' > "$CLOUDIFY_GRANT_INPUT"
    run cloudify_deployment_secret_set shop/default/prod DB_PASSWORD
    printf 'out:\n%s\n' "$output"
    [ "$status" -eq 0 ]
    grep -qxF "CLOUDIFY/shop/default/prod/DB_PASSWORD=gen-s3cret" "$VAULT"
    [ "$(jq -r .DB_PASSWORD "$d/web/default/state.json")" = "****" ]
    [ "$(jq -r .PORT "$d/web/default/state.json")" = 80 ]
    subrubric "a package that does not declare the name is untouched"
    [ "$(jq -c . "$d/other/default/state.json")" = "$before" ]
    subrubric "the value is in no argv, record, event or output"
    ! grep -q gen-s3cret "$CALLS" || false
    ! grep -rq gen-s3cret "$IVPS_CONFIG_DIR" "$CLOUDIFY_STATE_DIR" "$HOME" || false
    [[ "$output" != *gen-s3cret* ]]
    subrubric "the event is a secret-set transition carrying only the **** marker"
    local ev
    ev=$(find "$HOME/.local/state/cloudify/events" -name '*.json' -exec jq -c 'select(.command_kind=="secret-set") | .values' {} \;)
    [ "$ev" = '{"DB_PASSWORD":"****"}' ]

    subrubric "a replay now asks the vault for it"
    unset DB_PASSWORD CLOUDIFY_NEEDS_CHECKED
    cloudify_needs_recorded "$IVPS_CONFIG_DIR/nodes/cloudai/box/deployments" shop default prod > "$REC"
    cloudify_needs_check "install web" shop default prod "" "$REC" "$STEPS"
    [ "$DB_PASSWORD" = gen-s3cret ]
}

@test "secret set: a name no package of the deployment declares secret is refused before any write" {
    rubric "the command records only what a package declares"
    deployment shop default prod
    export NOPE=x
    run cloudify_deployment_secret_set shop/default/prod NOPE
    [ "$status" -ne 0 ]
    [[ "$output" == *"no package of shop/default/prod declares NOPE as a secret"* ]]
    [ ! -s "$CALLS" ]
    subrubric "without a terminal and no value in the environment it says to set it"
    unset DB_PASSWORD
    export CLOUDIFY_NO_INPUT=1
    run cloudify_deployment_secret_set shop/default/prod DB_PASSWORD
    [ "$status" -ne 0 ]
    [[ "$output" == *"set DB_PASSWORD and re-run"* ]]
}
