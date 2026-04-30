#!/bin/zsh
# Removes the tmux SSH logging setup.
# Logs under /usr/local/var/log/tmux/ are preserved.
# Backups under ~/.config-backups/ are preserved.

set -eu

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

# 4. Unload + remove launchd job and rotation script
sudo launchctl unload /Library/LaunchDaemons/com.local.tmux-log-rotate.plist 2>/dev/null || true
sudo rm -f /Library/LaunchDaemons/com.local.tmux-log-rotate.plist
sudo rm -rf "/Library/Application Support/com.local.tmux-log-rotate"
sudo rm -rf /Library/Logs/com.local.tmux-log-rotate
sudo rm -f /usr/local/bin/tmux-log-rotate.sh   # legacy install location
log "unloaded launchd job and removed rotator script"

log "Done. Logs preserved at /usr/local/var/log/tmux/. Backups at ~/.config-backups/."
