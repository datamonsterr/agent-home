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
  local tool name mode missing=""
  local -a units=(mem-guard.service cargo-target-prune.timer disk-clean.timer)
  local library=${SKILL_LIBRARY:-$XDG_DATA_HOME/skill-library}
  local os_config=${OPENCODE_CONFIG_DIR:-$XDG_CONFIG_HOME/opencode}
  local codex_config=${CODEX_HOME:-$HOME/.codex}
  local agy_config=$HOME/.gemini/config
  for tool in claude codex agy opencode heavy heavy-gate node pnpm uv gh; do
    check "$tool executable" have "$tool"
  done
  if [ "$PROFILE" = headless ]; then
    check "goat2 executable" have goat2
    check "goat2-host.service active" install_env systemctl --user is-active --quiet goat2-host.service
  else
    if have goat2; then ok "goat2 executable"
    elif [ -x "$HOME/.local/opt/goat2/resources/bin/goat2" ]; then
      ok "bundled goat2 executable (launch GOAT 2 to add it to PATH)"
    else warn "goat2 executable"; fi
    units+=(sccache.service)
  fi
  have jq || { warn "jq unavailable; skipping configuration checks"; return 0; }

  check "agy settings" jq -e 'type == "object"' "$HOME/.gemini/antigravity-cli/settings.json"
  check "agy authenticated Context7 MCP" jq -e '.mcpServers.context7.headers.CONTEXT7_API_KEY | length > 0' "$agy_config/mcp_config.json"
  check "Codex heavy-gate hook" match_all "$codex_config/hooks.json" heavy-gate
  check "Codex authenticated Context7 MCP" match_all "$codex_config/config.toml" '^\[mcp_servers\.context7' 'CONTEXT7_API_KEY'
  check "Claude heavy-gate hook" match_all "$HOME/.claude/settings.json" heavy-gate
  check "Claude authenticated Context7 and OpenRouter MCP" jq -e '.mcpServers |
    (.context7.headers.CONTEXT7_API_KEY | length > 0) and (.openrouter.headers.Authorization | length > 7)' "$HOME/.claude.json"
  check "OpenCode authenticated Context7 MCP" jq -e '.mcp.servers |
    (.context7.headers.CONTEXT7_API_KEY | length > 0)' "$os_config/opencode.json"

  check "skill library index" jq -e '.skills | length > 0' "$library/index.json"
  while IFS= read -r name; do
    [ -f "$HOME/.goat2/skills/$name/SKILL.md" ] || missing+=" $name"
  done < <(jq -r '.core[]' "$AH_ROOT/skills/manifest.json")
  if [ -z "$missing" ]; then ok "GOAT core skills"; else warn "GOAT core skills missing:$missing"; fi

  if have systemctl && install_env systemctl --user show-environment >/dev/null 2>&1; then
    for mode in "${units[@]}"; do
      if install_env systemctl --user is-active --quiet "$mode" && install_env systemctl --user is-enabled --quiet "$mode"; then
        ok "$mode enabled and active"
      else warn "$mode inactive or disabled"; fi
    done
  else warn "systemd user session unavailable"; fi
}
