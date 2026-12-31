#!/usr/bin/env bash
# ERASES the disk of the PC and puts t3os on it. The PC must run the rescue (arm.sh <name> hold).
#   deploy.sh <name> erase
# First the image goes to the RAM of the PC. From then on it needs no connection, neither to this computer nor to the
# internet. If this script stops, run it again: it goes on, or only follows a deploy that already runs.
. "$(dirname "$0")/common.sh"
load "${1:-}"
[[ ${2:-} == erase ]] || die "usage: deploy.sh <name> erase"
user=$(sed -n 's/^T3OS_USER=//p' "$pc/build.env")
wait_for root 60 || die "the rescue does not answer"
disk="Nothing was erased"
status() { pc_ssh root 'cat /run/deploy/status 2>/dev/null' 2>/dev/null; }
if [[ $(status) == *FAILED* ]]; then
  say "the last try failed, starting again"
  # rsync does not send an image again that is as long as the old one.
  pc_ssh root "mv /run/deploy/log /run/deploy/log.old; rm /run/deploy/status
    echo '$(<"$pc/golden.sha256")  /tmp/golden.qcow2' | sha256sum -c --status || rm -f /tmp/golden.qcow2"
  retry=1 disk="The last try may have erased the disk: do not restart the PC"
fi
if [[ -z $(status) ]]; then
  if [[ ${NO_BACKUP:-} != 1 && -z ${retry:-} ]]; then
    [[ -s $pc/backup/root.tar.zst && -s $pc/backup/sha256 ]] || die "no backup. Run backup.sh, or set NO_BACKUP=1"
    [[ $(<"$pc/backup/sha256") == "$(pc_ssh root 'cat /run/rescue/backup.sha256 2>/dev/null')" ]] ||
      die "the PC was restarted after the backup. Is the old system still on the disk? Then move the backup away and make a new one. Is it erased already? Then keep the backup, it is the only one, and set NO_BACKUP=1"
  fi
  pc_ssh root rescue-hold
  say "copying the image to the RAM of the PC"
  sent=
  for _ in {1..20}; do
    rsync --partial --append-verify --info=progress2 -e "ssh ${pc_opts[*]}" "$pc/golden.qcow2" "root@$addr:/tmp/golden.qcow2" && sent=1 && break
    say "the connection broke, going on"; sleep 5; wait_for root 600 || die "the rescue does not answer. $disk"
  done
  [[ -n $sent ]] || die "the image does not arrive. $disk"
  pc_ssh root "mkdir -p /run/deploy && cat >/run/deploy/deploy.env" <<ENV
DISK='$DISK'
DISK_BYTES=$DISK_BYTES
IMAGE=/tmp/golden.qcow2
IMAGE_SHA256=$(<"$pc/golden.sha256")
FIRMWARE=$FIRMWARE
REBOOT=1
ENV
  pc_ssh root 'setsid -f rescue-deploy /run/deploy/deploy.env'
fi
last=
while :; do
  now=$(status) || true
  [[ -z $now || $now == "$last" ]] || { say "$now"; last=$now; }
  case $now in *FAILED*) pc_ssh root 'tail -n 30 /run/deploy/log'; die "nothing restarts by itself. Fix the cause in the rescue, then run this again" ;; *" done") break ;; esac
  # A missed "done" shows itself: the user of the new system can log in. The rescue goes first: it may only have
  # missed one question.
  [[ -n $now ]] || reach root || ! reach "$user" || break
  sleep 5
done
say "the PC restarts into t3os"
sleep 30
wait_for "$user" 1200 || die "t3os does not answer yet. After two failed starts, the rescue comes back: try ssh root@..."
pc_ssh "$user" 'cat /etc/t3os/build-id; uname -r; cat /etc/issue.d/t3os.issue'
say "t3os answers at $addr with the old host key"
