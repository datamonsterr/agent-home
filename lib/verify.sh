# shellcheck shell=bash

check() {
  local label=$1; shift
  if "$@" >/dev/null 2>&1; then ok "$label"; else warn "$label"; fi
}

match_all() {
  local file=$1 pattern; shift
  for pattern; do grep -Eq "$pattern" "$file" || return 1; done
}

verify() {
  local tool home bank native missing name bot entry routes="" installed stats mode
  local os_config=${OPENCODE_CONFIG_DIR:-$XDG_CONFIG_HOME/opencode}
  local codex_config=${CODEX_HOME:-$HOME/.codex}
  local agy_config=$HOME/.gemini/config
  local bank_dir=${OTHERSKILL_BANK_PATH:-$XDG_DATA_HOME/otherskill/bank}
  for tool in claude codex agy opencode orca-ide so tkm tkmd tkm-hook otherskill; do
    check "$tool executable" have "$tool"
  done
  have jq || { warn "jq unavailable; skipping configuration checks"; return 0; }

  check "agy settings" jq -e 'type == "object"' "$HOME/.gemini/antigravity-cli/settings.json"
  check "agy OtherSkill, tokenimum and tokimi hooks" match_all "$agy_config/hooks.json" otherskill tkm-hook tokimi
  check "agy SO and authenticated Context7 MCP" jq -e '.mcpServers | (.so != null) and (.context7.headers.CONTEXT7_API_KEY | length > 0)' "$agy_config/mcp_config.json"
  check "Codex OtherSkill and tokenimum hooks" match_all "$codex_config/hooks.json" otherskill tkm-hook
  check "Codex tokimi rules" match_all "$codex_config/AGENTS.md" tokimi-begin
  check "Codex SO and authenticated Context7 MCP" match_all "$codex_config/config.toml" '^\[mcp_servers\.so\]' '^\[mcp_servers\.context7' 'CONTEXT7_API_KEY'
  check "Claude OtherSkill, tokenimum and tokimi settings" match_all "$HOME/.claude/settings.json" otherskill tkm-hook tokimi
  check "Claude SO, authenticated Context7 and OpenRouter MCP" jq -e '.mcpServers |
    (.so != null) and (.context7.headers.CONTEXT7_API_KEY | length > 0) and (.openrouter.headers.Authorization | length > 7)' "$HOME/.claude.json"
  check "OpenCode 2 OtherSkill and tokenimum adapter" match_all "$os_config/plugins/agent-home/index.js" otherskill tkm-hook
  check "OpenCode 2 tokimi adapter" match_all "$os_config/plugins/tokimi/setup.cjs" 'execute.after'
  check "OpenCode configuration and SO/authenticated Context7 MCP" jq -e '.mcp.servers |
    (.so != null) and (.context7.headers.CONTEXT7_API_KEY | length > 0)' "$os_config/opencode.json"

  home=$HOME/.agents/skills
  local core='orca-cli orchestration use-so-mcp so-cli so-config so-orca use-otherskill tokenimum orca-artifacts'
  local allowed_extra='orca-computer-use' # provided by the Orca plugin
  for native in "$home" "$HOME/.gemini/skills" "$HOME/.claude/skills"; do
    missing=''
    for name in $core; do [ -f "$native/$name/SKILL.md" ] || missing+=" $name"; done
    if [ -z "$missing" ]; then ok "${native#"$HOME/"} core skills"; else warn "${native#"$HOME/"} missing:$missing"; fi
  done
  for native in "$home"/*/SKILL.md; do
    [ -f "$native" ] || continue
    name=${native%/SKILL.md}; name=${name##*/}
    [[ " $core $allowed_extra " == *" $name "* ]] || warn "extra shared native skill $name"
  done

  if bank=$(install_env timeout 5 otherskill list --scope global --home "$HOME" 2>/dev/null); then
    stats=$(jq -r --slurpfile m "$AH_ROOT/skills/manifest.json" '
      . as $bank | [$m[0].skills[] | select(.categories | length > 0) | . as $s
      | [$bank[] | select(.name == $s.name) | .category] as $present
      | select(($present | unique) != ($s.categories | unique)) | $s.name] | join(", ")
    ' <<<"$bank" 2>/dev/null) || stats="unreadable bank"
    if [ -z "$stats" ]; then ok "OtherSkill bank categories match manifest"; else warn "OtherSkill bank category drift: $stats"; fi
    for tool in claude codex antigravity opencode; do
      if install_env timeout 3 otherskill find --scope global --home "$HOME" --agent "$tool" --prompt '' --json 2>/dev/null |
        jq -e 'type == "object"' >/dev/null; then routes+=" $tool"; fi
    done
    [ -z "$routes" ] || ok "OtherSkill find adapters respond:$routes"
    [ "$routes" = ' claude codex antigravity opencode' ] || warn "one or more OtherSkill find adapters did not respond"
  else warn "OtherSkill bank unavailable"; fi
  check "OtherSkill provider credentials configured" test -s "$HOME/.config/otherskill/credentials.json"

  installed=0
  for bot in "$AH_ROOT"/config/orca/bots/*; do
    entry=$HOME/.orca/bots/${bot##*/}
    if [ ! -d "$entry" ]; then warn "Orca bot ${bot##*/} needs creation"; continue; fi
    missing=0
    while IFS= read -r name || [ -n "$name" ]; do
      [[ "$name" =~ ^[a-z0-9][a-z0-9-]*$ ]] || continue
      [ -f "$entry/skills/$name/SKILL.md" ] || missing=$((missing + 1))
    done <"$bot/skills.txt"
    if [ "$missing" = 0 ] && [ -f "$entry/SOUL.md" ] && cmp -s "$bot/skills.txt" "$entry/skills.txt"; then
      installed=$((installed + 1))
    else warn "Orca bot ${bot##*/} needs SOUL/skills restore ($missing skills missing)"; fi
  done
  ok "$installed Orca bot profiles verified"
  local automations expected
  if ! expected=$(jq -c '[.automations[].name]' "${ORCA_AUTOMATIONS_FILE:-$AH_ROOT/config/orca/automations.json}"); then
    warn "Orca automation config unavailable"
  elif [ "$expected" = '[]' ]; then ok "no Orca automations configured"
  elif automations=$(install_env timeout 5 orca-ide --environment local automations list --json 2>/dev/null); then
    # shellcheck disable=SC2016
    check "Orca automations restored" jq -e --argjson expected "$expected" '
      [.result.automations[]?.name] as $names | ($expected - $names | length == 0)' <<<"$automations"
  else warn "Orca runtime unavailable; automation state unknown"; fi
  if have systemctl && install_env systemctl --user show-environment >/dev/null 2>&1; then
    for mode in so.service tkmd.service mem-guard.service cargo-target-prune.timer disk-clean.timer; do
      if install_env systemctl --user is-active --quiet "$mode" && install_env systemctl --user is-enabled --quiet "$mode"; then
        ok "$mode enabled and active"
      else warn "$mode inactive or disabled"; fi
    done
  else warn "systemd user session unavailable"; fi
  check "SO supervisor healthy" install_env bash -c 'timeout 4 so status | grep -q "^supervisor: running"'
  check "tokenimum daemon healthy" install_env bash -c 'timeout 4 tkm status | grep -q "^Daemon: running"'
  # Check real bank layout without logging its path or its credential files.
  check "OtherSkill bank directory exists" test -d "$bank_dir"
}
