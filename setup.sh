#!/bin/bash
# Sets up schmux (tmux SSH session logging) on this host.

set -eu

usage() {
    cat <<'EOF'
Usage: setup.sh [--with-web] [--help]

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

Options:
  --with-web   Also install schmux-web (Python log browser at http://127.0.0.1:8765)
               Requires: python3, uv
                 macOS:  brew install python3 uv
                 Debian: curl -LsSf https://astral.sh/uv/install.sh | sh
               Dependencies are installed automatically into a uv virtualenv.

Run via deploy.sh from your local machine, or directly on the target host:

  cd ~/.schmux && ./setup.sh [--with-web]

Requires: tmux, ansifilter (install manually before running — see Prerequisites below)
  macOS:  brew install tmux ansifilter
  Debian: sudo apt install tmux ansifilter
EOF
}

WITH_WEB=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        -h|--help)   usage; exit 0 ;;
        --with-web)  WITH_WEB=1 ;;
        *)           printf 'setup.sh: unknown option: %s\n' "$1" >&2; usage >&2; exit 1 ;;
    esac
    shift
done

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

# Ensure Homebrew is on PATH so prerequisite checks find brew-installed tools
# (tmux, ansifilter, uv) when setup runs via a non-login SSH shell.
for __brew_cand in /opt/homebrew/bin/brew /usr/local/bin/brew; do
    if [[ -x "$__brew_cand" ]]; then
        eval "$("$__brew_cand" shellenv)"
        break
    fi
done
unset __brew_cand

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

if [[ "$WITH_WEB" -eq 1 ]]; then
    log "Checking web prerequisites (--with-web)"
    if ! command -v python3 >/dev/null 2>&1; then
        err "python3 not found
  macOS:  brew install python3
  Debian: sudo apt install python3"
    fi
    if ! command -v uv >/dev/null 2>&1; then
        err "uv not found
  macOS:  brew install uv
  Any:    curl -LsSf https://astral.sh/uv/install.sh | sh"
    fi
    log "  python3 and uv present"
fi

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

if [[ "$WITH_WEB" -eq 1 ]]; then
    log "Installing schmux-web"
    WEB_LIB="$HOME/.local/lib/schmux-web"
    mkdir -p "$WEB_LIB"
    for f in schmux_web.py log_parser.py ansi_renderer.py web_app.py requirements.txt; do
        install -m 644 "$FILES_DIR/schmux-web/$f" "$WEB_LIB/$f"
        log "  installed $f"
    done
    cp -r "$FILES_DIR/schmux-web/templates" "$WEB_LIB/"
    log "  installed templates/"
    log "  creating virtualenv and installing dependencies (uv)"
    uv venv "$WEB_LIB/.venv" --quiet
    uv pip install --quiet --python "$WEB_LIB/.venv/bin/python" -r "$WEB_LIB/requirements.txt"
    log "  dependencies installed"
    cat > "$LOCAL_BIN/schmux-web" <<'SHEOF'
#!/bin/bash
exec "$HOME/.local/lib/schmux-web/.venv/bin/python" \
     "$HOME/.local/lib/schmux-web/schmux_web.py" "$@"
SHEOF
    chmod 755 "$LOCAL_BIN/schmux-web"
    log "  installed schmux-web entry point"
fi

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

if [[ "$WITH_WEB" -eq 1 ]]; then
    log "Installing schmux-web daemon"
    VENV_PYTHON="$HOME/.local/lib/schmux-web/.venv/bin/python"
    WEB_SCRIPT="$HOME/.local/lib/schmux-web/schmux_web.py"
    if [[ "$OS" == "Darwin" ]]; then
        LAUNCH_AGENTS="$HOME/Library/LaunchAgents"
        WEB_PLIST="$LAUNCH_AGENTS/com.local.schmux-web.plist"
        mkdir -p "$LAUNCH_AGENTS"
        cat > "$WEB_PLIST" <<WEBPLISTEOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>com.local.schmux-web</string>
    <key>ProgramArguments</key>
    <array>
        <string>$VENV_PYTHON</string>
        <string>$WEB_SCRIPT</string>
        <string>--host</string>
        <string>127.0.0.1</string>
        <string>--port</string>
        <string>8765</string>
    </array>
    <key>KeepAlive</key>
    <true/>
    <key>StandardOutPath</key>
    <string>$LOG_ROOT/web.stdout.log</string>
    <key>StandardErrorPath</key>
    <string>$LOG_ROOT/web.stderr.log</string>
    <key>RunAtLoad</key>
    <true/>
</dict>
</plist>
WEBPLISTEOF
        launchctl unload "$WEB_PLIST" 2>/dev/null || true
        launchctl load -w "$WEB_PLIST"
        log "  launchd agent loaded (schmux-web at http://127.0.0.1:8765)"
    else
        SYSTEMD_USER="${SYSTEMD_USER:-$HOME/.config/systemd/user}"
        mkdir -p "$SYSTEMD_USER"
        install -m 644 "$FILES_DIR/schmux-web.service" "$SYSTEMD_USER/schmux-web.service"
        systemctl --user daemon-reload
        systemctl --user enable --now schmux-web.service
        log "  systemd service enabled (schmux-web at http://127.0.0.1:8765)"
    fi
fi

# 8. Reload the new config into any running tmux server (non-destructive).
# Applies updated options and the pipe-pane logging hooks live, without killing
# sessions or the processes running in them.
if pgrep -u "$USER_NAME" -x tmux >/dev/null 2>&1; then
    if tmux source-file "$HOME/.tmux.conf" 2>/dev/null; then
        log "  reloaded ~/.tmux.conf into the running tmux server (sessions preserved)"
    else
        warn "  could not reload config into the running server; new sessions will still pick it up"
    fi
fi

log "Done. Backup: $BACKUP_DIR"
log "Test by logging out and SSHing back in."
[[ "$WITH_WEB" -eq 1 ]] && log "  schmux-web running at http://127.0.0.1:8765"
