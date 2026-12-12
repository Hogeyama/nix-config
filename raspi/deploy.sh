#!/usr/bin/env bash
# Set up Claude Code Remote Control on the Raspberry Pi, over SSH.
#
#   raspi/deploy.sh [HOST]    (default: raspi)
#
# Run it on this PC, as the user who logs in to the Pi. Only what differs is
# changed, and a replaced file is kept as FILE.bak. The service is restarted,
# which ends its sessions, only when its unit changed.
#
# No secret is copied. On a new Pi the script creates an SSH key and tells you
# which steps need a person: logging in to Claude and registering the key.
set -euo pipefail

case ${1:-} in -*) sed -n '2,12s/^# \{0,1\}//p' "$0"; exit 0 ;; esac
host=${1:-raspi}
here=$(cd "$(dirname "$0")" && pwd)
nix_module=$here/../modules/networking/ssh-from-pi.nix
pc_address=$(awk '$1 == "HostName" { print $2 }' "$here/ssh_config")
pc_host_key=$(cut -d' ' -f1,2 /etc/ssh/ssh_host_ed25519_key.pub)

stage=$(ssh "$host" mktemp -d)
trap 'ssh "$host" rm -rf "$stage" 2>/dev/null || true' EXIT
scp -q "$here"/{CLAUDE.md,claude-remote-control.service,pc-login,ssh_config} "$host:$stage/"

# shellcheck disable=SC2029  # expanded here on purpose
ssh "$host" "bash -s -- '$stage' '$pc_address $pc_host_key'" <<'REMOTE'
set -euo pipefail
stage=$1 known_host=$2
export XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}

install_if_changed() {  # src dst mode
  if cmp -s "$1" "$2"; then chmod "$3" "$2"; return 1; fi
  # Callers test the result, which turns errexit off in here.
  if [[ -f $2 ]]; then cp -p "$2" "$2.bak" || exit 1; fi
  install -m "$3" "$1" "$2" || exit 1
  echo "updated $2"
}

command -v wakeonlan >/dev/null || sudo apt-get install -y -q wakeonlan
[[ -x ~/.local/bin/claude ]] || curl -fsSL https://claude.ai/install.sh | bash

mkdir -p ~/work ~/.local/bin ~/.claude ~/.config/systemd/user
mkdir -p -m 700 ~/.ssh
install_if_changed "$stage/pc-login" ~/.local/bin/pc-login 755 || true
install_if_changed "$stage/CLAUDE.md" ~/.claude/CLAUDE.md 600 || true
install_if_changed "$stage/ssh_config" ~/.ssh/config 600 || true
if ! grep -qxF "$known_host" ~/.ssh/known_hosts 2>/dev/null; then
  echo "$known_host" >> ~/.ssh/known_hosts
  echo "added the PC's host key to ~/.ssh/known_hosts"
fi
[[ -f ~/.ssh/id_ed25519_pc ]] ||
  ssh-keygen -q -t ed25519 -N "" -C raspi-claude-to-pc -f ~/.ssh/id_ed25519_pc

unit=claude-remote-control.service
restart=0
if install_if_changed "$stage/$unit" ~/.config/systemd/user/$unit 600; then
  systemctl --user daemon-reload
  restart=1
fi
# Without lingering, user services only run while the user is logged in.
[[ $(loginctl show-user "$USER" -p Linger --value) == yes ]] || sudo loginctl enable-linger "$USER"

if [[ ! -f ~/.claude/.credentials.json ]]; then
  cat <<'STEPS'
NOT STARTED: Claude is not logged in. On the Pi, in a terminal, run
  cd ~/work && claude                          # trust the folder, /login, /exit
  cd ~/work && claude remote-control           # answer y, then Ctrl+C
and then run this script again. (~/work, because trust is never saved for the
home directory and Remote Control refuses to start in an untrusted one.)
STEPS
  exit 0
fi
systemctl --user enable --quiet "$unit"
if ((restart)); then systemctl --user restart "$unit"; else systemctl --user start "$unit"; fi
sleep 5
echo "$unit: $(systemctl --user is-active "$unit" || true)"
REMOTE

pi_key=$(ssh "$host" cat .ssh/id_ed25519_pc.pub)
if ! grep -qF "$pi_key" "$nix_module"; then
  echo "The PC does not accept this Pi's key yet. Put it in"
  echo "modules/networking/ssh-from-pi.nix and run nixos-rebuild switch:"
  echo "  $pi_key"
fi
