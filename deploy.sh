#!/bin/zsh
# Deploys the tmux SSH logging setup to a remote host via rsync + ssh.
# Usage: ./deploy.sh <ssh-host>
# Example: ./deploy.sh user@hostname.example.com

set -eu

if [[ $# -ne 1 ]]; then
    print "Usage: $0 <ssh-host>" >&2
    print "Example: $0 user@hostname.example.com" >&2
    exit 1
fi

HOST="$1"
SCRIPT_DIR="${0:A:h}"

print -P "%F{blue}[deploy]%f target: $HOST"

# Sanity: verify SSH reachability before doing anything
if ! ssh -o BatchMode=no -o ConnectTimeout=10 "$HOST" 'echo ok >/dev/null'; then
    print -P "%F{red}[deploy] ERROR:%f cannot SSH to $HOST" >&2
    exit 1
fi

print -P "%F{blue}[deploy]%f syncing files to ~/.macmini-setup/ on $HOST"
ssh "$HOST" 'mkdir -p ~/.macmini-setup'
rsync -avz --delete --delete-excluded \
    --exclude '.git/' \
    --filter=':- .gitignore' \
    "$SCRIPT_DIR/" "$HOST:.macmini-setup/"

print -P "%F{blue}[deploy]%f running setup.sh on $HOST"
ssh -t "$HOST" 'cd ~/.macmini-setup && chmod +x setup.sh files/*.sh && ./setup.sh'

print -P "%F{green}[deploy]%f done. Disconnect any current SSH sessions and reconnect to test."
