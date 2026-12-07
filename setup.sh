#!/usr/bin/env bash
# agent-home bootstrap: install the coding-agent toolchain and restore its config.
# Usage: ./setup.sh [--dry-run] [--only a,b] [--skip a,b] [--force] [--allow-system-packages] [--list]
set -euo pipefail

AH_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
export AH_ROOT

# Order matters: later components use tools installed by earlier ones.
DEFAULT_COMPONENTS=(prereqs agents orca so tokenimum tokimi otherskill skills configs mcp orca-bots services extras)
OPTIONAL_COMPONENTS=(backup tts orca-colab)

usage() {
  cat <<EOF
Usage: ./setup.sh [options]

  --dry-run         Preview setup actions without applying them.
  --only a,b        Run only these components (may include optional ones).
  --skip a,b        Skip these components.
  --force           Overwrite tool-managed files (e.g. ~/.codex/config.toml) after backing them up.
  --allow-system-packages
                    Allow sudo for required distro packages.
  --list            List components and exit.
  -h, --help        This help.

Default components: ${DEFAULT_COMPONENTS[*]}
Optional (only via --only): ${OPTIONAL_COMPONENTS[*]}

Secrets are read from ./.env (see .env.example) or the environment.
Managed config files may be merged, backed up, or written to a .agent-home sidecar.
EOF
}

validate_skip() {
  local item remaining=$1, known
  printf -v known ',%s' "${DEFAULT_COMPONENTS[@]}" "${OPTIONAL_COMPONENTS[@]}"
  while [[ "$remaining" == *,* ]]; do
    item=${remaining%%,*}
    remaining=${remaining#*,}
    case "$known," in
      *",$item,"*) ;;
      *) printf 'error: unknown component in --skip: %q; see --list\n' "$item" >&2; return 2 ;;
    esac
  done
}

DRY_RUN=0 FORCE=0 ALLOW_SYSTEM_PACKAGES=0 ONLY='' SKIP=''
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY_RUN=1 ;;
    --force) FORCE=1 ;;
    --allow-system-packages) ALLOW_SYSTEM_PACKAGES=1 ;;
    --only) ONLY=${2:?--only needs a value}; shift ;;
    --only=*) ONLY=${1#*=} ;;
    --skip) SKIP=${2:?--skip needs a value}; validate_skip "$SKIP"; shift ;;
    --skip=*) SKIP=${1#*=}; validate_skip "$SKIP" ;;
    --list) printf '%s\n' "${DEFAULT_COMPONENTS[@]}" "${OPTIONAL_COMPONENTS[@]/%/ (optional)}"; exit 0 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done
export DRY_RUN FORCE ALLOW_SYSTEM_PACKAGES

# shellcheck source=lib/common.sh
. "$AH_ROOT/lib/common.sh"
[ "$EUID" -ne 0 ] || [ "$DRY_RUN" = 1 ] || die 'run setup as your regular user'
load_env

in_list() { case ",$2," in *",$1,"*) return 0 ;; esac; return 1; }

selected=()
if [ -n "$ONLY" ]; then
  IFS=, read -ra want <<<"$ONLY"
  for c in "${DEFAULT_COMPONENTS[@]}" "${OPTIONAL_COMPONENTS[@]}"; do
    in_list "$c" "$ONLY" && selected+=("$c")
  done
  for c in "${want[@]}"; do [ -f "$AH_ROOT/components/$c.sh" ] || die "unknown component: $c"; done
else
  selected=("${DEFAULT_COMPONENTS[@]}")
fi

[ "$DRY_RUN" = 1 ] && log 'dry run: previewing setup actions'
for c in "${selected[@]}"; do
  in_list "$c" "$SKIP" && { log "skip $c"; continue; }
  log "component: $c"
  # Each component runs in a subshell so its functions and variables stay local.
  # shellcheck disable=SC1090
  ( . "$AH_ROOT/components/$c.sh"; main )
done
log "done"
