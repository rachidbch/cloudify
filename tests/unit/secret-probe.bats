#!/usr/bin/env bats
# The live secret-test package declares every kind of secret it advertises
# (Secret supply, capture and replay, ADR-047; pkg/secret-probe/README.md).

setup() {
    source tests/helpers/common.bash
    setup_test_env
    export HOME="$CLOUDIFY_TMP/home"
    mkdir -p "$HOME"
    source lib/colors.sh && cloudify_setup_colors
    source lib/utils.sh
    source lib/os.sh
    source lib/package-api.sh
    source lib/packages.sh
    source lib/vars.sh
    source lib/needs.sh
}

teardown() {
    teardown_test_env
}

@test "secret-probe: working secrets, one required and one optional, for install only" {
    rubric "the probe exercises a required and an optional working secret"
    run _cloudify_needs_working install remote "$CLOUDIFY_SCRIPT_DIR/pkg/secret-probe/secret-needs.yaml"
    [ "$status" -eq 0 ]
    [[ "$output" == *CLOUDIFY_GITHUB_READONLY_TOKEN$'\x1f'*$'\x1f'* ]]
    [[ "$output" == *CLOUDIFY_GITLABPWD* ]]
    subrubric "verify and uninstall need none"
    run _cloudify_needs_working verify remote "$CLOUDIFY_SCRIPT_DIR/pkg/secret-probe/secret-needs.yaml"
    [ -z "$output" ]
}

@test "secret-probe: the input declarations carry every supply kind" {
    rubric "marked, suffix-only, verify-needed, install-only and plain inputs are all declared"
    local f="$CLOUDIFY_SCRIPT_DIR/pkg/secret-probe/.remote-vars.yaml"
    subrubric "the real declaration reader accepts the file and lists all five names in order"
    CLOUDIFY_DIR="$CLOUDIFY_SCRIPT_DIR" run cloudify_vars_declared_names secret-probe
    [ "$status" -eq 0 ]
    [ "$(printf '%s\n' "${lines[@]}" | cut -f1)" = "$(printf '%s\n' CLOUDIFY_PROBE_ENV_SECRET CLOUDIFY_PROBE_PROMPT_SECRET CLOUDIFY_PROBE_SUFFIX_TOKEN CLOUDIFY_PROBE_GENERATED_SECRET CLOUDIFY_PROBE_PLAIN)" ]
    grep -q '^CLOUDIFY_PROBE_ENV_SECRET: .*secret: true.*needed_for: \[install, verify\]' "$f"
    grep -q '^CLOUDIFY_PROBE_PROMPT_SECRET: .*secret: true.*needed_for: \[install, verify\]' "$f"
    subrubric "the suffix case has no marker (and no needed_for, which is for marked secrets), so it defaults to install and configure"
    grep -q '^CLOUDIFY_PROBE_SUFFIX_TOKEN: ' "$f"
    ! grep '^CLOUDIFY_PROBE_SUFFIX_TOKEN: ' "$f" | grep -q 'secret: true'
    ! grep '^CLOUDIFY_PROBE_SUFFIX_TOKEN: ' "$f" | grep -q 'needed_for'
    subrubric "the generated secret is verify-only and the control is plain"
    grep -q '^CLOUDIFY_PROBE_GENERATED_SECRET: .*needed_for: \[verify\]' "$f"
    grep '^CLOUDIFY_PROBE_PLAIN: ' "$f" | grep -q 'default: "plain-ok"'
}
