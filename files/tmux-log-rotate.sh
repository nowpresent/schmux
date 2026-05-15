#!/bin/bash
# Daily log rotation for ~/.local/var/log/schmux.
# Normally run by the user-level launchd agent (macOS) or systemd timer (Linux) at 03:15 daily.

set -u

usage() {
    cat <<'EOF'
Usage: tmux-log-rotate.sh [--help]

Rotates schmux session logs under ~/.local/var/log/schmux/.
Normally invoked by the user-level daemon at 03:15 daily; can also be run manually.

Policy:
  - Compress (gzip) logs older than 7 days
  - Delete logs older than 30 days
  - Remove empty date directories

Log location: ~/.local/var/log/schmux/
EOF
}

case "${1:-}" in
    -h|--help) usage; exit 0 ;;
esac

LOG_ROOT="$HOME/.local/var/log/schmux"
[[ ! -d "$LOG_ROOT" ]] && exit 0

# Compress >7d uncompressed logs.
find "$LOG_ROOT" -type f -name "*.log" -mtime +7 -print0 2>/dev/null \
    | xargs -0 -I{} gzip -q "{}" 2>/dev/null

# Delete >30d files (compressed or otherwise).
find "$LOG_ROOT" -type f \( -name "*.log" -o -name "*.log.gz" \) -mtime +30 -delete 2>/dev/null

# Remove empty date directories.
find "$LOG_ROOT" -mindepth 1 -type d -empty -delete 2>/dev/null

exit 0
