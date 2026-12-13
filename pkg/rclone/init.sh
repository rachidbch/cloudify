#!/usr/bin/env bash
# Rclone Installation

pkg_depends jq

# --- Install guard ---
if command -v rclone >/dev/null 2>&1 && [[ -z "${CLOUDIFY_FORCE:-}" ]] && [[ -z "${CLOUDIFY_CLEAR_DATA:-}" ]]; then
    log_info "rclone already installed. Skipping (use --clear-data to reinstall)."
    return 0
fi

# --- Clear data if requested ---
if [[ "${CLOUDIFY_CLEAR_DATA:-}" == "true" ]]; then
    log_info "Clearing rclone data..."
    rm -rf "$HOME/.config/rclone"
fi

pkg_install_release rclone "rclone/rclone"

# Create a S3 Rclone remote in ~/.config/rclone/rclone.conf by evaluating ./rclone.conf and copying on the host
# =NOTE= This is done to prevent leaking credentials in git repos as the rclone.conf template committed only contains environment variable names
PKG_DEBUG "${RED}Creating ${HOME}/.config/rclone/rclone.conf file"
mkdir -p "$HOME/.config/rclone" || die "rclone: could not create the config directory"
(umask 077; envsubst < "${BASH_SOURCE[0]%/*}/rclone.conf" > "$HOME/.config/rclone/rclone.conf") \
    || die "rclone: could not render rclone.conf"
PKG_DEBUG "${RED}Created ${HOME}/.config/rclone/rclone.conf file"
