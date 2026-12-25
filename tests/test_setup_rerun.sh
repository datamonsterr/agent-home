#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
sandbox=$(mktemp -d)
trap 'rm -rf "$sandbox"' EXIT
export HOME=$sandbox/home
export XDG_CONFIG_HOME=$HOME/.config XDG_DATA_HOME=$HOME/.local/share
export AH_SRC_DIR=$HOME/dev AH_BIN_DIR=$HOME/.local/bin
export MUTATIONS=$sandbox/mutations
export TMPDIR=$sandbox/tmp
so_rev=$(printf '%040d' 1)
os_rev=$(printf '%040d' 2)
unset CODEX_HOME OTHERSKILL_CONFIG OTHERSKILL_BANK_PATH TOKIMI_REPO TOKIMI_REF ORCA_AUTOMATIONS_FILE
unset CONTEXT7_API_KEY OPENROUTER_API_KEY TYPESAFE_API_KEY CLOUDFLARE_ACCOUNT_ID CLOUDFLARE_API_TOKEN
repo=$sandbox/repo
mkdir -p "$repo" "$sandbox/stubs" "$sandbox/units" "$TMPDIR" "$AH_BIN_DIR"
cp -R "$root"/{setup.sh,bin,components,config,lib,manifest,skills,systemd} "$repo/"
export PATH=$sandbox/stubs:/usr/bin:/bin

cat >"$sandbox/stubs/dispatch" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
name=${0##*/}
MUTATIONS=${TMPDIR%/tmp}/mutations
MANIFEST=$AH_ROOT/manifest/tools.json
case "$name" in
  curl|sudo|npm|pnpm|cargo) echo "unexpected installer/network attempt: $name" >&2; exit 1 ;;
  git)
    if [ "$1" = ls-remote ]; then
      case "$3" in
        */so.git) printf '%040d\tHEAD\n' 1 ;;
        */other-skill.git) printf '%040d\tHEAD\n' 2 ;;
        *) exit 1 ;;
      esac
      exit 0
    fi
    test "$1" = -C
    case "${2##*/}" in other-skill) tool=otherskill ;; *) tool=${2##*/} ;; esac
    case "$3" in
      config)
        if [ "$tool" = tokimi ]; then printf '%s\n' 'https://example.com/tokimi.git'
        else jq -er --arg t "$tool" '.tools[]|select(.name==$t)|.repo' "$MANIFEST" | sed 's/\.git$//;s/$/.git/'; fi
        ;;
      rev-parse)
        case "$tool" in
          tokimi) echo 0123456789abcdef0123456789abcdef01234567 ;;
          so) printf '%040d\n' 1 ;;
          otherskill) printf '%040d\n' 2 ;;
          *) exit 1 ;;
        esac ;;
      status|fetch|checkout) ;;
      *) exit 1 ;;
    esac ;;
  node)
    if [ "$2" = --list ]; then
      printf '  ✓ Claude Code\n  ✓ Codex CLI\n  ✓ OpenCode\n'
      exit 0
    fi
    printf 'tokimi hooks\n' >>"$MUTATIONS"
    mkdir -p "$XDG_CONFIG_HOME/opencode/plugins/tokimi"
    touch "$XDG_CONFIG_HOME/opencode/plugins/tokimi/setup.cjs"
    ;;
  claude)
    file=$HOME/.claude.json
    case "$2" in
      list) if [ -f "$file" ]; then jq -r '.mcpServers|keys[]' "$file"; fi ;;
      add)
        test "$3 $4 $5 $6 $9" = '--scope user --transport http --header'
        [ -s "$file" ] || printf '{}\n' >"$file"
        header=${10}
        jq --arg name "$7" --arg url "$8" --arg nameOfHeader "${header%%:*}" --arg value "${header#*: }" '
          .mcpServers[$name] = {type:"http",url:$url,headers:{($nameOfHeader):$value}}' "$file" >"$file.tmp"
        mv "$file.tmp" "$file"
        ;;
      *) exit 1 ;;
    esac ;;
  bun)
    printf 'bun %s\n' "$1" >>"$MUTATIONS"
    if [ "$1" != install ]; then
      mkdir -p "$XDG_DATA_HOME/otherskill/bin"
      ln -sf /usr/bin/true "$XDG_DATA_HOME/otherskill/bin/otherskill"
    fi
    ;;
  so)
    case "$1" in
      install)
        printf 'so install\n' >>"$MUTATIONS"
        printf '\n[mcp_servers.so]\ncommand = "so"\n' >>"$HOME/.codex/config.toml"
        cfg=$XDG_CONFIG_HOME/opencode/opencode.json
        jq '.mcp.so = {type:"local",command:["so","mcp"],enabled:true}' "$cfg" >"$cfg.tmp"
        mv "$cfg.tmp" "$cfg" ;;
      status) echo 'supervisor: running' ;;
      *) exit 1 ;;
    esac ;;
  systemctl)
    unit=${@: -1}
    case "$2" in
      show-environment) ;;
      is-enabled|is-active) test -f "$(dirname "$MUTATIONS")/units/$unit" ;;
      daemon-reload) : ;;
      enable)
        touch "$(dirname "$MUTATIONS")/units/$unit"
        printf 'enabled %s\n' "$unit" >>"$MUTATIONS" ;;
      restart) printf 'restarted %s\n' "$unit" >>"$MUTATIONS" ;;
      *) exit 1 ;;
    esac ;;
  orca-ide)
    case "${3:-}/${4:-}" in
      automations/list)
        if [ -f "$(dirname "$MUTATIONS")/automation.json" ]; then cat "$(dirname "$MUTATIONS")/automation.json";
        else echo '{"result":{"automations":[]}}'; fi ;;
      automations/create)
        printf 'automation create\n' >>"$MUTATIONS"
        [[ "$*" = *'--trigger 0 9 * * 1 --timezone UTC'* ]]
        printf '{"result":{"automations":[{"name":"Fixture schedule"}]}}\n' >"$(dirname "$MUTATIONS")/automation.json" ;;
      *) exit 1 ;;
    esac ;;
esac
STUB
chmod +x "$sandbox/stubs/dispatch"
for tool in git curl sudo npm pnpm cargo node bun systemctl orca-ide claude; do
  ln -s dispatch "$sandbox/stubs/$tool"
done
mkdir -p "$AH_SRC_DIR/so/.git" "$AH_SRC_DIR/so/integrations/orca/skills/so-orca" \
  "$AH_SRC_DIR/tokimi/.agents/rules" "$AH_SRC_DIR/tokimi/hooks" "$AH_SRC_DIR/tokimi/.git" "$AH_SRC_DIR/other-skill/.git" "$HOME/.orca/bots/workspace-cleanup"
printf 'fixture\n' >"$AH_SRC_DIR/so/.git/HEAD"
printf 'fixture\n' >"$AH_SRC_DIR/so/integrations/orca/skills/so-orca/SKILL.md"
printf 'fixture\n' >"$AH_SRC_DIR/tokimi/.agents/rules/tokimi.md"
printf '// fixture\n' >"$AH_SRC_DIR/tokimi/hooks/tokimi-run.js"
cp "$sandbox/stubs/dispatch" "$AH_BIN_DIR/so"
mkdir -p "$XDG_DATA_HOME/agent-home"
workflow_hash=$(sha256sum <"$repo/config/so/workflow.patch")
printf '%s-%s\n' "$so_rev" "${workflow_hash%% *}" >"$XDG_DATA_HOME/agent-home/so-build"
touch -d '1 minute ago' "$AH_SRC_DIR/so/.git/HEAD"

"$repo/setup.sh" --only tokimi,orca-bots >"$sandbox/optional.log" 2>&1
grep -q 'TOKIMI_REPO unset' "$sandbox/optional.log"
test ! -e "$MUTATIONS"
export TOKIMI_REPO=https://example.com/tokimi.git TOKIMI_REF=0123456789abcdef0123456789abcdef01234567
export ORCA_AUTOMATIONS_FILE=$sandbox/schedules.json
cat >"$ORCA_AUTOMATIONS_FILE" <<'JSON'
{"automations":[{"name":"Fixture schedule","bot":"workspace-cleanup","agent":"claude",
  "prompt":"Inspect fixture workspaces.","rrule":"0 9 * * 1","timezone":"UTC",
  "runsIn":"new","resultsTo":"chat","missedRunGraceMinutes":60}]}
JSON

bootstrap() {
  "$repo/setup.sh" --only configs,so,tokimi,otherskill,mcp,orca-bots,services >"$1" 2>&1 ||
    { cat "$1" >&2; return 1; }
}

bootstrap "$sandbox/keyless.log"
accounts_dir=$XDG_CONFIG_HOME/so/accounts
mkdir -p "$accounts_dir"
test -z "$(ls -A "$accounts_dir")"
printf 'name = "personal"\n' >"$accounts_dir/personal.toml"
grep -q 'CONTEXT7_API_KEY unset' "$sandbox/keyless.log"
test ! -e "$HOME/.claude.json"
test ! -e "$HOME/.gemini/config/mcp_config.json"
test ! -e "$XDG_CONFIG_HOME/otherskill/credentials.json"
test -f "$HOME/.orca/bots/workspace-cleanup/skills/workspace-hygiene/SKILL.md"
grep -q '^automation create$' "$MUTATIONS"
cp "$MUTATIONS" "$sandbox/first-mutations"
stat -c '%y' "$HOME/.claude/settings.json" "$HOME/.gemini/config/hooks.json" \
  "$XDG_CONFIG_HOME/systemd/user/"* "$XDG_CONFIG_HOME/so/config.toml" >"$sandbox/pre-key-static"

fixture_account=$(printf '%.0s0' {1..32})
cat >"$repo/.env" <<KEYS
CONTEXT7_API_KEY=fixture-context
OPENROUTER_API_KEY=fixture-router
TYPESAFE_API_KEY=fixture-typesafe
CLOUDFLARE_ACCOUNT_ID=$fixture_account
CLOUDFLARE_API_TOKEN=fixture-cloud
KEYS
bootstrap "$sandbox/keyed.log"
test "$(ls -A "$accounts_dir")" = personal.toml
grep -Fxq 'name = "personal"' "$accounts_dir/personal.toml"
grep -Fx 'restarted so.service' "$MUTATIONS" >/dev/null
grep -vE '^(restarted|enabled so\.service)' "$MUTATIONS" >"$sandbox/current-mutations"
grep -vE '^(restarted|enabled so\.service)' "$sandbox/first-mutations" >"$sandbox/prior-mutations"
cmp "$sandbox/current-mutations" "$sandbox/prior-mutations"
stat -c '%y' "$HOME/.claude/settings.json" "$HOME/.gemini/config/hooks.json" \
  "$XDG_CONFIG_HOME/systemd/user/"* "$XDG_CONFIG_HOME/so/config.toml" >"$sandbox/post-key-static"
cmp "$sandbox/pre-key-static" "$sandbox/post-key-static"
jq -e '.mcpServers.context7.headers.CONTEXT7_API_KEY == "${CONTEXT7_API_KEY}" and
  .mcpServers.openrouter.headers.Authorization == "Bearer ${OPENROUTER_API_KEY}"' "$HOME/.claude.json" >/dev/null
jq -e '.mcpServers.context7.headers.CONTEXT7_API_KEY == "fixture-context"' "$HOME/.gemini/config/mcp_config.json" >/dev/null
jq -e '.mcp.servers.context7.headers.CONTEXT7_API_KEY == "fixture-context" and
  .mcp.servers.so.command == ["so","mcp"] and .mcp.so == null' "$XDG_CONFIG_HOME/opencode/opencode.json" >/dev/null
grep -F 'CONTEXT7_API_KEY = "fixture-context"' "$HOME/.codex/config.toml" >/dev/null
jq -e '.cloudflare == "fixture-cloud" and .openrouter == "fixture-router" and .typesafe == "fixture-typesafe"' \
  "$XDG_CONFIG_HOME/otherskill/credentials.json" >/dev/null
test "$(stat -c '%a' "$XDG_CONFIG_HOME/otherskill/credentials.json")" = 600

snapshot() {
  find "$HOME" -type f -printf '%P %T@ %s\n' | sort
}
snapshot >"$sandbox/before-final"
cp "$MUTATIONS" "$sandbox/before-mutations"
bootstrap "$sandbox/rerun.log"
snapshot >"$sandbox/after-final"
cmp "$sandbox/before-final" "$sandbox/after-final"
cmp "$sandbox/before-mutations" "$MUTATIONS"
"$repo/setup.sh" --verify >"$sandbox/verify.log" 2>&1
grep -q '^  ok SO supervisor healthy' "$sandbox/verify.log"
if grep -Eq 'fixture-(context|router|typesafe|cloud)' "$sandbox/"*.log; then
  echo 'setup exposed a credential' >&2
  exit 1
fi

# Present-but-old tools whose upgrades fail (npm EEXIST, curl|bash failure) warn
# and continue; absent tools whose installs fail abort setup.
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
  echo 'expected absent codex install failure to abort setup' >&2
  exit 1
fi
grep -Fq "error: failed to install codex ($codex_pin)" "$sandbox/absent-codex.log"
test ! -e "$up_home/.claude/settings.json"

rm -f "$up_stubs/claude"
if run_agents --only agents >"$sandbox/absent-claude.log" 2>&1; then
  echo 'expected absent claude curl|bash failure to abort setup' >&2
  exit 1
fi
grep -Fq "error: failed to install claude ($claude_pin)" "$sandbox/absent-claude.log"

# components/so.sh resolves custom cargo build.target-dir via `cargo metadata`
# and stays safe during --dry-run with or without Cargo.toml.
so_home=$sandbox/so-target-home
so_stubs=$sandbox/so-target-stubs
so_target=$sandbox/custom-cargo-target
mkdir -p "$so_home/.local/bin" "$so_home/dev/so/.git" "$so_home/dev/so/integrations/orca/skills/so-orca" "$so_stubs"
printf 'fixture\n' >"$so_home/dev/so/.git/HEAD"
printf '[package]\nname = "so"\nversion = "0.1.0"\n' >"$so_home/dev/so/Cargo.toml"
printf 'fixture\n' >"$so_home/dev/so/integrations/orca/skills/so-orca/SKILL.md"
cat >"$so_stubs/git" <<STUB
#!/usr/bin/env bash
set -euo pipefail
if [ "\$1" = ls-remote ]; then printf '%s\tHEAD\n' '$so_rev'; exit; fi
test "\$1" = -C
case "\$3" in
  config) printf '%s\\n' 'https://github.com/datamonsterr/so.git' ;;
  status|apply) ;;
  rev-parse) echo '$so_rev' ;;
  *) exit 1 ;;
esac
STUB
cat >"$so_stubs/pnpm" <<'STUB'
#!/usr/bin/env bash
exit 0
STUB
cat >"$so_stubs/cargo" <<STUB
#!/usr/bin/env bash
set -euo pipefail
case "\$1" in
  build)
    [[ "\$*" == *"--manifest-path $so_home/dev/so/Cargo.toml"* ]]
    mkdir -p "$so_target/release"
    cat >"$so_target/release/so" <<'BIN'
#!/usr/bin/env bash
echo 'custom-target-dir-so'
BIN
    chmod +x "$so_target/release/so"
    ;;
  metadata)
    touch "$sandbox/metadata-called"
    [[ "\$*" == *"--format-version 1"* && "\$*" == *"--no-deps"* && "\$*" == *"--manifest-path $so_home/dev/so/Cargo.toml"* ]]
    printf '{"target_directory":"%s"}\n' "$so_target"
    ;;
  *) exit 1 ;;
esac
STUB
cat >"$so_stubs/systemctl" <<'STUB'
#!/usr/bin/env bash
exit 1
STUB
chmod +x "$so_stubs/"{git,pnpm,cargo,systemctl}

run_so() {
  HOME="$so_home" XDG_CONFIG_HOME="$so_home/.config" XDG_DATA_HOME="$so_home/.local/share" \
    AH_SRC_DIR="$so_home/dev" AH_BIN_DIR="$so_home/.local/bin" PATH="$so_stubs:$up_sysbin" \
    "$repo/setup.sh" "$@"
}

run_so --only so --dry-run >"$sandbox/so-target-dry.log" 2>&1
grep -Fq 'would resolve the Cargo target directory during setup' "$sandbox/so-target-dry.log"
grep -Fq "install -Dm755 $so_home/dev/so/target/release/so $so_home/.local/bin/so" "$sandbox/so-target-dry.log"
test ! -e "$so_home/.local/bin/so"
test ! -e "$sandbox/metadata-called"

HOME="$sandbox/so-dry-empty" XDG_CONFIG_HOME="$sandbox/so-dry-empty/.config" \
  XDG_DATA_HOME="$sandbox/so-dry-empty/.local/share" \
  AH_SRC_DIR="$sandbox/so-dry-empty/dev" AH_BIN_DIR="$sandbox/so-dry-empty/.local/bin" \
  PATH="$so_stubs:$up_sysbin" "$repo/setup.sh" --only so --dry-run >"$sandbox/so-empty-dry.log" 2>&1
grep -Fq "install -Dm755 $sandbox/so-dry-empty/dev/so/target/release/so $sandbox/so-dry-empty/.local/bin/so" "$sandbox/so-empty-dry.log"
test ! -e "$sandbox/so-dry-empty"

run_so --only so >"$sandbox/so-target.log" 2>&1 || { tail -8 "$sandbox/so-target.log" >&2; exit 1; }
test -e "$sandbox/metadata-called"
test -x "$so_home/.local/bin/so"
cmp "$so_target/release/so" "$so_home/.local/bin/so"
test ! -e "$so_home/dev/so/target"

# Existing OtherSkill config with old-only categories retains template categories
# (in template order) plus old extra ids after `setup.sh --only otherskill`.
os_home=$sandbox/os-cats-home
os_stubs=$sandbox/os-cats-stubs
mkdir -p "$os_home/.config/otherskill" "$os_home/.local/share" "$os_home/dev/other-skill/.git" "$os_stubs"
printf 'fixture\n' >"$os_home/dev/other-skill/.git/HEAD"
cat >"$os_stubs/git" <<STUB
#!/usr/bin/env bash
set -euo pipefail
if [ "\$1" = ls-remote ]; then printf '%s\tHEAD\n' '$os_rev'; exit; fi
test "\$1" = -C
case "\$3" in
  config) printf '%s\\n' 'https://github.com/datamonsterr/other-skill.git' ;;
  status) test "\$4" = --porcelain ;;
  rev-parse) echo '$os_rev' ;;
  *) exit 1 ;;
esac
STUB
cat >"$os_stubs/bun" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
if [ "$1" != install ]; then
  mkdir -p "$XDG_DATA_HOME/otherskill/bin"
  ln -sf /usr/bin/true "$XDG_DATA_HOME/otherskill/bin/otherskill"
fi
STUB
chmod +x "$os_stubs/"{git,bun}
cat >"$os_home/.config/otherskill/otherskill.config.json" <<'JSON'
{
  "agent": "codex",
  "categories": [
    {"id": "product/discovery", "description": "Old product discovery"},
    {"id": "techstack", "description": "Old techstack"},
    {"id": "web", "description": "Old web"}
  ]
}
JSON
chmod 0600 "$os_home/.config/otherskill/otherskill.config.json"

run_otherskill() {
  HOME="$os_home" XDG_CONFIG_HOME="$os_home/.config" XDG_DATA_HOME="$os_home/.local/share" \
    AH_SRC_DIR="$os_home/dev" AH_BIN_DIR="$os_home/.local/bin" PATH="$os_stubs:$up_sysbin" \
    "$repo/setup.sh" "$@"
}

run_otherskill --only otherskill >"$sandbox/os-cats.log" 2>&1 || { tail -8 "$sandbox/os-cats.log" >&2; exit 1; }
jq -e --slurpfile tmpl "$repo/config/otherskill/otherskill.config.json.tmpl" '
  (.categories | map(.id)) == (($tmpl[0].categories | map(.id)) + ["product/discovery", "techstack", "web"])
  and (.categories[] | select(.id == "product/discovery") | .description) == "Old product discovery"
  and (.categories[] | select(.id == "techstack") | .description) == "Old techstack"
  and (.categories[] | select(.id == "web") | .description) == "Old web"
  and .agent == "codex"
' "$os_home/.config/otherskill/otherskill.config.json" >/dev/null
run_otherskill --only otherskill >"$sandbox/os-cats-rerun.log" 2>&1
grep -q "unchanged $os_home/.config/otherskill/otherskill.config.json" "$sandbox/os-cats-rerun.log"

echo 'PASS: keyless install, keys-only rerun, no-op rerun, upgrade-failure fallback, custom cargo target-dir, category merge and secret-free doctor'
