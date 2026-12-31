# Root file system of the rescue: a small Linux that runs only from RAM.
# build-rescue.sh adds the kernel modules, the SSH public keys and Tailscale.
FROM ubuntu:26.04
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
  openssh-server iproute2 iputils-ping dhcpcd-base udev kmod lvm2 e2fsprogs xfsprogs btrfs-progs dosfstools \
  gdisk fdisk zstd rsync curl ca-certificates pciutils ethtool smartmontools hdparm efibootmgr \
  grub-pc-bin grub2-common qemu-utils busybox-static cpio procps psmisc less jq \
  && rm -rf /var/lib/apt/lists/* /var/cache/apt/*.bin /usr/share/doc/* /usr/share/man/* /usr/share/locale/* /etc/ssh/ssh_host_*
COPY root/ /
# No LVM volume starts by itself: a volume on the freshly written disk would block it.
RUN rm /usr/lib/udev/rules.d/69-lvm.rules
RUN chmod 755 /init /usr/local/sbin/* && chmod 700 /root /root/.ssh && chmod 600 /root/.ssh/authorized_keys \
  && for v in /usr/lib/modules/*; do depmod "${v##*/}"; done
