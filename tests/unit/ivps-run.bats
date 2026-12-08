#!/usr/bin/env bats
# Running ivps from Cloudify (Secret supply, capture and replay, ADR-047;
# PRD.md "Running ivps"): script mode on every call, its errors never hidden,
# and its refusal block relayed with Cloudify's own re-run line.

setup() {
    source tests/helpers/common.bash
    setup_test_env
    export HOME="$CLOUDIFY_TMP/home"
    mkdir -p "$HOME" "$CLOUDIFY_TMP/stubs"
    source lib/colors.sh && cloudify_setup_colors
    source lib/utils.sh
    source lib/ivps.sh
    export CALLS="$CLOUDIFY_TMP/calls"
    : > "$CALLS"
    # ivps stub: logs argv and IVPS_NO_INPUT; STUB_MODE picks the behaviour.
    cat > "$CLOUDIFY_TMP/stubs/ivps" <<'STUB'
#!/usr/bin/env bash
echo "ivps $* [no_input=${IVPS_NO_INPUT:-}]" >> "$CALLS"
case "${STUB_MODE:-ok}" in
    ok) echo "stdout-line"; exit 0 ;;
    fail) echo "stdout-before" ; echo "ivps: unknown node 'ghost'" >&2; exit 3 ;;
    refuse)
        {
            echo "ivps launch needs secrets it could not get. Nothing was changed."
            echo "  DO_TOKEN - to create the droplet"
            echo "    Could not get DO_TOKEN from secretspec:"
            echo "      Error: interaction required for DO_TOKEN"
            echo "To grant, the owner runs:"
            echo "  sudo sv grant DO_TOKEN -t 300"
            echo "then puts each printed SV_TOKEN=... line in /run/user/1000/securevault/ivps-tokens (mode 0600) and reruns:"
            echo "  ivps launch box"
            echo "or reruns with the token(s):"
            echo "  SV_TOKEN=<token> ivps launch box"
        } >&2
        exit 1 ;;
esac
STUB
    chmod +x "$CLOUDIFY_TMP/stubs/ivps"
    export PATH="$CLOUDIFY_TMP/stubs:$PATH"
    unset STUB_MODE _CLOUDIFY_ARGV
}

teardown() {
    teardown_test_env
}

@test "ivps: every call runs in script mode, stdout and the exit status pass through" {
    rubric "ivps never waits at a terminal when Cloudify runs it"
    run cloudify_ivps node path box
    [ "$status" -eq 0 ]
    [ "$output" = "stdout-line" ]
    grep -qxF "ivps node path box [no_input=1]" "$CALLS"
    subrubric "a failing call keeps its status, its stdout and shows its error"
    STUB_MODE=fail run cloudify_ivps node path ghost
    [ "$status" -eq 3 ]
    [[ "$output" == *"stdout-before"* ]]
    [[ "$output" == *"ivps: unknown node 'ghost'"* ]]
}

@test "ivps: a refusal block is relayed with Cloudify's own re-run line" {
    rubric "the user re-runs the cloudify command, not the ivps one inside it"
    _CLOUDIFY_ARGV=(--on box install web)
    STUB_MODE=refuse run cloudify_ivps launch box
    [ "$status" -eq 1 ]
    [[ "$output" == *"ivps launch needs secrets it could not get. Nothing was changed."* ]]
    [[ "$output" == *"DO_TOKEN - to create the droplet"* ]]
    [[ "$output" == *"Error: interaction required for DO_TOKEN"* ]]
    [[ "$output" == *"sudo sv grant DO_TOKEN -t 300"* ]]
    [[ "$output" == *"  cloudify --on box install web"* ]]
    [[ "$output" == *"SV_TOKEN=<token> cloudify --on box install web"* ]]
    subrubric "no ivps re-run line is left in the block"
    [[ "$output" != *"  ivps launch box"* ]]
    [[ "$output" != *"<token> ivps launch box"* ]]
    subrubric "without a recorded command line the block is relayed as ivps wrote it"
    unset _CLOUDIFY_ARGV
    STUB_MODE=refuse run cloudify_ivps launch box
    [[ "$output" == *"SV_TOKEN=<token> ivps launch box"* ]]
}

@test "ivps: a probe keeps its expected negative answers quiet but never a refusal block" {
    rubric "only expected-negative probes are quiet; a secret refusal always reaches the user"
    STUB_MODE=fail run cloudify_ivps_probe node path ghost
    [ "$status" -eq 3 ]
    [[ "$output" != *"unknown node"* ]]
    _CLOUDIFY_ARGV=(--on box install web)
    STUB_MODE=refuse run cloudify_ivps_probe node path box
    [ "$status" -eq 1 ]
    [[ "$output" == *"needs secrets it could not get"* ]]
    [[ "$output" == *"SV_TOKEN=<token> cloudify --on box install web"* ]]
    grep -q 'no_input=1' "$CALLS"
}

@test "ivps: the token file reaches ivps, so one pasted grant serves both tools" {
    rubric "Cloudify exports its token file to the ivps it runs"
    cat > "$CLOUDIFY_TMP/stubs/ivps" <<'STUB'
#!/usr/bin/env bash
echo "tokfile=${SV_TOKENS_FILE:-}"
STUB
    export XDG_RUNTIME_DIR="$CLOUDIFY_TMP/run"
    unset SV_TOKENS_FILE
    source lib/needs.sh
    run cloudify_ivps list
    [ "$output" = "tokfile=$XDG_RUNTIME_DIR/securevault/cloudify-tokens" ]
}

@test "ivps: no module runs ivps directly - every call goes through cloudify_ivps" {
    rubric "script mode and error relay cannot be bypassed by a new call site"
    local hits
    hits=$(grep -nE '(^|[^_[:alnum:]./-])ivps (list|node|launch|delete|ip|exec|show|create|expose|secret|--)' cloudify lib/*.sh \
        | grep -v '^lib/ivps.sh' | grep -vE '^[^:]*:[0-9]+:[[:space:]]*#' | grep -vE 'die |msg |log_|cloudify_ivps|echo|printf|Usage|usage' || true)
    [ -z "$hits" ] || { echo "direct ivps calls:"; echo "$hits"; false; }
}
