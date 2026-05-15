#!/bin/zsh
# Invoked by tmux hooks (session-created, after-new-window, after-split-window).
# Starts pipe-pane logging for the given pane to a date-stamped file.
# Idempotent: tmux pipe-pane -o is a no-op if a pipe already exists for the pane.

set -u
umask 077  # log files owner-only — defense-in-depth on top of the 700 parent dir

usage() {
    cat <<'EOF'
Usage: tmux-pane-log-start.sh <pane_id>

Starts pipe-pane logging for a tmux pane to a date-stamped log file.
Called automatically by tmux hooks; not typically invoked directly.

Arguments:
  <pane_id>    tmux pane ID (e.g. %0, %1)

Log location: /usr/local/var/log/tmux/<user>/<YYYY-MM-DD>/<HHMMSS>-pane-<id>.log
EOF
}

case "${1:-}" in
    -h|--help) usage; exit 0 ;;
esac

if [[ $# -lt 1 ]]; then
    usage >&2; exit 1
fi

PANE_ID="$1"
USER_NAME="${USER:-$(whoami)}"
DATE_DIR=$(date +%Y-%m-%d)
TIME_PREFIX=$(date +%H%M%S)

LOG_DIR="/usr/local/var/log/tmux/${USER_NAME}/${DATE_DIR}"
LOG_FILE="${LOG_DIR}/${TIME_PREFIX}-pane-${PANE_ID#%}.log"

mkdir -p "$LOG_DIR"
chmod 700 "$LOG_DIR" 2>/dev/null || true

{
    echo ""
    echo "=== pane ${PANE_ID} start $(date -Iseconds) ==="
    echo "session=$(tmux display-message -p -t "$PANE_ID" '#{session_name}' 2>/dev/null || echo unknown)"
    echo "window=$(tmux display-message -p -t "$PANE_ID" '#{window_index}:#{window_name}' 2>/dev/null || echo unknown)"
    echo ""
} >> "$LOG_FILE"

LOG_FILE_Q=$(printf '%q' "$LOG_FILE")
tmux pipe-pane -t "$PANE_ID" -o "exec cat >> $LOG_FILE_Q"
