#!/bin/bash
# Deploys schmux to a remote host via rsync + ssh.

set -eu

usage() {
    cat <<'EOF'
Usage: deploy.sh <ssh-host>

Deploys schmux (tmux SSH session logging) to a remote macOS or Linux host.

Arguments:
  <ssh-host>    Target SSH host (e.g. user@hostname.example.com)

Steps:
  1. Verifies SSH reachability
  2. Syncs project files to ~/.schmux/ on the remote host
  3. Runs setup.sh on the remote host

Example:
  ./deploy.sh user@hostname.example.com
EOF
}

case "${1:-}" in
    -h|--help) usage; exit 0 ;;
esac

if [[ $# -ne 1 ]]; then
    usage >&2
    exit 1
fi

HOST="$1"
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

_blue='\033[34m'; _green='\033[32m'; _red='\033[31m'; _reset='\033[0m'

printf "${_blue}[deploy]${_reset} target: %s\n" "$HOST"

if ! ssh -o BatchMode=no -o ConnectTimeout=10 "$HOST" 'echo ok >/dev/null'; then
    printf "${_red}[deploy] ERROR:${_reset} cannot SSH to %s\n" "$HOST" >&2
    exit 1
fi

printf "${_blue}[deploy]${_reset} syncing files to ~/.schmux/ on %s\n" "$HOST"
ssh "$HOST" 'mkdir -p ~/.schmux'
rsync -avz --delete --delete-excluded \
    --exclude '.git/' \
    --filter=':- .gitignore' \
    "$SCRIPT_DIR/" "$HOST:.schmux/"

printf "${_blue}[deploy]${_reset} running setup.sh on %s\n" "$HOST"
ssh -t "$HOST" 'cd ~/.schmux && chmod +x setup.sh files/*.sh && ./setup.sh'

printf "${_green}[deploy]${_reset} done. Disconnect any current SSH sessions and reconnect to test.\n"
