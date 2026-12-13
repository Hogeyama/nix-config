#!/usr/bin/env bash
# Deploy natts to the Raspberry Pi, over SSH.
#
#   raspi/natts/deploy.sh [-s SOURCE_DIR] [-f FQDN] [HOST]
#
# Builds natts from SOURCE_DIR (default ~/repo/natts) and installs it with its
# systemd unit. With -f it also writes /etc/natts/env: FQDN, and CF_API_TOKEN
# taken from the environment. Run raspi/tunnel/deploy.sh first: it opens the
# port.
set -euo pipefail

usage() { sed -n '2,9s/^# \{0,1\}//p' "$0"; exit "${1:-0}"; }

source_dir=$HOME/repo/natts fqdn=""
while getopts "s:f:h" opt; do
  case $opt in
    s) source_dir=$OPTARG ;;
    f) fqdn=$OPTARG ;;
    h) usage ;;
    *) usage 2 ;;
  esac
done
shift $((OPTIND - 1))
host=${1:-raspi}
here=$(cd "$(dirname "$0")" && pwd)
[[ -z $fqdn || -n ${CF_API_TOKEN:-} ]] || { echo "-f needs CF_API_TOKEN" >&2; exit 1; }

build=$(mktemp -d)
stage=$(ssh "$host" mktemp -d)
trap 'rm -rf "$build"; ssh "$host" rm -rf "$stage" 2>/dev/null || true' EXIT

(cd "$source_dir" && CGO_ENABLED=0 GOOS=linux GOARCH=arm64 go build -trimpath -ldflags=-s -o "$build/natts" ./cmd/natts)
scp -q "$build/natts" "$here/natts.service" "$host:$stage/"
if [[ -n $fqdn ]]; then
  # Through stdin, so the token never shows up in a process list.
  printf 'CF_API_TOKEN=%s\nTARGET_FQDN=%s\n' "$CF_API_TOKEN" "$fqdn" |
    ssh "$host" 'sudo install -d -m 700 /etc/natts && sudo sh -c "umask 077; cat > /etc/natts/env"'
fi
ssh "$host" bash -s -- "$stage" <<'REMOTE'
set -euo pipefail
sudo test -f /etc/natts/env || { echo "/etc/natts/env is missing; rerun with -f" >&2; exit 1; }
sudo install -m 755 -o root -g root "$1/natts" /usr/local/bin/natts
sudo install -m 644 -o root -g root "$1/natts.service" /etc/systemd/system/natts.service
sudo systemctl daemon-reload
sudo systemctl enable --quiet natts.service
sudo systemctl restart natts.service
sleep 8
systemctl is-active natts.service
sudo journalctl -u natts.service -n 5 -o cat --no-pager
REMOTE
