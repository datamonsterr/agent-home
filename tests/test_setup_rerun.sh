#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
sandbox=$(mktemp -d)
trap 'rm -rf "$sandbox"' EXIT
export HOME=$sandbox/home
export XDG_CONFIG_HOME=$HOME/.config XDG_DATA_HOME=$HOME/.local/share
export AH_BIN_DIR=$HOME/.local/bin
export MUTATIONS=$sandbox/mutations
export TMPDIR=$sandbox/tmp
unset CODEX_HOME CLAUDE_CONFIG_DIR OPENCODE_CONFIG_DIR SKILL_LIBRARY CONTEXT7_API_KEY OPENROUTER_API_KEY
repo=$sandbox/repo
mkdir -p "$repo" "$sandbox/stubs" "$sandbox/units" "$TMPDIR" "$AH_BIN_DIR"
cp -R "$root"/{setup.sh,bin,components,config,lib,manifest,skills,systemd} "$repo/"
export PATH=$sandbox/stubs:/usr/bin:/bin

cat >"$sandbox/stubs/dispatch" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
name=${0##*/}
MUTATIONS=${TMPDIR%/tmp}/mutations
case "$name" in
  curl|sudo|npm|git) echo "unexpected installer/network attempt: $name" >&2; exit 1 ;;
  claude)
    file=$HOME/.claude.json
    test "$1 $2" = 'mcp add'
    test "$3 $4 $5 $6 $9" = '--scope user --transport http --header'
    [ -s "$file" ] || printf '{}\n' >"$file"
    header=${10}
    jq --arg name "$7" --arg url "$8" --arg nameOfHeader "${header%%:*}" --arg value "${header#*: }" '
      .mcpServers[$name] = {type:"http",url:$url,headers:{($nameOfHeader):$value}}' "$file" >"$file.tmp"
    mv "$file.tmp" "$file" ;;
  systemctl)
    unit=${@: -1}
    case "$2" in
      show-environment|daemon-reload) ;;
      is-enabled|is-active) test -f "$(dirname "$MUTATIONS")/units/$unit" ;;
      enable)
        touch "$(dirname "$MUTATIONS")/units/$unit"
        printf 'enabled %s\n' "$unit" >>"$MUTATIONS" ;;
      *) exit 1 ;;
    esac ;;
esac
STUB
chmod +x "$sandbox/stubs/dispatch"
for tool in git curl sudo npm systemctl claude; do
  ln -s dispatch "$sandbox/stubs/$tool"
done

bootstrap() {
  "$repo/setup.sh" --only configs,mcp,services >"$1" 2>&1 ||
    { cat "$1" >&2; return 1; }
}

bootstrap "$sandbox/keyless.log"
grep -q 'CONTEXT7_API_KEY unset' "$sandbox/keyless.log"
test ! -e "$HOME/.claude.json"
test ! -e "$HOME/.gemini/config/mcp_config.json"
grep -Fxq 'enabled mem-guard.service' "$MUTATIONS"
cp "$MUTATIONS" "$sandbox/first-mutations"
static_times() { stat -c '%y' "$HOME/.claude/settings.json" "$HOME/.codex/hooks.json" "$XDG_CONFIG_HOME/systemd/user/"*; }
static_times >"$sandbox/pre-key-static"

cat >"$repo/.env" <<KEYS
CONTEXT7_API_KEY=fixture-context
OPENROUTER_API_KEY=fixture-router
KEYS
bootstrap "$sandbox/keyed.log"
cmp "$MUTATIONS" "$sandbox/first-mutations"
static_times >"$sandbox/post-key-static"
cmp "$sandbox/pre-key-static" "$sandbox/post-key-static"
jq -e '.mcpServers.context7.headers.CONTEXT7_API_KEY == "${CONTEXT7_API_KEY}" and
  .mcpServers.openrouter.headers.Authorization == "Bearer ${OPENROUTER_API_KEY}"' "$HOME/.claude.json" >/dev/null
jq -e '.mcpServers.context7.headers.CONTEXT7_API_KEY == "fixture-context"' "$HOME/.gemini/config/mcp_config.json" >/dev/null
jq -e '.mcp.servers.context7.headers.CONTEXT7_API_KEY == "fixture-context"' "$XDG_CONFIG_HOME/opencode/opencode.json" >/dev/null
grep -F 'CONTEXT7_API_KEY = "fixture-context"' "$HOME/.codex/config.toml" >/dev/null

snapshot() {
  find "$HOME" -type f -printf '%P %T@ %s\n' | sort
}
# Registering Context7 makes config.toml differ from its template, so one more run adds the sidecar.
bootstrap "$sandbox/sidecar.log"
test -f "$HOME/.codex/config.toml.agent-home"
snapshot >"$sandbox/before-final"
bootstrap "$sandbox/rerun.log"
snapshot >"$sandbox/after-final"
diff "$sandbox/before-final" "$sandbox/after-final" >&2
cmp "$sandbox/first-mutations" "$MUTATIONS"
"$repo/setup.sh" --verify >"$sandbox/verify.log" 2>&1
grep -Fq 'ok mem-guard.service enabled and active' "$sandbox/verify.log"
if grep -Eq 'fixture-(context|router)' "$sandbox/"*.log; then
  echo 'setup exposed a credential' >&2
  exit 1
fi

# Present-but-old tools whose upgrades fail (npm EEXIST, curl|bash failure) warn
# and continue; absent tools whose installs fail are reported after later components.
up_home=$sandbox/upgrade-home
up_stubs=$sandbox/upgrade-stubs
up_sysbin=$sandbox/upgrade-sysbin
mkdir -p "$up_home/.local/bin" "$up_home/.local/opt" "$up_stubs" "$up_sysbin"
for cmd in awk basename bash cat chmod cmp cp cut date dirname env envsubst find grep head install jq ln mkdir mktemp mv readlink rm rmdir sed sh sha256sum sort stat tail tee test touch tr uname wc; do
  if p=$(command -v "$cmd" 2>/dev/null); then ln -sf "$p" "$up_sysbin/$cmd"; fi
done
claude_pin=2.1.999
codex_pin=0.199.0
agy_pin=1.9.9
opencode_pin=2.9.9
agy_sha512=$(printf '%.0sa' {1..128})
cat >"$up_stubs/curl" <<STUB
#!/usr/bin/env bash
set -euo pipefail
case "\${!#}" in
  */manifests/linux_amd64.json|*/manifests/linux_arm64.json)
    echo '{"version":"$agy_pin","url":"https://example.invalid/agy.tar.gz","sha512":"$agy_sha512"}'
    exit 0 ;;
esac
echo 'curl: simulated network failure' >&2
exit 22
STUB
cat >"$up_stubs/npm" <<STUB
#!/usr/bin/env bash
set -euo pipefail
if [ "\${1:-}" = view ] && [ "\${3:-}" = version ]; then
  case "\$2" in
    @anthropic-ai/claude-code) echo '$claude_pin' ;;
    @openai/codex) echo '$codex_pin' ;;
    @opencode/cli) echo '$opencode_pin' ;;
    *) echo "unexpected npm view package: \$2" >&2; exit 1 ;;
  esac
  exit 0
fi
echo 'npm error code EEXIST' >&2
exit 1
STUB
cat >"$up_stubs/claude" <<'STUB'
#!/usr/bin/env bash
echo '0.0.1-old (Claude Code)'
STUB
cat >"$up_home/.local/opt/codex-bin" <<'STUB'
#!/usr/bin/env bash
echo 'codex-cli 0.0.1-old'
STUB
ln -s "$up_home/.local/opt/codex-bin" "$up_home/.local/bin/codex"
cat >"$up_stubs/agy" <<'STUB'
#!/usr/bin/env bash
echo 'agy 1.0.0'
STUB
cat >"$up_stubs/opencode" <<STUB
#!/usr/bin/env bash
echo '$opencode_pin'
STUB
chmod +x "$up_stubs/"{curl,npm,claude,agy,opencode} "$up_home/.local/opt/codex-bin"

run_agents() {
  HOME="$up_home" XDG_CONFIG_HOME="$up_home/.config" XDG_DATA_HOME="$up_home/.local/share" \
    AH_BIN_DIR="$up_home/.local/bin" PATH="$up_stubs:$up_sysbin" \
    "$repo/setup.sh" "$@"
}

run_agents --only agents,configs >"$sandbox/upgrade-warn.log" 2>&1
grep -Fq "warn claude upgrade to $claude_pin failed; keeping 0.0.1-old (Claude Code)" "$sandbox/upgrade-warn.log"
grep -Fq "warn codex upgrade to $codex_pin failed; keeping codex-cli 0.0.1-old" "$sandbox/upgrade-warn.log"
grep -Fq "warn agy upgrade to $agy_pin failed; keeping agy 1.0.0" "$sandbox/upgrade-warn.log" ||
  { grep -E 'agy|verify' "$sandbox/upgrade-warn.log" >&2; exit 1; }
test -f "$up_home/.claude/settings.json"

rm -f "$up_home/.local/bin/codex" "$up_home/.claude/settings.json"
if run_agents --only agents,configs >"$sandbox/absent-codex.log" 2>&1; then
  echo 'expected absent Codex install failure to fail setup' >&2
  exit 1
fi
grep -Fq "error: failed to install codex ($codex_pin)" "$sandbox/absent-codex.log"
grep -Fxq 'Failed components:' "$sandbox/absent-codex.log"
grep -Fq -- '--profile headless --only agents' "$sandbox/absent-codex.log"
test -f "$up_home/.claude/settings.json"

rm -f "$up_stubs/claude"
if run_agents --only agents >"$sandbox/absent-claude.log" 2>&1; then
  echo 'expected absent Claude install failure to fail setup' >&2
  exit 1
fi
grep -Fq "error: failed to install claude ($claude_pin)" "$sandbox/absent-claude.log"

echo 'PASS: keyless install, keys-only rerun, no-op rerun, upgrade-failure fallback and secret-free doctor'

# A downloaded GOAT installer must match its release digest before execution.
goat_home=$sandbox/goat-home
mkdir -p "$goat_home" "$sandbox/goat-release" "$sandbox/goat-bin"
cat >"$sandbox/goat-release/install-goat2-server.sh" <<'SH'
#!/bin/sh
set -eu
[ "$1 $2 $3 $4 $5 $6 $7" = '--channel stable --base-url https://github.com/goat-si/goat2-releases/releases/latest/download --version goat2-v1.2.3 --join' ]
printf '%s\n' "$8"
touch "$HOME/installed"
SH
(
  cd "$sandbox/goat-release"
  sha256sum install-goat2-server.sh >SHA256SUMS
)
cat >"$sandbox/goat-bin/curl" <<'SH'
#!/bin/bash
set -eu
url=${!#}
repo=https://github.com/goat-si/goat2-releases
if [ "$url" = "$repo/releases/latest" ]; then
  printf '%s\n' "$repo/releases/tag/goat2-v1.2.3"
  exit 0
fi
case "$url" in
  "$repo/releases/download/goat2-v1.2.3/"*) ;;
  *) exit 2 ;;
esac
while [ "$1" != -o ]; do shift; done
cp "${HOME%/*}/goat-release/${url##*/}" "$2"
SH
cat >"$sandbox/goat-bin/systemctl" <<'SH'
#!/bin/bash
set -eu
case "$*" in
  '--user show-environment') ;;
  '--user is-active --quiet goat2-host.service') test -f "$HOME/installed" ;;
  *) touch "$HOME/unexpected-service-action"; exit 2 ;;
esac
SH
chmod +x "$sandbox/goat-bin/"*
run_goat() {
  HOME="$goat_home" XDG_CONFIG_HOME="$goat_home/.config" XDG_DATA_HOME="$goat_home/.local/share" \
    AH_BIN_DIR="$goat_home/.local/bin" PATH="$sandbox/goat-bin:/usr/bin:/bin" \
    GOAT_JOIN_CODE=fixture-join-value "$repo/setup.sh" --only goat "$@"
}
run_goat >"$sandbox/goat-valid.log" 2>&1
test -f "$goat_home/installed"
if grep -Fq fixture-join-value "$sandbox/goat-valid.log"; then
  echo 'GOAT setup printed the pairing code' >&2
  exit 1
fi
rm "$goat_home/installed"
printf '\n# Changed after checksumming\n' >>"$sandbox/goat-release/install-goat2-server.sh"
if run_goat >"$sandbox/goat-corrupt.log" 2>&1; then
  echo 'GOAT setup accepted a corrupt server installer' >&2
  exit 1
fi
grep -Fq 'cannot download or verify install-goat2-server.sh' "$sandbox/goat-corrupt.log"
test ! -e "$goat_home/installed"
touch "$goat_home/installed"
printf '#!/bin/sh\nexit 0\n' >"$sandbox/goat-bin/goat2-host"
chmod +x "$sandbox/goat-bin/goat2-host"
run_goat >"$sandbox/goat-existing.log" 2>&1
grep -Fq 'GOAT 2 host already installed' "$sandbox/goat-existing.log"
test ! -e "$goat_home/unexpected-service-action"
mkdir -p "$goat_home/.local/opt/GOAT-2-stable-fixture"
printf '#!/bin/sh\n' >"$goat_home/.local/opt/GOAT-2-stable-fixture/goat2-desktop"
chmod +x "$goat_home/.local/opt/GOAT-2-stable-fixture/goat2-desktop"
run_goat --profile laptop >"$sandbox/goat-desktop.log" 2>&1
grep -Fq 'GOAT 2 desktop already installed at' "$sandbox/goat-desktop.log"
test ! -e "$goat_home/.local/opt/goat2"
echo 'PASS: GOAT checksums, redacted pairing, and existing service preservation'
