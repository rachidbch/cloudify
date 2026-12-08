#!/usr/bin/env bash
# lib/ivps.sh - how Cloudify runs ivps (Secret supply, capture and replay,
# ADR-047; PRD.md "Running ivps").
#
# Every ivps call goes through cloudify_ivps (or cloudify_ivps_probe):
#   - script mode (IVPS_NO_INPUT=1), so ivps never waits at a terminal inside
#     a Cloudify run; Cloudify's own check is the one place that waits;
#   - Cloudify's grant token file (SV_TOKENS_FILE) is exported to it, so one
#     pasted grant serves both tools;
#   - its error output is shown, not discarded; when ivps refuses for a missing
#     secret, its block is printed as is, except that ivps's own re-run line is
#     replaced by the Cloudify command the user typed.
set -Eeuo pipefail

[[ -n "${_CLOUDIFY_IVPS_LOADED:-}" ]] && return 0
_CLOUDIFY_IVPS_LOADED=1

# _cloudify_ivps_relay - filter ivps's stderr (stdin) to stdout: inside a refusal
# block the lines that re-run ivps become the Cloudify command line.
_cloudify_ivps_relay() {
    local line rerun="" inblock=0
    local re='^([[:space:]]*(SV_TOKENS?=("[^"]*"|[^[:space:]]+)[[:space:]]+)?)ivps([[:space:]].*)?$'
    if [[ -n "${_CLOUDIFY_ARGV[0]+x}" ]]; then
        rerun="cloudify$(printf ' %q' "${_CLOUDIFY_ARGV[@]}")"
    fi
    while IFS= read -r line || [[ -n "$line" ]]; do
        if [[ "$line" == *"needs secrets it could not get."* ]]; then
            inblock=1
            printf '%s\n' "$line"
            continue
        fi
        if ((inblock)) && [[ -n "$rerun" && "$line" =~ $re ]]; then
            line="${BASH_REMATCH[1]}$rerun"
        fi
        printf '%s\n' "$line"
    done
}

# _cloudify_ivps_env - hand ivps Cloudify's token file (one grant, both tools).
_cloudify_ivps_env() {
    local tf=""
    if declare -F cloudify_needs_tokens_file > /dev/null; then
        tf=$(cloudify_needs_tokens_file)
    fi
    [[ -z "$tf" ]] || export SV_TOKENS_FILE="$tf"
}

# cloudify_ivps <ivps args...> - run ivps in script mode. stdout and the exit
# status are ivps's own; stderr is shown live.
cloudify_ivps() {
    local rc=0
    _cloudify_ivps_env
    # stdout goes straight through (fd 3); stderr is relayed line by line.
    { IVPS_NO_INPUT=1 ivps "$@" 2>&1 1>&3 3>&- | _cloudify_ivps_relay >&2; } 3>&1 || rc=$?
    return "$rc"
}

# cloudify_ivps_probe <ivps args...> - for questions whose "no" is an expected
# answer (is this a node? is it a known host?): the ordinary error text is not
# shown, a secret refusal block always is.
cloudify_ivps_probe() {
    local rc=0 errf
    _cloudify_ivps_env
    errf=$(mktemp "${TMPDIR:-/tmp}/.cloudify-ivps-XXXXXX") || return 1
    IVPS_NO_INPUT=1 ivps "$@" 2> "$errf" || rc=$?
    if grep -q 'needs secrets it could not get' "$errf"; then
        _cloudify_ivps_relay < "$errf" >&2
    fi
    rm -f "$errf"
    return "$rc"
}
