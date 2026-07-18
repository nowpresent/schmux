# schmux

tmux SSH session logging for macOS and Linux hosts. See [README.md](README.md).

## Current State

- All scripts: bash, no sudo, user-level install
- Logs: `~/.local/var/log/schmux/`
- Log rotation: launchd user agent (macOS), systemd user timer (Linux)
- Staging dir on remote hosts: `~/.schmux/`
- GitHub: `git@github.com:nowpresent/schmux.git`

## Deployment Targets

- `swc2@swc-mini2.raman.ink` — pre-dates schmux rename; needs re-deploy
- `sundarraman@swc-mini2.raman.ink` — set up 2026-05-15

## Design Rules

- Never auto-install packages. Check for prerequisites and error with install instructions.
- No sudo. Use user-level paths (`~/.local/`, `~/Library/LaunchAgents/`, `~/.config/systemd/user/`).
- Bash over zsh for portability across macOS and Linux.
