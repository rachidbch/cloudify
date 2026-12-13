#!/usr/bin/env bash

# Restic Installation 

pkg_depends rclone

# --- Install guard ---
if command -v restic >/dev/null 2>&1 && [[ -z "${CLOUDIFY_FORCE:-}" ]] && [[ -z "${CLOUDIFY_CLEAR_DATA:-}" ]]; then
    log_info "restic already installed. Skipping (use --clear-data to reinstall)."
    return 0
fi

# --- Clear data if requested ---
if [[ "${CLOUDIFY_CLEAR_DATA:-}" == "true" ]]; then
    log_info "Clearing restic data..."
    rm -rf "$HOME/.config/restic"
fi

pkg_install_release restic "restic/restic"

# Copy Restic scripts
# =NOTE= These are custom scripts that aim to ease restic use (in manual and cron mode) 

PKG_DEBUG "Creating /usr/local/bin/resticfy file"
#  Ensure it's owned by root:root and it can be executed by everybody but not modified or read
sudo cp "${BASH_SOURCE[0]%/*}/resticfy" /usr/local/bin/resticfy \
    || die "restic: could not copy resticfy"
sudo chown root:root /usr/local/bin/resticfy
sudo chmod 711 /usr/local/bin/resticfy
PKG_DEBUG "Created /usr/local/bin/resticfy file"

PKG_DEBUG "Creating 'Default' restic backup Operation"
mkdir -p "$HOME/.config/restic/Operations/Default/"
touch "$HOME/.config/restic/Operations/Default/whitelist"
touch "$HOME/.config/restic/Operations/Default/blacklist"
[[ -f "$HOME/.config/restic/Operations/Default/.repo" ]] || echo "rclone:${CLOUDIFY_RCLONE_REMOTE:-default}:cloudify/$(hostname)" > "$HOME/.config/restic/Operations/Default/.repo" 
PKG_DEBUG "Created 'Default' restic backup Operation"

# =NOTE= Look at the dance around the simple quote!
#        Unfortunately this is required because the whole heredoc will be surrounded by single quote in our implementation of tee shadow function
#        And this escape syntax (The only way to escape a single quote inside a single quote string) is needed for the quote to make it to the cloudify-backup file ...
PKG_DEBUG "Creating Default Backup cron job"
sudo tee /etc/cron.daily/cloudify-backup <<EOF
#!/usr/bin/env bash
/usr/bin/logger '\''BEGIN RESTIC'\''
export RESTIC_PASSWORD='\''${RESTIC_PASSWORD}'\''
export RCLONE_TIMEOUT=50m
/usr/local/bin/resticfy All '\''${USER}'\'' >> /var/log/cloudify-backup.log  2>&1
unset RESTIC_PASSWORD
/usr/bin/logger '\''END RESTIC'\''
EOF

#sudo chown root:root /etc/cron.daily/cloudify-backup
sudo chmod 700 /etc/cron.daily/cloudify-backup
PKG_DEBUG "Created Default Backup cron job."

