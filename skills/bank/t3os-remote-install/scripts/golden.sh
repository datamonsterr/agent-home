#!/usr/bin/env bash
# Makes the golden image for a PC: the normal t3os installer, in a VM with a disk like the one of the PC. The image is
# what the installer leaves on the disk before its first start, sealed for a remote install (rescue/rescue-seal).
#   golden.sh <name> [iso|install|seal|pack]...     all steps by default. Needs probe.sh and build-rescue.sh
# Settings of the install: $T3OS_REMOTE/<name>/build.env (stick/README.md of t3os). The PC keeps its SSH host key.
. "$(dirname "$0")/common.sh"
load "${1:-}"
shift
steps=${*:-iso install seal pack}
rescue=$T3OS_REMOTE/rescue
raw=$pc/disk.raw iso=$pc/t3os.iso
[[ -s $pc/build.env ]] || die "write $pc/build.env first"
! grep -q '^ *\(export \)\?TS_AUTHKEY' "$pc/build.env" || die "no Tailscale key in build.env: the rehearsal would use it. Join after the install"
tools
for step in $steps; do case $step in
  iso)
    say "building the ISO"
    in_tools -- env T3OS_HOME="$T3OS_HOME" T3OS_CONFIG="$pc/build.env" OUT_ISO="$iso" "$T3OS_SRC/stick/build.sh" >"$pc/iso.log" 2>&1 ||
      { tail -n 20 "$pc/iso.log"; die "no ISO, see $pc/iso.log"; }
    tail -n 1 "$pc/iso.log" ;;
  install)
    say "installing in a VM ($FIRMWARE, $DISK_BYTES bytes)"
    rm -f "$raw" "$pc/vars.fd"
    truncate -s "$DISK_BYTES" "$raw"
    # The stick comes first: a BIOS starts only its first disk, also when that one is empty.
    vm_disk "$raw" 2
    # The installer ends with a restart, and -no-reboot turns that into the end of the VM. An error keeps it running.
    vm install 3600 "${vm_disk[@]}" -drive "if=none,id=usb,format=raw,readonly=on,file=$iso" \
      -device qemu-xhci -device usb-storage,drive=usb,removable=on,bootindex=1 || die "the install did not finish"
    say "installed: $(du -h "$raw" | cut -f1) on the disk" ;;
  seal)
    say "sealing"
    vm_disk "$raw"
    vm seal 1200 "${vm_disk[@]}" -kernel "$rescue/vmlinuz" -initrd "$rescue/rescue.img" \
      -append "console=ttyS0 panic=5 rescue.deadman=0" &
    vm=$!
    vm_wait root 180 || { tail -n 30 "$pc/seal.serial"; die "the rescue does not answer in the VM"; }
    vm_ssh root@127.0.0.1 'mkdir -p /tmp/files && cat >/tmp/files/vmlinuz' <"$rescue/vmlinuz"
    vm_ssh root@127.0.0.1 'cat >/tmp/files/rescue.img' <"$rescue/rescue.img"
    vm_ssh root@127.0.0.1 "rescue-seal '$vm_disk_name' /tmp/files $FIRMWARE '$DISK'" 2>&1 | tee "$pc/seal.log"
    vm_ssh root@127.0.0.1 'setsid -f rescue-reboot >/dev/null 2>&1' || true
    wait $vm || true
    grep -q '^seal: OK' "$pc/seal.log" || die "sealing failed" ;;
  pack)
    say "packing"
    in_tools -- qemu-img convert -O qcow2 -c -m 4 -W -o compression_type=zstd "$raw" "$pc/golden.qcow2.part"
    mv "$pc/golden.qcow2.part" "$pc/golden.qcow2"
    in_tools -- qemu-img compare -f raw -F qcow2 "$raw" "$pc/golden.qcow2"
    sha256sum "$pc/golden.qcow2" | cut -d' ' -f1 >"$pc/golden.sha256"
    mb=$(($(stat -c %s "$pc/golden.qcow2") / 1048576))
    say "golden image: $mb MB"
    ((mb < RAM_MB * 80 / 100 - 900)) || die "it does not fit in the RAM of the PC next to the rescue" ;;
  *) die "unknown step $step" ;;
esac; done
