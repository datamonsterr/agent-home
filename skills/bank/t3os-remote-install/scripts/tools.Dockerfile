# Builds the t3os ISO and runs QEMU without root on the setup machine. It needs only /dev/kvm.
FROM debian:trixie
RUN apt-get update && apt-get install -y --no-install-recommends \
  ca-certificates curl python3 openssh-client xorriso git jq \
  qemu-system-x86 qemu-utils seabios ovmf squashfs-tools zstd cpio gdisk fdisk e2fsprogs socat file netpbm tzdata \
  && rm -rf /var/lib/apt/lists/*
