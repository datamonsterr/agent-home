#!/usr/bin/env bash
# Runs a command in which plain "ssh <name>" reaches the PC, with the key and the pinned host key of this folder.
# For the scripts of t3os. ~/.ssh/config stays as it is.
#   with.sh <name> <command>...     e.g. with.sh box ~/t3os/stick/desktop.sh box
. "$(dirname "$0")/common.sh"
load "${1:-}"
name=$1
shift
(($#)) || die "usage: with.sh <name> <command>..."
user=$(sed -n 's/^T3OS_USER=//p' "$pc/build.env")
wait_for "$user" 60 || die "the PC does not answer"
mkdir -p "$pc/bin"
cat >"$pc/ssh_config" <<CONFIG
Host $name
  HostName $addr
  User $user
  IdentityFile $SSH_KEY
  IdentitiesOnly yes
  ControlPath none
  HostKeyAlias $name
  UserKnownHostsFile $pc/known_hosts
  StrictHostKeyChecking yes
CONFIG
printf '#!/bin/sh\nexec %s -F %q "$@"\n' "$(command -v ssh)" "$pc/ssh_config" >"$pc/bin/ssh"
chmod 700 "$pc/bin/ssh"
PATH=$pc/bin:$PATH exec "$@"
