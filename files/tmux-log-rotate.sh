#!/bin/zsh
# Daily log rotation for /usr/local/var/log/tmux.
# Compress logs older than 7 days (gzip), delete older than 30 days.
# Run via launchd (com.local.tmux-log-rotate) at 03:15 daily.

set -u

LOG_ROOT="/usr/local/var/log/tmux"
[[ ! -d "$LOG_ROOT" ]] && exit 0

# Compress >7d uncompressed logs.
find "$LOG_ROOT" -type f \( -name "*.log" \) -mtime +7 -print0 2>/dev/null \
    | xargs -0 -I{} gzip -q "{}" 2>/dev/null

# Delete >30d files (compressed or otherwise).
find "$LOG_ROOT" -type f \( -name "*.log" -o -name "*.log.gz" \) -mtime +30 -delete 2>/dev/null

# Remove empty date directories (depth >= 2 keeps the user/ root).
find "$LOG_ROOT" -mindepth 2 -type d -empty -delete 2>/dev/null

exit 0
