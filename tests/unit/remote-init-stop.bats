#!/usr/bin/env bats
# A failed host setup stops the remote payload before the requested command
# runs (Fresh-host setup, ADR-049). The payload is built through the real
# transport (stubbed ssh reads it from stdin), then run by bash -s with a fake
# `cloudify` on PATH whose `init` exits INIT_RC. The update window is fresh,
# so the bootstrap is skipped; a fake curl guards it anyway. The payload writes
# its log under the fixed /tmp/cloudify/logs and repoints latest.log there, as
# in production: the test names that log and restores latest.log on teardown.

setup() {
    source tests/helpers/common.bash
    setup_test_env
    source lib/colors.sh && cloudify_setup_colors
    source lib/utils.sh
    source lib/os.sh
    source lib/pkg-config.sh
    source lib/package-api.sh
    source lib/packages.sh
    source lib/remote.sh
    mkdir -p "$CLOUDIFY_PKGS_REGISTRY_DIR/foo"
    decl_write foo 'FOO_SETTING='
    export CLOUDIFY_REMOTE_USER=testuser CLOUDIFY_FORCE_UPDATE=false CLOUDIFY_UPDATE_DELAY=30
    # A named controller log in the sandbox; its basename is the payload's log.
    # Keyed on the bats run (one tmpdir per run), not $$ (one process per test).
    LOGBASE="remote-init-stop-$(basename "$BATS_RUN_TMPDIR")-${BATS_TEST_NUMBER}.log"
    mkdir -p "$CLOUDIFY_TMP/logs" && : > "$CLOUDIFY_TMP/logs/$LOGBASE"
    export CLOUDIFY_LOG_FILE="$CLOUDIFY_TMP/logs/$LOGBASE"
    PREV_LATEST=$(readlink /tmp/cloudify/logs/latest.log 2>/dev/null) || PREV_LATEST=""
    cloudify_init_log
    ssh() { cat > "$CLOUDIFY_TMP/payload"; return 0; }
    cloudify_remote_sync somehost install foo

    RHOME="$CLOUDIFY_TMP/rhome" FAKEBIN="$CLOUDIFY_TMP/fakebin"
    mkdir -p "$RHOME/cloudify" "$FAKEBIN"
    touch "$RHOME/cloudify/.#last_update"
    export CALLS="$CLOUDIFY_TMP/calls"
    printf '#!/usr/bin/env bash\necho "$*" >> "$CALLS"\n[[ "$1" == init ]] && exit "${INIT_RC:-0}"\nexit 0\n' > "$FAKEBIN/cloudify"
    printf '#!/bin/sh\nexit 0\n' > "$FAKEBIN/curl"
    chmod +x "$FAKEBIN/cloudify" "$FAKEBIN/curl"
}

teardown() {
    rm -f "/tmp/cloudify/logs/$LOGBASE"
    if [[ -n "$PREV_LATEST" ]]; then
        ln -sfn "$PREV_LATEST" /tmp/cloudify/logs/latest.log
    elif [[ "$(readlink /tmp/cloudify/logs/latest.log 2>/dev/null)" == *"/$LOGBASE" ]]; then
        rm -f /tmp/cloudify/logs/latest.log
    fi
    teardown_test_env
}

run_payload() { # run_payload <init exit code>
    INIT_RC="$1" HOME="$RHOME" PATH="$FAKEBIN:$PATH" run bash -s < "$CLOUDIFY_TMP/payload"
}

@test "remote payload: a failed host setup stops before the requested command" {
    rubric "init's exit code ends the run; the trailing cloudify command never runs"
    run_payload 3
    [ "$status" -eq 3 ]
    [ "$(cat "$CALLS")" = "init" ]
}

@test "remote payload: a successful host setup runs the requested command" {
    rubric "the stop is on failure only"
    run_payload 0
    [ "$status" -eq 0 ]
    [ "$(cat "$CALLS")" = "$(printf 'init\ninstall foo')" ]
}

# Keep last: the payload runs above each wrote a named log; teardown removed it.
@test "remote payload tests: no log left behind on the test host" {
    rubric "teardown removes each run's /tmp/cloudify/logs file and never leaves latest.log on it"
    run ls /tmp/cloudify/logs/
    [[ "$output" != *"remote-init-stop-$(basename "$BATS_RUN_TMPDIR")-"* ]]
    [[ "$(readlink /tmp/cloudify/logs/latest.log 2>/dev/null)" != *remote-init-stop-* ]]
}
