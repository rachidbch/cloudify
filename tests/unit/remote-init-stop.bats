#!/usr/bin/env bats
# A failed host setup stops the remote payload before the requested command
# runs (Fresh-host setup, ADR-049). The payload is built through the real
# transport (stubbed ssh reads it from stdin), then run by bash -s with a fake
# `cloudify` on PATH whose `init` exits INIT_RC. The update window is fresh,
# so the bootstrap is skipped; a fake curl guards it anyway. The payload's own
# log lands under the test host's /tmp/cloudify/logs, as in production.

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
