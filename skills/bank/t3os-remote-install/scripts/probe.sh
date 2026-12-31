#!/usr/bin/env bash
# Reads what the install needs to know about a PC, changes nothing there, and checks that this way can work.
#   probe.sh <name> <user>@<address>     writes $T3OS_REMOTE/<name>/target.env
. "$(dirname "$0")/common.sh"
name=${1:?usage: probe.sh <name> <user>@<address>} target=${2:?usage: probe.sh <name> <user>@<address>}
[[ $name =~ ^[a-z0-9][a-z0-9-]*$ ]] || die "use a-z, 0-9 and - in the name"
pc=$T3OS_REMOTE/$name
mkdir -p "$pc"
pc_opts accept-new
facts=$(ssh "${pc_opts[@]}" "$target" 'sudo -n bash -s' <<'REMOTE'
set -u
export LC_ALL=C PATH="$PATH:/usr/sbin:/sbin"
put() { printf '%s=%q\n' "$1" "$2"; }
root=$(findmnt -no SOURCE / | sed 's/\[.*//')
disk=$(lsblk -nrspo NAME,TYPE "$root" | awk '$2 == "disk" { print $1 }' | sort -u)
put HOST "$(hostname)"
put ARCH "$(uname -m)"
put FIRMWARE "$([ -d /sys/firmware/efi ] && echo uefi || echo bios)"
put SECURE_BOOT "$(od -An -tu1 -j4 -N1 /sys/firmware/efi/efivars/SecureBoot-* 2>/dev/null | tr -d ' ')"
put RAM_MB "$(awk '/^MemTotal/ { print int($2 / 1024) }' /proc/meminfo)"
put ROOT_DISKS "$(wc -l <<<"$disk")"
disk=$(head -n 1 <<<"$disk")
put DISK_BYTES "$(blockdev --getsize64 "$disk")"
put DISK_SECTOR "$(blockdev --getss "$disk")"
put DISK_TRAN "$(lsblk -dno TRAN "$disk" | tr -d ' ')"
put DISK_ROTA "$(lsblk -dno ROTA "$disk" | tr -d ' ')"
put DISK_MODEL "$(lsblk -dno MODEL "$disk" | sed 's/ *$//')"
put DISK_SERIAL "$(lsblk -dno SERIAL "$disk" | tr -d ' ')"
put DISK_WWN "$(lsblk -dno WWN "$disk" | tr -d ' ')"
put DISK "$(for l in /dev/disk/by-id/{ata,nvme,scsi,virtio}-*; do [ "$(readlink -f "$l")" = "$disk" ] && echo "$l"; done | head -n 1)"
put OTHER_DISKS "$(lsblk -dbnro NAME,TYPE,SIZE,TRAN | awk -v d="${disk##*/}" '$2 == "disk" && $1 != d && $4 != "usb" && $3 > 1e8 && $1 !~ /^zram/ { print $1 }' | paste -sd' ')"
# What the backup does not hold and the install erases: any other file system on this disk.
put NOT_IN_BACKUP "$(for n in $(lsblk -nrpo NAME "$disk" | sort -u); do
  fs=$(lsblk -dnro FSTYPE "$n") at=$(findmnt -nro TARGET --source "$n")
  case $fs in '' | swap | LVM2_member) continue ;; esac
  grep -qxE '/|/boot|/boot/efi|/efi' <<<"$at" || echo "$n=$fs"
done | paste -sd' ')"
put ENCRYPTED "$(lsblk -nrspo TYPE "$root" | grep -c crypt)"
# The new system has a volume group of this name too, and two of them do not start.
put OTHER_VG "$(pvs --noheadings -o vg_name,pv_name 2>/dev/null | while read -r vg pv; do
  [ "$vg" != ubuntu-vg ] || lsblk -nrspo NAME "$pv" | grep -qx "$disk" || echo "$pv"
done | paste -sd' ')"
put ROOT_UUID "$(findmnt -no UUID /)"
put ROOT_FS "$(findmnt -no FSTYPE /)"
put BOOT_FS "$(findmnt -no FSTYPE -T /boot)"
put BOOT_SOURCE "$(findmnt -no SOURCE -T /boot)"
put BOOT_FREE_MB "$(df -m --output=avail /boot | tail -n 1 | tr -d ' ')"
put GRUB_REBOOT "$(command -v grub-reboot || command -v grub2-reboot)"
nic=$(ip -o route show default | awk '{ for (i = 1; i < NF; i++) if ($i == "dev") print $(i + 1); exit }')
put NIC "$nic"
put NIC_DRIVER "$(basename "$(readlink -f "/sys/class/net/$nic/device/driver")")"
put NIC_WIFI "$([ -d "/sys/class/net/$nic/wireless" ] && echo 1 || echo 0)"
put LAN_IP "$(ip -4 -o addr show "$nic" | awk '{ split($4, a, "/"); print a[1]; exit }')"
put DHCP "$(ip -4 -o addr show "$nic" | grep -c dynamic)"
put TS_IP "$(tailscale ip -4 2>/dev/null | head -n 1)"
put TS_STATE "$(python3 -I -c 'import json; print("plain" if "_machinekey" in json.load(open("/var/lib/tailscale/tailscaled.state")) else "unknown")' 2>/dev/null || echo none)"
put TIMEZONE "$(readlink -f /etc/localtime | sed 's|.*/zoneinfo/||')"
put KVM "$([ -e /dev/kvm ] && echo 1 || echo 0)"
REMOTE
)
{ echo "TARGET=$(printf %q "$target")"; echo "$facts"; } >"$pc/target.env"
load "$name"
cat "$pc/target.env"
bad=0
no() { echo "STOP: $*"; bad=1; }
[[ $ARCH == x86_64 ]] || no "t3os needs a 64-bit Intel or AMD processor"
[[ $ROOT_DISKS == 1 ]] || no "the system is on $ROOT_DISKS disks"
[[ -n $DISK ]] || no "the disk has no stable name below /dev/disk/by-id"
((DISK_BYTES >= 60000000000)) || no "the disk is too small"
[[ $DISK_SECTOR == 512 ]] || no "the disk has sectors of $DISK_SECTOR bytes. The image here has 512"
[[ $ROOT_FS == ext4 || $ROOT_FS == xfs ]] || no "the backup knows ext4 and xfs, not $ROOT_FS"
[[ $ENCRYPTED == 0 ]] || no "the disk is encrypted: the rescue cannot open it"
[[ -z $OTHER_VG ]] || no "another disk has a volume group ubuntu-vg too: $OTHER_VG. Rename it (vgrename) or take the disk out"
if [[ -n $NOT_IN_BACKUP ]]; then
  if [[ ${LOSE_PARTITIONS:-} == 1 ]]; then echo "NOTE: erased without a backup: $NOT_IN_BACKUP"
  else no "these are erased too, and the backup does not hold them: $NOT_IN_BACKUP. Copy them away, then set LOSE_PARTITIONS=1"; fi
fi
((RAM_MB >= 7000)) || no "less than 8 GB of RAM: the image does not fit next to the rescue"
[[ $NIC_WIFI == 0 ]] || no "the PC is on Wi-Fi. The rescue needs a cable"
[[ -n $GRUB_REBOOT ]] || no "no grub-reboot: there is no safe way to start the rescue once"
[[ $BOOT_FS == ext[234] && $BOOT_SOURCE != /dev/mapper/* ]] ||
  no "GRUB cannot reset its one-shot entry on $BOOT_FS at $BOOT_SOURCE. The PC would start the rescue forever"
((BOOT_FREE_MB >= 700)) || no "less than 700 MB free in /boot"
[[ $SECURE_BOOT != 1 ]] || no "Secure Boot is on: the old GRUB may refuse the kernel of Ubuntu. Test arm.sh first"
[[ -z $OTHER_DISKS ]] || echo "NOTE: other internal disks stay as they are: $OTHER_DISKS"
[[ $DHCP != 0 ]] || echo "NOTE: the address looks fixed. The rescue and t3os ask DHCP for one, so $LAN_IP may change"
[[ $TS_STATE == plain ]] || echo "NOTE: Tailscale state: $TS_STATE. Without a plain state file, the PC does not come back on the tailnet by itself"
((bad)) && exit 1
say "this PC can be installed remotely"
