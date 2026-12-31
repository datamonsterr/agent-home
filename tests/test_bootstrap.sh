#!/usr/bin/env bash
# Fast offline tests for bootstrap.sh using PATH stubs (no root, no docker, no network).
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
BOOTSTRAP="$ROOT/bootstrap.sh"

sandbox=$(mktemp -d)
trap 'rm -rf -- "$sandbox"' EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

# Build a fresh stub environment in $sandbox/$name.
setup_env() {
  local name=$1
  WORK="$sandbox/$name"
  STUBS="$WORK/stubs"
  STATE="$WORK/state"
  USER_HOME="$WORK/users/agent"
  RUN_USER_BASE="$WORK/run-user"
  SYS_DIR="$WORK/run-systemd"
  APT_KEYRINGS="$WORK/etc-apt/keyrings"
  APT_SOURCES="$WORK/etc-apt/sources.list.d"
  LOG="$WORK/calls.log"
  ARGV_LOG="$WORK/argv.log"

  mkdir -p "$STUBS" "$STATE" "$USER_HOME" "$RUN_USER_BASE" "$SYS_DIR" "$APT_KEYRINGS" "$APT_SOURCES"
  : >"$LOG"
  : >"$ARGV_LOG"

  printf 'ID=ubuntu\nID_LIKE=debian\nVERSION_ID="24.04"\n' >"$WORK/os-release"

  # Create real UNIX socket for systemd user bus when loginctl enable-linger runs.
  cat >"$STUBS/id" <<'EOF'
#!/usr/bin/env bash
printf 'id %s\n' "$*" >>"$TEST_ARGV_LOG"
if [ "$1" = "-u" ] && [ $# -eq 1 ]; then
  printf '0\n'
elif [ "$1" = "-u" ] && [ $# -eq 2 ]; then
  if [ -f "$TEST_STATE/user_exists" ]; then
    printf '1001\n'
  else
    exit 1
  fi
else
  /usr/bin/id "$@"
fi
EOF

  cat >"$STUBS/useradd" <<'EOF'
#!/usr/bin/env bash
printf 'useradd %s\n' "$*" >>"$TEST_ARGV_LOG"
printf 'useradd\n' >>"$TEST_LOG"
touch "$TEST_STATE/user_exists"
EOF

  cat >"$STUBS/usermod" <<'EOF'
#!/usr/bin/env bash
printf 'usermod %s\n' "$*" >>"$TEST_ARGV_LOG"
printf 'usermod %s\n' "$*" >>"$TEST_LOG"
EOF

  cat >"$STUBS/getent" <<'EOF'
#!/usr/bin/env bash
printf 'getent %s\n' "$*" >>"$TEST_ARGV_LOG"
if [ "$1" = "passwd" ]; then
  printf '%s:x:1001:1001::%s:/bin/bash\n' "$2" "$TEST_USER_HOME"
else
  /usr/bin/getent "$@"
fi
EOF

  cat >"$STUBS/loginctl" <<'EOF'
#!/usr/bin/env bash
printf 'loginctl %s\n' "$*" >>"$TEST_ARGV_LOG"
printf 'loginctl %s\n' "$*" >>"$TEST_LOG"
mkdir -p "$TEST_RUN_USER_BASE/1001"
if [ ! -S "$TEST_RUN_USER_BASE/1001/bus" ]; then
  (cd "$TEST_RUN_USER_BASE/1001" && python3 -c 'import socket; s = socket.socket(socket.AF_UNIX); s.bind("bus"); s.close()')
fi
EOF

  cat >"$STUBS/apt-get" <<'EOF'
#!/usr/bin/env bash
printf 'apt-get %s\n' "$*" >>"$TEST_ARGV_LOG"
printf 'apt-get %s\n' "$1" >>"$TEST_LOG"
[ ! -f "$TEST_STATE/fail_apt" ]
EOF

  cat >"$STUBS/dpkg-query" <<'EOF'
#!/usr/bin/env bash
[ -f "$TEST_STATE/fail_apt" ] || printf 'installed\n'
EOF

  cat >"$STUBS/dpkg" <<'EOF'
#!/usr/bin/env bash
printf 'dpkg %s\n' "$*" >>"$TEST_ARGV_LOG"
printf 'amd64\n'
EOF

  cat >"$STUBS/curl" <<'EOF'
#!/usr/bin/env bash
printf 'curl %s\n' "$*" >>"$TEST_ARGV_LOG"
printf 'curl %s\n' "$*" >>"$TEST_LOG"
# Handle -o <path> for keyring download
out=""
while [ $# -gt 0 ]; do
  if [ "$1" = "-o" ]; then out=$2; shift 2; continue; fi
  shift
done
if [ -n "$out" ]; then
  printf 'fake-keyring\n' >"$out"
fi
EOF

  cat >"$STUBS/systemctl" <<'EOF'
#!/usr/bin/env bash
printf 'systemctl %s\n' "$*" >>"$TEST_ARGV_LOG"
printf 'systemctl %s\n' "$*" >>"$TEST_LOG"
EOF

  cat >"$STUBS/tailscale" <<'EOF'
#!/usr/bin/env bash
printf 'tailscale %s\n' "$*" >>"$TEST_ARGV_LOG"
if [ "${1:-}" = "status" ]; then
  if [ -f "$TEST_STATE/ts_running" ]; then
    printf '{"BackendState":"Running","Self":{"DNSName":"example.invalid."},"TailscaleIPs":["192.0.2.10"]}\n'
  else
    printf '{"BackendState":"NeedsLogin","Self":{"DNSName":""},"TailscaleIPs":[]}\n'
  fi
elif [ "${1:-}" = "up" ]; then
  printf 'tailscale up\n' >>"$TEST_LOG"
  for arg in "$@"; do
    case "$arg" in
      --auth-key=file:*)
        key_path=${arg#--auth-key=file:}
        [ -f "$key_path" ] || { echo "missing key file" >&2; exit 1; }
        stat -c '%a' "$key_path" >"$TEST_STATE/ts_key_mode"
        cat "$key_path" >"$TEST_STATE/ts_key_seen"
        printf '%s\n' "$key_path" >"$TEST_STATE/ts_key_path"
        ;;
    esac
  done
  touch "$TEST_STATE/ts_running"
fi
EOF

  cat >"$STUBS/gh" <<'EOF'
#!/usr/bin/env bash
printf 'gh %s\n' "$*" >>"$TEST_ARGV_LOG"
case "${1:-} ${2:-}" in
  "auth status")
    [ -f "$TEST_STATE/gh_authed" ]
    ;;
  "auth login")
    printf 'gh auth login\n' >>"$TEST_LOG"
    if [[ " $* " == *" --with-token "* ]]; then
      cat >"$TEST_STATE/gh_token_stdin"
    fi
    touch "$TEST_STATE/gh_authed"
    ;;
  "auth setup-git")
    printf 'gh auth setup-git\n' >>"$TEST_LOG"
    ;;
  "api user")
    printf 'example-user\n'
    ;;
  *)
    exit 1
    ;;
esac
EOF

  cat >"$STUBS/git" <<'EOF'
#!/usr/bin/env bash
printf 'git %s\n' "$*" >>"$TEST_ARGV_LOG"
if [ "${1:-}" = "clone" ]; then
  printf 'git %s\n' "$*" >>"$TEST_LOG"
  # Last argument is destination directory
  dest=${*: -1}
  if [[ "$dest" == */dotfiles || "$dest" == */dotfiles-debian ]] && [ -f "$TEST_STATE/no_dotfiles" ]; then
    exit 1
  fi
  mkdir -p "$dest/.git"
  printf '%s\n' "$4" >"$dest/.git/fixture-branch"
  if [[ "$dest" == */agent-home ]]; then
    cat >"$dest/setup.sh" <<'SETUP'
#!/usr/bin/env bash
printf 'setup.sh %s\n' "$*" >>"$TEST_LOG"
printf 'HOME=%s\nPWD=%s\nXDG_RUNTIME_DIR=%s\nDBUS_SESSION_BUS_ADDRESS=%s\nPATH=%s\n' \
  "$HOME" "$(pwd)" "${XDG_RUNTIME_DIR:-}" "${DBUS_SESSION_BUS_ADDRESS:-}" "$PATH" \
  >"$TEST_STATE/setup_env"
if [ -f "$TEST_STATE/fail_setup" ]; then
  exit 1
fi
SETUP
    chmod +x "$dest/setup.sh"
  elif [[ "$dest" == */dotfiles || "$dest" == */dotfiles-debian ]]; then
    cat >"$dest/install.sh" <<'DFINSTALL'
#!/usr/bin/env bash
set -eu
test "$#" -eq 0
[[ "$PWD" == "$TEST_USER_HOME/dotfiles" || "$PWD" == "$TEST_USER_HOME/dotfiles-debian" ]]
printf 'dotfiles/install.sh\n' >>"$TEST_LOG"
printf '%s\n' "${TEST_SUDO_USER:-root}" >"$TEST_STATE/dotfiles_user"
if [ -n "${TEST_SUDO_USER:-}" ]; then
  read -r input
  printf '%s\n' "$input" >"$TEST_STATE/dotfiles_stdin"
fi
printf 'AGENT_USER=%s\nDOTFILES_DIR=%s\nDOTFILES_BRANCH=%s\nNON_INTERACTIVE=%s\nENABLE_WARP_PROXY=%s\n' \
  "${AGENT_USER:-}" "${DOTFILES_DIR:-}" "${DOTFILES_BRANCH:-}" "${NON_INTERACTIVE:-}" "${ENABLE_WARP_PROXY:-}" \
  >"$TEST_STATE/dotfiles_env"
DFINSTALL
    chmod +x "$dest/install.sh"
  fi
elif [ "${1:-}" = "-C" ] && [ "${3:-}" = "branch" ]; then
  cat "$2/.git/fixture-branch"
elif [ "${1:-}" = "--no-optional-locks" ] && [ "${4:-}" = "status" ]; then
  [ ! -f "$3/.git/fixture-dirty" ] || printf '?? local-change\n'
elif [ "${1:-}" = "-C" ] && [ "${3:-}" = "pull" ]; then
  test "$4" = --ff-only
  printf 'git pull %s\n' "$2" >>"$TEST_LOG"
else
  exit 1
fi
EOF

  cat >"$STUBS/sudo" <<'EOF'
#!/usr/bin/env bash
printf 'sudo %s\n' "$*" >>"$TEST_ARGV_LOG"
# Strip -u <user> and -H, then execute the rest.
while [ $# -gt 0 ]; do
  case "$1" in
    -u) export TEST_SUDO_USER="$2"; shift 2 ;;
    -H|--preserve-env=GOAT_JOIN_CODE) shift ;;
    *) break ;;
  esac
done
exec "$@"
EOF

  cat >"$STUBS/hostname" <<'EOF'
#!/usr/bin/env bash
printf 'example.invalid\n'
EOF

  chmod +x "$STUBS"/*
}

run_bootstrap() {
  env -i \
    PATH="$STUBS:/usr/bin:/bin" \
    BOOTSTRAP_OS_RELEASE="$WORK/os-release" \
    BOOTSTRAP_SYSTEMD_DIR="$SYS_DIR" \
    BOOTSTRAP_RUN_USER_BASE="$RUN_USER_BASE" \
    BOOTSTRAP_APT_KEYRINGS="$APT_KEYRINGS" \
    BOOTSTRAP_APT_SOURCES="$APT_SOURCES" \
    BOOTSTRAP_TTY="/nonexistent" \
    TEST_STATE="$STATE" \
    TEST_LOG="$LOG" \
    TEST_ARGV_LOG="$ARGV_LOG" \
    TEST_USER_HOME="$USER_HOME" \
    TEST_RUN_USER_BASE="$RUN_USER_BASE" \
    "$@" \
    bash "$BOOTSTRAP"
}

# 1. Order, unattended secrets handling, env contracts, and summary.
test_order_and_secrets() {
  setup_env order_secrets
  local ts_secret='fixture-ts-authkey-secret-value'
  local gh_secret='fixture-gh-token-secret-value'
  local out
  out=$(run_bootstrap SUDO_USER=root TAILSCALE_AUTHKEY="$ts_secret" GH_TOKEN="$gh_secret" 2>&1) \
    || { printf '%s\n' "$out" >&2; fail "bootstrap failed in order_and_secrets"; }

  # Secrets must never appear in argv logs or output.
  ! grep -Fq "$ts_secret" "$ARGV_LOG" || fail "TAILSCALE_AUTHKEY leaked into argv"
  ! grep -Fq "$gh_secret" "$ARGV_LOG" || fail "GH_TOKEN leaked into argv"
  ! grep -Fq "$ts_secret" <<<"$out" || fail "TAILSCALE_AUTHKEY leaked into output"
  ! grep -Fq "$gh_secret" <<<"$out" || fail "GH_TOKEN leaked into output"

  # Tailscale auth key file was mode 600, contained the secret, and was deleted afterwards.
  [ "$(cat "$STATE/ts_key_mode")" = "600" ] || fail "tailscale auth key file was not mode 600"
  [ "$(cat "$STATE/ts_key_seen")" = "$ts_secret" ] || fail "tailscale did not receive auth key via file"
  local key_path
  key_path=$(cat "$STATE/ts_key_path")
  [ ! -e "$key_path" ] || fail "tailscale auth key temp file was not deleted: $key_path"

  # GH_TOKEN passed via stdin.
  [ "$(cat "$STATE/gh_token_stdin")" = "$gh_secret" ] || fail "gh auth login did not receive GH_TOKEN on stdin"

  # Order: tailscale up BEFORE gh auth login BEFORE git clone.
  local ts_line gh_line clone_line
  ts_line=$(grep -n '^tailscale up$' "$LOG" | head -n1 | cut -d: -f1)
  gh_line=$(grep -n '^gh auth login$' "$LOG" | head -n1 | cut -d: -f1)
  clone_line=$(grep -n '^git clone ' "$LOG" | head -n1 | cut -d: -f1)
  if [ -z "$ts_line" ] || [ -z "$gh_line" ] || [ -z "$clone_line" ]; then
    fail "missing expected steps in call log"
  fi
  [ "$ts_line" -lt "$gh_line" ] || fail "tailscale up did not run before gh auth login"
  [ "$gh_line" -lt "$clone_line" ] || fail "gh auth login did not run before git clone"

  # Step 6 dotfiles/install.sh env contract.
  grep -Fxq root "$STATE/dotfiles_user" || fail "headless dotfiles installer must run as root"
  grep -Fxq 'AGENT_USER=agent' "$STATE/dotfiles_env" || fail "dotfiles missing AGENT_USER"
  grep -Fxq "DOTFILES_DIR=$USER_HOME/dotfiles" "$STATE/dotfiles_env" || fail "dotfiles missing DOTFILES_DIR"
  grep -Fxq 'DOTFILES_BRANCH=headless' "$STATE/dotfiles_env" || fail "dotfiles missing DOTFILES_BRANCH"
  grep -Fxq 'NON_INTERACTIVE=1' "$STATE/dotfiles_env" || fail "dotfiles missing NON_INTERACTIVE=1"
  grep -Fxq 'ENABLE_WARP_PROXY=0' "$STATE/dotfiles_env" || fail "dotfiles missing ENABLE_WARP_PROXY=0"

  # Step 7 agent-home setup.sh env, cwd, and args.
  grep -Fxq 'setup.sh --profile headless' "$LOG" || fail "setup.sh not invoked with the default components"
  grep -Fxq "HOME=$USER_HOME" "$STATE/setup_env" || fail "setup.sh missing HOME"
  grep -Fxq "PWD=$USER_HOME" "$STATE/setup_env" || fail "setup.sh did not run with cwd=$USER_HOME"
  grep -Fxq "XDG_RUNTIME_DIR=$RUN_USER_BASE/1001" "$STATE/setup_env" || fail "setup.sh missing XDG_RUNTIME_DIR"
  grep -Fxq "DBUS_SESSION_BUS_ADDRESS=unix:path=$RUN_USER_BASE/1001/bus" "$STATE/setup_env" \
    || fail "setup.sh missing DBUS_SESSION_BUS_ADDRESS"
  grep -Eq "^PATH=$USER_HOME/\.local/bin:$USER_HOME/\.cargo/bin:" "$STATE/setup_env" \
    || fail "setup.sh PATH does not put ~/.local/bin and ~/.cargo/bin first"

  # Step 8 summary contents.
  grep -Fq 'ssh agent@example.invalid' <<<"$out" || fail "summary missing ssh command"
  grep -Fq 'codex login' <<<"$out" || fail "summary missing codex login"
  grep -Fq './setup.sh --profile headless --verify' <<<"$out" || fail "summary missing verify command"

  pass "order, secrets redaction/cleanup, env contracts, and summary"
}

# t3os owns part of the system setup, so it has its own dotfiles branch.
test_t3os_dotfiles_branch() {
  setup_env t3os
  touch "$STATE/user_exists" "$STATE/ts_running" "$STATE/gh_authed" "$WORK/t3os-settings"
  local out
  out=$(run_bootstrap BOOTSTRAP_T3OS_SETTINGS="$WORK/t3os-settings" 2>&1) ||
    { printf '%s\n' "$out" >&2; fail "bootstrap failed on t3os"; }
  grep -Eq '^git clone .*--branch t3os-headless .*dotfiles' "$LOG" || fail "t3os did not get its dotfiles branch"
  grep -Fxq 'DOTFILES_BRANCH=t3os-headless' "$STATE/dotfiles_env" || fail "installer did not get the t3os branch"
  pass "t3os uses its own dotfiles branch"
}

# 2. Rerun skips login when already up and uses pull --ff-only.
test_rerun_skips_login() {
  setup_env rerun
  touch "$STATE/user_exists" "$STATE/ts_running" "$STATE/gh_authed"
  mkdir -p "$USER_HOME/agent-home/.git" "$USER_HOME/dotfiles/.git"
  printf 'main\n' >"$USER_HOME/agent-home/.git/fixture-branch"
  printf 'headless\n' >"$USER_HOME/dotfiles/.git/fixture-branch"
  cat >"$USER_HOME/agent-home/setup.sh" <<'EOF'
#!/usr/bin/env bash
printf 'setup.sh %s\n' "$*" >>"$TEST_LOG"
EOF
  cat >"$USER_HOME/dotfiles/install.sh" <<'EOF'
#!/usr/bin/env bash
printf 'dotfiles/install.sh\n' >>"$TEST_LOG"
EOF
  chmod +x "$USER_HOME/agent-home/setup.sh" "$USER_HOME/dotfiles/install.sh"

  local out
  out=$(run_bootstrap 2>&1) || { printf '%s\n' "$out" >&2; fail "bootstrap failed on rerun"; }

  ! grep -Fq 'tailscale up' "$LOG" || fail "rerun called tailscale up when already Running"
  ! grep -Fq 'gh auth login' "$LOG" || fail "rerun called gh auth login when already authenticated"
  ! grep -Fq 'useradd' "$LOG" || fail "rerun called useradd for existing user"
  ! grep -Fq 'git clone' "$LOG" || fail "rerun cloned existing repos instead of pulling"
  grep -Fxq "git pull $USER_HOME/agent-home" "$LOG" || fail "rerun did not pull agent-home"
  grep -Fxq "git pull $USER_HOME/dotfiles" "$LOG" || fail "rerun did not pull dotfiles"

  pass "rerun skips logins and uses git pull --ff-only"
}

# 3. Missing dotfiles repo warns and continues with agent-home only.
test_missing_dotfiles_continues() {
  setup_env missing_dotfiles
  touch "$STATE/ts_running" "$STATE/gh_authed" "$STATE/no_dotfiles"
  local out rc=0
  out=$(run_bootstrap 2>&1) || rc=$?

  [ "$rc" -ne 0 ] || fail "bootstrap succeeded despite missing dotfiles"
  grep -Fq 'step failed: dotfiles checkout' <<<"$out" || fail "missing warning for inaccessible dotfiles repo"
  grep -Fq 'Retry: curl' <<<"$out" || fail "missing retry for inaccessible dotfiles repo"
  grep -Fxq 'setup.sh --profile headless' "$LOG" || fail "agent-home setup did not run when dotfiles missing"
  ! grep -Fq 'dotfiles/install.sh' "$LOG" || fail "dotfiles/install.sh ran despite missing dotfiles"
  grep -Fq 'Bootstrap summary' <<<"$out" || fail "summary not printed when dotfiles missing"

  pass "missing dotfiles repo warns and continues with agent-home only"
}

# 4. Failed step 7 still prints the summary and exits non-zero.
test_failed_step7_prints_summary() {
  setup_env fail_step7
  touch "$STATE/ts_running" "$STATE/gh_authed" "$STATE/fail_setup" "$STATE/fail_apt"
  local out rc=0
  out=$(run_bootstrap 2>&1) || rc=$?

  [ "$rc" -ne 0 ] || fail "bootstrap exited 0 despite step 7 failure"
  grep -Fq 'Bootstrap summary' <<<"$out" || fail "summary not printed after step 7 failure"
  grep -Fq 'Failed steps:' <<<"$out" || fail "summary did not list Failed steps"
  grep -Fq 'agent-home setup' <<<"$out" || fail "summary did not name failed agent-home setup step"
  grep -Fxq '  - base packages' <<<"$out" || fail "summary did not list base package failure"
  grep -Fxq '  - agent-home setup' <<<"$out" || fail "summary did not list agent-home setup failure"
  [ "$(grep -c '    Retry: ' <<<"$out")" = 2 ] || fail "summary did not print both retry commands"

  pass "failed step 7 continues to summary and exits non-zero"
}

# 5. Missing tty without TAILSCALE_AUTHKEY fails clearly with next command.
test_no_tty_fails_clearly() {
  setup_env no_tty
  local out rc=0
  out=$(run_bootstrap 2>&1) || rc=$?

  [ "$rc" -ne 0 ] || fail "bootstrap exited 0 without tty or TAILSCALE_AUTHKEY"
  grep -Fq 'sudo tailscale up --ssh' <<<"$out" || fail "no-tty error did not print next command"

  pass "no tty without TAILSCALE_AUTHKEY prints next command and fails"
}

test_laptop() {
  setup_env laptop
  touch "$STATE/user_exists" "$STATE/ts_running" "$STATE/gh_authed"
  printf 'ID=debian\nVERSION_ID="13"\n' >"$WORK/os-release"
  printf 'fixture-terminal-input\n' >"$WORK/tty"
  local out
  # A headless checkout next to the laptop one must be left alone.
  mkdir -p "$USER_HOME/dotfiles/.git"
  printf 'headless\n' >"$USER_HOME/dotfiles/.git/fixture-branch"
  out=$(run_bootstrap PROFILE=laptop BOOTSTRAP_TTY="$WORK/tty" SUDO_USER=agent 2>&1) \
    || { printf '%s\n' "$out" >&2; fail "laptop bootstrap fixture failed"; }
  grep -Fq "git clone --no-local --branch main -- https://github.com/example-user/dotfiles.git $USER_HOME/dotfiles-debian" "$LOG" || { cat "$LOG" >&2; fail "laptop dotfiles must use main"; }
  grep -Fxq agent "$STATE/dotfiles_user" || fail "laptop dotfiles installer must run as the user"
  grep -Fxq fixture-terminal-input "$STATE/dotfiles_stdin" || fail "laptop dotfiles installer did not receive terminal input"
  grep -Fxq 'setup.sh --profile laptop' "$LOG" || fail "laptop agent setup did not receive its profile"
  pass "laptop installer gets the main branch, user, terminal input and zero arguments"
}

test_env_install() {
  setup_env agent_env
  touch "$STATE/ts_running" "$STATE/gh_authed"
  local src="$WORK/private-env" dest="$USER_HOME/agent-home/.env" out
  printf 'CONTEXT7_API_KEY=fixture-private-value\n' >"$src"
  cp "$src" "$WORK/expected-env"
  out=$(run_bootstrap AGENT_ENV_FILE="$src" 2>&1) || fail "private env install failed"
  [ "$(stat -c %a "$dest")" = 600 ] || fail "private env must use mode 600"
  cmp "$WORK/expected-env" "$dest" || fail "private env copy differs from source"
  ! grep -Fq fixture-private-value <<<"$out" || fail "private env value leaked to output"
  printf 'CONTEXT7_API_KEY=fixture-new-value\n' >"$src"
  out=$(run_bootstrap AGENT_ENV_FILE="$src" 2>&1) || fail "private env rerun failed"
  cmp "$WORK/expected-env" "$dest" || fail "private env changed on rerun"
  ! grep -Fq fixture-new-value <<<"$out" || fail "new private env value leaked to output"
  pass "private env copy uses mode 600 and survives a rerun"
}

test_order_and_secrets
test_t3os_dotfiles_branch
test_rerun_skips_login
test_missing_dotfiles_continues
test_failed_step7_prints_summary
test_no_tty_fails_clearly
test_laptop
test_env_install
echo "ALL BOOTSTRAP TESTS PASSED"
