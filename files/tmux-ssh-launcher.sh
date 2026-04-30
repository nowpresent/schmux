#!/bin/zsh
# Invoked from ~/.zprofile via `exec` when an interactive SSH login shell starts.
# Shows existing tmux sessions, lets the user attach or create new, and starts
# a per-SSH-connection process tree snapshotter.
#
# This script's PID is the SSH-spawned login shell PID (because of `exec`).
# When `exec tmux ...` runs, this PID becomes the tmux client; when that exits,
# SSH disconnects and the snapshotter (which polls $SSH_PID) exits with it.

set -u

USER_NAME="${USER:-$(whoami)}"
DATE_DIR=$(date +%Y-%m-%d)
TIME_PREFIX=$(date +%H%M%S)
SSH_PID="$$"
SSH_CLIENT_RAW="${SSH_CLIENT:-${SSH_CONNECTION:-}}"
SSH_CLIENT_IP="${SSH_CLIENT_RAW%% *}"
SSH_CLIENT_IP="${SSH_CLIENT_IP:-unknown}"

LOG_DIR="/usr/local/var/log/tmux/${USER_NAME}/${DATE_DIR}"
SSH_LOG="${LOG_DIR}/${TIME_PREFIX}-${SSH_CLIENT_IP}-${SSH_PID}.ssh.log"
PROCTREE_LOG="${LOG_DIR}/${TIME_PREFIX}-${SSH_CLIENT_IP}-${SSH_PID}.proctree.log"

mkdir -p "$LOG_DIR"
chmod 700 "$LOG_DIR" 2>/dev/null || true

{
    echo "=== ssh login $(date -Iseconds) ==="
    echo "user=$USER_NAME"
    echo "ssh_client=$SSH_CLIENT_RAW"
    echo "ssh_connection=${SSH_CONNECTION:-}"
    echo "tty=$(tty 2>/dev/null || echo unknown)"
    echo "pid=$SSH_PID"
} >> "$SSH_LOG"

# Start proctree snapshotter, parent-tied to this shell PID.
nohup "$HOME/.local/bin/proctree-snapshotter.sh" "$SSH_PID" "$PROCTREE_LOG" >/dev/null 2>&1 &
disown 2>/dev/null || true

# Show chooser
typeset -a session_names
typeset -A session_meta
while IFS='|' read -r _name _wins _attached _created; do
    [[ -z "$_name" ]] && continue
    session_names+=("$_name")
    session_meta[$_name]="${_wins} win  ${_attached:+attached  }created ${_created}"
done < <(tmux list-sessions -F '#{session_name}|#{session_windows}|#{?session_attached,1,}|#{t:session_created}' 2>/dev/null)

HOST_SHORT=$(hostname -s)

# Helper: prompt for an optional purpose label and build the new-session name.
# Sanitizes to [a-zA-Z0-9._-]; spaces become dashes; everything else dropped.
build_new_session_name() {
    local label
    print ""
    print -P "  %F{cyan}New session label%f (optional — e.g. %F{244}claude-codebase-review%f, or Enter to skip):"
    print -nP "  %B%F{yellow}❯%f%b "
    read -r label || label=""
    label="${label// /-}"
    label="${label//[^a-zA-Z0-9._-]/}"
    label="${label##-}"; label="${label%%-}"
    if [[ -n "$label" ]]; then
        REPLY="ssh-$(date +%Y%m%d-%H%M%S)-${SSH_PID}-${label}"
    else
        REPLY="ssh-$(date +%Y%m%d-%H%M%S)-${SSH_PID}"
    fi
}

RULE="━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
SESSION_COUNT=${#session_names[@]}

# Introduction — log paths and a brief cheatsheet so the user knows where
# session output lands and which helpers exist.
print ""
print ""
print -P "%F{cyan}${RULE}%f"
print -P "  %BIntroduction%b"
print -P "%F{cyan}${RULE}%f"
print ""
print -P "  %F{244}Logs    /usr/local/var/log/tmux/${USER_NAME}/${DATE_DIR}/%f"
print -P "  %F{244}Tools   tmux-log-view --latest | --list | --grep PAT     tmux-procs%f"
print -P "  %F{244}Detach  Ctrl-b d  (sessions persist across SSH disconnects)%f"
print ""

# Unified header — same shape regardless of count. Bold title between cyan
# rules. No background fill so theme-remapped palette slots can't make it
# unreadable.
print -P "%F{cyan}${RULE}%f"
print -P "  %B${SESSION_COUNT} tmux session$([[ $SESSION_COUNT -eq 1 ]] || echo s) on ${HOST_SHORT}%b"
print -P "%F{cyan}${RULE}%f"
print ""

if (( SESSION_COUNT == 0 )); then
    build_new_session_name
    new_name="$REPLY"
    print -P "  Creating: %B${new_name}%b"
    print ""
    echo "tmux_action=new session=$new_name at $(date -Iseconds)" >> "$SSH_LOG"
    exec tmux new-session -s "$new_name"
fi

local i=1
for _name in "${session_names[@]}"; do
    print -P "    %F{green}%B${i})%b%f  %B${_name}%b  %F{244}— ${session_meta[$_name]}%f"
    ((i++))
done

print ""
print -P "    %F{cyan}<number>%f or %F{cyan}<name>%f   attach to that session"
print -P "    %F{cyan}n%f or %F{cyan}<Enter>%f         create new session"
print -P "    %F{cyan}q%f                       quit (no tmux, plain shell)"
print ""
print -nP "  %B%F{yellow}❯%f%b Choose: "
read -r choice || choice=""

# Pure-numeric choice → translate to the indexed session name.
if [[ "$choice" == <-> ]] && (( choice >= 1 && choice <= ${#session_names[@]} )); then
    choice="${session_names[$choice]}"
fi

case "$choice" in
    ""|n|N)
        build_new_session_name
        new_name="$REPLY"
        print -P "  Creating: %B${new_name}%b"
        echo "tmux_action=new session=$new_name at $(date -Iseconds)" >> "$SSH_LOG"
        exec tmux new-session -s "$new_name"
        ;;
    q|Q)
        echo "tmux_action=quit at $(date -Iseconds)" >> "$SSH_LOG"
        print -P "  %F{244}Continuing without tmux. Type 'exit' to disconnect.%f"
        # `-i` not `-l`: a login shell would re-source ~/.zprofile and re-enter
        # this launcher (infinite loop). Brew/PATH is already in env via exec.
        exec zsh -i
        ;;
    *)
        if tmux has-session -t "$choice" 2>/dev/null; then
            echo "tmux_action=attach session=$choice at $(date -Iseconds)" >> "$SSH_LOG"
            exec tmux attach -t "$choice"
        else
            print -P "  %F{red}No session named '$choice'. Creating new with that name.%f"
            echo "tmux_action=new session=$choice (named) at $(date -Iseconds)" >> "$SSH_LOG"
            exec tmux new-session -s "$choice"
        fi
        ;;
esac
