#!/bin/bash
# Invoked from ~/.bash_profile via `exec` when an interactive SSH login shell starts.
# Shows existing tmux sessions, lets the user attach or create new, and starts
# a per-SSH-connection process tree snapshotter.
#
# This script's PID is the SSH-spawned login shell PID (because of `exec`).
# When `exec tmux ...` runs, this PID becomes the tmux client; when that exits,
# SSH disconnects and the snapshotter (which polls $SSH_PID) exits with it.

set -u
umask 077

USER_NAME="${USER:-$(whoami)}"
DATE_DIR=$(date +%Y-%m-%d)
TIME_PREFIX=$(date +%H%M%S)
SSH_PID="$$"
SSH_CLIENT_RAW="${SSH_CLIENT:-${SSH_CONNECTION:-}}"
SSH_CLIENT_IP="${SSH_CLIENT_RAW%% *}"
SSH_CLIENT_IP="${SSH_CLIENT_IP:-unknown}"

LOG_DIR="$HOME/.local/var/log/schmux/${DATE_DIR}"
SSH_LOG="${LOG_DIR}/${TIME_PREFIX}-${SSH_CLIENT_IP}-${SSH_PID}.ssh.log"
PROCTREE_LOG="${LOG_DIR}/${TIME_PREFIX}-${SSH_CLIENT_IP}-${SSH_PID}.proctree.log"

mkdir -p "$LOG_DIR"
chmod 700 "$LOG_DIR" 2>/dev/null || true

{
    echo "=== ssh login $(date +%Y-%m-%dT%H:%M:%S%z) ==="
    echo "user=$USER_NAME"
    echo "ssh_client=$SSH_CLIENT_RAW"
    echo "ssh_connection=${SSH_CONNECTION:-}"
    echo "tty=$(tty 2>/dev/null || echo unknown)"
    echo "pid=$SSH_PID"
} >> "$SSH_LOG"

# Start proctree snapshotter, parent-tied to this shell PID.
nohup "$HOME/.local/bin/proctree-snapshotter.sh" "$SSH_PID" "$PROCTREE_LOG" >/dev/null 2>&1 &
disown 2>/dev/null || true

# Collect session info into parallel arrays (bash 3.2 compatible, no assoc arrays)
session_names=()
session_infos=()
while IFS='|' read -r _name _wins _attached _created; do
    [[ -z "$_name" ]] && continue
    session_names+=("$_name")
    _info="${_wins} win"
    [[ -n "$_attached" ]] && _info="$_info  attached"
    _info="$_info  created ${_created}"
    session_infos+=("$_info")
done < <(tmux list-sessions -F '#{session_name}|#{session_windows}|#{?session_attached,1,}|#{t:session_created}' 2>/dev/null)

HOST_SHORT=$(hostname -s)

# Prompt for an optional purpose label and build the new-session name.
# Output written to REPLY (global variable).
build_new_session_name() {
    local label
    printf '\n'
    printf '  \033[36mNew session label\033[0m (optional — e.g. \033[90mclaude-codebase-review\033[0m, or Enter to skip):\n'
    printf '  \033[1;33m❯\033[0m '
    read -r label || label=""
    label="${label// /-}"
    label=$(printf '%s' "$label" | LC_ALL=C tr -cd 'a-zA-Z0-9._-')
    label="${label##-}"; label="${label%%-}"
    if [[ -n "$label" ]]; then
        REPLY="ssh-$(date +%Y%m%d-%H%M%S)-${SSH_PID}-${label}"
    else
        REPLY="ssh-$(date +%Y%m%d-%H%M%S)-${SSH_PID}"
    fi
}

RULE="━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
SESSION_COUNT=${#session_names[@]}

printf '\n'
printf '\n'
printf '\033[36m%s\033[0m\n' "$RULE"
printf '  \033[1mIntroduction\033[0m\n'
printf '\033[36m%s\033[0m\n' "$RULE"
printf '\n'
printf '  \033[90mLogs    %s/%s/\033[0m\n' "$HOME/.local/var/log/schmux" "$DATE_DIR"
printf '  \033[90mTools   tmux-log-view --latest | --list | --grep PAT     tmux-procs\033[0m\n'
printf '  \033[90mDetach  Ctrl-b d  (sessions persist across SSH disconnects)\033[0m\n'
printf '\n'

printf '\033[36m%s\033[0m\n' "$RULE"
if (( SESSION_COUNT == 1 )); then
    printf '  \033[1m%d tmux session on %s\033[0m\n' "$SESSION_COUNT" "$HOST_SHORT"
else
    printf '  \033[1m%d tmux sessions on %s\033[0m\n' "$SESSION_COUNT" "$HOST_SHORT"
fi
printf '\033[36m%s\033[0m\n' "$RULE"
printf '\n'

if (( SESSION_COUNT > 0 )); then
    i=1
    for idx in "${!session_names[@]}"; do
        printf '    \033[32;1m%d)\033[0m  \033[1m%s\033[0m  \033[90m— %s\033[0m\n' \
            "$i" "${session_names[$idx]}" "${session_infos[$idx]}"
        ((i++))
    done
    printf '\n'
    printf '    \033[36m<number>\033[0m or \033[36m<name>\033[0m   attach to that session\n'
fi
printf '    \033[36mn\033[0m or \033[36m<Enter>\033[0m         create new session\n'
printf '    \033[36mq\033[0m                       quit (no tmux, plain shell)\n'
printf '\n'
printf '  \033[1;33m❯\033[0m Choose: '
read -r choice || choice=""

# Pure-numeric choice → translate to the indexed session name.
# bash arrays are 0-indexed; display is 1-indexed, so subtract 1.
if (( SESSION_COUNT > 0 )) && [[ "$choice" =~ ^[0-9]+$ ]] && (( choice >= 1 && choice <= SESSION_COUNT )); then
    choice="${session_names[$((choice-1))]}"
fi

case "$choice" in
    ""|n|N)
        build_new_session_name
        new_name="$REPLY"
        printf '  Creating: \033[1m%s\033[0m\n' "$new_name"
        echo "tmux_action=new session=$new_name at $(date +%Y-%m-%dT%H:%M:%S%z)" >> "$SSH_LOG"
        exec tmux new-session -s "$new_name"
        ;;
    q|Q)
        echo "tmux_action=quit at $(date +%Y-%m-%dT%H:%M:%S%z)" >> "$SSH_LOG"
        printf '  \033[90mContinuing without tmux. Type '\''exit'\'' to disconnect.\033[0m\n'
        exec bash -i
        ;;
    *)
        if tmux has-session -t "$choice" 2>/dev/null; then
            echo "tmux_action=attach session=$choice at $(date +%Y-%m-%dT%H:%M:%S%z)" >> "$SSH_LOG"
            exec tmux attach -t "$choice"
        else
            printf '  \033[31mNo session named '\''%s'\''. Creating new with that name.\033[0m\n' "$choice"
            echo "tmux_action=new session=$choice (named) at $(date +%Y-%m-%dT%H:%M:%S%z)" >> "$SSH_LOG"
            exec tmux new-session -s "$choice"
        fi
        ;;
esac
