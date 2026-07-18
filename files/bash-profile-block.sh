# >>> schmux >>>
# Managed by schmux/setup.sh — do not edit between markers.
# Ensures Homebrew is on PATH so tmux (and other brew tools) resolve under SSH.
for __brew_cand in /opt/homebrew/bin/brew /usr/local/bin/brew; do
    if [[ -x "$__brew_cand" ]]; then
        eval "$("$__brew_cand" shellenv)"
        break
    fi
done
unset __brew_cand
# Normalize an unknown TERM so tmux/ncurses apps don't hard-fail
# ("missing or unsuitable terminal"). Terminals like Ghostty ship their own
# terminfo the remote host lacks; fall back to a universal entry.
if [[ -n "${SSH_CONNECTION:-}" ]] && [[ -n "${TERM:-}" ]] \
   && command -v infocmp >/dev/null 2>&1 && ! infocmp "$TERM" >/dev/null 2>&1; then
    export TERM=xterm-256color
fi
if [[ -n "${SSH_CONNECTION:-}" ]] && [[ -z "${TMUX:-}" ]] && [[ $- == *i* ]] && [[ -t 0 ]] && command -v tmux >/dev/null 2>&1; then
    if [[ -x "$HOME/.local/bin/tmux-ssh-launcher.sh" ]]; then
        exec "$HOME/.local/bin/tmux-ssh-launcher.sh"
    fi
fi
# <<< schmux <<<
