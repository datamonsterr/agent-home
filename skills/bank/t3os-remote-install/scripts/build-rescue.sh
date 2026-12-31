#!/usr/bin/env bash
# Makes $T3OS_REMOTE/rescue/{vmlinuz,rescue.img}: a Linux that runs only from RAM, with the kernel that t3os
# itself will start. So a start of the rescue on the real PC also tests that kernel and its drivers.
#   build-rescue.sh          needs $T3OS_HOME/authorized_keys and the package layer of the t3os release
. "$(dirname "$0")/common.sh"
out=$T3OS_REMOTE/rescue
layer=$T3OS_SRC/stick/.cache/t3os-packages.squashfs
[[ -s $layer ]] || die "no $layer. Run: $T3OS_SRC/stick/build.sh fetch"
grep -qE '^(ssh-|ecdsa-|sk-)' "$T3OS_HOME/authorized_keys" || die "no public key in $T3OS_HOME/authorized_keys"
tools
ctx=$(mktemp -d "$T3OS_REMOTE/ctx.XXXXXX")
trap 'rm -rf "$ctx"' EXIT
root=$ctx/root
mkdir -p "$root/usr/local/sbin" "$root/root/.ssh" "$root/usr/lib/modules" "$out"

say "kernel from the package layer"
# The newest one. The layer also has marks for files of the older kernel that it hides.
kernel=$(in_tools -- unsquashfs -lls "$layer" boot | awk '$1 ~ /^-/ { print $NF }' | sed -n 's|.*/boot/vmlinuz-||p' | sort -V | tail -n 1)
[[ -n $kernel ]] || die "no kernel in $layer"
in_tools -- unsquashfs -q -n -f -no-xattrs -d "$ctx/layer" "$layer" "boot/vmlinuz-$kernel" "usr/lib/modules/$kernel" usr/lib/firmware/rtl_nic >/dev/null
cp "$ctx/layer/boot/vmlinuz-$kernel" "$out/vmlinuz"
from=$ctx/layer/usr/lib/modules/$kernel to=$root/usr/lib/modules/$kernel
mkdir -p "$to"
cp "$from"/modules.{builtin,builtin.modinfo,order} "$to/"
# Disks, wired network, file systems, USB, screens and watchdogs. No Wi-Fi: use a cable for a remote install.
(cd "$from" && { find kernel/{arch,block,crypto,lib,net,fs/{ext4,jbd2,xfs,btrfs,fat,nls,netfs,isofs,overlayfs}} \
  kernel/drivers/{ata,block,char,dax,gpio,hid,hv,i2c,md,mfd,mmc,net/{ethernet,mdio,phy,pcs,hyperv,vmxnet3},net/virtio_net*,nvme,pci,phy,pinctrl,platform/x86,ptp,pps,scsi,thunderbolt,usb,virtio,watchdog} \
  kernel/drivers/gpu/drm/{i915,display,ttm} kernel/drivers/gpu/drm/*.ko* kernel/drivers/{acpi,video,firmware,misc} \
  -name '*.ko*' -print0 2>/dev/null || true; } | xargs -0 cp --parents -t "$to")
# Folders come and go between kernels. What a PC needs to start must be here, as a module or in the kernel.
for m in ahci nvme sd_mod usb-storage dm-mod ext4 xfs vfat virtio_net e1000e igb igc r8169 tg3 $(sed -n 's/^NIC_DRIVER=//p' "$T3OS_REMOTE"/*/target.env 2>/dev/null); do
  find "$to/kernel" -name "$m.ko*" | grep -q . || grep -q "/$m.ko" "$to/modules.builtin" || die "the kernel module $m is missing"
done
[[ ! -d $ctx/layer/usr/lib/firmware/rtl_nic ]] || { mkdir -p "$root/usr/lib/firmware"; cp -r "$ctx/layer/usr/lib/firmware/rtl_nic" "$root/usr/lib/firmware/"; }
rm -rf "$ctx/layer"

say "Tailscale"
tgz=$(curl -fsSL 'https://pkgs.tailscale.com/stable/?mode=json' | python3 -c 'import json, sys; print(json.load(sys.stdin)["Tarballs"]["amd64"])')
[[ $tgz =~ ^tailscale_[0-9.]+_amd64\.tgz$ ]] || die "no Tailscale release"
curl -fsSL -o "$ctx/$tgz" "https://pkgs.tailscale.com/stable/$tgz"
want=$(curl -fsSL "https://pkgs.tailscale.com/stable/$tgz.sha256")
echo "$want  $ctx/$tgz" | sha256sum -c --quiet
tar -xzf "$ctx/$tgz" -C "$root/usr/local/sbin" --strip-components=1 "${tgz%.tgz}/tailscale" "${tgz%.tgz}/tailscaled"
rm "$ctx/$tgz"

install -m 755 "$scripts"/rescue/rescue-* "$root/usr/local/sbin/"
install -m 755 "$scripts/rescue/init" "$root/init"
install -m 600 "$T3OS_HOME/authorized_keys" "$root/root/.ssh/authorized_keys"
cp "$scripts/rescue/Dockerfile" "$ctx/"

say "root file system"
docker build -q -t t3os-remote-rescue "$ctx" >/dev/null
# The files that Docker mounts over /etc come from Docker, not from the image. init writes its own.
docker run --rm --network none t3os-remote-rescue bash -c '
  cd / && find . -xdev \( -path ./proc -o -path ./sys -o -path ./dev -o -path ./.dockerenv -o -path ./boot -o -path ./var/cache/apt \
    -o -path ./etc/resolv.conf -o -path ./etc/hosts -o -path ./etc/hostname \) -prune -o -print0 >/tmp/list
  printf "./proc\0./sys\0./dev\0" >>/tmp/list
  grep -zv "^./tmp/list$" /tmp/list | cpio --null --quiet -o -H newc | zstd -q -T0 -12' >"$out/rescue.img.part"
mv "$out/rescue.img.part" "$out/rescue.img"
echo "$kernel" >"$out/kernel"
say "built: kernel $kernel, $(du -h "$out/rescue.img" | cut -f1) rescue.img"
