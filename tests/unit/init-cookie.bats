#!/usr/bin/env bats
# `cloudify init` writes its once-per-machine cookie (CLOUDIFY_INIT_COOKIE,
# .initialized) inside the host's checkout. It is machine state, not code: it
# must not make the checkout dirty, or the first dispatch on a fresh host emits
# a clean then a dirty `checkout v1:` line and the executed-code check fails it
# as divergent (found by the Fresh-host install fixes (F1) E2E, ADR-049).

source tests/helpers/common.bash

@test "init cookie: a host checkout stays clean after init writes its cookie" {
    rubric "the cookie is git-ignored, so checkout lines agree before and after init"
    local repo="$BATS_TEST_TMPDIR/checkout"
    mkdir -p "$repo"
    cp .gitignore "$repo/.gitignore"
    git -C "$repo" init -q
    git -C "$repo" add .gitignore
    git -C "$repo" -c user.email=t@t -c user.name=t commit -qm base
    grep -q 'CLOUDIFY_INIT_COOKIE="$CLOUDIFY_SCRIPT_DIR/.initialized"' cloudify
    touch "$repo/.initialized"
    [ -z "$(git -C "$repo" status --porcelain)" ]
}
