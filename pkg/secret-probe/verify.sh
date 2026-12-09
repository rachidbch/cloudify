#!/usr/bin/env bash
# secret-probe verify.sh - re-check what install recorded (README.md has the sheet).
# Exit status is the verdict: cloudify prints "Verified secret-probe" or fails.
# The table is also written to ~/.secret-probe/report; read it with
#   cloudify --on <host> exec 'cat ~/.secret-probe/report'
pkg_verify() {
    local dir="$HOME/.secret-probe" report line name want have bad=0 notes=0
    [[ -f "$dir/receipt" ]] || { echo "secret-probe: no receipt, install first" >&2; return 1; }
    report="$dir/report"
    : > "$report"; chmod 600 "$report"

    _fp() {
        local v="${1-}"
        if [[ -z "$v" ]]; then printf 'absent'; else printf 'len=%s sha=%s' "${#v}" "$(printf %s "$v" | sha256sum | cut -c1-8)"; fi
    }
    _row() { printf '%-5s %-34s %s\n' "$1" "$2" "$3" >> "$report"; }

    # sudo, with the password the dispatch handed to the host.
    if [[ "$(sudo id -u 2>&1)" == "0" ]]; then _row OK sudo "root through sudo"; else _row FAIL sudo "sudo did not give root"; bad=1; fi

    # Inputs verify needs: what verify received must equal what install saw.
    for name in CLOUDIFY_PROBE_ENV_SECRET CLOUDIFY_PROBE_PROMPT_SECRET; do
        want=$(grep "^$name " "$dir/receipt" | head -1); want=${want#"$name "}
        have=$(_fp "${!name:-}")
        if [[ "$want" == "$have" && "$want" != "absent" ]]; then
            _row OK "$name" "replayed value equals the captured one ($have)"
        else
            _row FAIL "$name" "install saw [$want], verify got [$have]"; bad=1
        fi
    done

    # The host-generated secret: compared with the file once the owner stored it.
    name=CLOUDIFY_PROBE_GENERATED_SECRET
    want=$(_fp "$(cat "$dir/generated" 2>/dev/null)")
    have=$(_fp "${!name:-}")
    if [[ "$have" == "absent" ]]; then
        _row NOTE "$name" "not stored in the vault yet (cloudify deployment secret set ...)"; notes=1
    elif [[ "$have" == "$want" ]]; then
        _row OK "$name" "vault value equals the host-generated one ($have)"
    else
        _row FAIL "$name" "host has [$want], verify got [$have]"; bad=1
    fi

    # Install-only secrets are not asked for at verify; show what install saw.
    while IFS= read -r line; do
        case "$line" in
            CLOUDIFY_GITHUB_READONLY_TOKEN\ *|CLOUDIFY_GITLABPWD\ *|CLOUDIFY_PROBE_SUFFIX_TOKEN\ *|CLOUDIFY_PROBE_PLAIN\ *)
                _row INFO "${line%% *}" "at install: ${line#* }" ;;
        esac
    done < "$dir/receipt"

    if (( bad )); then
        printf 'secret-probe: FAIL\n' >> "$report"; cat "$report" >&2; return 1
    fi
    if (( notes )); then printf 'secret-probe: PASS (generated secret not yet exercised)\n' >> "$report"
    else printf 'secret-probe: PASS\n' >> "$report"; fi
    return 0
}
