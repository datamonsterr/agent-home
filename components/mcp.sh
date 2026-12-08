# shellcheck shell=bash
# SO is registered by so install. Remote credentials are applied separately.
codex_context7() {
  local dest=${CODEX_HOME:-$HOME/.codex}/config.toml url=$1 tmp header
  if keep_config_directory_symlink "$dest" || keep_config_symlink "$dest"; then return 0; fi
  tmp=$(mktemp)
  header=$(CONTEXT7_API_KEY="$CONTEXT7_API_KEY" jq -n 'env.CONTEXT7_API_KEY')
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
    place_config_file "$tmp" "$dest" 0600
  else
    warn "Codex Context7 has manually configured inline headers; review its CONTEXT7_API_KEY header"
  fi
  rm -f "$tmp"
}

register_claude_mcp() {
  [ -n "${CONTEXT7_API_KEY:-}${OPENROUTER_API_KEY:-}" ] || return 0
  have claude || { warn "claude not installed; skipping MCP registration"; return 0; }
  local existing='' config=${CLAUDE_CONFIG_DIR:-$HOME}/.claude.json
  if keep_config_directory_symlink "$config" || keep_config_symlink "$config"; then return 0; fi
  [ "$DRY_RUN" = 1 ] || existing=$(install_env claude mcp list 2>/dev/null || true)
  if [ -n "${CONTEXT7_API_KEY:-}" ]; then
    if grep -q '^context7' <<<"$existing"; then
      ok "claude mcp context7 present"
    else
      # Claude expands this reference from its own environment when it connects.
      # shellcheck disable=SC2016
      run_install claude mcp add --scope user --transport http context7 https://mcp.context7.com/mcp --header 'CONTEXT7_API_KEY: ${CONTEXT7_API_KEY}'
    fi
  else warn "CONTEXT7_API_KEY unset; skipping context7 for Claude"; fi
  if [ -n "${OPENROUTER_API_KEY:-}" ]; then
    if grep -q '^openrouter' <<<"$existing"; then
      ok "claude mcp openrouter present"
    else
      # shellcheck disable=SC2016
      run_install claude mcp add --scope user --transport http openrouter https://mcp.openrouter.ai/mcp --header 'Authorization: Bearer ${OPENROUTER_API_KEY}'
    fi
  else warn "OPENROUTER_API_KEY unset; skipping openrouter MCP"; fi
}

main() {
  local tmp url=https://mcp.context7.com/mcp
  local opencode=${OPENCODE_CONFIG_DIR:-$XDG_CONFIG_HOME/opencode}
  if [ "$DRY_RUN" = 1 ]; then
    log 'would reconcile OpenCode 2 MCP configuration and register configured providers'
    return 0
  fi
  tmp=$(mktemp)
  if ! keep_config_directory_symlink "$opencode/opencode.json" && ! keep_config_symlink "$opencode/opencode.json" &&
    [ -f "$opencode/opencode.json" ] && jq -e '.mcp | to_entries |
      any(.key != "servers" and (.value | type == "object" and (.type == "local" or .type == "remote")))' \
      "$opencode/opencode.json" >/dev/null 2>&1; then
    # The pinned SO installer still writes OpenCode 1's flat MCP table.
    jq 'def legacy: .key != "servers" and (.value | type == "object" and (.type == "local" or .type == "remote"));
      .mcp |= ((with_entries(select(legacy)) |
      with_entries(.value |= (if has("enabled") then .disabled = (.enabled | not) | del(.enabled) else . end))) as $old |
      with_entries(select(legacy | not)) | .servers = ($old * (.servers // {})))' "$opencode/opencode.json" >"$tmp"
    place_config_file "$tmp" "$opencode/opencode.json" 0600
  fi
  if [ -n "${CONTEXT7_API_KEY:-}" ]; then
    CONTEXT7_API_KEY="$CONTEXT7_API_KEY" jq -n --arg url "$url" '{mcpServers:{context7:{serverUrl:$url,headers:{CONTEXT7_API_KEY:env.CONTEXT7_API_KEY}}}}' >"$tmp"
    merge_json "$tmp" "$HOME/.gemini/config/mcp_config.json" '' 1
    CONTEXT7_API_KEY="$CONTEXT7_API_KEY" jq -n --arg url "$url" '{mcp:{servers:{context7:{type:"remote",oauth:false,url:$url,headers:{CONTEXT7_API_KEY:env.CONTEXT7_API_KEY}}}}}' >"$tmp"
    merge_json "$tmp" "$opencode/opencode.json" '' 1
    local codex_config=${CODEX_HOME:-$HOME/.codex}/config.toml
    if ! keep_config_directory_symlink "$codex_config" && ! keep_config_symlink "$codex_config"; then
      if [ ! -f "$codex_config" ]; then
        place_config_file "$AH_ROOT/config/codex/config.toml.tmpl" "$codex_config" 0600
      fi
      codex_context7 "$url"
    fi
  else
    warn "CONTEXT7_API_KEY unset; skipping Context7 in all four harnesses"
  fi
  register_claude_mcp
  if [ -n "${OXIONAI_API_KEY:-}" ]; then
    printf '%s\n' "$OXIONAI_API_KEY" >"$tmp"
    place_config_file "$tmp" "$opencode/oxionai.key" 0600
  else
    warn "OXIONAI_API_KEY unset; skipping OpenCode OxionAI credentials"
  fi
  rm -f "$tmp"
}
