#!/bin/zsh
# On-demand process tree dump for the current SSH user.
# Useful for ad-hoc auditing of orphans/stale processes inside a tmux session.

set -u

USER_NAME="${USER:-$(whoami)}"

print -P "%F{cyan}=== $(date -Iseconds) processes for $USER_NAME on $(hostname -s) ===%f"
ps -u "$USER_NAME" -o pid,ppid,stat,lstart,etime,%cpu,%mem,command
