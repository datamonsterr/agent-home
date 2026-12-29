# shellcheck shell=bash

check() {
  local label=$1; shift
  if "$@" >/dev/null 2>&1; then ok "$label"; else warn "$label"; fi
}

match_all() {
  local file=$1 pattern; shift
  for pattern; do grep -Eq "$pattern" "$file" || return 1; done
}

goat_context7_enabled() {
  [ -n "$1" ] && install_env "$1" mcp list --json |
    jq -e '.status == "ok" and any(.servers[]; .name == "context7" and .enabled == true)'
}

verify() {
  local tool name mode goat_cli missing=""
  local -a units=(mem-guard.service cargo-target-prune.timer disk-clean.timer)
  local library=${SKILL_LIBRARY:-$XDG_DATA_HOME/skill-library}
  local codex_config=${CODEX_HOME:-$HOME/.codex}
  for tool in claude codex agy opencode heavy heavy-gate node pnpm uv gh; do
    check "$tool executable" have "$tool"
  done
  goat_cli=$(goat2_path) || goat_cli=''
  check "goat2 executable" test -n "$goat_cli"
  if [ "$PROFILE" = headless ]; then
    check "goat2-host.service active" install_env systemctl --user is-active --quiet goat2-host.service
  else
    units+=(sccache.service)
  fi
  have jq || { warn "jq unavailable; skipping configuration checks"; return 0; }

  check "agy settings" jq -e 'type == "object"' "$HOME/.gemini/antigravity-cli/settings.json"
  check "Codex heavy-gate hook" match_all "$codex_config/hooks.json" heavy-gate
  check "Claude heavy-gate hook" match_all "$HOME/.claude/settings.json" heavy-gate
  check "GOAT Context7 MCP enabled" goat_context7_enabled "$goat_cli"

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
