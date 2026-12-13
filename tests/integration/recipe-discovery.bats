#!/usr/bin/env bats
# Integration proof against the register staged by tests/remote-bats.sh.
# bats test_tags=integration

load '../helpers/report.bash'

setup() {
    export HOME="$BATS_TEST_TMPDIR/home"
    export CLOUDIFY_DIR="$BATS_TEST_TMPDIR/tool"
    export CLOUDIFY_TMP_ROOT="$BATS_TEST_TMPDIR/tmp"
    export CLOUDIFY_SKIPCREDENTIALS=true CLOUDIFY_DISABLE_COLORS=true
    export CLOUDIFY_PKGS_DIR="${CLOUDIFY_TEST_PKGS_DIR:?stage the register via tests/remote-bats.sh}"
    mkdir -p "$HOME" "$CLOUDIFY_DIR"
    printf '# CLOUDIFY PATH END\n' > "$HOME/.bashrc"
}

@test "the CLI reads real and fixture recipes from the staged register" {
    rubric "Finds recipes and fixture declarations from the private register with no pkg directory under CLOUDIFY_DIR"
    [ ! -e "$CLOUDIFY_DIR/pkg" ]

    run bash cloudify packages
    [ "$status" -eq 0 ]
    [[ " $output " =~ [[:space:]]basics[[:space:]] ]]
    [[ " $output " =~ [[:space:]]bat[[:space:]] ]]
    [[ " $output " =~ [[:space:]]fixture-split[[:space:]] ]]

    run bash cloudify packages show basics bat fixture-split fixture-legacy fixture-dep-split fixture-uninstall
    [ "$status" -eq 0 ]
    [[ "$output" == *"$CLOUDIFY_PKGS_DIR/basics/init.sh"* ]]
    [[ "$output" == *"$CLOUDIFY_PKGS_DIR/bat/init.sh"* ]]
    [[ "$output" == *"$CLOUDIFY_PKGS_DIR/fixture-split/install.sh"* ]]
    [[ "$output" == *"$CLOUDIFY_PKGS_DIR/fixture-legacy/init.sh"* ]]
    [[ "$output" == *"$CLOUDIFY_PKGS_DIR/fixture-dep-split/install.sh"* ]]
    [[ "$output" == *"$CLOUDIFY_PKGS_DIR/fixture-uninstall/install.sh"* ]]

    run bash cloudify vars declared fixture-split --sources
    [ "$status" -eq 0 ]
    [[ "$output" == *"secret K3S_TOKEN"* ]]
}
