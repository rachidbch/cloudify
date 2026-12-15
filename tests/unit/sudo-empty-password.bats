#!/usr/bin/env bats
# An empty sudo password means passwordless sudo on the target, as on the
# controller (Fresh-host setup, ADR-049). Privileged calls then run `sudo -n`
# with their argv and stdin untouched; a supplied password keeps travelling on
# sudo's stdin only. A fake `sudo` on PATH records argv and any stdin password;
# FAKE_SUDO_DRYRUN=1 records without running, so nothing on the host changes.

setup() {
    source tests/helpers/common.bash
    setup_test_env
    source lib/colors.sh && cloudify_setup_colors
    source lib/utils.sh
    source lib/package-api.sh
    source lib/shadow.sh
    FAKEBIN="$BATS_TEST_TMPDIR/fakebin"
    mkdir -p "$FAKEBIN"
    export SUDO_LOG="$BATS_TEST_TMPDIR/sudo.log" APT_LOG="$BATS_TEST_TMPDIR/apt.log"
    : > "$SUDO_LOG"
    cat > "$FAKEBIN/sudo" <<'EOF'
#!/usr/bin/env bash
{ printf 'argv:'; printf ' [%s]' "$@"; echo; } >> "$SUDO_LOG"
nonint=0 stdin_pwd=0
while [[ "${1:-}" == -* ]]; do
    case "$1" in
        -n) nonint=1 ;;
        -kS | -Sk | -S) stdin_pwd=1 ;;
        -kSp) stdin_pwd=1; shift ;;
        -p | -u) shift ;;
    esac
    shift
done
if ((stdin_pwd)); then
    IFS= read -r pw
    printf 'stdin-password: [%s]\n' "$pw" >> "$SUDO_LOG"
elif ((nonint)) && [[ "${FAKE_SUDO_NEEDS_PWD:-0}" == 1 ]]; then
    echo "sudo: a password is required" >&2
    exit 1
fi
[[ "${FAKE_SUDO_DRYRUN:-0}" == 1 ]] && exit 0
exec "$@"
EOF
    printf '#!/usr/bin/env bash\necho "real apt-get $*" >> "$APT_LOG"\n' > "$FAKEBIN/apt-get"
    chmod +x "$FAKEBIN/sudo" "$FAKEBIN/apt-get"
    export PATH="$FAKEBIN:$PATH"
    export CLOUDIFY_HOSTPWD="" CLOUDIFY_LOCAL_PWD=""
}

teardown() {
    teardown_test_env
}

@test "sudo shadow, empty password: runs sudo -n with argv intact" {
    rubric "passwordless sudo keeps the command's own arguments"
    run sudo printf '%s|' "a b" c
    [ "$status" -eq 0 ]
    [ "$output" = "a b|c|" ]
    grep -qxF 'argv: [-n] [printf] [%s|] [a b] [c]' "$SUDO_LOG"
    ! grep -q 'stdin-password' "$SUDO_LOG"
}

@test "sudo shadow, empty password: piped stdin reaches the command" {
    rubric "echo ... | sudo tee keeps working without a password"
    local f="$BATS_TEST_TMPDIR/out"
    printf 'hello\n' | sudo tee "$f" >/dev/null
    [ "$(cat "$f")" = "hello" ]
}

@test "sudo shadow, empty password: sudo flags such as -u pass through" {
    rubric "sudo -u <user> env ... is not flattened into a bash -c string"
    run sudo -u nobody env X=1 true
    [ "$status" -eq 0 ]
    grep -qxF 'argv: [-n] [-u] [nobody] [env] [X=1] [true]' "$SUDO_LOG"
}

@test "sudo shadow, empty password: the apt-get shadow does not recurse" {
    rubric "sudo apt-get reaches the real binary, never the bash function"
    run apt-get update --force
    [ "$status" -eq 0 ]
    grep -qxF 'real apt-get -qq update' "$APT_LOG"
    [ "$(grep -c '^argv:.*\[apt-get\]' "$SUDO_LOG")" -eq 1 ]
}

@test "sudo shadow, empty password: sudo still asking for one dies with Cloudify's message" {
    rubric "a host that needs a password says which variable to set"
    export FAKE_SUDO_NEEDS_PWD=1
    CLOUDIFY_IS_LOCAL=false run sudo true
    [ "$status" -ne 0 ]
    [[ "$output" == *"Password not set for user"* ]]
    [[ "$output" == *"CLOUDIFY_REMOTE_PWD"* ]]
}

@test "sudo shadow, password set: the password travels on stdin only" {
    rubric "the supplied-password path is unchanged: -kS, value never in argv"
    export CLOUDIFY_HOSTPWD=s3cret FAKE_SUDO_DRYRUN=1
    run sudo true
    [ "$status" -eq 0 ]
    grep -q '^argv: \[-kS\]' "$SUDO_LOG"
    grep -qxF 'stdin-password: [s3cret]' "$SUDO_LOG"
    ! grep '^argv:' "$SUDO_LOG" | grep -q s3cret
}

@test "cloudify_add_in_hosts, empty password: edits through sudo -n" {
    rubric "the hosts helper no longer refuses an empty password"
    export FAKE_SUDO_DRYRUN=1
    run cloudify_add_in_hosts "10.0.0.9 cfytest"
    [ "$status" -eq 0 ]
    grep -q '^argv: \[-n\] \[sed\] \[-i\] \[-e\] \[/# CLOUDIFY HOSTS END/i 10\.0\.0\.9 cfytest\] \[/etc/hosts\]' "$SUDO_LOG"
    ! grep -q 'stdin-password' "$SUDO_LOG"
}

@test "cloudify_add_in_hosts, password set: stdin only" {
    rubric "the hosts helper keeps -kS with the password on stdin"
    export CLOUDIFY_HOSTPWD=s3cret FAKE_SUDO_DRYRUN=1
    run cloudify_add_in_hosts "10.0.0.9 cfytest"
    [ "$status" -eq 0 ]
    grep -q '^argv: \[-kS\] \[-p\] \[\] \[sed\]' "$SUDO_LOG"
    grep -qxF 'stdin-password: [s3cret]' "$SUDO_LOG"
    ! grep '^argv:' "$SUDO_LOG" | grep -q s3cret
}

@test "pkg_install_release, empty password: installs the binary through sudo -n" {
    rubric "the GitHub release installer no longer refuses an empty password"
    local cmd="cfyrel$$" src="$BATS_TEST_TMPDIR/src"
    mkdir -p "$src/pkg" && printf '#!/bin/sh\n' > "$src/pkg/$cmd" && chmod +x "$src/pkg/$cmd"
    tar -C "$src" -czf "$BATS_TEST_TMPDIR/rel.tar.gz" pkg
    cat > "$FAKEBIN/curl" <<EOF
#!/usr/bin/env bash
case "\$*" in
    *api.github.com*) echo '{"assets":[{"browser_download_url":"https://x/$cmd-linux-amd64.tar.gz"}]}' ;;
    *) cat "$BATS_TEST_TMPDIR/rel.tar.gz" ;;
esac
EOF
    chmod +x "$FAKEBIN/curl"
    export FAKE_SUDO_DRYRUN=1
    run pkg_install_release "$cmd" some/repo
    [ "$status" -eq 0 ]
    grep -qxF "argv: [-n] [install] [-Dm] [755] [/tmp/$cmd/$cmd] [/usr/local/bin/]" "$SUDO_LOG"
    ! grep -q 'stdin-password' "$SUDO_LOG"
}

@test "sudo shadow, empty password: root without a sudo binary runs the command itself" {
    rubric "the check looks for the sudo binary, not the sudo shadow function"
    [ "$EUID" -eq 0 ] || skip "needs root (the test host runs as root)"
    local nosudo="$BATS_TEST_TMPDIR/nosudo" t
    mkdir -p "$nosudo"
    for t in env printf whoami hostname; do ln -s "$(type -P "$t")" "$nosudo/$t"; done
    PATH="$nosudo" run sudo printf '%s|' "a b" c
    [ "$status" -eq 0 ]
    [ "$output" = "a b|c|" ]
    [ ! -s "$SUDO_LOG" ]
}

@test "sudo shadow, password set, DEBUG: the password never reaches the output" {
    rubric "debug lines show **** in place of the sudo password"
    export CLOUDIFY_HOSTPWD=s3cret FAKE_SUDO_DRYRUN=1 CLOUDIFY_LOG_LEVEL=DEBUG
    run sudo true
    [ "$status" -eq 0 ]
    [[ "$output" == *"DEBUG"*"****"* ]]
    [[ "$output" != *s3cret* ]]
}

@test "pkg_install_release: an installed tool returns before any sudo probe" {
    rubric "a no-op install never demands a password (empty-password host whose sudo prompts)"
    printf '#!/bin/sh\n' > "$FAKEBIN/cfyinst" && chmod +x "$FAKEBIN/cfyinst"
    export FAKE_SUDO_NEEDS_PWD=1
    run pkg_install_release cfyinst some/repo
    [ "$status" -eq 0 ]
    [ ! -s "$SUDO_LOG" ]
}
