#!/usr/bin/env bats
# `cloudify lint` (package dev time): the suffix safety net is masking-only;
# a secret-looking name must carry the marker, and a declared working secret
# must be a name the remote payload actually forwards (ADR-042, ADR-047).

setup() {
    source tests/helpers/common.bash
    setup_test_env
    export HOME="$CLOUDIFY_TMP/home"
    mkdir -p "$HOME"
    source lib/colors.sh && cloudify_setup_colors
    source lib/utils.sh
    source lib/os.sh
    source lib/vars.sh
    source lib/remote.sh
    source lib/lint.sh
    export CLOUDIFY_PKGS_REGISTRY_DIR="$CLOUDIFY_TMP/tree/pkg"
    mkdir -p "$CLOUDIFY_PKGS_REGISTRY_DIR"
}

teardown() {
    teardown_test_env
}

new_pkg() { # new_pkg <name>
    mkdir -p "$CLOUDIFY_PKGS_REGISTRY_DIR/$1"
}

@test "lint: a secret-looking name without the marker is an error naming the fix" {
    rubric "the suffix net masks but never asks or captures; the marker is the contract"
    new_pkg demo
    printf 'API_TOKEN: {required: true}\n' > "$CLOUDIFY_PKGS_REGISTRY_DIR/demo/.remote-vars.yaml"
    run cloudify_lint_pkg demo
    [ "$status" -ne 0 ]
    [[ "$output" == *"API_TOKEN"* ]]
    [[ "$output" == *"secret: true"* ]]
    subrubric "marked, or not secret-looking, is clean"
    printf 'API_TOKEN: {required: true, secret: true}\nPLAIN_NAME: {}\n' > "$CLOUDIFY_PKGS_REGISTRY_DIR/demo/.remote-vars.yaml"
    run cloudify_lint_pkg demo
    [ "$status" -eq 0 ]
}

@test "lint: a working secret the payload never forwards is an error" {
    rubric "the needs check would pass while the recipe on the host sees the value empty"
    new_pkg demo
    printf 'key: CLOUDIFY_NEVER_FORWARDED_TOKEN\nwhy: test\ncommands:\n  install: [{key: CLOUDIFY_NEVER_FORWARDED_TOKEN, why: test}]\n' > "$CLOUDIFY_PKGS_REGISTRY_DIR/demo/secret-needs.yaml"
    run cloudify_lint_pkg demo
    [ "$status" -ne 0 ]
    [[ "$output" == *"CLOUDIFY_NEVER_FORWARDED_TOKEN"* ]]
    [[ "$output" == *"payload"* ]]
    subrubric "a forwarded name passes; a local-only name is exempt"
    printf 'commands:\n  install: [{key: CLOUDIFY_GITHUB_READONLY_TOKEN, why: test}]\n' > "$CLOUDIFY_PKGS_REGISTRY_DIR/demo/secret-needs.yaml"
    run cloudify_lint_pkg demo
    [ "$status" -eq 0 ]
    printf 'commands:\n  install: [{key: CLOUDIFY_LOCAL_PWD, why: test, when: local}]\n' > "$CLOUDIFY_PKGS_REGISTRY_DIR/demo/secret-needs.yaml"
    run cloudify_lint_pkg demo
    [ "$status" -eq 0 ]
}

@test "lint: a runbook input that looks secret without its marker is an error" {
    rubric "same rule as package declarations, on the inputs: list"
    local test_script_dir="$CLOUDIFY_TMP/test-script" test_runbooks="$CLOUDIFY_TMP/test-script/runbooks"
    mkdir -p "$test_script_dir" "$test_runbooks/app/default" "$CLOUDIFY_PKGS_REGISTRY_DIR"
    printf -- '---\ntargets: web\ninputs: DB_PASSWORD\n---\n\n# runbook\n' > "$test_runbooks/app/default/runbook.md"
    CLOUDIFY_SCRIPT_DIR="$test_script_dir" run cloudify_lint_all
    [ "$status" -ne 0 ]
    [[ "$output" == *"DB_PASSWORD"* ]]
    [[ "$output" == *"secret DB_PASSWORD"* ]]
    subrubric "the marked spelling is clean"
    printf -- '---\ntargets: web\ninputs: secret DB_PASSWORD\n---\n\n# runbook\n' > "$test_runbooks/app/default/runbook.md"
    CLOUDIFY_SCRIPT_DIR="$test_script_dir" run cloudify_lint_all
    [ "$status" -eq 0 ]
}

@test "lint: the shipped tree is clean" {
    rubric "every shipped package and runbook passes its own linter"
    CLOUDIFY_PKGS_REGISTRY_DIR="${CLOUDIFY_TEST_PKGS_DIR:?stage the register via tests/remote-bats.sh}" run cloudify_lint_all
    [ "$status" -eq 0 ]
}
