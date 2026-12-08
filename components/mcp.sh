# shellcheck shell=bash
# SO is registered by so install. Remote credentials are applied separately.
codex_context7() {
  local dest=${CODEX_HOME:-$HOME/.codex}/config.toml url=$1 tmp header
  tmp=$(mktemp)
  header=$(jq -n 'env.CONTEXT7_API_KEY')
  # Keep Codex's state and any manually configured server headers.
  awk -v url="$url" '
    /^\[mcp_servers\.context7\][[:space:]]*(#.*)?$/ { found=1; parent=1 }
    /^\[mcp_servers\.context7\.http_headers\][[:space:]]*(#.*)?$/ { headers=1 }
    parent && /^http_headers[[:space:]]*=/ { inline=1 }
    /^\[/ && $0 !~ /^\[mcp_servers\.context7\][[:space:]]*(#.*)?$/ { parent=0 }
    { print }
    END {
      if (!found && !headers) { print ""; print "[mcp_servers.context7]"; print "url = \"" url "\"" }
      if (!headers && !inline) { print ""; print "[mcp_servers.context7.http_headers]" }
    }' "$dest" >"$tmp"
  if grep -Eq '^\[mcp_servers\.context7\.http_headers\]' "$tmp"; then
    cp "$tmp" "$tmp.input"
    AH_CONTEXT7_HEADER=$header awk '
      /^\[/ { in_headers=0 }
      /^\[mcp_servers\.context7\.http_headers\]/ {
        print; print "CONTEXT7_API_KEY = " ENVIRON["AH_CONTEXT7_HEADER"]; in_headers=1; next
      }
      in_headers && /^[[:space:]]*"?CONTEXT7_API_KEY"?[[:space:]]*=/ { next }
      { print }
    ' "$tmp.input" >"$tmp"
    rm -f "$tmp.input"
    place_file "$tmp" "$dest" 0600
  else
    warn "Codex Context7 has manually configured inline headers; review its CONTEXT7_API_KEY header"
  fi
  rm -f "$tmp"
}

main() {
  local tmp url=https://mcp.context7.com/mcp
  local claude_config=$HOME/.claude.json opencode=$XDG_CONFIG_HOME/opencode
  tmp=$(mktemp)
  if [ -f "$opencode/opencode.json" ] && jq -e '.mcp | to_entries |
      any(.key != "servers" and (.value | type == "object" and (.type == "local" or .type == "remote")))' \
      "$opencode/opencode.json" >/dev/null 2>&1; then
    # The pinned SO installer still writes OpenCode 1's flat MCP table.
    jq 'def legacy: .key != "servers" and (.value | type == "object" and (.type == "local" or .type == "remote"));
      .mcp |= ((with_entries(select(legacy)) |
      with_entries(.value |= (if has("enabled") then .disabled = (.enabled | not) | del(.enabled) else . end))) as $old |
      with_entries(select(legacy | not)) | .servers = ($old * (.servers // {})))' "$opencode/opencode.json" >"$tmp"
    place_file "$tmp" "$opencode/opencode.json" 0600
  fi
  if [ -n "${CONTEXT7_API_KEY:-}" ]; then
    jq -n --arg url "$url" '{mcpServers:{context7:{type:"http",url:$url,headers:{CONTEXT7_API_KEY:env.CONTEXT7_API_KEY}}}}' >"$tmp"
    merge_json "$tmp" "$claude_config"
    jq -n --arg url "$url" '{mcpServers:{context7:{serverUrl:$url,headers:{CONTEXT7_API_KEY:env.CONTEXT7_API_KEY}}}}' >"$tmp"
    merge_json "$tmp" "$HOME/.gemini/config/mcp_config.json"
    jq -n --arg url "$url" '{mcp:{servers:{context7:{type:"remote",oauth:false,url:$url,headers:{CONTEXT7_API_KEY:env.CONTEXT7_API_KEY}}}}}' >"$tmp"
    merge_json "$tmp" "$opencode/opencode.json"
    if [ "$DRY_RUN" = 1 ] && [ ! -f "${CODEX_HOME:-$HOME/.codex}/config.toml" ]; then
      log "would add Context7 to Codex config.toml"
    else
      local codex_config=${CODEX_HOME:-$HOME/.codex}/config.toml
      if [ ! -f "$codex_config" ]; then
        place_file "$AH_ROOT/config/codex/config.toml.tmpl" "$codex_config" 0600
      fi
      codex_context7 "$url"
    fi
  else
    warn "CONTEXT7_API_KEY unset; skipping Context7 in all four harnesses"
  fi
  if [ -n "${OPENROUTER_API_KEY:-}" ]; then
    jq -n '{mcpServers:{openrouter:{type:"http",url:"https://mcp.openrouter.ai/mcp",headers:{Authorization:("Bearer " + env.OPENROUTER_API_KEY)}}}}' >"$tmp"
    merge_json "$tmp" "$claude_config"
  else
    warn "OPENROUTER_API_KEY unset; skipping Claude OpenRouter MCP"
  fi
  if [ -n "${OXIONAI_API_KEY:-}" ]; then
    printf '%s\n' "$OXIONAI_API_KEY" >"$tmp"
    place_file "$tmp" "$opencode/oxionai.key" 0600
  else
    warn "OXIONAI_API_KEY unset; skipping OpenCode OxionAI credentials"
  fi
  rm -f "$tmp"
}
