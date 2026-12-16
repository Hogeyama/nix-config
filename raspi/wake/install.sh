#!/usr/bin/env bash
# Install the wake page on this Raspberry Pi. Run it on the Pi: sudo ./install.sh
#
# Creates the claude-wake user and, once, its SSH key. Prints the public key,
# which belongs in modules/networking/claude-rc/claude-wake.pub on the PC.
set -euo pipefail
[[ $EUID == 0 ]] || { echo "run with sudo" >&2; exit 1; }
here=$(cd "$(dirname "$0")" && pwd)
state=/var/lib/claude-wake lib=/usr/local/lib/claude-wake

id claude-wake >/dev/null 2>&1 ||
  useradd --system --home-dir "$state" --no-create-home --shell /usr/sbin/nologin claude-wake
install -d -m 700 -o claude-wake -g claude-wake "$state"
install -d -m 755 "$lib"
install -m 755 "$here/server.py" "$here/askpass" "$lib/"
install -m 644 "$here/index.html" "$here/app.js" "$lib/"
install -m 644 "$here/claude-wake.socket" "$here/claude-wake.service" /etc/systemd/system/

if [[ ! -f $state/id_ed25519 ]]; then
  runuser -u claude-wake -- ssh-keygen -q -t ed25519 -N "" -C claude-wake -f "$state/id_ed25519"
fi
# Trust the host key that the Pi's own user already checked; never fetch it.
# Reads the entries for the PC from the invoking user's known_hosts: one for
# NixOS and, once added by hand, one for NixOS-WSL on the Windows side, which
# answers at the same address (modules/wsl/windows/README.md).
pc=$(sed -nE 's/^PC = "([0-9.]+)"$/\1/p' "$here/server.py")
[[ -n $pc ]] || { echo "no PC address in server.py" >&2; exit 1; }
user_home=$(getent passwd "${SUDO_USER:?run with sudo}" | cut -d: -f6)
keys=$(ssh-keygen -F "$pc" -f "$user_home/.ssh/known_hosts" | grep -v '^#' | awk '$2 == "ssh-ed25519" { print $2, $3 }' | sort -u)
[[ -n $keys ]] || { echo "no known host key for the PC" >&2; exit 1; }
printf '%s\n' "$keys" | sed "s/^/$pc /" > "$state/known_hosts"
chmod 644 "$state/known_hosts"

systemctl daemon-reload
# reenable drops a link left in another unit's .wants by an older version.
systemctl reenable --quiet claude-wake.socket
systemctl stop claude-wake.service
systemctl restart claude-wake.socket
echo "listening: http://10.8.0.1:8080/ (WireGuard only)"
echo "public key:"
cat "$state/id_ed25519.pub"
