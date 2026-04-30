#!/bin/zsh
# Per-SSH-connection process tree snapshotter.
# Polls every 60s; exits when the parent SSH login shell PID is gone.
# Captures only the SSH user's processes — sufficient for orphan/stale auditing
# of Claude sessions and child processes.
#
# Usage: proctree-snapshotter.sh <ssh_login_pid> <log_file>

set -u
umask 077  # log files owner-only — defense-in-depth on top of the 700 parent dir

SSH_PID="$1"
LOG_FILE="$2"
USER_NAME="${USER:-$(whoami)}"
INTERVAL="${PROCTREE_INTERVAL:-60}"

mkdir -p "$(dirname "$LOG_FILE")"

snapshot() {
    {
        echo ""
        echo "--- $(date -Iseconds) ---"
        ps -u "$USER_NAME" -o pid,ppid,stat,lstart,etime,%cpu,%mem,command 2>/dev/null
    } >> "$LOG_FILE"
}

{
    echo "=== proctree start $(date -Iseconds) ==="
    echo "ssh_pid=$SSH_PID user=$USER_NAME interval=${INTERVAL}s host=$(hostname -s)"
} >> "$LOG_FILE"

# Initial snapshot so even short sessions have at least one record.
snapshot

while kill -0 "$SSH_PID" 2>/dev/null; do
    sleep "$INTERVAL"
    kill -0 "$SSH_PID" 2>/dev/null || break
    snapshot
done

{
    echo ""
    echo "=== proctree end (ssh_pid $SSH_PID gone) $(date -Iseconds) ==="
} >> "$LOG_FILE"
