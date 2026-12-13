#!/usr/bin/env bats

load '../helpers/report.bash'

setup() {
    export HOME="$BATS_TEST_TMPDIR/home"
    export CLOUDIFY_TMP_ROOT="$BATS_TEST_TMPDIR/tmp"
    export CLOUDIFY_SKIPCREDENTIALS=true CLOUDIFY_DISABLE_COLORS=true
    unset CLOUDIFY_PKGS_REGISTRY_DIR XDG_DATA_HOME
    mkdir -p "$HOME"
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
    rubric "Reads the default register under HOME and lets CLOUDIFY_PKGS_REGISTRY_DIR override it"
    mkdir -p "$HOME/.local/share/cloudify/pkg/default-recipe" "$BATS_TEST_TMPDIR/other/custom-recipe"

    run bash cloudify packages
    [ "$status" -eq 0 ]
    [[ "$output" =~ ^[[:space:]]*default-recipe[[:space:]]*$ ]]

    export CLOUDIFY_PKGS_REGISTRY_DIR="$BATS_TEST_TMPDIR/other"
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

@test "packages clone uses normal Git URL configuration for HTTPS and SSH" {
    rubric "Clones through Git configuration into the XDG default and the explicit override"
    local mirror="$BATS_TEST_TMPDIR/mirror"
    git init -q "$mirror"
    mkdir -p "$mirror/fixture"
    touch "$mirror/fixture/init.sh"
    git -C "$mirror" add fixture
    git -C "$mirror" -c user.name=Fixture -c user.email=fixture@example.invalid commit -qm seed
    local revision
    revision=$(git -C "$mirror" rev-parse HEAD)

    export GIT_ALLOW_PROTOCOL=file GIT_CONFIG_COUNT=2
    export GIT_CONFIG_KEY_0="url.file://$mirror.insteadOf"
    export GIT_CONFIG_VALUE_0=https://github.com/rachidbch/cloudify-pkgs.git
    export GIT_CONFIG_KEY_1="url.file://$mirror.insteadOf"
    export GIT_CONFIG_VALUE_1=git@github.com:rachidbch/cloudify-pkgs.git

    run bash cloudify packages clone
    [ "$status" -eq 0 ]
    [ "$(git -C "$HOME/.local/share/cloudify/pkg" rev-parse HEAD)" = "$revision" ]

    export CLOUDIFY_PKGS_REGISTRY_DIR="$BATS_TEST_TMPDIR/ssh-register"
    run bash cloudify packages clone --ssh
    [ "$status" -eq 0 ]
    [ "$(git -C "$CLOUDIFY_PKGS_REGISTRY_DIR" rev-parse HEAD)" = "$revision" ]
}

@test "the renamed registry override works through the symlinked CLI without a home register" {
    rubric "CLOUDIFY_PKGS_REGISTRY_DIR is the only package root, and the launcher resolves the real script tree"
    local register="$BATS_TEST_TMPDIR/renamed-register"
    local launcher="$BATS_TEST_TMPDIR/bin/cloudify"
    mkdir -p "$register/renamed-recipe" "$BATS_TEST_TMPDIR/bin"
    printf '# recipe\n' > "$register/renamed-recipe/init.sh"
    ln -s "$PWD/cloudify" "$launcher"

    export CLOUDIFY_PKGS_REGISTRY_DIR="$register"
    run "$launcher" packages show renamed-recipe
    [ "$status" -eq 0 ]
    [[ "$output" == *"$register/renamed-recipe/init.sh"* ]]
    [ ! -e "$HOME/.local/share/cloudify" ]
}
