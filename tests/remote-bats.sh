#!/usr/bin/env bash
# One plain ssh session to the test target: stream the tree in, run bats
# there (non-tty => live TAP), stream it back, tear the run dir down; the
# SSH failures keep their exit status; local staging/report failures also fail.
# CLOUDIFY_TEST_TARGET defaults to cloudify; CLOUDIFY_PKGS_REGISTRY_DIR selects the
# register checkout to stage (its committed tree only).
# Usage: tests/remote-bats.sh <name> <bats args...>
set -euo pipefail
cd "$(dirname "$0")/.." || exit
name=${1:?usage: tests/remote-bats.sh <name> <bats args...>}; shift
target=${CLOUDIFY_TEST_TARGET:-cloudify}
data_home="${XDG_DATA_HOME:-}"
[[ "$data_home" == /* ]] || data_home="$HOME/.local/share"
register="${CLOUDIFY_PKGS_REGISTRY_DIR:-$data_home/cloudify/pkg}"
if [[ ! -e "$register/.git" ]]; then
    printf 'Test register must be a Git checkout at %s. Clone the private GitHub register first.\n' "$register" >&2
    exit 1
fi
register_status=$(git -C "$register" status --porcelain)
if [[ -n "$register_status" ]]; then
    printf 'Test register has uncommitted changes at %s. Commit the register tree before staging it.\n' "$register" >&2
    exit 1
fi
printf -v bats_args ' %q' "$@"
mkdir -p results
report_dir=$(mktemp -d "results/$name.XXXXXXXX")
ln -sfn "${report_dir#results/}/report.tap" "results/$name.tap"
archive="$report_dir/tree.tar"
trap 'trash-put -- "$archive"' EXIT
register_commit=$(git -C "$register" rev-parse HEAD)
git -C "$register" archive --format=tar --prefix=pkg/ "$register_commit" > "$archive"
tar -C . -rf "$archive" lib tests schemas runbooks cloudify VERSION secret-needs.yaml .gitignore
printf 'Staged package register %s at %s\n' "$register_commit" "$register"
set +e
# Arguments are deliberately expanded here after shell quoting, not on the target.
# shellcheck disable=SC2029
ssh "root@$target" "
      set -eu
      command -v trash-put
      d=\$(mktemp -d /root/cloudify-run-XXXXXX)
      trap 'trash-put -- \"\$d\"' EXIT
      tar -xf - -C \"\$d\"
      cd \"\$d\"
      export CLOUDIFY_TEST_PKGS_DIR=\"\$d/pkg\"
      export CLOUDIFY_PKGS_REGISTRY_DIR=\"\$CLOUDIFY_TEST_PKGS_DIR\"
      if bats${bats_args} 9>&1; then rc=0; else rc=\$?; fi
      exit \$rc
    " < "$archive" 2>&1 | tee "$report_dir/report.tap"
pipeline_status=("${PIPESTATUS[@]}")
rc=${pipeline_status[0]}
if (( rc == 0 )); then rc=${pipeline_status[1]}; fi
exit "$rc"
