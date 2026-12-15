#!/usr/bin/env bats
# mikefarah yq v4 reads package declarations on the controller and on every
# target host (Secret capture to securevault, ADR-047). `cloudify init`, which the
# payload runs on the host before every dispatch, installs it when missing.

setup() {
    source tests/helpers/common.bash
    setup_test_env
    source lib/colors.sh && cloudify_setup_colors
    source lib/utils.sh
    source lib/packages.sh
    mkdir -p "$BATS_TEST_TMPDIR/fakebin"
    export INSTALL_LOG="$BATS_TEST_TMPDIR/installs"
    : > "$INSTALL_LOG"
}

teardown() {
    teardown_test_env
}

_fake_yq() { # _fake_yq <version text>
    printf '#!/usr/bin/env bash\necho %q\n' "$1" > "$BATS_TEST_TMPDIR/fakebin/yq"
    chmod +x "$BATS_TEST_TMPDIR/fakebin/yq"
}

@test "ensure yq: a present mikefarah yq v4 installs nothing" {
    rubric "the check is silent and side-effect free once yq v4 is there"
    _fake_yq "yq (https://github.com/mikefarah/yq/) version v4.52.5"
    cloudify_install_package() { echo "$*" >> "$INSTALL_LOG"; }
    PATH="$BATS_TEST_TMPDIR/fakebin:$PATH" run cloudify_ensure_yq
    [ "$status" -eq 0 ]
    [ ! -s "$INSTALL_LOG" ]
}

@test "ensure yq: a missing or wrong yq installs the yq package, then checks again" {
    rubric "a host without yq v4 gets it from the yq package (python yq or v3 do not count)"
    _fake_yq "yq 3.4.1"
    cloudify_install_package() {
        echo "$*" >> "$INSTALL_LOG"
        _fake_yq "yq (https://github.com/mikefarah/yq/) version v4.52.5"
    }
    PATH="$BATS_TEST_TMPDIR/fakebin:$PATH" run cloudify_ensure_yq
    [ "$status" -eq 0 ]
    [ "$(cat "$INSTALL_LOG")" = "yq" ]
}

@test "ensure yq: an install that leaves no yq v4 dies naming the dependency" {
    rubric "never continue without the declaration reader"
    _fake_yq "yq 3.4.1"
    cloudify_install_package() { echo "$*" >> "$INSTALL_LOG"; }
    PATH="$BATS_TEST_TMPDIR/fakebin:$PATH" run cloudify_ensure_yq
    [ "$status" -ne 0 ]
    [[ "$output" == *"mikefarah yq v4"* ]]
}

@test "router: init checks yq on every run, before the once-per-machine cookie" {
    rubric "hosts set up before yq was needed still get it"
    local block
    block=$(sed -n '/^        init)$/,/^            ;;$/p' cloudify)
    [[ "$block" == *cloudify_ensure_yq* ]]
    [ "$(printf '%s\n' "$block" | grep -n 'cloudify_ensure_yq' | cut -d: -f1)" -lt \
      "$(printf '%s\n' "$block" | grep -n 'CLOUDIFY_INIT_COOKIE' | head -1 | cut -d: -f1)" ]
}

@test "declaration reader: the missing-yq hint names a real command" {
    rubric "the hint says cloudify init: cloudify add does not exist, and cloudify install yq would itself need yq (ADR-049)"
    source lib/os.sh
    source lib/pkg-config.sh
    source lib/package-api.sh
    source lib/vars.sh
    _fake_yq "yq 3.4.1"
    PATH="$BATS_TEST_TMPDIR/fakebin:$PATH" run _cloudify_vars_yq_check
    [ "$status" -ne 0 ]
    [[ "$output" == *"Install it: cloudify init"* ]]
}
