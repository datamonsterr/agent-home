# shellcheck shell=bash
# Entry point after setup.sh has restored the allowed environment.
AH_ROOT=$(cd "$(dirname -- "$0")" && pwd)
export AH_ROOT

# Order matters: later components use tools installed by earlier ones.
DEFAULT_COMPONENTS=(prereqs agents configs goat skills mcp services extras)
OPTIONAL_COMPONENTS=(rust backup)
PROFILE=headless

usage() {
  cat <<EOF
Usage: ./setup.sh [options]

  --profile NAME    Select headless (default) or laptop.
  --dry-run         Preview setup actions without applying them.
  --verify          Inspect the installation without applying setup.
  --only a,b        Run only these components (may include optional ones).
  --skip a,b        Skip these components.
  --force           Overwrite tool-managed files (e.g. ~/.codex/config.toml) after backing them up.
  --allow-system-packages
                    Allow sudo for required distro packages.
  --list            List components and exit.
  -h, --help        This help.

Default components: ${DEFAULT_COMPONENTS[*]}
Laptop also runs rust. Optional components: ${OPTIONAL_COMPONENTS[*]}

Secrets are read from ./.env (see .env.example) or the environment.
Managed config files may be merged, backed up, or written to a .agent-home sidecar.
EOF
}

validate_components() {
  local option=$1 item remaining=$2, known
  printf -v known ',%s' "${DEFAULT_COMPONENTS[@]}" "${OPTIONAL_COMPONENTS[@]}"
  while [[ "$remaining" == *,* ]]; do
    item=${remaining%%,*}
    remaining=${remaining#*,}
    case "$known," in
      *",$item,"*) ;;
      *) printf 'error: invalid component in %s: %q; see --list\n' "$option" "$item" >&2; return 2 ;;
    esac
  done
}

DRY_RUN=0 FORCE=0 VERIFY=0 ALLOW_SYSTEM_PACKAGES=0 ONLY='' SKIP=''
while [ $# -gt 0 ]; do
  case "$1" in
    --profile) PROFILE=${2:?--profile needs headless or laptop}; shift ;;
    --profile=*) PROFILE=${1#*=} ;;
    --dry-run) DRY_RUN=1 ;;
    --verify) VERIFY=1 ;;
    --force) FORCE=1 ;;
    --allow-system-packages) ALLOW_SYSTEM_PACKAGES=1 ;;
    --only) ONLY=${2:?--only needs a value}; validate_components --only "$ONLY"; shift ;;
    --only=*) ONLY=${1#*=}; validate_components --only "$ONLY" ;;
    --skip) SKIP=${2:?--skip needs a value}; validate_components --skip "$SKIP"; shift ;;
    --skip=*) SKIP=${1#*=}; validate_components --skip "$SKIP" ;;
    --list) printf '%s\n' "${DEFAULT_COMPONENTS[@]}" "${OPTIONAL_COMPONENTS[@]/%/ (optional)}"; exit 0 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done
case "$PROFILE" in headless|laptop) ;; *) printf 'error: profile must be headless or laptop\n' >&2; exit 2 ;; esac
export DRY_RUN FORCE ALLOW_SYSTEM_PACKAGES

# shellcheck source=lib/common.sh
. "$AH_ROOT/lib/common.sh"
load_env "$AH_ROOT/.env"
if [ "$VERIFY" = 1 ]; then
  if [ "$DRY_RUN" = 1 ]; then log 'would inspect the installation'; exit 0; fi
  # shellcheck source=lib/verify.sh
  . "$AH_ROOT/lib/verify.sh"
  verify
  exit
fi
[ "$EUID" -ne 0 ] || [ "$DRY_RUN" = 1 ] || die 'run setup as your regular user'

in_list() { case ",$2," in *",$1,"*) return 0 ;; esac; return 1; }

selected=()
if [ -n "$ONLY" ]; then
  for c in "${DEFAULT_COMPONENTS[@]}" "${OPTIONAL_COMPONENTS[@]}"; do
    in_list "$c" "$ONLY" && selected+=("$c")
  done
else
  selected=("${DEFAULT_COMPONENTS[@]}")
  if [ "$PROFILE" = laptop ]; then selected+=(rust); fi
fi

[ "$DRY_RUN" = 1 ] && log 'dry run: previewing setup actions'
failed=()
for c in "${selected[@]}"; do
  in_list "$c" "$SKIP" && { log "skip $c"; continue; }
  log "component: $c"
  started=$SECONDS
  # A conditional around the subshell would disable errexit inside the component.
  set +e
  # shellcheck disable=SC1090
  ( set -e; . "$AH_ROOT/components/$c.sh"; main )
  status=$?
  set -e
  log "finished component: $c ($((SECONDS - started))s)"
  if [ "$status" -ne 0 ]; then
    failed+=("$c")
    if [ "$c" = prereqs ]; then break; fi
  fi
done
if [ "${#failed[@]}" -gt 0 ]; then
  printf 'Failed components:\n' >&2
  for c in "${failed[@]}"; do
    printf '  %s (retry: %q --profile %s --only %s)\n' "$c" "$0" "$PROFILE" "$c" >&2
  done
  exit 1
fi
log "done"
