#!/usr/bin/env bash
# Common test helpers for cloudify bats tests

# Load bats libraries from /usr/lib/bats/ (Ubuntu 24.04 apt paths)
load '/usr/lib/bats/bats-assert/load'
load '/usr/lib/bats/bats-support/load'
load '/usr/lib/bats/bats-file/load'

# Timestamped rubric/step report (tests/helpers/report.bash)
# shellcheck source=/dev/null
source "${BASH_SOURCE[0]%/*}/report.bash"

# Setup a test environment with mock directories
setup_test_env() {
    # Create temp CLOUDIFY_DIR with mock pkg/inventory dirs
    export CLOUDIFY_TMP="$(mktemp -d /tmp/cloudify_test.XXXXXX)"
    export CLOUDIFY_DIR="$(mktemp -d /tmp/cloudify_dir_test.XXXXXX)"
    export CLOUDIFY_PKGS_DIR="$CLOUDIFY_DIR/pkg"
    export CLOUDIFY_TEST_ORIG_DIR="$CLOUDIFY_DIR"

    # Create mock directories
    mkdir -p "$CLOUDIFY_DIR/pkg"
    mkdir -p "$CLOUDIFY_DIR/inventory"
    mkdir -p "$CLOUDIFY_TMP/backup"

    # Disable colors for test output
    export CLOUDIFY_DISABLE_COLORS=true

    # Sandbox isolation: the state root prefers XDG_STATE_HOME over HOME, so an
    # operator shell that exports XDG would route test events into the real
    # events tree. Tests that exercise the override set their own value.
    unset XDG_STATE_HOME

    # Skip credential prompts
    export CLOUDIFY_SKIPCREDENTIALS=true

    # Default settings
    export CLOUDIFY_IS_LOCAL=true
    export CLOUDIFY_LOCAL_BIN="$CLOUDIFY_TMP/.local/bin"
    mkdir -p "$CLOUDIFY_LOCAL_BIN"

    export CLOUDIFY_LOCAL_USER=testuser
    export CLOUDIFY_LOCAL_PWD=dummy
    export CLOUDIFY_HOSTPWD=dummy
    export CLOUDIFY_RECIPE_FILENAME=init.sh

    export CLOUDIFY_CREDENTIALS_DIR="$CLOUDIFY_TMP/config"
    export CLOUDIFY_CREDENTIALS_FILE="$CLOUDIFY_CREDENTIALS_DIR/credentials"
    mkdir -p "$CLOUDIFY_CREDENTIALS_DIR"

    export CLOUDIFY_BOOTSTRAP_URL="https://gist.githubusercontent.com/rachidbch/2e10095b0042e784c557a15e2c804807/raw/3741c58d083f1463f6580e792f75ec227744a304/cloudify.sh"

    export DEBUG=false
    export CLOUDIFY_LOG_LEVEL=INFO

    # The repo tree UNDER TEST - the tree bats is running from, never a
    # mirror: under the shim the tests run in a fresh extraction
    # (/root/cloudify-run), while /root/cloudify is the clean-room mirror
    # (task sync) and may be stale. Tests that source/walk repo paths must
    # see the same bytes the run is testing. BATS_TEST_DIRNAME is tests/unit;
    # the repo root is two levels up.
    export CLOUDIFY_SCRIPT_DIR="$(cd "${BATS_TEST_DIRNAME:-$PWD}/../.." && pwd)"
}

# Teardown the test environment
teardown_test_env() {
    rm -rf "$CLOUDIFY_TMP"
    rm -rf "$CLOUDIFY_DIR"
}

# Source the cloudify script (for integration tests)
# This makes all functions available without executing main()
source_cloudify() {
    # shellcheck disable=SC1090
    source "$CLOUDIFY_SCRIPT_DIR/cloudify" --source-only 2>/dev/null || true
}

# decl_write <pkg> <line...> - write a package's declarations to
# $CLOUDIFY_DIR/pkg/<pkg>/.remote-vars.yaml from the old one-line shapes, so
# fixtures keep their compact form: `NAME` (required), `NAME=` (optional),
# `NAME=text` (defaulted, text is the display mirror) and `secret NAME` (marks
# NAME secret). Entry order is declaration order; a name only marked secret is
# appended as optional. Comments, blanks and other shapes write nothing.
decl_write() {
    local pkg="$1" line name dir
    shift
    local -a order=()
    local -A body=() secret=()
    for line in "$@"; do
        line="${line#"${line%%[![:space:]]*}"}"
        line="${line%"${line##*[![:space:]]}"}"
        if [[ "$line" =~ ^secret[[:space:]]+([A-Z_][A-Z0-9_]*)$ ]]; then
            secret[${BASH_REMATCH[1]}]=1
        elif [[ "$line" =~ ^([A-Z_][A-Z0-9_]*)=(.*)$ ]]; then
            name="${BASH_REMATCH[1]}"
            [[ -v "body[$name]" ]] || order+=("$name")
            if [[ -n "${BASH_REMATCH[2]}" ]]; then
                body[$name]="default: $(jq -Rn --arg v "${BASH_REMATCH[2]}" '$v')"
            else
                body[$name]=""
            fi
        elif [[ "$line" =~ ^([A-Z_][A-Z0-9_]*)$ ]]; then
            name="$line"
            [[ -v "body[$name]" ]] || order+=("$name")
            body[$name]="required: true"
        fi
    done
    for name in "${!secret[@]}"; do
        [[ -v "body[$name]" ]] || { order+=("$name"); body[$name]=""; }
    done
    dir="$CLOUDIFY_DIR/pkg/$pkg"
    mkdir -p "$dir"
    {
        for name in ${order[@]+"${order[@]}"}; do
            local fields="${body[$name]}"
            if [[ -n "${secret[$name]:-}" ]]; then
                fields="${fields:+$fields, }secret: true"
            fi
            printf '%s: {%s}\n' "$name" "$fields"
        done
    } > "$dir/.remote-vars.yaml"
}

# decl_mark_secret <pkg> <NAME> - mark NAME secret in the package's
# .remote-vars.yaml, declaring it optional when it is not declared yet.
decl_mark_secret() {
    local file="$CLOUDIFY_DIR/pkg/$1/.remote-vars.yaml"
    # The plain path form: an alternative-operator rewrite is a silent no-op
    # under yq v4.52 (the test host's version).
    NAME="$2" yq -i '.[strenv(NAME)].secret = true' "$file"
}
