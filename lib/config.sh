#!/usr/bin/env bash
# lib/config.sh - Cloudify's non-secret settings file (Secret supply, capture
# and replay, ADR-047; PRD.md "What stays and what goes").
#
# `~/.config/cloudify/config` holds the settings that are not secrets: today
# the remote user name and the GitHub and GitLab user names. Secrets never live
# here - they come from the environment, then the vault. The file is read as
# data (one `NAME=value` per line, `#` comments, optional matching quotes),
# never evaluated, and only the names below are accepted. A caller's value wins,
# even an empty one. The old plain-text credentials file is retired: it is
# never read, and its presence is reported.
set -Eeuo pipefail

[[ -n "${_CLOUDIFY_CONFIG_LOADED:-}" ]] && return 0
_CLOUDIFY_CONFIG_LOADED=1

_CLOUDIFY_CONFIG_NAMES=(CLOUDIFY_REMOTE_USER CLOUDIFY_GITHUBUSER CLOUDIFY_GITLABUSER)

# cloudify_config_file - the settings file in the Cloudify config directory.
cloudify_config_file() {
    printf '%s\n' "${CLOUDIFY_CONFIG_FILE:-${CLOUDIFY_CREDENTIALS_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/cloudify}/config}"
}

# cloudify_config_load - export each setting the caller has not set. A leftover
# credentials file is warned about, never loaded.
cloudify_config_load() {
    local dir old file line n name value known ok
    dir="${CLOUDIFY_CREDENTIALS_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/cloudify}"
    old="$dir/credentials"
    if [[ -f "$old" ]]; then
        log_warn "$old is retired and no longer read. Move each secret into the vault (printf %s \"\$VALUE\" | sudo sv add CLOUDIFY/credentials/<NAME> --value-stdin), put the user names in $(cloudify_config_file) as NAME=value lines, then delete it."
    fi
    file=$(cloudify_config_file)
    [[ -f "$file" ]] || return 0
    n=0
    while IFS= read -r line || [[ -n "$line" ]]; do
        n=$((n + 1))
        line="${line#"${line%%[![:space:]]*}"}"
        line="${line%"${line##*[![:space:]]}"}"
        [[ -z "$line" || "$line" == \#* ]] && continue
        if [[ ! "$line" =~ ^([A-Z_][A-Z0-9_]*)=(.*)$ ]]; then
            die "config: $file line $n is not NAME=value."
        fi
        name="${BASH_REMATCH[1]}"
        value="${BASH_REMATCH[2]}"
        ok=0
        for known in "${_CLOUDIFY_CONFIG_NAMES[@]}"; do [[ "$known" == "$name" ]] && ok=1; done
        ((ok)) || die "config: $file line $n: '$name' is not a setting (allowed: ${_CLOUDIFY_CONFIG_NAMES[*]}). Secrets belong in the vault."
        if [[ ${#value} -ge 2 && ( "${value:0:1}" == '"' || "${value:0:1}" == "'" ) && "${value: -1}" == "${value:0:1}" ]]; then
            value="${value:1:${#value}-2}"
        fi
        [[ -n "${!name+x}" ]] || export "$name=$value"
    done < "$file"
    return 0
}
