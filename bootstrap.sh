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
ENABLE_WARP_PROXY=${ENABLE_WARP_PROXY:-0}
BOOTSTRAP_URL=https://raw.githubusercontent.com/datamonsterr/agent-home/main/bootstrap.sh
BOOTSTRAP_TTY=${BOOTSTRAP_TTY:-/dev/tty}

log()  { printf '==> %s\n' "$*"; }
warn() { printf 'warn: %s\n' "$*" >&2; }
die()  { printf 'error: %s\n' "$*" >&2; exit 1; }

cleanup() {
  rm -f -- "${_CLEANUP_FILES[@]}"
}

has_tty() {
  (: <"$BOOTSTRAP_TTY") 2>/dev/null
}

run_step() {
  local label=$1 retry=$2 started=$SECONDS status=0
  shift 2
  "$@" || status=$?
  log "$label took $((SECONDS - started))s (exit $status)"
  if [ "$status" -ne 0 ]; then
    FAILED_STEPS+=("$label"$'\n'"    Retry: $retry")
    warn "step failed: $label"
  fi
  return "$status"
}

USER_SUDO_OPTIONS=()
run_as_user() {
  sudo "${USER_SUDO_OPTIONS[@]}" -u "$AGENT_USER" -H env -C "${AGENT_WORK_DIR:-$AGENT_HOME}" -u GH_TOKEN -u TAILSCALE_AUTHKEY \
    -u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_CACHE_HOME -u XDG_STATE_HOME \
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
  local os_id os_like version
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
  if [ "$PROFILE" = laptop ]; then
    version=$(awk -F= '$1=="VERSION_ID"{gsub(/^"|"$/, "", $2); print $2}' "$os_release")
    [[ "$os_id:$version" == debian:13 ]] || die "the laptop profile requires Debian 13"
    has_tty || die "the laptop dotfiles installer requires a terminal"
  fi
  local systemd_dir=${BOOTSTRAP_SYSTEMD_DIR:-/run/systemd/system}
  if [ ! -d "$systemd_dir" ] || ! command -v systemctl >/dev/null 2>&1; then
    die "systemd is required"
  fi

}

install_base_packages() {
  local -a missing=()
  local package
  for package in ca-certificates curl git sudo jq gettext-base shellcheck python3 xz-utils unzip dbus-user-session; do
    if ! dpkg-query -W -f='${db:Status-Status}' "$package" 2>/dev/null | grep -qx installed; then
      missing+=("$package")
    fi
  done
  if [ "${#missing[@]}" -gt 0 ]; then
    log "Installing base packages"
    apt-get update -qq || return
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "${missing[@]}"
  fi
}

setup_tailscale() {
  log "Setting up Tailscale"
  if ! command -v tailscale >/dev/null 2>&1; then
    curl -fsSL https://tailscale.com/install.sh | sh || return
  fi
  systemctl enable --now tailscaled || return

  local state
  state=$(tailscale status --json 2>/dev/null | jq -r '.BackendState // ""' 2>/dev/null || true)
  if [ "$state" = "Running" ]; then
    log "Tailscale is already running; skipping tailscale up"
    return 0
  fi

  if [ -n "${TAILSCALE_AUTHKEY:-}" ]; then
    local key_file rc=0
    key_file=$(umask 077 && mktemp) || return
    _CLEANUP_FILES+=("$key_file")
    printf '%s\n' "$TAILSCALE_AUTHKEY" >"$key_file" || return
    tailscale up --ssh --auth-key="file:$key_file" >/dev/null 2>&1 || rc=$?
    rm -f -- "$key_file"
    if [ "$rc" -ne 0 ]; then warn "Tailscale login with TAILSCALE_AUTHKEY failed"; return "$rc"; fi
  else
    if ! has_tty; then
      warn "no tty available for Tailscale login; set TAILSCALE_AUTHKEY or run sudo tailscale up --ssh"
      return 1
    fi
    tailscale up --ssh <"$BOOTSTRAP_TTY"
  fi
}

select_user() {
  if [ -z "$AGENT_USER" ] && [ "${SUDO_USER:-root}" != root ]; then AGENT_USER=$SUDO_USER; fi
  if [ "$PROFILE" = laptop ]; then
    if [ -z "$AGENT_USER" ] || ! id -u "$AGENT_USER" >/dev/null 2>&1; then
      die "laptop requires SUDO_USER or AGENT_USER to name an existing user"
    fi
  fi
  AGENT_USER=${AGENT_USER:-agent}
  case "$AGENT_USER" in ''|-*|*[!a-zA-Z0-9_.-]*) die "invalid AGENT_USER" ;; esac
  [ "$(id -u "$AGENT_USER" 2>/dev/null || :)" != 0 ] || die "AGENT_USER must not be root"
  [ "$AGENT_USER" != root ] || die "AGENT_USER must not be root"
}

setup_user() {
  log "Configuring user $AGENT_USER"
  if ! id -u "$AGENT_USER" >/dev/null 2>&1; then
    useradd -m -s /bin/bash "$AGENT_USER" || return
  fi
  AGENT_UID=$(id -u "$AGENT_USER") || return
  AGENT_HOME=$(getent passwd "$AGENT_USER" | cut -d: -f6) || return
  [ -d "$AGENT_HOME" ] || { warn "no home directory for $AGENT_USER"; AGENT_HOME=''; return 1; }
  AGENT_RUNTIME_DIR="${BOOTSTRAP_RUN_USER_BASE:-/run/user}/$AGENT_UID"
  usermod -aG sudo "$AGENT_USER" || return
  loginctl enable-linger "$AGENT_USER" || return

  for _ in 1 2 3 4 5 6 7 8 9 10; do
    [ -S "$AGENT_RUNTIME_DIR/bus" ] && break
    sleep 0.5
  done
  if [ ! -S "$AGENT_RUNTIME_DIR/bus" ]; then
    warn "systemd user bus not found at $AGENT_RUNTIME_DIR/bus"
    return 1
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
      if ! printf '%s\n' "$GH_TOKEN" | run_as_user gh auth login -h github.com --with-token >/dev/null 2>&1; then
        warn "GitHub login with GH_TOKEN failed"
        return 1
      fi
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
  case "$url" in
    https://*|http://*)
      local authority=${url#*://}
      if [[ ${authority%%/*} == *@* ]]; then
        warn "use GitHub CLI or a Git credential helper for repository credentials"
        return 1
      fi ;;
  esac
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
    run_as_user GIT_TERMINAL_PROMPT=0 git clone --no-local --branch "$branch" -- "$url" "$dir"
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
  sync_repo "$DOTFILES_NAME" "$DOTFILES_BRANCH" "$repo"
}

run_dotfiles_install() (
  local dir="$AGENT_HOME/$DOTFILES_NAME"
  unset GH_TOKEN TAILSCALE_AUTHKEY GOAT_JOIN_CODE
  if [ "$PROFILE" = laptop ]; then
    log "Running dotfiles install as $AGENT_USER"
    AGENT_WORK_DIR="$dir" run_as_user bash "$dir/install.sh" <"$BOOTSTRAP_TTY"
  else
    log "Running dotfiles install as root"
    cd -- "$dir" || return
    AGENT_USER="$AGENT_USER" DOTFILES_DIR="$dir" DOTFILES_BRANCH="$DOTFILES_BRANCH" \
      NON_INTERACTIVE=1 ENABLE_WARP_PROXY="$ENABLE_WARP_PROXY" bash "$dir/install.sh"
  fi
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
  local -a USER_SUDO_OPTIONS=(--preserve-env=GOAT_JOIN_CODE)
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
  printf '\nPair GOAT 2 from the GOAT app if this machine is still unpaired.\n'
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
    headless)
      DOTFILES_BRANCH=headless DOTFILES_NAME=dotfiles
      # t3os owns part of the system setup, so it has its own branch.
      [ ! -e "${BOOTSTRAP_T3OS_SETTINGS:-/etc/t3os/settings}" ] || DOTFILES_BRANCH=t3os-headless ;;
    # The laptop README and its live config links use this folder.
    laptop) DOTFILES_BRANCH=main DOTFILES_NAME=dotfiles-debian ;;
    *) die "profile must be headless or laptop" ;;
  esac
  case "$ENABLE_WARP_PROXY" in 0|1) ;; *) die "ENABLE_WARP_PROXY must be 0 or 1" ;; esac

  if [[ ${AGENT_ENV_FILE:-} != /* && -n ${AGENT_ENV_FILE:-} ]]; then AGENT_ENV_FILE=$PWD/$AGENT_ENV_FILE; fi
  cd /
  require_prereqs
  select_user

  local bootstrap_retry dotfiles_retry setup_retry
  bootstrap_retry="curl -fsSL $BOOTSTRAP_URL | sudo --preserve-env=AGENT_USER,AGENT_ENV_FILE,AGENT_HOME_REPO,DOTFILES_REPO,GH_TOKEN,TAILSCALE_AUTHKEY,ENABLE_WARP_PROXY,GOAT_JOIN_CODE bash -s -- --profile $PROFILE"
  run_step "base packages" "$bootstrap_retry" install_base_packages || :
  run_step "Tailscale" "$bootstrap_retry" setup_tailscale || :
  run_step "user and linger" "$bootstrap_retry" setup_user || :
  if [ -n "$AGENT_HOME" ]; then
    if [ "$PROFILE" = headless ]; then
      # shellcheck disable=SC2016
      printf -v dotfiles_retry 'sudo env AGENT_USER=%q DOTFILES_DIR=%q DOTFILES_BRANCH=%q NON_INTERACTIVE=1 ENABLE_WARP_PROXY=%q bash -c %q' \
        "$AGENT_USER" "$AGENT_HOME/$DOTFILES_NAME" "$DOTFILES_BRANCH" "$ENABLE_WARP_PROXY" 'cd -- "$DOTFILES_DIR" && exec bash ./install.sh'
    else
      printf -v dotfiles_retry 'sudo -Hu %q env -C %q bash ./install.sh </dev/tty' "$AGENT_USER" "$AGENT_HOME/$DOTFILES_NAME"
    fi
    printf -v setup_retry 'sudo --preserve-env=GOAT_JOIN_CODE -Hu %q env XDG_RUNTIME_DIR=%q DBUS_SESSION_BUS_ADDRESS=%q %q --profile %q' \
      "$AGENT_USER" "$AGENT_RUNTIME_DIR" "unix:path=$AGENT_RUNTIME_DIR/bus" "$AGENT_HOME/agent-home/setup.sh" "$PROFILE"
    run_step "GitHub CLI" "$bootstrap_retry" setup_gh || :
    local agent_home_ready=0
    if run_step "agent-home checkout" "$bootstrap_retry" sync_repo agent-home main \
      "${AGENT_HOME_REPO:-https://github.com/datamonsterr/agent-home.git}"; then
      agent_home_ready=1
    fi
    if run_step "dotfiles checkout" "$bootstrap_retry" sync_dotfiles; then
      run_step "dotfiles install" "$dotfiles_retry" run_dotfiles_install || :
    fi
    if [ "$agent_home_ready" = 1 ]; then
      run_step "agent-home .env install" "$bootstrap_retry" install_agent_env || :
      run_step "agent-home setup" "$setup_retry" run_agent_home_setup || :
    fi
  fi
  print_summary
  [ "${#FAILED_STEPS[@]}" -eq 0 ]
}

main "$@"
