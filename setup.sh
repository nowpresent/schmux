#!/bin/zsh
# Sets up tmux SSH session logging on this host.

set -eu

usage() {
    cat <<'EOF'
Usage: setup.sh [--help]

Installs tmux SSH session logging on this macOS host. Idempotent — safe to run
multiple times.

What it does:
  1. Backs up ~/.tmux.conf, ~/.zprofile, ~/.zshrc to ~/.config-backups/<timestamp>/
  2. Installs tmux and ansifilter via Homebrew if missing
  3. Creates log directory at /usr/local/var/log/tmux/<user>/
  4. Installs helper scripts to ~/.local/bin/
  5. Installs ~/.tmux.conf with per-pane logging hooks
  6. Appends SSH launcher block to ~/.zprofile
  7. Installs log rotation launchd daemon and helper dirs (runs daily at 03:15)
  8. Registers this user in the daemon's user registry (used by uninstall.sh)

Run via deploy.sh from your local machine, or directly on the target host after
syncing this repo to ~/.macmini-setup/:

  cd ~/.macmini-setup && ./setup.sh

Requires: macOS, Homebrew, sudo (for log directory and launchd setup)
EOF
}

case "${1:-}" in
    -h|--help) usage; exit 0 ;;
esac

SCRIPT_DIR="${0:A:h}"
FILES_DIR="${SCRIPT_DIR}/files"
USER_NAME="${USER:-$(whoami)}"
TS=$(date +%Y%m%d-%H%M%S)
BACKUP_DIR="${HOME}/.config-backups/${TS}"
LOG_ROOT="/usr/local/var/log/tmux"
LOCAL_BIN="${HOME}/.local/bin"

log()  { print -P "%F{blue}[setup]%f $*"; }
warn() { print -P "%F{yellow}[setup] WARN:%f $*"; }
err()  { print -P "%F{red}[setup] ERROR:%f $*" >&2; exit 1; }

[[ "$(uname -s)" == "Darwin" ]] || err "macOS only (this is for the Mac mini)."
[[ -d "$FILES_DIR" ]] || err "files/ dir not found at $FILES_DIR"

# 1. Backups
log "Backing up existing configs to $BACKUP_DIR"
mkdir -p "$BACKUP_DIR"
for f in "$HOME/.tmux.conf" "$HOME/.zprofile" "$HOME/.zshrc"; do
    if [[ -e "$f" ]]; then
        cp -p "$f" "$BACKUP_DIR/"
        log "  backed up $(basename "$f")"
    fi
done

# 2. Prerequisites
log "Locating Homebrew"
# Apple Silicon: /opt/homebrew. Intel: /usr/local. Search both, then PATH.
BREW=""
for cand in /opt/homebrew/bin/brew /usr/local/bin/brew; do
    if [[ -x "$cand" ]]; then BREW="$cand"; break; fi
done
if [[ -z "$BREW" ]] && command -v brew >/dev/null 2>&1; then
    BREW="$(command -v brew)"
fi
if [[ -z "$BREW" ]]; then
    err "Homebrew not found at /opt/homebrew/bin/brew, /usr/local/bin/brew, or on PATH. Install from https://brew.sh first."
fi
log "  brew at $BREW"
# Set up brew env (PATH, MANPATH, etc.) for the rest of this script
eval "$("$BREW" shellenv)"

log "Checking tmux + ansifilter"
_installed=$("$BREW" list --formula 2>/dev/null)
for pkg in tmux ansifilter; do
    if ! grep -qx "$pkg" <<< "$_installed"; then
        log "  installing $pkg"
        "$BREW" install "$pkg"
    else
        log "  $pkg already installed"
    fi
done

# 3. Log directory
log "Creating $LOG_ROOT/$USER_NAME"
sudo mkdir -p "$LOG_ROOT/$USER_NAME"
sudo chown root:staff "$LOG_ROOT"
sudo chmod 750 "$LOG_ROOT"
sudo chown "${USER_NAME}:staff" "$LOG_ROOT/$USER_NAME"
chmod 700 "$LOG_ROOT/$USER_NAME"

# 4. Install scripts to ~/.local/bin (already on PATH via the user's existing
#    `. "$HOME/.local/bin/env"` line in .zshrc).
log "Installing scripts to $LOCAL_BIN"
mkdir -p "$LOCAL_BIN"
for s in tmux-ssh-launcher.sh tmux-pane-log-start.sh proctree-snapshotter.sh tmux-log-view.sh tmux-procs.sh; do
    install -m 755 "$FILES_DIR/$s" "$LOCAL_BIN/$s"
    log "  installed $s"
done

# Convenience symlinks without .sh extension for the user-facing tools.
ln -sf "$LOCAL_BIN/tmux-log-view.sh" "$LOCAL_BIN/tmux-log-view"
ln -sf "$LOCAL_BIN/tmux-procs.sh"    "$LOCAL_BIN/tmux-procs"

# 5. tmux config
log "Installing ~/.tmux.conf"
install -m 644 "$FILES_DIR/tmux.conf" "$HOME/.tmux.conf"

# 6. .zprofile block
log "Updating ~/.zprofile (marker block)"
ZPROFILE="$HOME/.zprofile"
touch "$ZPROFILE"
if grep -q "^# >>> tmux-ssh-logging >>>" "$ZPROFILE"; then
    log "  removing old block"
    awk '/^# >>> tmux-ssh-logging >>>/,/^# <<< tmux-ssh-logging <<</ { next } { print }' "$ZPROFILE" > "$ZPROFILE.tmp"
    mv "$ZPROFILE.tmp" "$ZPROFILE"
fi
# Ensure trailing newline before appending
[[ -s "$ZPROFILE" ]] && [[ "$(tail -c 1 "$ZPROFILE")" != "" ]] && echo "" >> "$ZPROFILE"
cat "$FILES_DIR/zprofile-tmux.sh" >> "$ZPROFILE"
log "  appended block"

# 7. Log rotation: install script + launchd job
# Script lives under /Library/Application Support/ in a root:wheel-only dir
# (not /usr/local/bin) so an admin-writable Homebrew prefix on Intel can't
# allow staff users to replace a root-running helper. Stdio writes go to
# /Library/Logs/com.local.tmux-log-rotate/ for the same reason.
log "Installing log rotation (launchd)"
ROTATE_DIR="/Library/Application Support/com.local.tmux-log-rotate"
ROTATE_LOG_DIR="/Library/Logs/com.local.tmux-log-rotate"
sudo mkdir -p "$ROTATE_DIR" "$ROTATE_LOG_DIR"
sudo chown root:wheel "$ROTATE_DIR" "$ROTATE_LOG_DIR"
sudo chmod 755 "$ROTATE_DIR"
sudo chmod 700 "$ROTATE_LOG_DIR"
# Register this user so uninstall.sh knows when it's the last active install
USERS_DIR="$ROTATE_DIR/users"
sudo mkdir -p "$USERS_DIR"
sudo chown root:wheel "$USERS_DIR"
sudo chmod 755 "$USERS_DIR"
sudo touch "$USERS_DIR/$USER_NAME"
sudo chown root:wheel "$USERS_DIR/$USER_NAME"
sudo chmod 644 "$USERS_DIR/$USER_NAME"
log "  registered user $USER_NAME"

sudo install -m 755 -o root -g wheel "$FILES_DIR/tmux-log-rotate.sh" "$ROTATE_DIR/tmux-log-rotate.sh"
sudo install -m 644 -o root -g wheel "$FILES_DIR/com.local.tmux-log-rotate.plist" /Library/LaunchDaemons/com.local.tmux-log-rotate.plist

sudo rm -f /usr/local/bin/tmux-log-rotate.sh  # migrate from legacy install location
sudo launchctl unload /Library/LaunchDaemons/com.local.tmux-log-rotate.plist 2>/dev/null || true
sudo launchctl load -w /Library/LaunchDaemons/com.local.tmux-log-rotate.plist
log "  launchd job loaded (runs daily at 03:15)"

# 8. Optionally kill existing tmux server so the new config takes effect
if pgrep -u "$USER_NAME" -x tmux >/dev/null 2>&1; then
    print -P "%F{yellow}[setup]%f An existing tmux server is running."
    print -n "Kill it now so the new config applies to fresh sessions? [y/N] "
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
