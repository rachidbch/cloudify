#!/usr/bin/env bats
# The dev push refuses early, with the fix, when the container's Incus remote
# name is not registered on this machine (tests/preflight-container.sh).

setup() {
    source tests/helpers/common.bash
    setup_test_env
    mkdir -p "$CLOUDIFY_TMP/stubs"
    # incus stub: STUB_REMOTES = remote list csv rows, STUB_CONTAINERS = list output
    cat > "$CLOUDIFY_TMP/stubs/incus" <<'STUB'
#!/usr/bin/env bash
case "$1" in
    remote) printf '%b' "${STUB_REMOTES:-}" ;;
    list) printf '%b' "${STUB_CONTAINERS:-}" ;;
esac
STUB
    chmod +x "$CLOUDIFY_TMP/stubs/incus"
    export PATH="$CLOUDIFY_TMP/stubs:$PATH"
}

teardown() {
    teardown_test_env
}

@test "preflight: an unregistered remote name stops with the one-line fix" {
    rubric "a missing remote is reported before any push, with the environment override"
    STUB_REMOTES='local (current),unix://,incus\nhorseai,https://x,incus\n' run bash tests/preflight-container.sh cloudai:cloudify
    [ "$status" -eq 1 ]
    [[ "$output" == *"no remote named 'cloudai'"* ]]
    [[ "$output" == *"CLOUDIFY_TEST_CONTAINER=local:cloudify"* ]]
    [[ "$output" == *"Do NOT register"* ]]
}

@test "preflight: a registered remote with a live container passes" {
    rubric "the happy path prints a single resolves line"
    STUB_REMOTES='local (current),unix://,incus\ncloudai,unix://,incus\n' STUB_CONTAINERS='cloudify\n' run bash tests/preflight-container.sh cloudai:cloudify
    [ "$status" -eq 0 ]
    [[ "$output" == *"'cloudai:cloudify' resolves"* ]]
    subrubric "a registered remote that does not answer for the container fails"
    STUB_REMOTES='cloudai,unix://,incus\n' STUB_CONTAINERS='' run bash tests/preflight-container.sh cloudai:cloudify
    [ "$status" -eq 1 ]
    [[ "$output" == *"does not answer"* ]]
}
