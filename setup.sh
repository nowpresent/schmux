#!/bin/bash
# Sets up schmux (tmux SSH session logging) on this host.

set -eu

usage() {
    cat <<'EOF'
Usage: setup.sh [--help]

Installs schmux tmux SSH session logging on this macOS or Linux host.
Idempotent — safe to run multiple times.

What it does:
  1. Checks prerequisites (tmux, ansifilter)
  2. Backs up ~/.tmux.conf, ~/.bash_profile to ~/.config-backups/<timestamp>/
  3. Creates log directory at ~/.local/var/log/schmux/
  4. Installs helper scripts to ~/.local/bin/
  5. Installs ~/.tmux.conf with per-pane logging hooks
  6. Appends schmux block to ~/.bash_profile
  7. Installs user-level log rotation daemon (launchd on macOS, systemd on Linux)

Run via deploy.sh from your local machine, or directly on the target host:

  cd ~/.schmux && ./setup.sh

Requires: tmux, ansifilter (install manually before running — see Prerequisites below)
  macOS:  brew install tmux ansifilter
  Debian: sudo apt install tmux ansifilter
EOF
}

case "${1:-}" in
    -h|--help) usage; exit 0 ;;
esac

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
FILES_DIR="$SCRIPT_DIR/files"
USER_NAME="${USER:-$(whoami)}"
TS=$(date +%Y%m%d-%H%M%S)
BACKUP_DIR="$HOME/.config-backups/$TS"
LOG_ROOT="$HOME/.local/var/log/schmux"
LOCAL_BIN="$HOME/.local/bin"

_blue='\033[34m'; _yellow='\033[33m'; _red='\033[31m'; _reset='\033[0m'
log()  { printf "${_blue}[setup]${_reset} %s\n" "$*"; }
warn() { printf "${_yellow}[setup] WARN:${_reset} %s\n" "$*"; }
err()  { printf "${_red}[setup] ERROR:${_reset} %s\n" "$*" >&2; exit 1; }

OS=$(uname -s)
[[ "$OS" == "Darwin" || "$OS" == "Linux" ]] || err "Unsupported OS: $OS (macOS and Linux only)"
[[ -d "$FILES_DIR" ]] || err "files/ dir not found at $FILES_DIR"

# 1. Prerequisites
log "Checking prerequisites"
_missing=()
for cmd in tmux ansifilter; do
    command -v "$cmd" >/dev/null 2>&1 || _missing+=("$cmd")
done
if [[ ${#_missing[@]} -gt 0 ]]; then
    err "Missing required tools: ${_missing[*]}
  macOS:  brew install ${_missing[*]}
  Debian: sudo apt install ${_missing[*]}"
fi
log "  tmux and ansifilter present"

# 2. Backups
log "Backing up existing configs to $BACKUP_DIR"
mkdir -p "$BACKUP_DIR"
for f in "$HOME/.tmux.conf" "$HOME/.bash_profile"; do
    if [[ -e "$f" ]]; then
        cp -p "$f" "$BACKUP_DIR/"
        log "  backed up $(basename "$f")"
    fi
done

# 3. Log directory
log "Creating log directory at $LOG_ROOT"
mkdir -p "$LOG_ROOT"
chmod 700 "$LOG_ROOT"

# 4. Install scripts to ~/.local/bin/
log "Installing scripts to $LOCAL_BIN"
mkdir -p "$LOCAL_BIN"
for s in tmux-ssh-launcher.sh tmux-pane-log-start.sh proctree-snapshotter.sh tmux-log-view.sh tmux-procs.sh tmux-log-rotate.sh; do
    install -m 755 "$FILES_DIR/$s" "$LOCAL_BIN/$s"
    log "  installed $s"
done

ln -sf "$LOCAL_BIN/tmux-log-view.sh" "$LOCAL_BIN/tmux-log-view"
ln -sf "$LOCAL_BIN/tmux-procs.sh"    "$LOCAL_BIN/tmux-procs"

# 5. tmux config
log "Installing ~/.tmux.conf"
install -m 644 "$FILES_DIR/tmux.conf" "$HOME/.tmux.conf"

# 6. .bash_profile block
log "Updating ~/.bash_profile (marker block)"
BASH_PROFILE="$HOME/.bash_profile"
touch "$BASH_PROFILE"
if grep -q "^# >>> schmux >>>" "$BASH_PROFILE"; then
    log "  removing old block"
    awk '/^# >>> schmux >>>/,/^# <<< schmux <<</ { next } { print }' "$BASH_PROFILE" > "$BASH_PROFILE.tmp"
    mv "$BASH_PROFILE.tmp" "$BASH_PROFILE"
fi
[[ -s "$BASH_PROFILE" ]] && [[ "$(tail -c 1 "$BASH_PROFILE")" != "" ]] && echo "" >> "$BASH_PROFILE"
cat "$FILES_DIR/bash-profile-block.sh" >> "$BASH_PROFILE"
log "  appended block to ~/.bash_profile"

# 7. User-level log rotation daemon
log "Installing log rotation daemon"
if [[ "$OS" == "Darwin" ]]; then
    LAUNCH_AGENTS="$HOME/Library/LaunchAgents"
    PLIST="$LAUNCH_AGENTS/com.local.schmux-log-rotate.plist"
    mkdir -p "$LAUNCH_AGENTS"
    cat > "$PLIST" <<PLISTEOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>com.local.schmux-log-rotate</string>
    <key>ProgramArguments</key>
    <array>
        <string>$LOCAL_BIN/tmux-log-rotate.sh</string>
    </array>
    <key>StartCalendarInterval</key>
    <dict>
        <key>Hour</key>
        <integer>3</integer>
        <key>Minute</key>
        <integer>15</integer>
    </dict>
    <key>StandardOutPath</key>
    <string>$LOG_ROOT/log-rotate.stdout.log</string>
    <key>StandardErrorPath</key>
    <string>$LOG_ROOT/log-rotate.stderr.log</string>
    <key>RunAtLoad</key>
    <false/>
</dict>
</plist>
PLISTEOF
    launchctl unload "$PLIST" 2>/dev/null || true
    launchctl load -w "$PLIST"
    log "  launchd user agent loaded (runs daily at 03:15)"
else
    SYSTEMD_USER="$HOME/.config/systemd/user"
    mkdir -p "$SYSTEMD_USER"
    install -m 644 "$FILES_DIR/schmux-log-rotate.service" "$SYSTEMD_USER/schmux-log-rotate.service"
    install -m 644 "$FILES_DIR/schmux-log-rotate.timer"   "$SYSTEMD_USER/schmux-log-rotate.timer"
    systemctl --user daemon-reload
    systemctl --user enable --now schmux-log-rotate.timer
    loginctl enable-linger "$USER_NAME"
    log "  systemd user timer enabled (runs daily at 03:15)"
fi

# 8. Optionally kill existing tmux server so the new config takes effect
if pgrep -u "$USER_NAME" -x tmux >/dev/null 2>&1; then
    printf "${_yellow}[setup]${_reset} An existing tmux server is running.\n"
    printf 'Kill it now so the new config applies to fresh sessions? [y/N] '
    read -r ans
    if [[ "$ans" == "y" || "$ans" == "Y" ]]; then
        tmux kill-server 2>/dev/null || true
        log "  tmux server killed"
    else
        warn "  skipped. Existing panes will keep using the old config until manually killed."
    fi
fi

log "Done. Backup: $BACKUP_DIR"
log "Test by logging out and SSHing back in."
