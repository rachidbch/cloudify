#!/usr/bin/env bash
# secret-probe - a manual live test of Cloudify's secret supply (ADR-047).
# It installs nothing. It proves sudo works and records, for every secret that
# reached this host, a fingerprint (length + 8 hex of sha256; never the value)
# in ~/.secret-probe/receipt. `cloudify verify secret-probe` re-checks it.
# See README.md in this directory for the run sheet.

PROBE_DIR="$HOME/.secret-probe"

# _probe_fp <value> - "absent", or "len=N sha=xxxxxxxx".
_probe_fp() {
    local v="${1-}"
    if [[ -z "$v" ]]; then
        printf 'absent'
    else
        printf 'len=%s sha=%s' "${#v}" "$(printf %s "$v" | sha256sum | cut -c1-8)"
    fi
}

mkdir -p "$PROBE_DIR" || die "secret-probe: cannot create $PROBE_DIR"
chmod 700 "$PROBE_DIR"

# The host-generated secret is made once and kept, so the vault entry the owner
# stores for it stays valid across installs.
if [[ ! -s "$PROBE_DIR/generated" ]]; then
    (umask 077; head -c 12 /dev/urandom | od -An -tx1 | tr -d ' \n' > "$PROBE_DIR/generated") \
        || die "secret-probe: cannot generate the host secret"
fi
chmod 600 "$PROBE_DIR/generated"

# Sudo: the whole point of the working secret for remote sudo.
sudo_uid=$(sudo id -u 2>&1) || true
[[ "$sudo_uid" == "0" ]] || die "secret-probe: sudo did not give root (got: ${sudo_uid:-nothing})"

generated=$(cat "$PROBE_DIR/generated")
{
    printf 'sudo uid=0\n'
    printf 'CLOUDIFY_GITHUB_READONLY_TOKEN %s\n' "$(_probe_fp "${CLOUDIFY_GITHUB_READONLY_TOKEN:-}")"
    printf 'CLOUDIFY_GITLABPWD %s\n' "$(_probe_fp "${CLOUDIFY_GITLABPWD:-}")"
    printf 'CLOUDIFY_PROBE_ENV_SECRET %s\n' "$(_probe_fp "${CLOUDIFY_PROBE_ENV_SECRET:-}")"
    printf 'CLOUDIFY_PROBE_PROMPT_SECRET %s\n' "$(_probe_fp "${CLOUDIFY_PROBE_PROMPT_SECRET:-}")"
    printf 'CLOUDIFY_PROBE_SUFFIX_TOKEN %s\n' "$(_probe_fp "${CLOUDIFY_PROBE_SUFFIX_TOKEN:-}")"
    printf 'CLOUDIFY_PROBE_GENERATED_SECRET %s\n' "$(_probe_fp "$generated")"
    printf 'CLOUDIFY_PROBE_PLAIN %s\n' "${CLOUDIFY_PROBE_PLAIN:-plain-ok}"
} > "$PROBE_DIR/receipt" || die "secret-probe: cannot write the receipt"
chmod 600 "$PROBE_DIR/receipt"
log_info "secret-probe: receipt written to $PROBE_DIR/receipt"
