#!/bin/zsh
# Removes the tmux SSH logging setup.

set -eu

usage() {
    cat <<'EOF'
Usage: uninstall.sh [--help]

Removes the tmux SSH logging setup from this host.

What is removed:
  - SSH launcher block from ~/.zprofile
  - Managed ~/.tmux.conf (only if installed by setup.sh)
  - Helper scripts from ~/.local/bin/
  - launchd log rotation daemon and its plist (only if no other users are registered)

What is preserved:
  - Logs at /usr/local/var/log/tmux/
  - Config backups at ~/.config-backups/
EOF
}

case "${1:-}" in
    -h|--help) usage; exit 0 ;;
esac

USER_NAME="${USER:-$(whoami)}"
LOCAL_BIN="${HOME}/.local/bin"

log()  { print -P "%F{blue}[uninstall]%f $*"; }

# 1. Strip block from ~/.zprofile
ZPROFILE="$HOME/.zprofile"
if [[ -f "$ZPROFILE" ]] && grep -q "^# >>> tmux-ssh-logging >>>" "$ZPROFILE"; then
    awk '/^# >>> tmux-ssh-logging >>>/,/^# <<< tmux-ssh-logging <<</ { next } { print }' "$ZPROFILE" > "$ZPROFILE.tmp"
    mv "$ZPROFILE.tmp" "$ZPROFILE"
    log "stripped block from ~/.zprofile"
fi

# 2. Remove ~/.tmux.conf only if it matches our managed marker
if [[ -f "$HOME/.tmux.conf" ]] && grep -q "Managed by macmini/setup.sh" "$HOME/.tmux.conf" 2>/dev/null; then
    rm "$HOME/.tmux.conf"
    log "removed managed ~/.tmux.conf"
elif [[ -f "$HOME/.tmux.conf" ]]; then
    log "~/.tmux.conf exists but not managed — leaving alone"
fi

# 3. Remove scripts from ~/.local/bin
for s in tmux-ssh-launcher.sh tmux-pane-log-start.sh proctree-snapshotter.sh tmux-log-view.sh tmux-procs.sh tmux-log-view tmux-procs; do
    rm -f "$LOCAL_BIN/$s"
done
log "removed scripts from $LOCAL_BIN"

# 4. Deregister user; remove launchd daemon only if no other users remain
ROTATE_DIR="/Library/Application Support/com.local.tmux-log-rotate"
ROTATE_LOG_DIR="/Library/Logs/com.local.tmux-log-rotate"
USERS_DIR="$ROTATE_DIR/users"
LOG_ROOT="/usr/local/var/log/tmux"

if [[ ! -d "$USERS_DIR" ]]; then
    log "  user registry not found (legacy install) — keeping launchd daemon"
    log "  Re-run setup.sh for each user to register, then uninstall again to remove"
else
    sudo rm -f "$USERS_DIR/$USER_NAME"
    remaining=$(ls -1 "$USERS_DIR" 2>/dev/null | tr '\n' ' ')
    remaining="${remaining% }"
    if [[ -n "$remaining" ]]; then
        log "  other users still registered: ${remaining}— keeping launchd daemon"
    else
        sudo launchctl unload /Library/LaunchDaemons/com.local.tmux-log-rotate.plist 2>/dev/null || true
        sudo rm -f /Library/LaunchDaemons/com.local.tmux-log-rotate.plist
        sudo rm -rf "$ROTATE_DIR"
        sudo rm -rf "$ROTATE_LOG_DIR"
        sudo rm -f /usr/local/bin/tmux-log-rotate.sh   # legacy install location
        log "  last registered user — removed launchd daemon and rotator"
    fi
fi

log "Done."
log "  Preserved: $LOG_ROOT/$USER_NAME/ (logs)  ~/.config-backups/ (backups)"
