#!/bin/zsh
# View a tmux session log with ANSI colors rendered (default), or stripped (--plain).
#
# Usage:
#   tmux-log-view <file>            render with colors via less -R
#   tmux-log-view --plain <file>    strip ANSI, paginate
#   tmux-log-view --list            list logs (most recent first)
#   tmux-log-view --latest          open the most recent pane log
#   tmux-log-view --grep <pattern>  ANSI-stripped grep across all logs

set -u

USER_NAME="${USER:-$(whoami)}"
LOG_ROOT="/usr/local/var/log/tmux/${USER_NAME}"

usage() {
    cat <<'EOF'
Usage:
  tmux-log-view <file>            render with colors via less -R
  tmux-log-view --plain <file>    strip ANSI, paginate
  tmux-log-view --list            list logs, most recent first
  tmux-log-view --latest          open the most recent pane log
  tmux-log-view --grep <pattern>  ANSI-stripped grep across all logs
EOF
}

strip_ansi() {
    if command -v ansifilter >/dev/null 2>&1; then
        ansifilter
    else
        sed -E 's/\x1B\[[0-9;?]*[ -/]*[@-~]//g; s/\x1B\][^\x07]*\x07//g; s/\r//g'
    fi
}

read_maybe_gz() {
    local f="$1"
    if [[ "$f" == *.gz ]]; then
        gzip -dc "$f"
    else
        cat "$f"
    fi
}

case "${1:-}" in
    ""|-h|--help)
        usage; exit 0 ;;
    --list)
        find "$LOG_ROOT" -type f \( -name "*.log" -o -name "*.log.gz" \) -exec stat -f "%m %N" {} + 2>/dev/null \
            | sort -rn | awk '{ ts=$1; $1=""; printf "%s  %s\n", strftime("%Y-%m-%d %H:%M:%S", ts), substr($0,2) }'
        ;;
    --latest)
        latest=$(find "$LOG_ROOT" -type f -name "*-pane-*.log" -exec stat -f "%m %N" {} + 2>/dev/null \
            | sort -rn | head -1 | cut -d' ' -f2-)
        if [[ -z "$latest" ]]; then
            echo "No pane logs found under $LOG_ROOT" >&2
            exit 1
        fi
        echo "Opening: $latest" >&2
        less -R "$latest"
        ;;
    --plain)
        shift
        [[ $# -lt 1 ]] && { usage; exit 1; }
        read_maybe_gz "$1" | strip_ansi | less
        ;;
    --grep)
        shift
        [[ $# -lt 1 ]] && { usage; exit 1; }
        pattern="$1"
        find "$LOG_ROOT" -type f \( -name "*.log" -o -name "*.log.gz" \) -print0 \
            | while IFS= read -r -d '' f; do
                read_maybe_gz "$f" | strip_ansi | grep --color=always -Hn -e "$pattern" 2>/dev/null \
                    | sed "s|^|$f: |"
            done
        ;;
    *)
        if [[ "$1" == *.gz ]]; then
            gzip -dc "$1" | less -R
        else
            less -R "$1"
        fi
        ;;
esac
