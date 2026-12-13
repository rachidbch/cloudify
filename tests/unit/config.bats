#!/usr/bin/env bats
# Cloudify's non-secret settings file and the retired credentials file
# (Secret supply, capture and replay, ADR-047; PRD.md "What stays and what goes").

setup() {
    source tests/helpers/common.bash
    setup_test_env
    export HOME="$CLOUDIFY_TMP/home"
    mkdir -p "$HOME"
    source lib/colors.sh && cloudify_setup_colors
    source lib/utils.sh
    source lib/config.sh
    CFG="$CLOUDIFY_CREDENTIALS_DIR/config"
    unset CLOUDIFY_REMOTE_USER CLOUDIFY_GITHUBUSER CLOUDIFY_GITLABUSER CLOUDIFY_REMOTE_PWD
}

teardown() {
    teardown_test_env
}

@test "config: settings come from the file; the environment wins, even set to empty" {
    rubric "non-secret settings live in a config file, never the vault"
    printf '# the remote user\nCLOUDIFY_REMOTE_USER=deploy\nCLOUDIFY_GITHUBUSER="gh-user"\n\nCLOUDIFY_GITLABUSER='"'"'gl-user'"'"'\n' > "$CFG"
    cloudify_config_load
    [ "$CLOUDIFY_REMOTE_USER" = deploy ]
    [ "$CLOUDIFY_GITHUBUSER" = gh-user ]
    [ "$CLOUDIFY_GITLABUSER" = gl-user ]
    subrubric "a caller's value wins, including an empty one"
    export CLOUDIFY_REMOTE_USER=from-env
    export CLOUDIFY_GITHUBUSER=""
    cloudify_config_load
    [ "$CLOUDIFY_REMOTE_USER" = from-env ]
    [ -z "$CLOUDIFY_GITHUBUSER" ]
    subrubric "no file is no setting and no error"
    rm -f "$CFG"
    unset CLOUDIFY_REMOTE_USER
    cloudify_config_load
    [ -z "${CLOUDIFY_REMOTE_USER:-}" ]
}

@test "config: the file is data, never code; an unknown name or a malformed line stops, naming file and line" {
    rubric "a config line is never evaluated, and a typo is loud"
    printf 'CLOUDIFY_REMOTE_USER=$(touch %s/pwned)\n' "$CLOUDIFY_TMP" > "$CFG"
    cloudify_config_load
    [ "$CLOUDIFY_REMOTE_USER" = "\$(touch $CLOUDIFY_TMP/pwned)" ]
    [ ! -e "$CLOUDIFY_TMP/pwned" ]

    subrubric "a secret or an unknown name is refused"
    unset CLOUDIFY_REMOTE_USER
    printf 'CLOUDIFY_REMOTE_USER=ok\nCLOUDIFY_REMOTE_PWD=hunter2\n' > "$CFG"
    run cloudify_config_load
    [ "$status" -ne 0 ]
    [[ "$output" == *"$CFG"* && "$output" == *"line 2"* && "$output" == *"CLOUDIFY_REMOTE_PWD"* ]]
    [[ "$output" != *hunter2* ]]
    printf 'not a setting\n' > "$CFG"
    run cloudify_config_load
    [ "$status" -ne 0 ]
    [[ "$output" == *"line 1"* ]]
}

@test "config: a leftover credentials file is never read; the owner is told to move it" {
    rubric "the credentials file is retired: its values are not loaded"
    printf "export CLOUDIFY_REMOTE_PWD='leftover-secret'\nexport CLOUDIFY_REMOTE_USER='old'\n" > "$CLOUDIFY_CREDENTIALS_DIR/credentials"
    run cloudify_config_load
    [ "$status" -eq 0 ]
    [[ "$output" == *"$CLOUDIFY_CREDENTIALS_DIR/credentials"* ]]
    [[ "$output" == *"sudo sv add CLOUDIFY/credentials/"* ]]
    [[ "$output" != *leftover-secret* ]]
    cloudify_config_load > /dev/null 2>&1
    [ -z "${CLOUDIFY_REMOTE_PWD:-}" ]
    [ -z "${CLOUDIFY_REMOTE_USER:-}" ]
}

@test "router: cloudify credentials is retired and says where its parts went" {
    rubric "the command is gone, with a pointer, not parsed as a package"
    run env HOME="$HOME" CLOUDIFY_PKGS_DIR="$CLOUDIFY_PKGS_DIR" CLOUDIFY_CREDENTIALS_DIR="$CLOUDIFY_CREDENTIALS_DIR" \
        CLOUDIFY_STATE_DIR="$CLOUDIFY_TMP/state" CLOUDIFY_TMP_ROOT="$CLOUDIFY_TMP/root" CLOUDIFY_DISABLE_COLORS=true PATH="$PATH" \
        bash "$CLOUDIFY_SCRIPT_DIR/cloudify" credentials
    [ "$status" -ne 0 ]
    [[ "$output" == *"retired"* && "$output" == *"CLOUDIFY/credentials/"* && "$output" == *"config"* ]]
}
