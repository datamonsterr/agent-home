#!/usr/bin/env bash
# Provision a Debian or Ubuntu agent machine.
set +x
set -euo pipefail

_CLEANUP_FILES=()
FAILED_STEPS=()
AGENT_USER=${AGENT_USER:-}
AGENT_UID=""
AGENT_HOME=""
AGENT_RUNTIME_DIR=""
PROFILE=${PROFILE:-headless}
DOTFILES_BRANCH=${DOTFILES_BRANCH:-}
ENABLE_WARP_PROXY=${ENABLE_WARP_PROXY:-0}
BOOTSTRAP_URL=https://raw.githubusercontent.com/datamonsterr/agent-home/main/bootstrap.sh
BOOTSTRAP_TTY=${BOOTSTRAP_TTY:-/dev/tty}

log()  { printf '==> %s\n' "$*"; }
warn() { printf 'warn: %s\n' "$*" >&2; }
die()  { printf 'error: %s\n' "$*" >&2; exit 1; }

cleanup() {
  if [ "${#_CLEANUP_FILES[@]}" -gt 0 ]; then
    rm -f -- "${_CLEANUP_FILES[@]}"
  fi
}

has_tty() {
  (: <"$BOOTSTRAP_TTY") 2>/dev/null
}

record_failure() {
  FAILED_STEPS+=("$1"$'\n'"    Retry: $2")
  warn "step failed: $1"
}

USER_SUDO_OPTIONS=()
run_as_user() {
  sudo "${USER_SUDO_OPTIONS[@]}" -u "$AGENT_USER" -H env -C "$AGENT_HOME" -u GH_TOKEN -u TAILSCALE_AUTHKEY \
    HOME="$AGENT_HOME" \
    USER="$AGENT_USER" \
    LOGNAME="$AGENT_USER" \
    XDG_RUNTIME_DIR="$AGENT_RUNTIME_DIR" \
    DBUS_SESSION_BUS_ADDRESS="unix:path=$AGENT_RUNTIME_DIR/bus" \
    PATH="$AGENT_HOME/.local/bin:$AGENT_HOME/.cargo/bin:$PATH" \
    "$@"
}

require_prereqs() {
  [ "$(id -u)" -eq 0 ] || die "run bootstrap.sh as root (e.g. curl -fsSL ... | sudo bash)"
  local os_release=${BOOTSTRAP_OS_RELEASE:-/etc/os-release}
  [ -r "$os_release" ] || die "cannot read $os_release; Debian or Ubuntu is required"
  local os_id os_like
  os_id=$(awk -F= '$1=="ID"{gsub(/^"|"$/, "", $2); print $2}' "$os_release")
  os_like=$(awk -F= '$1=="ID_LIKE"{gsub(/^"|"$/, "", $2); print $2}' "$os_release")
  case "$os_id" in
    debian|ubuntu) ;;
    *)
      case " $os_like " in
        *" debian "*|*" ubuntu "*) ;;
        *) die "Debian or Ubuntu is required (detected ID=${os_id:-unknown})" ;;
      esac
      ;;
  esac
  local systemd_dir=${BOOTSTRAP_SYSTEMD_DIR:-/run/systemd/system}
  if [ ! -d "$systemd_dir" ] || ! command -v systemctl >/dev/null 2>&1; then
    die "systemd is required"
  fi

  local -a missing=()
  local package
  for package in ca-certificates curl git sudo jq gettext-base shellcheck python3 xz-utils unzip; do
    if ! dpkg-query -W -f='${db:Status-Status}' "$package" 2>/dev/null | grep -qx installed; then
      missing+=("$package")
    fi
  done
  if [ "${#missing[@]}" -gt 0 ]; then
    log "Installing base packages"
    apt-get update -qq
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "${missing[@]}"
  fi
}

setup_tailscale() {
  log "Setting up Tailscale"
  if ! command -v tailscale >/dev/null 2>&1; then
    curl -fsSL https://tailscale.com/install.sh | sh
  fi
  systemctl enable --now tailscaled

  local state
  state=$(tailscale status --json 2>/dev/null | jq -r '.BackendState // ""' 2>/dev/null || true)
  if [ "$state" = "Running" ]; then
    log "Tailscale is already running; skipping tailscale up"
    return 0
  fi

  if [ -n "${TAILSCALE_AUTHKEY:-}" ]; then
    local key_file rc=0
    key_file=$(umask 077 && mktemp)
    _CLEANUP_FILES+=("$key_file")
    chmod 600 "$key_file"
    printf '%s\n' "$TAILSCALE_AUTHKEY" >"$key_file"
    tailscale up --ssh --auth-key="file:$key_file" || rc=$?
    rm -f -- "$key_file"
    [ "$rc" -eq 0 ] || die "tailscale up failed"
  else
    if ! has_tty; then
      die "no tty available for Tailscale login; rerun with TAILSCALE_AUTHKEY=... or run: sudo tailscale up --ssh"
    fi
    tailscale up --ssh <"$BOOTSTRAP_TTY"
  fi
}

select_user() {
  AGENT_USER=${AGENT_USER:-${SUDO_USER:-}}
  if [ "$PROFILE" = laptop ]; then
    if [ -z "$AGENT_USER" ] || ! id -u "$AGENT_USER" >/dev/null 2>&1; then
      die "laptop requires SUDO_USER or AGENT_USER to name an existing user"
    fi
  fi
  AGENT_USER=${AGENT_USER:-agent}
  [ "$(id -u "$AGENT_USER" 2>/dev/null || :)" != 0 ] || die "AGENT_USER must not be root"
  [ "$AGENT_USER" != root ] || die "AGENT_USER must not be root"
}

setup_user() {
  log "Configuring user $AGENT_USER"
  if ! id -u "$AGENT_USER" >/dev/null 2>&1; then
    useradd -m -s /bin/bash "$AGENT_USER"
  fi
  usermod -aG sudo "$AGENT_USER"
  loginctl enable-linger "$AGENT_USER"

  AGENT_UID=$(id -u "$AGENT_USER")
  AGENT_HOME=$(getent passwd "$AGENT_USER" | cut -d: -f6)
  [ -n "$AGENT_HOME" ] || die "could not resolve home directory for $AGENT_USER"
  AGENT_RUNTIME_DIR="${BOOTSTRAP_RUN_USER_BASE:-/run/user}/$AGENT_UID"

  for _ in 1 2 3 4 5 6 7 8 9 10; do
    [ -S "$AGENT_RUNTIME_DIR/bus" ] && break
    sleep 0.5
  done
  if [ ! -S "$AGENT_RUNTIME_DIR/bus" ]; then
    warn "systemd user bus not found at $AGENT_RUNTIME_DIR/bus yet; continuing"
  fi
}

setup_gh() {
  log "Setting up GitHub CLI"
  if ! command -v gh >/dev/null 2>&1; then
    local keyrings=${BOOTSTRAP_APT_KEYRINGS:-/etc/apt/keyrings}
    local sources=${BOOTSTRAP_APT_SOURCES:-/etc/apt/sources.list.d}
    install -d -m 0755 "$keyrings" "$sources" || return
    curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
      -o "$keyrings/githubcli-archive-keyring.gpg" || return
    chmod go+r "$keyrings/githubcli-archive-keyring.gpg" || return
    local arch
    arch=$(dpkg --print-architecture) || return
    printf 'deb [arch=%s signed-by=%s/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main\n' \
      "$arch" "$keyrings" >"$sources/github-cli.list" || return
    apt-get update -qq || return
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends gh || return
  fi

  if ! run_as_user gh auth status >/dev/null 2>&1; then
    if [ -n "${GH_TOKEN:-}" ]; then
      printf '%s\n' "$GH_TOKEN" | run_as_user gh auth login --with-token || return
    else
      if ! has_tty; then
        warn "GitHub login requires GH_TOKEN or a terminal"
        return 1
      fi
      log "Enter the one-time code below at https://github.com/login/device (any device)"
      # Without a terminal on stdin gh skips its prompts and only prints the code.
      run_as_user gh auth login -h github.com -p https -w -s workflow </dev/null || return
    fi
  else
    log "GitHub CLI already authenticated for $AGENT_USER"
  fi
  run_as_user gh auth setup-git
}

sync_repo() {
  local name=$1 branch=$2 url=$3 dir="$AGENT_HOME/$1" current status
  log "Syncing $name ($branch)"
  if [ -e "$dir/.git" ]; then
    current=$(run_as_user git -C "$dir" branch --show-current) || return
    if [ "$current" != "$branch" ]; then
      warn "$dir is on ${current:-a detached HEAD}; switch to $branch before retrying"
      return 1
    fi
    status=$(run_as_user git --no-optional-locks -C "$dir" status --porcelain --untracked-files=all) || return
    if [ -n "$status" ]; then
      warn "$dir has local changes; clean the worktree before retrying"
      return 1
    fi
    run_as_user GIT_TERMINAL_PROMPT=0 git -C "$dir" pull --ff-only origin "$branch"
  else
    run_as_user GIT_TERMINAL_PROMPT=0 git clone --branch "$branch" -- "$url" "$dir"
  fi
}

sync_dotfiles() {
  local repo=${DOTFILES_REPO:-} login
  if [ -z "$repo" ]; then
    login=$(run_as_user gh api user --jq .login) || return
    [ -n "$login" ] || { warn "set DOTFILES_REPO to your dotfiles repository"; return 1; }
    repo="$login/dotfiles"
  fi
  case "$repo" in
    https://*|http://*|ssh://*|git@*|file://*|/*) ;;
    */*) repo="https://github.com/$repo.git" ;;
    *) warn "DOTFILES_REPO must be a Git URL, absolute path, or owner/repo"; return 1 ;;
  esac
  sync_repo dotfiles "$DOTFILES_BRANCH" "$repo"
}

run_dotfiles_install() (
  log "Running dotfiles install as root"
  unset GH_TOKEN TAILSCALE_AUTHKEY GOAT_JOIN_CODE
  export AGENT_USER ENABLE_WARP_PROXY
  export NON_INTERACTIVE=1
  bash "$AGENT_HOME/dotfiles/install.sh" --profile "$PROFILE"
)

install_agent_env() {
  local dest="$AGENT_HOME/agent-home/.env"
  [ -n "${AGENT_ENV_FILE:-}" ] || return 0
  if [ -e "$dest" ] || [ -L "$dest" ]; then return 0; fi
  [ -f "$AGENT_ENV_FILE" ] || { warn "AGENT_ENV_FILE must name a regular file"; return 1; }
  # Read the source as root and make the user own the private copy from creation.
  # Linking the staged copy refuses to overwrite any entry at the destination.
  # shellcheck disable=SC2016
  run_as_user bash -euc '
    umask 077
    tmp=$(mktemp -- "${1%/*}/.env.XXXXXXXX")
    trap "rm -f -- \"\$tmp\"" EXIT
    cat >"$tmp"
    ln -T -- "$tmp" "$1"
  ' _ "$dest" <"$AGENT_ENV_FILE"
}

run_agent_home_setup() {
  USER_SUDO_OPTIONS=()
  if [ -n "${GOAT_JOIN_CODE:-}" ]; then USER_SUDO_OPTIONS+=(--preserve-env=GOAT_JOIN_CODE); fi
  log "Running agent-home setup as $AGENT_USER"
  GOAT_JOIN_CODE="${GOAT_JOIN_CODE:-}" run_as_user "$AGENT_HOME/agent-home/setup.sh" --profile "$PROFILE"
}

print_summary() {
  local ts_json ts_host ts_ip step
  ts_json=$(tailscale status --json 2>/dev/null || true)
  ts_host=$(jq -r '.Self.DNSName // ""' <<<"$ts_json" 2>/dev/null || true)
  ts_host=${ts_host%.}
  [ -n "$ts_host" ] || ts_host=$(hostname -f 2>/dev/null || hostname 2>/dev/null || printf '<host>')
  ts_ip=$(jq -r '.TailscaleIPs[0] // .Self.TailscaleIPs[0] // ""' <<<"$ts_json" 2>/dev/null || true)
  [ -n "$ts_ip" ] || ts_ip='<tailscale-ip>'

  printf '\n==> Bootstrap summary\n'
  if [ "${#FAILED_STEPS[@]}" -gt 0 ]; then
    printf 'Failed steps:\n'
    for step in "${FAILED_STEPS[@]}"; do
      printf '  - %s\n' "$step"
    done
  else
    printf 'All steps succeeded.\n'
  fi
  printf '\nTailscale:\n'
  printf '  Host: %s\n' "$ts_host"
  printf '  IP:   %s\n' "$ts_ip"
  printf '  SSH:  ssh %s@%s\n' "$AGENT_USER" "$ts_host"
  printf '\nRemaining sign-ins (as %s):\n' "$AGENT_USER"
  printf '  claude\n'
  printf '  codex login\n'
  printf '  agy\n'
  printf '  opencode auth login\n'
  printf '\nVerify setup:\n'
  printf '  cd ~/agent-home && ./setup.sh --profile %s --verify\n' "$PROFILE"
}

main() {
  trap cleanup EXIT
  export PATH="$PATH:/usr/local/sbin:/usr/sbin:/sbin"
  while [ $# -gt 0 ]; do
    case "$1" in
      --profile) PROFILE=${2:?--profile needs headless or laptop}; shift ;;
      --profile=*) PROFILE=${1#*=} ;;
      -h|--help) printf 'Usage: bootstrap.sh [--profile headless|laptop]\n'; return ;;
      *) die "unknown option: $1" ;;
    esac
    shift
  done
  case "$PROFILE" in
    headless) DOTFILES_BRANCH=${DOTFILES_BRANCH:-headless} ;;
    laptop) DOTFILES_BRANCH=${DOTFILES_BRANCH:-main} ;;
    *) die "profile must be headless or laptop" ;;
  esac
  case "$ENABLE_WARP_PROXY" in 0|1) ;; *) die "ENABLE_WARP_PROXY must be 0 or 1" ;; esac

  # Keep relative .env paths relative to the caller across user and repo changes.
  if [[ ${AGENT_ENV_FILE:-} != /* && -n ${AGENT_ENV_FILE:-} ]]; then AGENT_ENV_FILE=$PWD/$AGENT_ENV_FILE; fi
  cd /
  select_user
  require_prereqs
  setup_tailscale
  setup_user

  local bootstrap_retry dotfiles_retry setup_retry agent_home_ready=0
  bootstrap_retry="curl -fsSL $BOOTSTRAP_URL | sudo --preserve-env=AGENT_USER,AGENT_ENV_FILE,DOTFILES_REPO,DOTFILES_BRANCH,GH_TOKEN,TAILSCALE_AUTHKEY,ENABLE_WARP_PROXY,BESZEL_KEY,BESZEL_TOKEN,BESZEL_HUB_URL,GOAT_JOIN_CODE bash -s -- --profile $PROFILE"
  printf -v dotfiles_retry 'sudo --preserve-env=BESZEL_KEY,BESZEL_TOKEN,BESZEL_HUB_URL env AGENT_USER=%q NON_INTERACTIVE=1 ENABLE_WARP_PROXY=%q bash %q --profile %q' \
    "$AGENT_USER" "$ENABLE_WARP_PROXY" "$AGENT_HOME/dotfiles/install.sh" "$PROFILE"
  printf -v setup_retry 'sudo -Hu %q --preserve-env=GOAT_JOIN_CODE env XDG_RUNTIME_DIR=%q DBUS_SESSION_BUS_ADDRESS=%q %q --profile %q' \
    "$AGENT_USER" "$AGENT_RUNTIME_DIR" "unix:path=$AGENT_RUNTIME_DIR/bus" "$AGENT_HOME/agent-home/setup.sh" "$PROFILE"
  setup_gh || record_failure "GitHub CLI" "$bootstrap_retry"
  if sync_repo agent-home main "${AGENT_HOME_REPO:-https://github.com/datamonsterr/agent-home.git}"; then
    agent_home_ready=1
  else
    record_failure "agent-home checkout" "$bootstrap_retry"
  fi
  if sync_dotfiles; then
    run_dotfiles_install || record_failure "dotfiles install" "$dotfiles_retry"
  else
    record_failure "dotfiles checkout" "$bootstrap_retry"
  fi
  if [ "$agent_home_ready" = 1 ]; then
    install_agent_env || record_failure "agent-home .env install" "$bootstrap_retry"
    run_agent_home_setup || record_failure "agent-home setup" "$setup_retry"
  fi
  print_summary
  [ "${#FAILED_STEPS[@]}" -eq 0 ]
}

main "$@"
