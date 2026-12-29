#!/usr/bin/env bash
if [[ ${GITHUB_ACTIONS:-} != true || ${RUNNER_ENVIRONMENT:-} != github-hosted ]]; then
  printf 'The replication test requires a GitHub-hosted Actions runner.\n' >&2
  exit 1
fi
set -Eeuo pipefail
trap 'printf "FAIL: line %s: %s\n" "$LINENO" "$BASH_COMMAND" >&2' ERR
: "${GH_TOKEN:?The replication test needs the workflow token}"

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
sandbox=$(mktemp -d /var/tmp/agent-home-e2e.XXXXXXXX)
started=$SECONDS
trap 'rm -rf -- "$sandbox"' EXIT
chmod 0755 "$sandbox"
mkdir "$sandbox"/{agent-home,dotfiles,bin}

# Keep the hosted runner's preinstalled development tools off the agent PATH.
# Retain distro commands so apt and upstream installers can do their own checks.
for file in /usr/bin/*; do
  case "${file##*/}" in
    agy|antigravity|bun|claude|codex|corepack|gitleaks|hf|mise|node|nodejs|npm|npx|opencode|pnpm|pnpx|uv|uvx|goat2*|gh|tailscale) continue ;;
  esac
  if [ -x "$file" ]; then ln -s -- "$file" "$sandbox/bin/"; fi
done
test_path="$sandbox/bin:/usr/sbin:/sbin"
if id agent >/dev/null 2>&1; then
  printf 'The test requires a fresh agent account.\n' >&2
  exit 1
fi
# The production bootstrap clones main. Publish this CI revision as the fixture's main.
git -C "$root" archive HEAD | tar -xf - -C "$sandbox/agent-home"
if [ -n "${DOTFILES_REPO:-}" ]; then
  git -C "$DOTFILES_REPO" archive headless | tar -xf - -C "$sandbox/dotfiles"
fi
if [ -z "${DOTFILES_REPO:-}" ]; then
  cat >"$sandbox/dotfiles/install.sh" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
[[ "$EUID:$AGENT_USER:$DOTFILES_BRANCH:$NON_INTERACTIVE:$ENABLE_WARP_PROXY:$#" == '0:agent:headless:1:0:0' ]]
[[ "$DOTFILES_DIR" == "$PWD" ]]
STUB
fi
for repo in "$sandbox"/{agent-home,dotfiles}; do
  branch=main
  if [ "${repo##*/}" = dotfiles ]; then branch=headless; fi
  git -C "$repo" init --quiet --initial-branch="$branch"
  git -C "$repo" add .
  git -C "$repo" -c user.name=Fixture -c user.email=fixture commit --quiet -m snapshot
  sudo git config --system --add safe.directory "$repo"
done

cat >"$sandbox/bin/tailscale" <<'STUB'
#!/usr/bin/env bash
set -eu
case "$1" in
  status) printf '{"BackendState":"Running","Self":{"DNSName":"example.invalid."}}\n' ;;
  *) exit 2 ;;
esac
STUB
sudo tee /etc/systemd/system/tailscaled.service >/dev/null <<'UNIT'
[Service]
Type=oneshot
ExecStart=/bin/true
RemainAfterExit=yes
[Install]
WantedBy=multi-user.target
UNIT
cat >"$sandbox/bin/gh" <<'STUB'
#!/usr/bin/env bash
set -eu
umask 077
case "$*" in
  'auth login -h github.com --with-token') cat >"$HOME/.gh-fixture-token" ;;
  'auth status') test -s "$HOME/.gh-fixture-token" ;;
  'auth token -h github.com') cat "$HOME/.gh-fixture-token" ;;
  'auth setup-git'|--version) printf 'gh fixture\n' ;;
  *) exit 2 ;;
esac
STUB
chmod +x "$sandbox"/bin/{gh,tailscale}


printf 'Preparing fixtures took %ss\n' "$((SECONDS - started))"
printf '# Managed by the replication test\n' >"$sandbox"/agent.env
bootstrap() {
  local started=$SECONDS status=0
  # The fixture is readable by the runner and is the real bootstrap on stdin.
  # shellcheck disable=SC2024
  sudo --preserve-env=GH_TOKEN env PATH="$test_path" AGENT_USER=agent AGENT_HOME_REPO="$sandbox/agent-home" \
    DOTFILES_REPO="$sandbox/dotfiles" AGENT_ENV_FILE="$sandbox/agent.env" \
    bash -s -- --profile headless <"$sandbox/agent-home/bootstrap.sh" || status=$?
  printf 'Bootstrap run %s took %ss (exit %s)\n' "$1" "$((SECONDS - started))" "$status"
  return "$status"
}
bootstrap 1
verified_at=$SECONDS

home=$(getent passwd agent | cut -d: -f6)
runtime=/run/user/$(id -u agent)
run_as_agent() {
  sudo -Hu agent env -C "$home" -u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_CACHE_HOME -u XDG_STATE_HOME "PATH=$home/.local/bin:$home/.local/share/mise/shims:$test_path" \
    XDG_RUNTIME_DIR="$runtime" DBUS_SESSION_BUS_ADDRESS="unix:path=$runtime/bus" "$@"
}
for tool in claude codex agy opencode node pnpm uv goat2; do
  # shellcheck disable=SC2016
  path=$(run_as_agent bash -c 'command -v "$1"' _ "$tool")
  printf 'Checking %s at %s\n' "$tool" "$path"
  [[ "$path" == "$home"/.local/* ]]
  run_as_agent "$tool" --version >/dev/null
done
test "$(run_as_agent bash -c 'command -v gh')" = "$sandbox/bin/gh"
help=$(run_as_agent goat2 --help)
grep -Fq 'connect join <token_or_code>' <<<"$help"
run_as_agent systemctl --user is-active --quiet goat2-host.service
while IFS= read -r skill; do
  # GOAT keeps its folder private, so look as its owner.
  run_as_agent test -L "$home/.goat2/skills/$skill" </dev/null
  run_as_agent test -f "$home/.goat2/skills/$skill/SKILL.md" </dev/null
done < <(jq -r '.core[]' "$root/skills/manifest.json")
test "$(sudo stat -c '%a %U' "$home/agent-home/.env")" = '600 agent'
sudo cmp "$sandbox"/agent.env "$home/agent-home/.env"

verify=$(run_as_agent "$home/agent-home/setup.sh" --verify 2>&1) || { printf '%s\n' "$verify"; false; }
printf '%s\n' "$verify"
for check in 'goat2-host.service active' 'GOAT Context7 MCP enabled' 'GOAT core skills' 'skill library index' \
  'mem-guard.service enabled and active' 'cargo-target-prune.timer enabled and active' 'disk-clean.timer enabled and active'; do
  grep -Fq "ok $check" <<<"$verify"
done
for tool in claude codex agy opencode node pnpm uv gh goat2; do
  grep -Fq "ok $tool executable" <<<"$verify"
done

snapshot() {
  for repo in agent-home dotfiles; do run_as_agent git -C "$home/$repo" rev-parse HEAD; done
  run_as_agent systemctl --user show goat2-host.service --property=InvocationID --value
  # Codex recreates its own .codex/tmp on every start, including `codex --version`.
  sudo find "$home"/{.claude,.codex,.config/systemd,.config/opencode,.gemini,.goat2/skills,.local/bin} \
    -path "$home/.codex/tmp" -prune -o \( -type f -o -type l \) -printf '%P %T@ %l\n' | sort
  sudo sha256sum "$home/.local/share/skill-library/index.json"
  sudo stat -c '%a %U %i %Y' "$home/agent-home/.env"
}
snapshot >"$sandbox"/before
printf 'Verification and first snapshot took %ss\n' "$((SECONDS - verified_at))"
printf '# The rerun must keep the installed copy\n' >"$sandbox"/agent.env
bootstrap 2
snapshot >"$sandbox"/after
diff -u "$sandbox"/{before,after}
run_as_agent systemctl --user is-active --quiet goat2-host.service
printf 'Hosted replication passed in %ss total.\n' "$((SECONDS - started))"
