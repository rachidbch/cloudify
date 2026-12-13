#!/usr/bin/env bats

load '../helpers/report.bash'

setup() {
    export HOME="$BATS_TEST_TMPDIR/home"
    export CLOUDIFY_DIR="$BATS_TEST_TMPDIR/tool"
    export CLOUDIFY_TMP_ROOT="$BATS_TEST_TMPDIR/tmp"
    export CLOUDIFY_SKIPCREDENTIALS=true CLOUDIFY_DISABLE_COLORS=true
    unset CLOUDIFY_PKGS_DIR XDG_DATA_HOME
    mkdir -p "$HOME" "$CLOUDIFY_DIR/pkg/tool-only"
    printf '# CLOUDIFY PATH END\n' > "$HOME/.bashrc"
}

@test "packages uses the XDG data home and skips checkout metadata" {
    rubric "Lists registered packages and ignores checkout tooling, including tags under .git"
    export XDG_DATA_HOME="$BATS_TEST_TMPDIR/data"
    local register="$XDG_DATA_HOME/cloudify/pkg"
    mkdir -p "$register/registered" "$register/.git"
    touch "$register/README.md" "$register/HISTORY.md" "$register/ADR.md"
    touch "$register/registered/@default" "$register/.git/@default"

    run bash cloudify packages
    [ "$status" -eq 0 ]
    [[ "$output" =~ ^[[:space:]]*registered[[:space:]]*$ ]]

    run bash cloudify packages @default
    [ "$status" -eq 0 ]
    [[ "$output" == *registered* && "$output" != *.git* ]]

    local entry
    for entry in .git README.md HISTORY.md ADR.md; do
        run bash cloudify install "$entry"
        [ "$status" -ne 0 ]
        [[ "$output" == *"Not a cloudify package: $entry"* ]]
    done
}

@test "packages uses the home data default and honors the explicit override" {
    rubric "Reads the default register under HOME and lets CLOUDIFY_PKGS_DIR override it"
    mkdir -p "$HOME/.local/share/cloudify/pkg/default-recipe" "$BATS_TEST_TMPDIR/other/custom-recipe"

    run bash cloudify packages
    [ "$status" -eq 0 ]
    [[ "$output" =~ ^[[:space:]]*default-recipe[[:space:]]*$ ]]

    export CLOUDIFY_PKGS_DIR="$BATS_TEST_TMPDIR/other"
    run bash cloudify packages
    [ "$status" -eq 0 ]
    [[ "$output" =~ ^[[:space:]]*custom-recipe[[:space:]]*$ ]]
}

@test "missing package register exits with authenticated clone instructions" {
    rubric "Refuses both listing and dispatch without a register and tells the operator how to clone it"
    run bash cloudify packages
    [ "$status" -ne 0 ]
    [[ "$output" == *"git clone https://github.com/rachidbch/cloudify-pkgs.git"* ]]
    [[ "$output" == *"$HOME/.local/share/cloudify/pkg"* && "$output" == *"GitHub authentication"* ]]

    run bash cloudify verify missing
    [ "$status" -ne 0 ]
    [[ "$output" == *"git clone https://github.com/rachidbch/cloudify-pkgs.git"* ]]
}
