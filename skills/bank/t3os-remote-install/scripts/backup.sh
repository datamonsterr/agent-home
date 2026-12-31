#!/usr/bin/env bash
# Copies the old system from the rescue to this computer: a compressed tar of its root file system, read only and with
# nothing running. Caches stay out. Holds all logins of the PC, so the file is private.
#   backup.sh <name> [<path to leave out>]...
. "$(dirname "$0")/common.sh"
load "${1:-}"
shift
wait_for root 60 || die "the rescue does not answer. Run arm.sh <name> hold first"
mkdir -p "$pc/backup"
file=$pc/backup/root.tar.zst
[[ ! -s $file ]] || die "$file exists. Move it away first"
leave=(./proc ./sys ./dev ./run ./tmp ./swap.img ./swapfile ./var/cache/apt ./var/lib/apt/lists ./boot/t3os-rescue './home/*/.cache' './home/*/.npm/_cacache' "$@")
pc_ssh root "rescue-hold; mkdir -p /run/rescue/old; mountpoint -q /run/rescue/old ||
  mount -o ro,noload UUID=$ROOT_UUID /run/rescue/old; df -h /run/rescue/old | tail -n 1"
say "copying"
printf '%s\n' "${leave[@]}" | pc_ssh root 'cat >/run/rescue/leave'
pc_ssh root 'set -o pipefail; cd /run/rescue/old && rm -f /run/rescue/pipe && mkfifo /run/rescue/pipe && tar --one-file-system --numeric-owner --acls --xattrs --exclude-from=/run/rescue/leave --anchored --wildcards --no-wildcards-match-slash \
  --index-file=/run/rescue/index -vcf - . | zstd -q -T0 -3 | { sha256sum </run/rescue/pipe | cut -d" " -f1 >/run/rescue/backup.sha256 & tee /run/rescue/pipe; wait; }' >"$file.part"
want=$(pc_ssh root 'cat /run/rescue/backup.sha256') count=$(pc_ssh root 'wc -l </run/rescue/index')
[[ $(sha256sum "$file.part" | cut -d' ' -f1) == "$want" ]] || die "the copy is broken"
in_tools -- sh -c 'zstd -dc "$1" | tar -tf - | wc -l' _ "$file.part" >"$pc/backup/count"
[[ $(<"$pc/backup/count") == "$count" ]] || die "the copy has $(<"$pc/backup/count") of $count files"
mv "$file.part" "$file"
pc_ssh root 'umount /run/rescue/old'
say "backup: $(du -h "$file" | cut -f1), $count files, checked: $file"
