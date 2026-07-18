#!/bin/bash
# Removes the schmux tmux SSH logging setup.

set -eu

usage() {
    cat <<'EOF'
Usage: uninstall.sh [--help]

Removes the schmux tmux SSH logging setup from this host.

What is removed:
  - schmux block from ~/.bash_profile
  - Managed ~/.tmux.conf (only if installed by setup.sh)
  - Helper scripts from ~/.local/bin/
  - User-level log rotation daemon (launchd on macOS, systemd on Linux)
  - schmux-web scripts, virtualenv (~/.local/lib/schmux-web/), and daemon if present

What is preserved:
  - Logs at ~/.local/var/log/schmux/
  - Config backups at ~/.config-backups/
EOF
}

case "${1:-}" in
    -h|--help) usage; exit 0 ;;
esac

USER_NAME="${USER:-$(whoami)}"
LOCAL_BIN="$HOME/.local/bin"
LOG_ROOT="$HOME/.local/var/log/schmux"
OS=$(uname -s)

_blue='\033[34m'; _reset='\033[0m'
log() { printf "${_blue}[uninstall]${_reset} %s\n" "$*"; }

# 1. Strip block from ~/.bash_profile
BASH_PROFILE="$HOME/.bash_profile"
if [[ -f "$BASH_PROFILE" ]] && grep -q "^# >>> schmux >>>" "$BASH_PROFILE"; then
    awk '/^# >>> schmux >>>/,/^# <<< schmux <<</ { next } { print }' "$BASH_PROFILE" > "$BASH_PROFILE.tmp"
    mv "$BASH_PROFILE.tmp" "$BASH_PROFILE"
    log "stripped block from ~/.bash_profile"
fi

# 2. Remove ~/.tmux.conf only if managed
if [[ -f "$HOME/.tmux.conf" ]] && grep -q "Managed by schmux/setup.sh" "$HOME/.tmux.conf" 2>/dev/null; then
    rm "$HOME/.tmux.conf"
    log "removed managed ~/.tmux.conf"
elif [[ -f "$HOME/.tmux.conf" ]]; then
    log "~/.tmux.conf exists but not managed by schmux — leaving alone"
fi

# 3. Remove scripts from ~/.local/bin
for s in tmux-ssh-launcher.sh tmux-pane-log-start.sh proctree-snapshotter.sh tmux-log-view.sh tmux-procs.sh tmux-log-rotate.sh tmux-log-view tmux-procs schmux-web.py schmux-web; do
    rm -f "$LOCAL_BIN/$s"
done
rm -rf "$HOME/.local/lib/schmux-web"
log "removed scripts from $LOCAL_BIN"

# 4. Remove user-level log rotation daemon
if [[ "$OS" == "Darwin" ]]; then
    LAUNCH_AGENTS="$HOME/Library/LaunchAgents"
    PLIST="$LAUNCH_AGENTS/com.local.schmux-log-rotate.plist"
    if [[ -f "$PLIST" ]]; then
        launchctl unload "$PLIST" 2>/dev/null || true
        rm -f "$PLIST"
        log "removed log rotation launchd agent"
    fi
    WEB_PLIST="$LAUNCH_AGENTS/com.local.schmux-web.plist"
    if [[ -f "$WEB_PLIST" ]]; then
        launchctl unload "$WEB_PLIST" 2>/dev/null || true
        rm -f "$WEB_PLIST"
        log "removed schmux-web launchd agent"
    fi
else
    SYSTEMD_USER="$HOME/.config/systemd/user"
    systemctl --user disable --now schmux-log-rotate.timer 2>/dev/null || true
    rm -f "$SYSTEMD_USER/schmux-log-rotate.timer" "$SYSTEMD_USER/schmux-log-rotate.service"
    systemctl --user disable --now schmux-web.service 2>/dev/null || true
    rm -f "$SYSTEMD_USER/schmux-web.service"
    systemctl --user daemon-reload 2>/dev/null || true
    log "removed systemd units"
fi

log "Done."
log "  Preserved: $LOG_ROOT/ (logs)  $HOME/.config-backups/ (backups)"
