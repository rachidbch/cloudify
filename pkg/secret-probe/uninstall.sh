#!/usr/bin/env bash
# secret-probe - uninstall: remove the receipt, report and generated secret.
# Idempotent. Nothing else was installed.
rm -rf "$HOME/.secret-probe" || die "secret-probe: cannot remove $HOME/.secret-probe"
log_info "secret-probe: removed"
