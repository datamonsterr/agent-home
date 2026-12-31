# shellcheck shell=bash
# Shared by the scripts here. All state is in $T3OS_REMOTE, one folder per PC below it.
set -Eeuo pipefail
umask 077
scripts=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
T3OS_SRC=${T3OS_SRC:-$HOME/t3os}
T3OS_HOME=${T3OS_HOME:-$HOME/.config/t3os}
T3OS_REMOTE=${T3OS_REMOTE:-$T3OS_HOME/remote}
SSH_KEY=${SSH_KEY:-$HOME/.ssh/t3os}
export T3OS_HOME
mkdir -p "$T3OS_REMOTE"
die() { echo "$(basename "$0"): $*" >&2; exit 1; }
say() { echo "== $(date +%T) $*"; }

# load <name>: the facts that probe.sh saved about this PC.
load() {
  [[ ${1:-} =~ ^[a-z0-9][a-z0-9-]*$ ]] || die "give the name of the PC"
  pc=$T3OS_REMOTE/$1
  [[ -s $pc/target.env ]] || die "run probe.sh first"
  # shellcheck disable=SC1091
  . "$pc/target.env"
  # The name of the disk in the VM. QEMU gives every NVMe disk its own model name.
  vm_disk_name=$DISK
  # shellcheck disable=SC2034  # golden.sh and rehearse-vm.sh use it
  [[ $DISK_TRAN != nvme ]] || vm_disk_name=/dev/disk/by-id/nvme-QEMU_NVMe_Ctrl_${DISK_SERIAL:0:20}
}
# Its own connection every time: no shared master of another session, no agent, no other keys.
ssh_opts=(-i "$SSH_KEY" -o IdentitiesOnly=yes -o ControlMaster=no -o ControlPath=none -o BatchMode=yes
  -o ConnectTimeout=10 -o ServerAliveInterval=10 -o ServerAliveCountMax=6)
tools() { docker build -q -t t3os-remote-tools -f "$scripts/tools.Dockerfile" "$scripts" >/dev/null; }
# in_tools [<docker option>...] -- <command>: as this user, and with the same paths as outside.
in_tools() {
  local opts=()
  while [[ $1 != -- ]]; do opts+=("$1"); shift; done
  shift
  docker run --rm --user "$(id -u):$(id -g)" --device /dev/kvm --group-add "$(stat -c %g /dev/kvm)" \
    -e HOME="$HOME" -v /etc/passwd:/etc/passwd:ro -v /etc/group:/etc/group:ro -v "$T3OS_SRC:$T3OS_SRC" -v "$T3OS_HOME:$T3OS_HOME" -v "$T3OS_REMOTE:$T3OS_REMOTE" -v "$scripts:$scripts:ro" \
    "${opts[@]}" t3os-remote-tools "$@"
}

# vm <name> <seconds> <qemu option>...: a VM like the PC in target.env, in a container without extra rights. SSH of
# the guest is on 127.0.0.1:$vm_port. Ends when the guest turns off or restarts, fails after <seconds>.
# Its screen: vm_screen <name> <file.png>. Its serial port: $pc/<name>.serial
vm_port=${VM_PORT:-22022}
vm() {
  local name=$1 limit=$2 firmware=()
  shift 2
  if [[ $FIRMWARE == uefi ]]; then
    [[ -s $pc/vars.fd ]] || in_tools -- cp /usr/share/OVMF/OVMF_VARS_4M.fd "$pc/vars.fd"
    firmware=(-drive "if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd" -drive "if=pflash,format=raw,file=$pc/vars.fd")
  fi
  rm -f "$pc/$name.monitor"
  in_tools --name "t3os-vm-$name" --memory 10g --cpus 4 -p "127.0.0.1:$vm_port:2222" -- timeout "$limit" \
    qemu-system-x86_64 -enable-kvm -machine q35 -cpu host -smp 4 -m "${VM_MB:-8192}" -display none -vga std -no-reboot \
    "${firmware[@]}" -netdev user,id=lan,hostfwd=tcp::2222-:22 -device e1000e,netdev=lan \
    -serial "file:$pc/$name.serial" -monitor "unix:$pc/$name.monitor,server=on,wait=off" "$@"
}
# The disk of the VM has the size, model and serial number of the real one, so its names below /dev/disk/by-id
# are the same (not for NVMe: $vm_disk_name).
vm_disk() { # <raw or qcow2 file> [<bootindex>]
  local format=raw model=${DISK_MODEL//,/,,}
  [[ $1 != *.qcow2 ]] || format=qcow2
  vm_disk=(-drive "if=none,id=disk,format=$format,discard=unmap,detect-zeroes=unmap,cache=unsafe,file=$1")
  if [[ $DISK_TRAN == nvme ]]; then
    vm_disk+=(-device "nvme,drive=disk,serial=${DISK_SERIAL:0:20},bootindex=${2:-1}")
  else
    vm_disk+=(-device "ide-hd,bus=ide.0,drive=disk,model=${model:0:40},serial=${DISK_SERIAL:0:20},rotation_rate=$((DISK_ROTA ? 7200 : 1)),bootindex=${2:-1}${DISK_WWN:+,wwn=$DISK_WWN}")
  fi
}
vm_screen() {
  in_tools -- sh -c 'echo "screendump $1.ppm" | socat - "unix-connect:$2" >/dev/null; sleep 1; pnmtopng "$1.ppm" >"$1" 2>/dev/null; rm -f "$1.ppm"' _ "$2" "$pc/$1.monitor"
}
vm_ssh_opts=(-i "$SSH_KEY" -o IdentitiesOnly=yes -o ControlMaster=no -o ControlPath=none -o BatchMode=yes -o LogLevel=ERROR
  -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5 -o ServerAliveInterval=10 -p "$vm_port")
vm_ssh() { ssh "${vm_ssh_opts[@]}" "$@"; }
vm_wait() { # <user> <seconds>
  local end=$((SECONDS + $2))
  until vm_ssh "$1@127.0.0.1" true 2>/dev/null; do ((SECONDS < end)) || return 1; sleep 3; done
}

# The real PC. The first contact pins its SSH host key, and the rescue and t3os must show the same one.
# shellcheck disable=SC2120  # probe.sh gives an argument
pc_opts() { pc_opts=("${ssh_opts[@]}" -o "HostKeyAlias=$(basename "$pc")" -o "UserKnownHostsFile=$pc/known_hosts" -o "StrictHostKeyChecking=${1:-yes}"); }
# reach <user>: sets $addr to the first address of the PC that lets this user in.
reach() {
  local a
  pc_opts
  for a in ${addr:-} ${TS_IP:-} ${LAN_IP:-} "${TARGET#*@}"; do
    # -n: without it, this eats the input of the script that calls it.
    if ssh -n "${pc_opts[@]}" "$1@$a" true 2>/dev/null; then addr=$a; return 0; fi
  done
  addr=
  return 1
}
wait_for() { # <user> <seconds>
  local end=$((SECONDS + $2))
  until reach "$1"; do ((SECONDS < end)) || return 1; sleep 5; done
}
pc_ssh() { local user=$1; shift; ssh "${pc_opts[@]}" "$user@$addr" "$@"; }
