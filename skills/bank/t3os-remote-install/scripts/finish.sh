#!/usr/bin/env bash
# Takes the rescue and the confirm service off the PC, when the new system is good. After that, a start that fails
# does not come back by itself any more. Changes nothing else, and nothing on this computer.
#   finish.sh <name>
. "$(dirname "$0")/common.sh"
load "${1:-}"
user=$(sed -n 's/^T3OS_USER=//p' "$pc/build.env")
wait_for "$user" 60 || die "the PC does not answer"
pc_ssh "$user" 'sudo bash -s' <<'REMOTE'
set -euo pipefail
[[ -e /var/lib/t3os/done ]] || { echo "finish: the first start of t3os is not done"; exit 1; }
# Without the menu, an earlier run stopped halfway: do the rest.
if [[ -e /boot/grub/custom.cfg ]]; then
  grub-editenv /boot/grub/grubenv list | grep -qx t3os_confirmed=1 || { echo "finish: this install is not confirmed"; exit 1; }
  grep -q 't3os remote rescue' /boot/grub/custom.cfg
  # The menu goes first: it starts the rescue when its variables are gone.
  rm /boot/grub/custom.cfg
fi
grub-editenv /boot/grub/grubenv unset t3os_tries t3os_confirmed
[[ ! -e /etc/systemd/system/t3os-remote-confirm.service ]] || systemctl disable --quiet t3os-remote-confirm.service
rm -rf /boot/t3os-rescue
rm -f /etc/systemd/system/t3os-remote-confirm.service /usr/local/sbin/t3os-remote-confirm /etc/t3os/remote-tailscale
systemctl daemon-reload
sync
echo "finish: the rescue is gone"
df -h /boot | tail -n 1
REMOTE
