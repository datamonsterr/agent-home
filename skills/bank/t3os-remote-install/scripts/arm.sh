#!/usr/bin/env bash
# Starts the rescue on the PC, once. The old system stays the default, and nothing on the disk is erased.
#   arm.sh <name> rehearse     start the rescue, test it, and let its dead-man timer bring the old system back
#   arm.sh <name> hold         start the rescue and keep it: the next steps are backup.sh and deploy.sh
. "$(dirname "$0")/common.sh"
load "${1:-}"
mode=${2:-}
[[ $mode == rehearse || $mode == hold ]] || die "usage: arm.sh <name> rehearse|hold"
rescue=$T3OS_REMOTE/rescue user=${TARGET%@*}
wait_for "$user" 60 || die "the old system does not answer"
say "copying the rescue to /boot ($addr)"
pc_ssh "$user" 'sudo install -d -m 700 /boot/t3os-rescue'
for f in vmlinuz rescue.img; do
  pc_ssh "$user" "sudo sh -c 'umask 077; cat >/boot/t3os-rescue/$f'" <"$rescue/$f"
  [[ $(pc_ssh "$user" "sudo sha256sum /boot/t3os-rescue/$f" | cut -d' ' -f1) == "$(sha256sum "$rescue/$f" | cut -d' ' -f1)" ]] || die "$f arrived broken"
done
pc_ssh "$user" "sudo bash -s '$DISK' '$DISK_BYTES' '$ROOT_UUID' '${DEADMAN:-900}'" <<'REMOTE'
set -euo pipefail
export PATH="$PATH:/usr/sbin:/sbin"
[[ $(blockdev --getsize64 "$1") == "$2" && $(findmnt -no UUID /) == "$3" ]] || { echo "arm: this is not the PC from probe.sh"; exit 1; }
cfg=/boot/grub/custom.cfg
[[ ! -e $cfg ]] || grep -q 't3os remote rescue' $cfg || { echo "arm: $cfg has other entries"; exit 1; }
grep -q 'custom.cfg' /boot/grub/grub.cfg || { echo "arm: grub.cfg does not read custom.cfg"; exit 1; }
# The path of the files on the file system that GRUB reads: with or without /boot.
prefix=$(grub-mkrelpath /boot/t3os-rescue)
cat >$cfg <<GRUB
menuentry 't3os remote rescue' --id t3os-rescue {
  search --no-floppy --set=root --file $prefix/vmlinuz
  linux $prefix/vmlinuz panic=30 oops=panic softlockup_panic=1 nmi_watchdog=panic rescue.deadman=$4 rescue.adopt=UUID=$3
  initrd $prefix/rescue.img
}
GRUB
grub-script-check $cfg
[[ $(blkid -s TYPE -o value "$(findmnt -no SOURCE -T /boot)") == ext[234] ]]
grub-reboot t3os-rescue
grub-editenv /boot/grub/grubenv list | grep -qx 'next_entry=t3os-rescue' || { echo "arm: GRUB did not take the one-shot entry"; exit 1; }
grep -A3 'if \[ "${next_entry}" \]' /boot/grub/grub.cfg | grep -q 'save_env next_entry' || { grub-editenv /boot/grub/grubenv unset next_entry; echo "arm: this GRUB does not reset the entry"; exit 1; }
sync
echo "arm: the next start, and only that one, is the rescue"
systemd-run --quiet --on-active=3 systemctl reboot
REMOTE
say "restarting into the rescue"
sleep 20
wait_for root 420 || { say "no rescue. The old system comes back after ${DEADMAN:-900} s"; wait_for "$user" 1500 && die "the rescue did not work. The old system is back, nothing changed"; die "the PC does not answer"; }
pc_ssh root 'cat /run/rescue/log' | tee "$pc/rescue.log"
if [[ $mode == hold ]]; then pc_ssh root rescue-hold; exit; fi
say "testing the hardware with the kernel of t3os"
pc_ssh root "DISK=$DISK NIC_DRIVER=$NIC_DRIVER bash -s" <<'REMOTE'
export PATH=/usr/local/sbin:$PATH
uname -r; free -m | sed -n 2p; ip -br addr
for n in /sys/class/net/*/device; do n=${n%/device}; echo "${n##*/}: $(basename "$(readlink -f "$n/device/driver")") $(cat "$n/speed" 2>/dev/null) Mb/s"; done
ls -l "$DISK"; hdparm -t --direct "$(readlink -f "$DISK")" 2>&1 | tail -n 1; smartctl -H "$DISK" | grep -i health
tailscale status --self --peers=false 2>&1 | head -n 2
dmesg --level=emerg,alert,crit,err | tail -n 15
lspci -nnk | grep -A2 -iE 'ethernet|sata|nvm|raid' | grep -iE 'ethernet|sata|nvm|raid|in use'
REMOTE
say "now nobody holds the rescue, so its timer must bring back the old system"
sleep 30
wait_for "$user" $((${DEADMAN:-900} + 420)) || die "the old system did not come back"
pc_ssh "$user" 'uptime; sudo grub-editenv /boot/grub/grubenv list'
say "rehearsal passed: the rescue works on this hardware, and the way back works too"
