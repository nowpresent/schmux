# macmini — tmux SSH session logging

[MIT licensed](LICENSE).

Deploy a per-pane logging tmux setup to a macOS host. SSH logins go through a chooser; each pane's output, each SSH connection's metadata, and a periodic process-tree snapshot are written under `/usr/local/var/log/tmux/<user>/<YYYY-MM-DD>/`. A launchd job rotates daily (compress >7d, delete >30d).

## Requirements (target host)

- macOS, Apple Silicon or Intel
- Homebrew at `/opt/homebrew/bin/brew` or `/usr/local/bin/brew`
- zsh login shell
- passwordless sudo (one-time, for the LaunchDaemon and log root)

## Deploy

```sh
./deploy.sh <user>@<host>
```

Idempotent. Backs up existing `~/.tmux.conf`, `~/.zprofile`, `~/.zshrc` to `~/.config-backups/<ts>/` on the remote before modifying.

## SSH login flow

```
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
  Introduction                    (log paths + cheatsheet)
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
  N tmux sessions on <host>
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

  1)  claude-debug   — 1 win  created ...
  2)  data-pipeline  — 1 win  created ...

  <number> or <name>   attach
  n or <Enter>         create new session (prompts for optional label)
  q                    quit (plain shell, no tmux)

  ❯ Choose:
```

New sessions are named `ssh-<YYYYMMDD>-<HHMMSS>-<pid>[-<label>]`.

## Bypassing the launcher for one-shot commands

The launcher only fires when stdin is a TTY *and* the shell is interactive. So:

```sh
ssh <user>@<host> 'docker ps'        # no TTY → runs raw, launcher skipped
ssh -T <user>@<host> 'docker ps'     # explicit no-TTY (use if your ssh config forces RequestTTY)
ssh <user>@<host>                    # TTY + interactive → launcher fires (normal login)
ssh -t <user>@<host> 'some-tui'      # TTY forced for a remote TUI; launcher will fire,
                                     # so prefer running the TUI inside a tmux session instead
```

If `ssh <host> 'cmd'` still triggers the launcher, your local ssh config likely has `RequestTTY yes|force` for that host — use `ssh -T` to override.

## Daily usage on the remote

```sh
tmux-log-view --latest        # most recent pane log, ANSI-rendered
tmux-log-view --list          # all logs newest-first
tmux-log-view --grep PATTERN  # ANSI-stripped grep across all logs
tmux-log-view --plain FILE    # ANSI-stripped paginated view
tmux-procs                    # one-shot process tree snapshot

# Inside tmux:
#   Ctrl-b d   detach (session persists)
#   Ctrl-b c   new window
#   Ctrl-b "   split horizontal
#   Ctrl-b %   split vertical
```

## Log paths

```
/usr/local/var/log/tmux/<user>/<YYYY-MM-DD>/
  <HHMMSS>-pane-<id>.log                          per-pane raw output (ANSI)
  <HHMMSS>-<sshclientip>-<sshpid>.ssh.log         SSH connection metadata
  <HHMMSS>-<sshclientip>-<sshpid>.proctree.log    process tree, 60s interval
```

Pane logs are raw ANSI. Use `less -R` or `tmux-log-view` for colored review; `--plain` or `ansifilter` for grep-friendly text.

## File layout

```
deploy.sh                              rsync + ssh-run setup.sh from local
setup.sh                               idempotent installer (runs on remote)
uninstall.sh                           remove configs (logs preserved)
files/
  tmux.conf                            → ~/.tmux.conf
  zprofile-tmux.sh                     → marker block in ~/.zprofile
  tmux-ssh-launcher.sh                 → ~/.local/bin/
  tmux-pane-log-start.sh               → ~/.local/bin/   (tmux hook target)
  proctree-snapshotter.sh              → ~/.local/bin/
  tmux-log-view.sh, tmux-procs.sh      → ~/.local/bin/
  tmux-log-rotate.sh                   → /Library/Application Support/com.local.tmux-log-rotate/ (root:wheel)
  com.local.tmux-log-rotate.plist      → /Library/LaunchDaemons/ (root:wheel, daily 03:15)
```

## Uninstall

```sh
ssh <user>@<host> 'cd ~/.macmini-setup && ./uninstall.sh'
```

Removes the marker block from `~/.zprofile`, scripts under `~/.local/bin/`, the LaunchDaemon plist, and the rotator under `/Library/Application Support/com.local.tmux-log-rotate/`. Logs and `~/.config-backups/` are preserved.
