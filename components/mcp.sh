# shellcheck shell=bash
# MCP servers for Claude Code (user scope). `so` is registered by `so install`;
# Codex/OpenCode/agy get context7 from their config templates.
main() {
  have claude || { warn "claude not installed; skipping MCP registration"; return 0; }
  local existing=''
  [ "$DRY_RUN" = 1 ] || existing=$(claude mcp list 2>/dev/null || true)
  if [ -n "${CONTEXT7_API_KEY:-}" ]; then
    if grep -q '^context7' <<<"$existing"; then
      ok "claude mcp context7 present"
    else
      # Claude expands this reference from its own environment when it connects.
      # shellcheck disable=SC2016
      run claude mcp add --scope user --transport http context7 https://mcp.context7.com/mcp --header 'CONTEXT7_API_KEY: ${CONTEXT7_API_KEY}'
    fi
  else warn "CONTEXT7_API_KEY unset; skipping context7 for Claude"; fi
  if [ -n "${OPENROUTER_API_KEY:-}" ]; then
    if grep -q '^openrouter' <<<"$existing"; then
      ok "claude mcp openrouter present"
    else
      # shellcheck disable=SC2016
      run claude mcp add --scope user --transport http openrouter https://mcp.openrouter.ai/mcp --header 'Authorization: Bearer ${OPENROUTER_API_KEY}'
    fi
  else warn "OPENROUTER_API_KEY unset; skipping openrouter MCP"; fi
}
