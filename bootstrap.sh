#!/usr/bin/env bash
# Bootstrap a headless Debian 12/13 or Ubuntu 24.04/26.04 machine into an agent box.
set -euo pipefail

_CLEANUP_FILES=()
FAILED_STEPS=()
AGENT_USER=${AGENT_USER:-}
AGENT_UID=""
AGENT_HOME=""
AGENT_RUNTIME_DIR=""
GH_LOGIN=""
HAS_DOTFILES=0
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
  FAILED_STEPS+=("$1")
  warn "step failed: $1"
}

run_as_user() {
  sudo -u "$AGENT_USER" -H env -C "$AGENT_HOME" -u GH_TOKEN -u TAILSCALE_AUTHKEY \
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

  log "Installing base packages"
  apt-get update -qq
  DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    ca-certificates curl git sudo jq gettext-base shellcheck python3 xz-utils unzip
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

setup_user() {
  if [ -z "$AGENT_USER" ]; then
    if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != "root" ]; then
      AGENT_USER=$SUDO_USER
    else
      AGENT_USER=agent
    fi
  fi
  [ "$AGENT_USER" != "root" ] || die "AGENT_USER must not be root"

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
  local gh_bin=${BOOTSTRAP_GH_BIN:-/usr/bin/gh}
  if [ ! -x "$gh_bin" ]; then
    local keyrings=${BOOTSTRAP_APT_KEYRINGS:-/etc/apt/keyrings}
    local sources=${BOOTSTRAP_APT_SOURCES:-/etc/apt/sources.list.d}
    install -d -m 0755 "$keyrings" "$sources"
    curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
      -o "$keyrings/githubcli-archive-keyring.gpg"
    chmod go+r "$keyrings/githubcli-archive-keyring.gpg"
    printf 'deb [arch=%s signed-by=%s/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main\n' \
      "$(dpkg --print-architecture)" "$keyrings" >"$sources/github-cli.list"
    apt-get update -qq
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends gh
  fi

  if ! run_as_user gh auth status >/dev/null 2>&1; then
    if [ -n "${GH_TOKEN:-}" ]; then
      printf '%s\n' "$GH_TOKEN" | run_as_user gh auth login --with-token
    else
      if ! has_tty; then
        die "no tty available for GitHub login; rerun with GH_TOKEN=... or run: sudo -u $AGENT_USER -H gh auth login -h github.com -p https -w -s workflow"
      fi
      log "Enter the one-time code below at https://github.com/login/device (any device)"
      # Without a terminal on stdin gh skips its prompts and only prints the code.
      run_as_user gh auth login -h github.com -p https -w -s workflow </dev/null
    fi
  else
    log "GitHub CLI already authenticated for $AGENT_USER"
  fi
  run_as_user gh auth setup-git
}

sync_repos() {
  log "Syncing repositories"
  local ah_repo=${AGENT_HOME_REPO:-https://github.com/datamonsterr/agent-home.git}
  local ah_dir="$AGENT_HOME/agent-home"
  if [ -d "$ah_dir/.git" ]; then
    run_as_user GIT_TERMINAL_PROMPT=0 git -C "$ah_dir" pull --ff-only
  else
    run_as_user GIT_TERMINAL_PROMPT=0 git clone "$ah_repo" "$ah_dir"
  fi

  GH_LOGIN=$(run_as_user gh api user 2>/dev/null | jq -r '.login // ""' 2>/dev/null || true)
  DOTFILES_BRANCH=${DOTFILES_BRANCH:-linux-headless-agent}
  local df_repo=${DOTFILES_REPO:-${GH_LOGIN:+$GH_LOGIN/dotfiles}}
  local df_url=""
  case "$df_repo" in
    http://*|https://*|git@*|file://*|/*) df_url=$df_repo ;;
    */*) df_url="https://github.com/$df_repo.git" ;;
  esac

  local df_dir="$AGENT_HOME/dotfiles"
  HAS_DOTFILES=0
  if [ -z "$df_url" ]; then
    warn "dotfiles repo could not be determined; continuing with agent-home only"
    return 0
  fi
  if [ -d "$df_dir/.git" ]; then
    if run_as_user GIT_TERMINAL_PROMPT=0 git -C "$df_dir" pull --ff-only; then
      HAS_DOTFILES=1
    else
      warn "failed to update dotfiles repo ($df_repo); continuing with existing checkout"
      HAS_DOTFILES=1
    fi
  else
    if run_as_user GIT_TERMINAL_PROMPT=0 git clone --branch "$DOTFILES_BRANCH" "$df_url" "$df_dir"; then
      HAS_DOTFILES=1
    else
      warn "dotfiles repo ($df_repo, branch $DOTFILES_BRANCH) is not accessible; continuing with agent-home only"
    fi
  fi
}

run_dotfiles_install() {
  if [ "$HAS_DOTFILES" != 1 ]; then
    warn "skipping dotfiles install (no dotfiles repo)"
    return 0
  fi
  if [ ! -f "$AGENT_HOME/dotfiles/install.sh" ]; then
    warn "missing $AGENT_HOME/dotfiles/install.sh; skipping dotfiles install"
    return 0
  fi
  log "Running dotfiles install as root"
  if ! env -u GH_TOKEN -u TAILSCALE_AUTHKEY \
    AGENT_USER="$AGENT_USER" \
    DOTFILES_DIR="$AGENT_HOME/dotfiles" \
    DOTFILES_BRANCH="$DOTFILES_BRANCH" \
    NON_INTERACTIVE=1 \
    ENABLE_WARP_PROXY="${ENABLE_WARP_PROXY:-0}" \
    bash "$AGENT_HOME/dotfiles/install.sh"; then
    record_failure "dotfiles install ($AGENT_HOME/dotfiles/install.sh)"
  fi
}

run_agent_home_setup() {
  log "Running agent-home setup as $AGENT_USER"
  local tokimi_repo=${TOKIMI_REPO:-}
  if [ -z "$tokimi_repo" ] && [ -n "$GH_LOGIN" ]; then
    if run_as_user gh api "repos/$GH_LOGIN/tokimi" >/dev/null 2>&1; then
      tokimi_repo="https://github.com/$GH_LOGIN/tokimi.git"
    fi
  fi
  if [ -n "$tokimi_repo" ]; then
    if ! run_as_user TOKIMI_REPO="$tokimi_repo" "$AGENT_HOME/agent-home/setup.sh" --skip orca-bots; then
      record_failure "agent-home setup ($AGENT_HOME/agent-home/setup.sh --skip orca-bots)"
    fi
  else
    if ! run_as_user "$AGENT_HOME/agent-home/setup.sh" --skip orca-bots; then
      record_failure "agent-home setup ($AGENT_HOME/agent-home/setup.sh --skip orca-bots)"
    fi
  fi
}

run_orca_server_install() {
  if [ "$HAS_DOTFILES" != 1 ]; then
    warn "skipping headless Orca server install (no dotfiles repo)"
    return 0
  fi
  if [ ! -f "$AGENT_HOME/dotfiles/scripts/install.sh" ]; then
    warn "missing $AGENT_HOME/dotfiles/scripts/install.sh; skipping headless Orca server install"
    return 0
  fi
  log "Installing headless Orca server as $AGENT_USER"
  if ! run_as_user bash "$AGENT_HOME/dotfiles/scripts/install.sh" orca; then
    record_failure "orca server install ($AGENT_HOME/dotfiles/scripts/install.sh orca)"
  fi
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
  printf '\nPair Orca IDE:\n'
  printf '  orca-ide pair --address %s\n' "$ts_ip"
  printf '\nRemaining sign-ins (as %s):\n' "$AGENT_USER"
  printf '  claude\n'
  printf '  codex login\n'
  printf '  agy\n'
  printf '  opencode auth login\n'
  printf '  so account add <harness> --login\n'
  printf '\nVerify setup:\n'
  printf '  cd ~/agent-home && ./setup.sh --verify\n'
}

main() {
  trap cleanup EXIT
  export PATH="$PATH:/usr/local/sbin:/usr/sbin:/sbin"
  cd /
  require_prereqs
  setup_tailscale
  setup_user
  setup_gh
  sync_repos
  run_dotfiles_install
  run_agent_home_setup
  run_orca_server_install
  print_summary
  [ "${#FAILED_STEPS[@]}" -eq 0 ]
}

main "$@"
