#!/usr/bin/env bash
# Deploy v6mig-ipip to the Raspberry Pi that terminates the tunnel, over SSH.
#
#   raspi/tunnel/deploy.sh [-t TOOL_DIR] [-c CONFIG] [-w WAN_IF] [HOST]
#
# Installs the tool and its systemd unit from TOOL_DIR, a checkout of
# v6mig-ipip (default ~/repo/v6mig-ipip), and the nftables ruleset and the
# sysctl that turns on IPv4 forwarding from this directory. Only what differs
# from what the host already has is changed:
#   - the service is restarted only when the tool, unit or config changed;
#   - a changed ruleset is applied with a 60 s automatic rollback that is
#     cancelled only after a fresh SSH connection succeeds.
# The config (it holds the credentials) is sent only with -c; WAN_IF in it is
# replaced by -w (default wlan0).
set -euo pipefail

usage() { sed -n '2,15s/^# \{0,1\}//p' "$0"; exit "${1:-0}"; }

tool_dir=$HOME/repo/v6mig-ipip config="" wan_if="wlan0"
while getopts "t:c:w:h" opt; do
  case $opt in
    t) tool_dir=$OPTARG ;;
    c) config=$OPTARG ;;
    w) wan_if=$OPTARG ;;
    h) usage ;;
    *) usage 2 ;;
  esac
done
shift $((OPTIND - 1))
host=${1:-raspi}

here=$(cd "$(dirname "$0")" && pwd)
files=("$tool_dir/v6mig_ipip.py" "$tool_dir/v6mig-ipip.service" "$here/nftables.conf" "$here/sysctl.conf")
for f in "${files[@]}" ${config:+"$config"}; do
  [[ -f $f ]] || { echo "$f not found (set the v6mig-ipip checkout with -t)" >&2; exit 1; }
done

stage=$(ssh "$host" mktemp -d)
trap 'ssh "$host" rm -rf "$stage" 2>/dev/null || true' EXIT

log() { printf '\033[1m==> %s\033[0m\n' "$*"; }

log "copying files to $host:$stage"
if [[ -n $config ]]; then
  # shellcheck disable=SC2029  # $stage is the remote path, expanded here on purpose
  sed "s/^WAN_IF=.*/WAN_IF=$wan_if/" "$config" | ssh "$host" "umask 077; cat > $stage/v6mig-ipip.conf"
fi
scp -q "${files[@]}" "$host:$stage/"

# Install changed files; print "restart" if the service needs it, "nft" if the
# ruleset changed (it is installed later, after the rollback check).
changes=$(ssh "$host" bash -s -- "$stage" <<'REMOTE'
set -euo pipefail
stage=$1
install_if_changed() {  # src dst mode
  if ! sudo cmp -s "$1" "$2"; then
    sudo install -m "$3" -o root -g root "$1" "$2"
    echo "  updated $2" >&2
    return 0
  fi
  return 1
}
restart=0
install_if_changed "$stage/v6mig_ipip.py" /usr/local/bin/v6mig_ipip.py 755 && restart=1
if install_if_changed "$stage/v6mig-ipip.service" /etc/systemd/system/v6mig-ipip.service 644; then
  sudo systemctl daemon-reload
  restart=1
fi
if install_if_changed "$stage/sysctl.conf" /etc/sysctl.d/90-v6mig-ipip.conf 644; then
  sudo sysctl --quiet --load /etc/sysctl.d/90-v6mig-ipip.conf
fi
if [[ -f $stage/v6mig-ipip.conf ]]; then
  install_if_changed "$stage/v6mig-ipip.conf" /etc/v6mig-ipip.conf 600 && restart=1
fi
[[ -f /etc/v6mig-ipip.conf ]] || { echo "  /etc/v6mig-ipip.conf is missing; rerun with -c" >&2; exit 1; }
((restart)) && echo restart
sudo cmp -s "$stage/nftables.conf" /etc/nftables.conf || echo nft
true
REMOTE
)

if [[ $changes == *nft* ]]; then
  log "applying nftables ruleset (rolls back in 60 s unless confirmed)"
  ssh "$host" bash -s -- "$stage" <<'REMOTE'
set -euo pipefail
stage=$1
sudo nft -c -f "$stage/nftables.conf"
if [[ -f /etc/nftables.conf ]]; then restore=(/usr/sbin/nft -f /etc/nftables.conf); else restore=(/usr/sbin/nft flush ruleset); fi
sudo systemd-run --quiet --collect --unit=nft-rollback --on-active=60 "${restore[@]}"
sudo nft -f "$stage/nftables.conf"
REMOTE
  if ssh -o ConnectTimeout=10 -o BatchMode=yes "$host" bash -s -- "$stage" <<'REMOTE'
set -euo pipefail
sudo systemctl stop nft-rollback.timer
sudo install -m 644 -o root -g root "$1/nftables.conf" /etc/nftables.conf
sudo systemctl enable --quiet nftables.service
REMOTE
  then
    echo "  ruleset confirmed and saved to /etc/nftables.conf"
  else
    echo "  fresh SSH connection failed; the previous ruleset comes back within 60 s" >&2
    exit 1
  fi
fi

if [[ $changes == *restart* ]]; then
  log "restarting v6mig-ipip"
  ssh "$host" 'sudo systemctl enable --quiet v6mig-ipip.service && sudo systemctl restart v6mig-ipip.service'
fi
[[ $changes == *nft* || $changes == *restart* ]] || log "nothing changed"

log "status"
# After a restart the tunnel needs a provisioning round trip, and its /128 is
# unusable until duplicate address detection finishes: wait up to 30 s.
ssh "$host" bash -s <<'REMOTE'
for _ in $(seq 30); do
  ip -br link show v6mig-ipip >/dev/null 2>&1 && ! ip -6 addr show tentative | grep -q . && break
  sleep 1
done
systemctl is-active v6mig-ipip nftables | paste -sd" "
ip -br link show v6mig-ipip 2>/dev/null || echo "tunnel not up"
sudo journalctl -u v6mig-ipip -n 1 -o cat --no-pager
REMOTE
