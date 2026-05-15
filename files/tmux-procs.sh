#!/bin/zsh
# On-demand process tree dump for the current SSH user.

set -u

usage() {
    cat <<'EOF'
Usage: tmux-procs

Prints a snapshot of all processes for the current user.
Useful for ad-hoc auditing of orphaned or stale processes inside a tmux session.

Columns: PID, PPID, STAT, start time, elapsed, %CPU, %MEM, command
EOF
}

case "${1:-}" in
    -h|--help) usage; exit 0 ;;
esac

USER_NAME="${USER:-$(whoami)}"

print -P "%F{cyan}=== $(date -Iseconds) processes for $USER_NAME on $(hostname -s) ===%f"
ps -u "$USER_NAME" -o pid,ppid,stat,lstart,etime,%cpu,%mem,command
