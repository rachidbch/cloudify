#!/usr/bin/env bash
# Pre-flight for the dev push (task sync): the container name must resolve on
# THIS machine, before any file is pushed. A remote name is only a label in the
# Incus client config; it is not tied to the machine's hostname, so the machine
# that hosts the container needs its own name registered as a remote.
# Read-only. Usage: preflight-container.sh <remote:container | container>
set -uo pipefail

target="${1:-}"
[[ -n "$target" ]] || { echo "usage: preflight-container.sh <remote:container>" >&2; exit 64; }
remote="" ; [[ "$target" == *:* ]] && remote="${target%%:*}"

if [[ -n "$remote" ]]; then
    names=$(incus remote list --format csv 2>/dev/null | cut -d, -f1 | sed 's/ (current)$//') || names=""
    if ! grep -qxF "$remote" <<< "$names"; then
        cat >&2 <<MSG
preflight: this machine's Incus client has no remote named '$remote', so '$target' cannot be reached.
  If this machine hosts the container itself, name it as the local remote instead:
    export CLOUDIFY_TEST_CONTAINER=local:${target#*:}
  Do NOT register '$remote' as an alias of the local daemon: ivps then lists every local
  container twice and every bare '--on <name>' becomes ambiguous.
  If another machine hosts it, add that machine: incus remote add $remote <address>
MSG
        exit 1
    fi
fi

if ! incus list "$target" --format csv -c n 2>/dev/null | grep -q .; then
    echo "preflight: Incus does not answer for '$target' (no such container, or the server is unreachable)." >&2
    exit 1
fi
echo "preflight: '$target' resolves."
