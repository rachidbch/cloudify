#!/usr/bin/env bats
# A run's secret needs and `cloudify --needed-secrets` (Secret supply, capture
# and replay, ADR-047; PRD.md "Computing a run's needs").

setup() {
    source tests/helpers/common.bash
    setup_test_env
    export HOME="$CLOUDIFY_TMP/home"
    export CLOUDIFY_STATE_DIR="$CLOUDIFY_TMP/state"
    export CLOUDIFY_CREDENTIALS_DIR="$CLOUDIFY_TMP/creds"
    export IVPS_CONFIG_DIR="$CLOUDIFY_TMP/ivps"
    mkdir -p "$HOME"
    source lib/colors.sh && cloudify_setup_colors
    source lib/utils.sh
    source lib/os.sh
    source lib/package-api.sh
    source lib/packages.sh
    source lib/vars.sh
    source lib/state.sh
    source lib/context.sh
    source lib/targets.sh
    source lib/runbooks.sh
    source lib/needs.sh
    # Calls to the secret tools land in a log, so a test can prove none happened.
    export CALLS="$CLOUDIFY_TMP/calls"
    : > "$CALLS"
    mkdir -p "$CLOUDIFY_TMP/stubs"
    local t
    for t in secretspec sv ivps; do
        printf '#!/usr/bin/env bash\necho "%s $*" >> "%s"\nexit 1\n' "$t" "$CALLS" > "$CLOUDIFY_TMP/stubs/$t"
        chmod +x "$CLOUDIFY_TMP/stubs/$t"
    done
    export PATH="$CLOUDIFY_TMP/stubs:$PATH"
    # Supplied (empty = passwordless sudo): the optional local sudo password is
    # not read from the vault unless a test unsets it.
    export CLOUDIFY_LOCAL_PWD=""
    STEPS="$CLOUDIFY_TMP/steps"
    REC="$CLOUDIFY_TMP/recorded"
    : > "$REC"
}

teardown() {
    teardown_test_env
}

# pkg <name> [dep...] - an install recipe that only depends on its deps.
pkg() {
    local name="$1" d
    shift
    mkdir -p "$CLOUDIFY_PKGS_REGISTRY_DIR/$name"
    : > "$CLOUDIFY_PKGS_REGISTRY_DIR/$name/init.sh"
    for d in "$@"; do printf 'pkg_depends %s\n' "$d" >> "$CLOUDIFY_PKGS_REGISTRY_DIR/$name/init.sh"; done
}

field() { # field <row> <n> - the n-th \x1f field of one need row
    printf '%s' "$1" | cut -d$'\x1f' -f"$2"
}

@test "needs: a mapped package secret becomes the runbook input, with the deployment's vault path" {
    rubric "a secret need on a mapped package variable is a need on the runbook input"
    pkg web
    printf 'DB_PASSWORD: {required: true, secret: true, why: "open the database"}\nPORT: {default: "80"}\n' \
        > "$CLOUDIFY_PKGS_REGISTRY_DIR/web/.remote-vars.yaml"
    printf 'install\x1fweb\x1flocal\n' > "$STEPS"
    run cloudify_needs_compute shop default prod "DB_PASSWORD=APP_DB" "$REC" "$STEPS"
    [ "$status" -eq 0 ]
    # A local install also lists the owner's optional local sudo password.
    [ "${#lines[@]}" -eq 2 ]
    [ "$(field "${lines[0]}" 1)" = CLOUDIFY_LOCAL_PWD ]
    [ "$(field "${lines[1]}" 1)" = APP_DB ]
    [ "$(field "${lines[1]}" 2)" = "open the database" ]
    [ "$(field "${lines[1]}" 3)" = false ]
    [ "$(field "${lines[1]}" 4)" = first ]
    [ "$(field "${lines[1]}" 5)" = CLOUDIFY/shop/default/prod/APP_DB ]
}

@test "needs: a verify whose packages do not need a secret lists none" {
    rubric "a command never needs a secret its packages do not declare for it"
    pkg web
    printf 'DB_PASSWORD: {required: true, secret: true, why: "open the database"}\n' \
        > "$CLOUDIFY_PKGS_REGISTRY_DIR/web/.remote-vars.yaml"
    printf 'verify\x1fweb\x1flocal\n' > "$STEPS"
    run cloudify_needs_compute shop default prod "" "$REC" "$STEPS"
    [ "$status" -eq 0 ]
    [ -z "$output" ]

    subrubric "a secret declared for verify is listed for verify"
    printf 'DB_PASSWORD: {required: true, secret: true, why: "x", needed_for: [verify]}\n' \
        > "$CLOUDIFY_PKGS_REGISTRY_DIR/web/.remote-vars.yaml"
    run cloudify_needs_compute shop default prod "" "$REC" "$STEPS"
    [ "$(field "$output" 1)" = DB_PASSWORD ]
}

@test "needs: an optional first-supply secret is optional; the same secret once recorded is required" {
    rubric "optional secrets matter only at first supply; a recorded one is a replay supply from the vault"
    pkg web
    printf 'API_KEY: {secret: true, why: "call the API"}\n' > "$CLOUDIFY_PKGS_REGISTRY_DIR/web/.remote-vars.yaml"
    printf 'configure\x1fweb\x1flocal\n' > "$STEPS"
    run cloudify_needs_compute shop default prod "" "$REC" "$STEPS"
    row=$(printf '%s\n' "$output" | grep '^API_KEY')
    [ "$(field "$row" 3)" = true ]
    [ "$(field "$row" 4)" = first ]

    printf 'web\tAPI_KEY\n' > "$REC"
    run cloudify_needs_compute shop default prod "" "$REC" "$STEPS"
    row=$(printf '%s\n' "$output" | grep '^API_KEY')
    [ "$(field "$row" 3)" = false ]
    [ "$(field "$row" 4)" = replay ]
    [ "$(field "$row" 5)" = CLOUDIFY/shop/default/prod/API_KEY ]
}

@test "needs: dependencies count, a name is listed once, and a remote target adds the working secret" {
    rubric "the whole run's needs: packages with their dependencies plus Cloudify's own secrets"
    pkg base
    pkg app base
    printf 'BASE_TOKEN: {required: true, secret: true, why: "pull the base image"}\n' > "$CLOUDIFY_PKGS_REGISTRY_DIR/base/.remote-vars.yaml"
    printf 'BASE_TOKEN: {required: true, secret: true, why: "same token"}\n' > "$CLOUDIFY_PKGS_REGISTRY_DIR/app/.remote-vars.yaml"
    printf 'install\x1fapp\x1fremote\n' > "$STEPS"
    run cloudify_needs_compute _direct direct "" "" "$REC" "$STEPS"
    [ "$status" -eq 0 ]
    [ "${#lines[@]}" -eq 2 ]
    [ "$(field "${lines[0]}" 1)" = CLOUDIFY_REMOTE_PWD ]
    [ "$(field "${lines[0]}" 4)" = working ]
    [ "$(field "${lines[0]}" 5)" = CLOUDIFY/credentials/CLOUDIFY_REMOTE_PWD ]
    [ "$(field "${lines[1]}" 1)" = BASE_TOKEN ]
    subrubric "a deployment not named yet has no vault path for its inputs"
    [ "$(field "${lines[1]}" 5)" = "" ]
}

@test "needs: the recorded names are the **** values of the deployment's package records" {
    rubric "replay supply is decided by the records, read from local files only"
    local root="$CLOUDIFY_TMP/inv/deployments"
    mkdir -p "$root/shop/default/prod/packages/web/default"
    printf '{"API_KEY": "****", "PORT": "80"}\n' > "$root/shop/default/prod/packages/web/default/state.json"
    run cloudify_needs_recorded "$root" shop default prod
    [ "$status" -eq 0 ]
    [ "$output" = "$(printf 'web\tAPI_KEY')" ]
}

@test "needs: the records are read only when a selected step's package declares a secret for it" {
    rubric "a run whose packages need no secret never reads records or the inventory"
    pkg base
    pkg web base
    printf 'verify\x1fweb\x1fremote\nshell\x1f\x1fremote\n' > "$STEPS"
    run cloudify_needs_steps_declare_secrets "$STEPS"
    [ "$status" -ne 0 ]
    subrubric "a secret declared for another command does not count"
    printf 'TOKEN: {required: true, secret: true, why: "x"}\n' > "$CLOUDIFY_PKGS_REGISTRY_DIR/base/.remote-vars.yaml"
    run cloudify_needs_steps_declare_secrets "$STEPS"
    [ "$status" -ne 0 ]
    subrubric "a dependency's secret for the step's command counts"
    printf 'install\x1fweb\x1fremote\n' >> "$STEPS"
    run cloudify_needs_steps_declare_secrets "$STEPS"
    [ "$status" -eq 0 ]
}

run_router() {
    run env HOME="$HOME" CLOUDIFY_STATE_DIR="$CLOUDIFY_STATE_DIR" \
        CLOUDIFY_CREDENTIALS_DIR="$CLOUDIFY_CREDENTIALS_DIR" IVPS_CONFIG_DIR="$IVPS_CONFIG_DIR" \
        CLOUDIFY_TMP_ROOT="$CLOUDIFY_TMP/root" CLOUDIFY_RUNBOOKS_DIR="$CLOUDIFY_TMP/runbooks" \
        CLOUDIFY_SKIPCREDENTIALS=true CLOUDIFY_DISABLE_COLORS=true PATH="$PATH" \
        bash "$CLOUDIFY_SCRIPT_DIR/cloudify" "$@"
    printf 'router output:\n%s\n' "$output"   # shown by bats on failure
}

@test "flag: --needed-secrets prints a bare command's needs, calls no secret tool and writes nothing" {
    rubric "cloudify --needed-secrets contacts nothing and changes nothing"
    pkg web
    printf 'DB_PASSWORD: {required: true, secret: true, why: "open the database"}\n' > "$CLOUDIFY_PKGS_REGISTRY_DIR/web/.remote-vars.yaml"
    run_router --needed-secrets --on box install web
    [ "$status" -eq 0 ]
    [[ "${lines[0]}" == "cloudify --on box install web needs:" ]]
    [[ "$output" == *"CLOUDIFY_REMOTE_PWD - to run sudo on the target host"* ]]
    [[ "$output" == *"DB_PASSWORD - to open the database [first supply: environment, then a prompt]"* ]]
    [[ "$output" == *"Grant: sudo sv grant CLOUDIFY/credentials/CLOUDIFY_REMOTE_PWD -t 300"* ]]

    subrubric "no secretspec, sv or ivps call; no log, no state"
    [ ! -s "$CALLS" ]
    [ ! -e "$CLOUDIFY_TMP/root/logs" ]
    [ ! -e "$CLOUDIFY_STATE_DIR" ]

    subrubric "--json carries the same needs"
    run_router --needed-secrets --on box install web --json
    [ "$status" -eq 0 ]
    [ "$(printf '%s' "$output" | jq -r '[.secrets[].name] | join(",")')" = "CLOUDIFY_REMOTE_PWD,DB_PASSWORD" ]
    [ "$(printf '%s' "$output" | jq -r '.secrets[1].supply')" = first ]
    [ "$(printf '%s' "$output" | jq -r '.grant')" = "sudo sv grant CLOUDIFY/credentials/CLOUDIFY_REMOTE_PWD -t 300" ]

    subrubric "a local command whose package needs nothing for it needs no secrets"
    run_router --needed-secrets verify web
    [ "$status" -eq 0 ]
    [ "$output" = "cloudify verify web needs no secrets." ]
}

@test "flag: --needed-secrets on app run maps package secrets to runbook inputs" {
    rubric "the runbook's selected steps and map decide the names"
    pkg web
    printf 'DB_PASSWORD: {required: true, secret: true, why: "open the database"}\n' > "$CLOUDIFY_PKGS_REGISTRY_DIR/web/.remote-vars.yaml"
    mkdir -p "$CLOUDIFY_TMP/runbooks/shop/default"
    cat > "$CLOUDIFY_TMP/runbooks/shop/default/runbook.md" <<'EOF'
---
targets: guest
inputs: APP_DB
map: DB_PASSWORD=APP_DB
---

```bash step=install target=guest pkg=web
cloudify --on "$TARGET_GUEST" install web
```
EOF
    run_router --needed-secrets app run shop --name prod
    [ "$status" -eq 0 ]
    [[ "$output" == *"APP_DB - to open the database [first supply: environment, then a prompt; stored at CLOUDIFY/shop/default/prod/APP_DB]"* ]]
    [[ "$output" != *"DB_PASSWORD -"* ]]
    [ ! -s "$CALLS" ]
}

# --- the needs check: environment, then one secretspec get per missing name ---

# stub_secretspec - a secretspec that logs each call and keeps the spec it was
# given; it returns NAME's value from $VALUES (NAME=value lines) and, when
# $NEED_TOKEN is set, only once SV_TOKENS carries that token. Otherwise it
# fails with an error text the refusal must show verbatim.
stub_secretspec() {
    export VALUES="$CLOUDIFY_TMP/values" LAST_SPEC="$CLOUDIFY_TMP/last-spec"
    : > "$VALUES"
    cat > "$CLOUDIFY_TMP/stubs/secretspec" <<'STUB'
#!/usr/bin/env bash
echo "secretspec $*" >> "$CALLS"
name="$2"; spec="$4"
cp "$spec" "$LAST_SPEC"
v=$(grep "^$name=" "$VALUES" | cut -d= -f2-)
if [[ -n "$v" && ( -z "${NEED_TOKEN:-}" || " ${SV_TOKENS:-} " == *" $NEED_TOKEN "* ) ]]; then
    printf '%s' "$v"; exit 0
fi
echo "Error: interaction required for $name" >&2
exit 1
STUB
    chmod +x "$CLOUDIFY_TMP/stubs/secretspec"
}

gets() { grep -c '^secretspec get' "$CALLS" || true; }

@test "check: a needed name already in the environment is used as is - no secretspec call" {
    rubric "environment first: a run whose secrets are all set contacts nothing"
    stub_secretspec
    pkg web
    printf 'DB_PASSWORD: {required: true, secret: true, why: "open the database"}\n' > "$CLOUDIFY_PKGS_REGISTRY_DIR/web/.remote-vars.yaml"
    printf 'install\x1fweb\x1fremote\n' > "$STEPS"
    export DB_PASSWORD=from-env CLOUDIFY_REMOTE_PWD=sudo-env
    cloudify_needs_check "install web" _direct direct "" "" "$REC" "$STEPS"
    [ "$(gets)" -eq 0 ]
    [ "$CLOUDIFY_NEEDS_CHECKED" = 1 ]

    subrubric "a working secret set to empty is supplied (passwordless sudo), a package secret is not"
    unset CLOUDIFY_NEEDS_CHECKED
    export CLOUDIFY_REMOTE_PWD="" CLOUDIFY_NO_INPUT=1
    run cloudify_needs_check "install web" _direct direct "" "" "$REC" "$STEPS"
    [ "$status" -eq 0 ]
    [ "$(gets)" -eq 0 ]
    export DB_PASSWORD=""
    run cloudify_needs_check "install web" _direct direct "" "" "$REC" "$STEPS"
    [ "$status" -ne 0 ]
    [[ "$output" == *"First supply: set DB_PASSWORD and re-run."* ]]
}

@test "check: one secretspec get per missing vault name, through a ref to its path; values exported" {
    rubric "missing working and replay secrets are read one key at a time from securevault grants"
    stub_secretspec
    pkg web
    printf 'API_KEY: {secret: true, why: "call the API"}\n' > "$CLOUDIFY_PKGS_REGISTRY_DIR/web/.remote-vars.yaml"
    printf 'web\tAPI_KEY\n' > "$REC"
    printf 'configure\x1fweb\x1fremote\n' > "$STEPS"
    printf 'CLOUDIFY_REMOTE_PWD=sudo-vault\nAPI_KEY=api-vault\n' > "$VALUES"
    unset CLOUDIFY_REMOTE_PWD API_KEY
    export XDG_RUNTIME_DIR="$CLOUDIFY_TMP/run"
    cloudify_needs_check "configure web" shop default prod "" "$REC" "$STEPS"
    [ "$CLOUDIFY_REMOTE_PWD" = sudo-vault ]
    [ "$API_KEY" = api-vault ]
    [ "$(gets)" -eq 2 ]
    grep -q -- '--provider securevault://grants' "$CALLS"
    grep -q -- '--caller cloudify' "$CALLS"
    grep -qF 'API_KEY = { description = "cloudify", required = false, ref = { item = "CLOUDIFY/shop/default/prod/API_KEY" } }' "$LAST_SPEC"
    grep -qF 'ref = { item = "CLOUDIFY/credentials/CLOUDIFY_REMOTE_PWD" }' "$LAST_SPEC"
    [ "$SV_TOKENS_FILE" = "$XDG_RUNTIME_DIR/securevault/cloudify-tokens" ]
    subrubric "the per-run spec file is gone after the check"
    [ -z "$(find "${CLOUDIFY_CONTEXT_DIR:-/tmp}" -maxdepth 1 -name '.needs-spec-*' -newer "$STEPS" 2>/dev/null)" ]
}

@test "check: without a terminal a missing needed secret refuses, naming it, why, the vault error, the grant and the exact re-run" {
    rubric "refuse before any side effect with ivps's block (ADR-047)"
    stub_secretspec
    pkg web
    printf 'DB_PASSWORD: {required: true, secret: true, why: "open the database"}\n' > "$CLOUDIFY_PKGS_REGISTRY_DIR/web/.remote-vars.yaml"
    printf 'install\x1fweb\x1fremote\n' > "$STEPS"
    unset CLOUDIFY_REMOTE_PWD DB_PASSWORD
    export CLOUDIFY_NO_INPUT=1 XDG_RUNTIME_DIR="$CLOUDIFY_TMP/run"
    _CLOUDIFY_ARGV=(--on box install web)
    run cloudify_needs_check "install web" _direct direct "" "" "$REC" "$STEPS"
    [ "$status" -ne 0 ]
    [[ "$output" == *"cloudify install web needs secrets it could not get. Nothing was changed."* ]]
    [[ "$output" == *"CLOUDIFY_REMOTE_PWD - to run sudo on the target host"* ]]
    [[ "$output" == *"Could not get CLOUDIFY_REMOTE_PWD from the vault at CLOUDIFY/credentials/CLOUDIFY_REMOTE_PWD:"* ]]
    [[ "$output" == *"Error: interaction required for CLOUDIFY_REMOTE_PWD"* ]]
    [[ "$output" == *"sudo sv grant CLOUDIFY/credentials/CLOUDIFY_REMOTE_PWD -t 300"* ]]
    [[ "$output" == *"$XDG_RUNTIME_DIR/securevault/cloudify-tokens (mode 0600)"* ]]
    [[ "$output" == *"SV_TOKEN=<token> cloudify --on box install web"* ]]
    subrubric "a first-supply input is never read from the vault: set it and re-run"
    [[ "$output" == *"DB_PASSWORD - to open the database"* ]]
    [[ "$output" == *"First supply: set DB_PASSWORD and re-run."* ]]
    ! grep -q 'get DB_PASSWORD' "$CALLS" || false
    [ "$(gets)" -eq 1 ]
}

@test "check: an optional first-supply secret that is absent is skipped" {
    rubric "optional secrets are used when present and never asked for"
    stub_secretspec
    pkg web
    printf 'API_KEY: {secret: true, why: "call the API"}\n' > "$CLOUDIFY_PKGS_REGISTRY_DIR/web/.remote-vars.yaml"
    printf 'install\x1fweb\x1flocal\n' > "$STEPS"
    unset API_KEY
    export CLOUDIFY_NO_INPUT=1
    run cloudify_needs_check "install web" _direct direct "" "" "$REC" "$STEPS"
    [ "$status" -eq 0 ]
    [ "$(gets)" -eq 0 ]
}

@test "check: verify and uninstall complete with recorded secrets they do not need" {
    rubric "a verify or uninstall is never refused for a secret it does not use"
    stub_secretspec
    pkg web
    printf 'DB_PASSWORD: {required: true, secret: true, why: "open the database"}\n' > "$CLOUDIFY_PKGS_REGISTRY_DIR/web/.remote-vars.yaml"
    printf 'web\tDB_PASSWORD\n' > "$REC"
    printf 'verify\x1fweb\x1flocal\nuninstall\x1fweb\x1flocal\n' > "$STEPS"
    unset DB_PASSWORD
    export CLOUDIFY_NO_INPUT=1
    run cloudify_needs_check "verify web" shop default prod "" "$REC" "$STEPS"
    [ "$status" -eq 0 ]
    [ "$(gets)" -eq 0 ]
}

@test "check: with a terminal the wait takes a pasted token and fetches only what is missing; q aborts" {
    rubric "ivps's bounded wait: grant, paste, retry the missing key only"
    stub_secretspec
    printf 'shell\x1f\x1fremote\n' > "$STEPS"
    printf 'CLOUDIFY_REMOTE_PWD=sudo-vault\n' > "$VALUES"
    unset CLOUDIFY_REMOTE_PWD CLOUDIFY_NO_INPUT SV_TOKENS
    export NEED_TOKEN=sv_abc123 CLOUDIFY_GRANT_WAIT=5 XDG_RUNTIME_DIR="$CLOUDIFY_TMP/run"
    printf 'here it is: SV_TOKEN=sv_abc123\n' > "$CLOUDIFY_TMP/answers"
    export CLOUDIFY_GRANT_INPUT="$CLOUDIFY_TMP/answers"
    cloudify_needs_check "shell" _direct direct "" "" "$REC" "$STEPS" 2> "$CLOUDIFY_TMP/err"
    [ "$CLOUDIFY_REMOTE_PWD" = sudo-vault ]
    [ "$(gets)" -eq 2 ]
    grep -q 'is waiting for secrets from the vault' "$CLOUDIFY_TMP/err"
    subrubric "the token file exists, mode 0600, before the user needs it"
    [ "$(stat -c %a "$XDG_RUNTIME_DIR/securevault/cloudify-tokens")" = 600 ]

    subrubric "q aborts, nothing changed"
    unset CLOUDIFY_REMOTE_PWD CLOUDIFY_NEEDS_CHECKED SV_TOKENS
    printf 'q\n' > "$CLOUDIFY_TMP/answers"
    run cloudify_needs_check "shell" _direct direct "" "" "$REC" "$STEPS"
    [ "$status" -ne 0 ]
    [[ "$output" == *"Aborted. Nothing was changed."* ]]
}

@test "router: a bare command missing a needed secret refuses before any side effect" {
    rubric "the check runs before the deployment name is allocated and before the recipe"
    pkg web
    printf 'touch "%s"\n' "$CLOUDIFY_TMP/recipe-ran" > "$CLOUDIFY_PKGS_REGISTRY_DIR/web/init.sh"
    printf 'DB_PASSWORD: {required: true, secret: true, why: "open the database"}\n' > "$CLOUDIFY_PKGS_REGISTRY_DIR/web/.remote-vars.yaml"
    run_router --no-input install web
    [ "$status" -ne 0 ]
    [[ "$output" == *"cloudify install web needs secrets it could not get. Nothing was changed."* ]]
    [[ "$output" == *"First supply: set DB_PASSWORD and re-run."* ]]
    [ ! -e "$CLOUDIFY_TMP/recipe-ran" ]
    [ ! -e "$CLOUDIFY_STATE_DIR" ]
    [ ! -s "$CALLS" ]
}

@test "check: without secretspec the refusal says so, and re-runs the command it was given" {
    rubric "a missing secretspec is named plainly, never as a shell error"
    rm -f "$CLOUDIFY_TMP/stubs/secretspec"
    local d p=""
    IFS=: read -ra _dirs <<< "$PATH"
    for d in "${_dirs[@]}"; do [[ -x "$d/secretspec" ]] || p+="${p:+:}$d"; done
    PATH="$p"
    ! command -v secretspec || false
    printf 'shell\x1f\x1fremote\n' > "$STEPS"
    unset CLOUDIFY_REMOTE_PWD _CLOUDIFY_ARGV
    export CLOUDIFY_NO_INPUT=1
    run cloudify_needs_check "shell" _direct direct "" "" "$REC" "$STEPS"
    [ "$status" -ne 0 ]
    [[ "$output" == *"secretspec is not installed (https://secretspec.dev)"* ]]
    [[ "$output" != *"command not found"* ]]
    [[ "$output" == *"SV_TOKEN=<token> cloudify shell"* ]]
}

@test "working: a package that clones a private repo declares its git token; one that does not never asks" {
    rubric "git tokens are declared by the packages that clone (ADR-047), as working secrets"
    pkg cloner
    pkg plain
    pkg app cloner
    cat > "$CLOUDIFY_PKGS_REGISTRY_DIR/cloner/secret-needs.yaml" <<'YAML'
github-token: &github-token
  key: CLOUDIFY_GITHUB_READONLY_TOKEN
  why: clone the private cloner repository from GitHub
commands:
  install: [*github-token]

YAML
    printf 'install\x1fapp\x1flocal\n' > "$STEPS"
    run cloudify_needs_compute _direct direct "" "" "$REC" "$STEPS"
    [ "$status" -eq 0 ]
    subrubric "a dependency's token counts; it is a working secret at the credentials path"
    local row
    row=$(printf '%s\n' "$output" | grep '^CLOUDIFY_GITHUB_READONLY_TOKEN')
    [ "$(field "$row" 4)" = working ]
    [ "$(field "$row" 5)" = CLOUDIFY/credentials/CLOUDIFY_GITHUB_READONLY_TOKEN ]
    [ "$(field "$row" 3)" = false ]
    subrubric "verify does not clone: no token"
    printf 'verify\x1fapp\x1flocal\n' > "$STEPS"
    run cloudify_needs_compute _direct direct "" "" "$REC" "$STEPS"
    [[ "$output" != *CLOUDIFY_GITHUB_READONLY_TOKEN* ]]
    subrubric "a package that does not clone never asks for it"
    printf 'install\x1fplain\x1flocal\n' > "$STEPS"
    run cloudify_needs_compute _direct direct "" "" "$REC" "$STEPS"
    [[ "$output" != *CLOUDIFY_GITHUB_READONLY_TOKEN* ]]

    subrubric "the cloning install refuses without the token, naming it and its credentials path"
    printf 'install\x1fapp\x1flocal\n' > "$STEPS"
    unset CLOUDIFY_GITHUB_READONLY_TOKEN
    export CLOUDIFY_NO_INPUT=1 XDG_RUNTIME_DIR="$CLOUDIFY_TMP/run"
    run cloudify_needs_check "install app" _direct direct "" "" "$REC" "$STEPS"
    [ "$status" -ne 0 ]
    [[ "$output" == *"CLOUDIFY_GITHUB_READONLY_TOKEN - to clone the private cloner repository from GitHub"* ]]
    [[ "$output" == *"sudo sv grant CLOUDIFY/credentials/CLOUDIFY_GITHUB_READONLY_TOKEN -t 300"* ]]
    subrubric "never captured: a working secret is the owner's, not the deployment's"
    export CLOUDIFY_GITHUB_READONLY_TOKEN=tok
    cloudify_needs_check "install app" _direct direct "" "" "$REC" "$STEPS"
    [ -z "${CLOUDIFY_NEEDS_CAPTURE:-}" ]
}

@test "working: the shipped cloning packages declare their tokens" {
    rubric "affine, play and pi-pocket clone private GitHub repos, dotfiles a private GitLab one"
    local p real="${CLOUDIFY_TEST_PKGS_DIR:?stage the register via tests/remote-bats.sh}"
    for p in affine play pi-pocket; do
        CLOUDIFY_PKGS_REGISTRY_DIR="$real" run _cloudify_needs_working install remote "$real/$p/secret-needs.yaml"
        [ "$status" -eq 0 ]
        [[ "$output" == CLOUDIFY_GITHUB_READONLY_TOKEN$'\x1f'* ]]
    done
    run _cloudify_needs_working install remote "$real/dotfiles/secret-needs.yaml"
    [[ "$output" == CLOUDIFY_GITLABPWD$'\x1f'* ]]
    subrubric "a public clone needs no token"
    [ ! -e "$real/fzf/secret-needs.yaml" ]
}

@test "working: rclone declares its access keys and restic its repository password, for install only" {
    rubric "backup keys are declared by their packages (ADR-047) and read through the vault"
    local real="${CLOUDIFY_TEST_PKGS_DIR:?stage the register via tests/remote-bats.sh}"
    run _cloudify_needs_working install remote "$real/rclone/secret-needs.yaml"
    [ "$status" -eq 0 ]
    [[ "$output" == *CLOUDIFY_RCLONE_REMOTE_ACCESSKEYID$'\x1f'* ]]
    [[ "$output" == *CLOUDIFY_RCLONE_REMOTE_SECRETACCESSKEY$'\x1f'* ]]
    run _cloudify_needs_working install remote "$real/restic/secret-needs.yaml"
    [[ "$output" == RESTIC_PASSWORD$'\x1f'* ]]
    subrubric "verify and uninstall do not need them"
    run _cloudify_needs_working verify remote "$real/restic/secret-needs.yaml"
    [ -z "$output" ]
    run _cloudify_needs_working uninstall remote "$real/rclone/secret-needs.yaml"
    [ -z "$output" ]
}

@test "working: the local sudo password is an optional read, only for local install, configure and uninstall" {
    rubric "an owner's local sudo password comes from the environment, then the vault; never demanded"
    pkg web
    unset CLOUDIFY_LOCAL_PWD
    local w
    for w in install configure uninstall; do
        printf '%s\x1fweb\x1flocal\n' "$w" > "$STEPS"
        run cloudify_needs_compute _direct direct "" "" "$REC" "$STEPS"
        [ "$(field "$output" 1)" = CLOUDIFY_LOCAL_PWD ]
        [ "$(field "$output" 3)" = true ]
        [ "$(field "$output" 4)" = working ]
        [ "$(field "$output" 5)" = CLOUDIFY/credentials/CLOUDIFY_LOCAL_PWD ]
    done
    subrubric "verify, shell and exec never read it, and a remote target uses the remote one"
    for w in verify shell exec; do
        printf '%s\x1fweb\x1flocal\n' "$w" > "$STEPS"
        run cloudify_needs_compute _direct direct "" "" "$REC" "$STEPS"
        [[ "$output" != *CLOUDIFY_LOCAL_PWD* ]]
    done
    printf 'install\x1fweb\x1fremote\n' > "$STEPS"
    run cloudify_needs_compute _direct direct "" "" "$REC" "$STEPS"
    [[ "$output" != *CLOUDIFY_LOCAL_PWD* ]]

    subrubric "a vault grant supplies it; no grant is no refusal"
    stub_secretspec
    printf 'install\x1fweb\x1flocal\n' > "$STEPS"
    printf 'CLOUDIFY_LOCAL_PWD=local-vault\n' > "$VALUES"
    export XDG_RUNTIME_DIR="$CLOUDIFY_TMP/run" CLOUDIFY_NO_INPUT=1
    cloudify_needs_check "install web" _direct direct "" "" "$REC" "$STEPS"
    [ "$CLOUDIFY_LOCAL_PWD" = local-vault ]
    unset CLOUDIFY_LOCAL_PWD CLOUDIFY_NEEDS_CHECKED
    : > "$VALUES"
    run cloudify_needs_check "install web" _direct direct "" "" "$REC" "$STEPS"
    [ "$status" -eq 0 ]
    [[ "$output" != *"needs secrets"* ]]
}

@test "working: cloudify_get_password gives the local sudo password when no host password is set" {
    rubric "the local sudo password reaches sudo whichever way it was supplied"
    source lib/utils.sh
    unset CLOUDIFY_HOSTPWD
    export CLOUDIFY_LOCAL_PWD=from-local
    local p
    cloudify_get_password p
    [ "$p" = from-local ]
    export CLOUDIFY_HOSTPWD=from-host
    cloudify_get_password p
    [ "$p" = from-host ]
    export CLOUDIFY_HOSTPWD=""
    cloudify_get_password p
    [ "$p" = from-local ]
}

@test "working: shell and remote exec check the remote sudo password before connecting" {
    rubric "shell and remote exec need CLOUDIFY_REMOTE_PWD like a remote dispatch"
    unset CLOUDIFY_REMOTE_PWD
    export CLOUDIFY_NO_INPUT=1 XDG_RUNTIME_DIR="$CLOUDIFY_TMP/run"
    run_router --no-input shell somehost
    [ "$status" -ne 0 ]
    [[ "$output" == *"cloudify shell needs secrets it could not get. Nothing was changed."* ]]
    [[ "$output" == *"CLOUDIFY_REMOTE_PWD - to run sudo on the target host"* ]]
    [[ "$output" == *"sudo sv grant CLOUDIFY/credentials/CLOUDIFY_REMOTE_PWD -t 300"* ]]
    run_router --no-input exec somehost true
    [ "$status" -ne 0 ]
    [[ "$output" == *"cloudify exec needs secrets it could not get."* ]]
    subrubric "a local exec runs without any check"
    run_router --no-input exec localhost 'echo local-ok'
    [ "$status" -eq 0 ]
    [[ "$output" == *local-ok* ]]
}
