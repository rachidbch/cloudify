#!/usr/bin/env bash
# lib/lint.sh - `cloudify lint [<pkg>]`: package dev-time checks (ADR-042/047).
# The name-ending safety net masks a value but never asks for it, captures it
# or replays it - only `secret: true` does. And a working secret the remote
# payload does not forward reaches the host as empty while its needs check
# passed. Both fail silently at runtime; this catches them at dev time.
# Reads local files only; no dispatch, no store, no secret read.
set -Eeuo pipefail

[[ -n "${_CLOUDIFY_LINT_LOADED:-}" ]] && return 0
_CLOUDIFY_LINT_LOADED=1

# _cloudify_lint_root - the tree to lint: the active CLOUDIFY_DIR, else the script's.
_cloudify_lint_root() {
    printf '%s\n' "${CLOUDIFY_DIR:-${CLOUDIFY_SCRIPT_DIR:-.}}"
}

# _cloudify_lint_allowlist - the variable names the remote payload forwards
# (the envsubst list in lib/remote.sh's sync function, read from the loaded
# function itself so the linter can never drift from the real payload).
_cloudify_lint_allowlist() {
    declare -F cloudify_remote_sync > /dev/null || die "lint: lib/remote.sh is not loaded."
    declare -f cloudify_remote_sync | grep -o '\\\$[A-Za-z_][A-Za-z0-9_]*' | sed 's/^\\\$//' | sort -u
}

# _cloudify_lint_needs <file> - one `key<TAB>when` line per working-secret
# entry of a secret-needs.yaml (anchors resolved by yq).
_cloudify_lint_needs() {
    yq -r '.commands | to_entries | .[] | .value[] | [.key, (.when // "")] | @tsv' "$1" 2>/dev/null
}

# _cloudify_lint_needs_file <file> <label> - every key must be a name the
# payload forwards, unless the entry is local-only.
_cloudify_lint_needs_file() {
    local file="$1" label="$2" key when errs=0
    while IFS=$'\t' read -r key when; do
        [[ -z "$key" || "$when" == "local" ]] && continue
        if ! _cloudify_lint_allowlist | grep -qx "$key"; then
            printf 'lint: %s: %s never reaches a remote host (not in the payload allow-list); use a forwarded name or declare when: local\n' "$label" "$key" >&2
            errs=1
        fi
    done < <(_cloudify_lint_needs "$file")
    return "$errs"
}

# cloudify_lint_pkg <name> - lint one package's declarations.
cloudify_lint_pkg() {
    local name="${1:?usage: cloudify_lint_pkg <name>}"
    cloudify_package_exists "$name" || die "Unknown package '$name'."
    local decl rows errs=0 n _k _m secret _rest
    decl="$CLOUDIFY_PKGS_DIR/$name/.remote-vars.yaml"

    if [[ -f "$decl" ]]; then
        rows=$(_cloudify_vars_yaml_rows "$decl") || { printf 'lint: %s: unreadable declarations\n' "$decl" >&2; return 1; }
        while IFS=$'\x1f' read -r n _k _m secret _rest; do
            [[ -n "$n" ]] || continue
            if [[ "$secret" != true ]] && _cloudify_vars_is_secret_name "$n"; then
                printf 'lint: pkg/%s/.remote-vars.yaml: %s looks secret by name; mark it secret: true or rename it (the suffix net only masks)\n' "$name" "$n" >&2
                errs=1
            fi
        done <<< "$rows"
    fi

    local needs="$CLOUDIFY_PKGS_DIR/$name/secret-needs.yaml"
    [[ -f "$needs" ]] && { _cloudify_lint_needs_file "$needs" "pkg/$name/secret-needs.yaml" || errs=1; }
    return "$errs"
}

# cloudify_lint_all - every package (plus Cloudify's own working-secret file)
# and every runbook's declared inputs.
cloudify_lint_all() {
    local root name rb line entry errs=0
    local -a entries=()
    root=$(_cloudify_lint_root)

    [[ -f "$root/secret-needs.yaml" ]] && { _cloudify_lint_needs_file "$root/secret-needs.yaml" "secret-needs.yaml" || errs=1; }

    for name in "$CLOUDIFY_PKGS_DIR"/*/; do
        [[ -d "$name" ]] || continue
        cloudify_lint_pkg "$(basename "$name")" || errs=1
    done

    while IFS= read -r rb; do
        line=$(grep -m1 '^inputs:' "$rb") || continue
        line="${line#inputs:}"
        IFS=',' read -ra entries <<< "$line"
        for entry in "${entries[@]}"; do
            entry="${entry#"${entry%%[![:space:]]*}"}"
            entry="${entry%"${entry##*[![:space:]]}"}"
            [[ -z "$entry" || "$entry" == secret\ * ]] && continue
            if _cloudify_vars_is_secret_name "$entry"; then
                printf 'lint: %s: input %s looks secret by name; mark it: secret %s, in inputs:\n' "${rb#"$root"/}" "$entry" "$entry" >&2
                errs=1
            fi
        done
    done < <(find "$root/runbooks" -mindepth 3 -maxdepth 3 -name runbook.md 2>/dev/null | sort)
    return "$errs"
}
