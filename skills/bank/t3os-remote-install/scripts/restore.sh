#!/usr/bin/env bash
# Puts parts of the old system back on the PC, from the backup, with the same paths, modes and owner numbers.
#   restore.sh <name> list [<regular expression>]     what the backup holds
#   restore.sh <name> missing                         what the backup holds and the PC does not, by folder
#   restore.sh <name> put <path>...                   paths without the first /. A * stands for one part of a path.
#                                                     A path with ! in front stays out: 'home/*/runner' '!home/*/runner/_work'
# Files that exist are replaced. Folders that exist keep their mode and owner. Stop the programs that use them first.
. "$(dirname "$0")/common.sh"
load "${1:-}"
file=$pc/backup/root.tar.zst mode=${2:-}
[[ -s $file ]] || die "no backup"
shift 2 || die "usage: restore.sh <name> list|missing|put ..."
user=$(sed -n 's/^T3OS_USER=//p' "$pc/build.env")
tools
case $mode in
  list) in_tools -- sh -c 'zstd -dc "$1" | tar -tf -' _ "$file" | grep -E -- "${1:-.}" ;;
  missing)
    wait_for "$user" 60 || die "the PC does not answer"
    pc_ssh "$user" 'sudo find /home /root /etc /srv /opt /usr/local /var -xdev ! -type d -print 2>/dev/null' >"$pc/here.list" || true
    [[ -s $pc/here.list ]] || die "cannot list the files of the PC"
    in_tools -- bash -c 'set -o pipefail; zstd -dc "$1" | tar -tvf - | python3 -I "$2" "$3"' _ "$file" "$scripts/missing.py" "$pc/here.list"
    rm -f "$pc/here.list" ;;
  put)
    (($#)) || die "name the paths"
    wait_for "$user" 60 || die "the PC does not answer"
    in_tools -- bash -c 'set -o pipefail; file=$1 pick=$2; shift 2; zstd -dc "$file" | python3 -I "$pick" "$@" | zstd -q -T0 -3' \
      _ "$file" "$scripts/pick.py" "$@" |
      pc_ssh "$user" 'set -o pipefail; zstd -dc | sudo tar -xpf - -C / --numeric-owner --acls --xattrs --no-overwrite-dir --keep-directory-symlink'
    say "restored" ;;
  *) die "usage: restore.sh <name> list|missing|put ..." ;;
esac
