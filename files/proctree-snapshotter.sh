#!/bin/bash
# Per-SSH-connection process tree snapshotter.
# Polls every 60s; exits when the parent SSH login shell PID is gone.

set -u
umask 077

usage() {
    cat <<'EOF'
Usage: proctree-snapshotter.sh <ssh_login_pid> <log_file>

Polls the process tree for the SSH user every 60 seconds until the given SSH
login PID exits, then writes a final snapshot and exits.
Called automatically by tmux-ssh-launcher.sh; not typically invoked directly.

Arguments:
  <ssh_login_pid>  PID of the SSH login shell to monitor
  <log_file>       Path to write process tree snapshots

Environment:
  PROCTREE_INTERVAL  Snapshot interval in seconds (default: 60)
EOF
}

case "${1:-}" in
    -h|--help) usage; exit 0 ;;
esac

if [[ $# -lt 2 ]]; then
    usage >&2; exit 1
fi

SSH_PID="$1"
LOG_FILE="$2"
USER_NAME="${USER:-$(whoami)}"
INTERVAL="${PROCTREE_INTERVAL:-60}"

mkdir -p "$(dirname "$LOG_FILE")"

snapshot() {
    {
        echo ""
        echo "--- $(date +%Y-%m-%dT%H:%M:%S%z) ---"
        ps -u "$USER_NAME" -o pid,ppid,stat,lstart,etime,%cpu,%mem,command 2>/dev/null
    } >> "$LOG_FILE"
}

{
    echo "=== proctree start $(date +%Y-%m-%dT%H:%M:%S%z) ==="
    echo "ssh_pid=$SSH_PID user=$USER_NAME interval=${INTERVAL}s host=$(hostname -s)"
} >> "$LOG_FILE"

snapshot

while kill -0 "$SSH_PID" 2>/dev/null; do
    sleep "$INTERVAL"
    kill -0 "$SSH_PID" 2>/dev/null || break
    snapshot
done

{
    echo ""
    echo "=== proctree end (ssh_pid $SSH_PID gone) $(date +%Y-%m-%dT%H:%M:%S%z) ==="
} >> "$LOG_FILE"
