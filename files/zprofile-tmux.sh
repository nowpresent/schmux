# >>> tmux-ssh-logging >>>
# Managed by macmini/setup.sh — do not edit between markers.
# Ensures Homebrew is on PATH so `tmux` (and other brew tools) resolve under SSH.
for __brew_cand in /opt/homebrew/bin/brew /usr/local/bin/brew; do
    if [[ -x "$__brew_cand" ]]; then
        eval "$("$__brew_cand" shellenv)"
        break
    fi
done
unset __brew_cand
if [[ -n "${SSH_CONNECTION:-}" ]] && [[ -z "${TMUX:-}" ]] && [[ -o interactive ]] && [[ -t 0 ]] && command -v tmux >/dev/null 2>&1; then
    if [[ -x "$HOME/.local/bin/tmux-ssh-launcher.sh" ]]; then
        exec "$HOME/.local/bin/tmux-ssh-launcher.sh"
    fi
fi
# <<< tmux-ssh-logging <<<
