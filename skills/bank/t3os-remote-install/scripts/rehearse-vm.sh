#!/usr/bin/env bash
# Tries the whole replacement in a VM with the same disk, before the real PC sees any of it.
#   rehearse-vm.sh <name> [deploy|start|fallback]...     all by default
#   deploy     an old system with an identity, the rescue, rescue-deploy. The discard lies here (it empties only the
#              first GB), so the byte check must find that and the image must be written a second time
#   start      first start of t3os up to "ready", its own restart, and the start after that
#   fallback   t3os does not get into its tailnet: it must restart by itself after 15 minutes, and after a second
#              start that is cut short, GRUB must take the rescue
. "$(dirname "$0")/common.sh"
load "${1:-}"
shift
steps=${*:-deploy start fallback}
rescue=$T3OS_REMOTE/rescue raw=$pc/rehearsal.raw id=$pc/rehearsal-id
user=$(sed -n 's/^T3OS_USER=//p' "$pc/build.env")
tools
# Checks the host key: the new system must show the key of the old one.
check() { ssh "${vm_ssh_opts[@]}" -o StrictHostKeyChecking=yes -o HostKeyAlias=rehearsal -o "UserKnownHostsFile=$id/known_hosts" "$@"; }
boot() { # <name> <seconds>: in the background, from the disk
  vm_disk "$raw"
  vm "$1" "$2" "${vm_disk[@]}" &
  vm=$!
}
stop() { docker kill "t3os-vm-$1" >/dev/null; wait $vm || true; }
for step in $steps; do case $step in
  deploy)
    say "an old system on the disk"
    rm -rf "$raw" "$id"
    mkdir -p "$id/root/etc/ssh"
    ssh-keygen -q -t ed25519 -N '' -C old -f "$id/root/etc/ssh/ssh_host_ed25519_key"
    echo "rehearsal $(cut -d' ' -f1,2 "$id/root/etc/ssh/ssh_host_ed25519_key.pub")" >"$id/known_hosts"
    echo "$HOST" >"$id/root/etc/hostname"
    truncate -s "$DISK_BYTES" "$raw"
    uuid=11111111-2222-4333-8444-555555555555
    # Old data also behind the first GB, where the golden image has nothing.
    in_tools -- bash -ec '
      raw=$1 id=$2 uuid=$3 bytes=$4
      printf "label: dos\nstart=2048, size=4194304, type=83, bootable\n" | sfdisk -q "$raw"
      truncate -s 2G "$id/old.img"
      mke2fs -q -t ext4 -U "$uuid" -d "$id/root" "$id/old.img"
      dd if="$id/old.img" of="$raw" bs=1M seek=1 conv=notrunc,sparse status=none
      for at in 3 $((bytes / 1073741824 / 2)) $((bytes / 1073741824 - 1)); do
        dd if=/dev/urandom of="$raw" bs=1M count=64 seek=$((at * 1024)) conv=notrunc status=none
      done' _ "$raw" "$id" "$uuid" "$DISK_BYTES"
    rm -f "$id/old.img"
    say "the rescue"
    vm_disk "$raw"
    vm deploy 5400 "${vm_disk[@]}" -kernel "$rescue/vmlinuz" -initrd "$rescue/rescue.img" \
      -append "console=ttyS0 panic=5 rescue.deadman=600 rescue.adopt=UUID=$uuid" &
    vm=$!
    vm_wait root 180 || { tail -n 30 "$pc/deploy.serial"; die "the rescue does not answer"; }
    check root@127.0.0.1 'cat /run/rescue/log; rescue-hold'
    check root@127.0.0.1 'cat >/tmp/golden.qcow2' <"$pc/golden.qcow2"
    # shellcheck disable=SC2016
    check root@127.0.0.1 "printf '%s\n' '#!/bin/sh' 'exec dd if=/dev/zero of=\"\$2\" bs=1M count=1024 conv=fsync status=none' >/usr/local/sbin/blkdiscard
      chmod 755 /usr/local/sbin/blkdiscard; mkdir -p /run/deploy; cat >/run/deploy/deploy.env" <<ENV
DISK='$vm_disk_name'
DISK_BYTES=$DISK_BYTES
IMAGE=/tmp/golden.qcow2
IMAGE_SHA256=$(<"$pc/golden.sha256")
FIRMWARE=$FIRMWARE
REBOOT=0
ENV
    check root@127.0.0.1 'setsid -f rescue-deploy /run/deploy/deploy.env'
    until check root@127.0.0.1 'cat /run/deploy/status' 2>/dev/null | grep -E ' done$|FAILED'; do sleep 5; done
    check root@127.0.0.1 'cat /run/deploy/log' | tee "$pc/rehearsal-deploy.log"
    check root@127.0.0.1 'setsid -f rescue-reboot' || true
    wait $vm || true
    grep -q ' done$' "$pc/rehearsal-deploy.log" || die "the deploy failed"
    grep -q 'comparing every byte again' "$pc/rehearsal-deploy.log" || die "the check did not find the old data" ;;
  start)
    say "first start of t3os"
    boot start 5400
    end=$((SECONDS + 600))
    until check "$user@127.0.0.1" true 2>/dev/null; do ((SECONDS < end)) || die "t3os does not answer, see vm_screen start"; sleep 5; done
    say "t3os answers with the host key of the old system"
    last=
    while kill -0 $vm 2>/dev/null; do
      now=$(check "$user@127.0.0.1" 'cd /var/lib/t3os && ls -t *.log | head -n 1' 2>/dev/null) || true
      [[ -z $now || $now == "$last" ]] || { say "step: ${now%.log}"; last=$now; }
      sleep 10
    done
    wait $vm || die "first start did not end with a restart"
    say "second start"
    boot again 1800
    end=$((SECONDS + 600))
    until check "$user@127.0.0.1" true 2>/dev/null; do ((SECONDS < end)) || die "t3os does not answer after its restart"; sleep 5; done
    sleep 60
    check "$user@127.0.0.1" 'cat /etc/t3os/build-id /etc/issue.d/t3os.issue; uname -r; sudo grub-editenv /boot/grub/grubenv list
      systemctl --failed --no-legend; systemctl is-enabled t3os-remote-confirm; ls /var/lib/t3os; df -h / /home /boot; t3os-doctor' || true
    # Only the start after the first one may confirm the install.
    confirm=$(check "$user@127.0.0.1" 'sudo journalctl -u t3os-remote-confirm -o cat --no-pager; sudo grub-editenv /boot/grub/grubenv list')
    [[ $confirm == *'to be confirmed after the first start'*'this install is confirmed'*t3os_confirmed=1* ]] || die "confirmed at the wrong time: $confirm"
    check "$user@127.0.0.1" 'sudo systemctl poweroff' || true
    wait $vm || true ;;
  fallback)
    say "a t3os that cannot reach its tailnet"
    vm_disk "$raw"
    vm seal 600 "${vm_disk[@]}" -kernel "$rescue/vmlinuz" -initrd "$rescue/rescue.img" -append "console=ttyS0 rescue.deadman=0" &
    vm=$!
    vm_wait root 180 || die "the rescue does not answer"
    vm_ssh root@127.0.0.1 "DISK='$vm_disk_name' bash -es" <<'REMOTE'
mkdir -p /run/b /run/r
mount "$(lsblk -nrpo NAME,FSTYPE "$DISK" | awk '$2 == "ext4" { print $1; exit }')" /run/b
grub-editenv /run/b/grub/grubenv set t3os_tries=2 t3os_confirmed=0
umount /run/b
vgchange -ay ubuntu-vg >/dev/null; udevadm settle
mount /dev/ubuntu-vg/ubuntu-lv /run/r
touch /run/r/etc/t3os/remote-tailscale
ln -sf /etc/systemd/system/t3os-remote-confirm.service /run/r/etc/systemd/system/multi-user.target.wants/
umount /run/r
setsid -f rescue-reboot
REMOTE
    wait $vm || true
    say "first start: must restart by itself"
    begin=$SECONDS
    boot try1 3000
    wait $vm || die "it did not restart by itself"
    say "restarted after $((SECONDS - begin)) s"
    boot try2 300; sleep 25; vm_screen try2 "$pc/try2.png" || true; stop try2
    boot third 600
    vm_wait root 240 || { vm_screen third "$pc/third.png"; die "no rescue at the third start, see $pc/third.png"; }
    check root@127.0.0.1 'cat /run/rescue/log; cat /proc/cmdline'
    say "GRUB took the rescue, with the host key of the PC"
    stop third ;;
  *) die "unknown step $step" ;;
esac; done
say "rehearsal in the VM passed: $steps"
