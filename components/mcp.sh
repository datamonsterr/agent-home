# shellcheck shell=bash
# jq variables and Claude runtime references are intentionally literal.
# shellcheck disable=SC2016
# SO is registered by so install. Remote credentials are applied separately.
mcp_config_writable() {
  if keep_config_directory_symlink "$1" || keep_config_symlink "$1"; then return 1; fi
  if [ -e "$1" ] && [ ! -f "$1" ]; then
    warn "skipping non-regular MCP config at $1"
    return 1
  fi
}

mcp_json_slot_missing() {
  local config=$1 path=$2
  mcp_config_writable "$config" || return 1
  [ -f "$config" ] || return 0
  install_env jq -es --argjson path "$path" '
    def missing($keys):
      if type != "object" then false
      elif (has($keys[0]) | not) then true
      elif ($keys | length) == 1 then false
      else .[$keys[0]] | missing($keys[1:])
      end;
    length == 1 and (.[0] | missing($path))' "$config" >/dev/null 2>&1
}

codex_context7() {
  local dest=${CODEX_HOME:-$HOME/.codex}/config.toml url=$1 tmp=$2 rc=0
  mcp_config_writable "$dest" || return 0
  if [ ! -f "$dest" ]; then
    place_config_file "$AH_ROOT/config/codex/config.toml.tmpl" "$dest" 0600
  fi
  # Parse both versions to preserve existing declarations and reject unsafe appends.
  printf '%s' "$CONTEXT7_API_KEY" | install_env python3 -c '
import json
from pathlib import Path
import sys
import tomllib

config = Path(sys.argv[1]).read_bytes().decode("utf-8")
servers = tomllib.loads(config).get("mcp_servers", {})
if not isinstance(servers, dict) or "context7" in servers:
    sys.exit(3)
url = json.dumps(sys.argv[2])
key = json.dumps(sys.stdin.buffer.read().decode("utf-8"), ensure_ascii=False)
candidate = config + (
    f"\n\n[mcp_servers.context7]\nurl = {url}\n"
    f"\n[mcp_servers.context7.http_headers]\nCONTEXT7_API_KEY = {key}\n"
)
tomllib.loads(candidate)
sys.stdout.buffer.write(candidate.encode("utf-8"))
' "$dest" "$url" >"$tmp" 2>/dev/null || rc=$?
  case "$rc" in
    0) place_config_file "$tmp" "$dest" 0600 ;;
    3) ok "keeping existing Codex MCP configuration" ;;
    *) warn "could not safely add Context7 to Codex; check its TOML and Python 3.11 or newer" ;;
  esac
}

register_claude_mcp() {
  [ -n "${CONTEXT7_API_KEY:-}${OPENROUTER_API_KEY:-}" ] || return 0
  have claude || { warn "claude not installed; skipping MCP registration"; return 0; }
  local existing='' config=${CLAUDE_CONFIG_DIR:-$HOME}/.claude.json
  mcp_config_writable "$config" || return 0
  # Claude stores user-scope entries here. Its CLI inventory also includes
  # project and local entries and can show those in place of user entries.
  if [ -f "$config" ]; then
    existing=$(install_env jq -ser '
      if length == 1 and (.[0] | type == "object") then
        .[0] | if has("mcpServers") then .mcpServers else {} end
        | if type == "object" then
            keys | map(select(. == "context7" or . == "openrouter")) | join("\n")
          else error("invalid MCP inventory") end
      else error("invalid Claude config") end
      ' "$config" 2>/dev/null) || {
        warn "could not read Claude user MCP inventory; skipping registration"
        return 0
      }
  fi
  if [ -n "${CONTEXT7_API_KEY:-}" ]; then
    if grep -Fxq context7 <<<"$existing"; then
      ok "claude mcp context7 present in user scope"
    else
      # Claude expands this reference from its own environment when it connects.
      run_install claude mcp add --scope user --transport http context7 https://mcp.context7.com/mcp --header 'CONTEXT7_API_KEY: ${CONTEXT7_API_KEY}'
    fi
  else warn "CONTEXT7_API_KEY unset; skipping context7 for Claude"; fi
  if [ -n "${OPENROUTER_API_KEY:-}" ]; then
    if grep -Fxq openrouter <<<"$existing"; then
      ok "claude mcp openrouter present in user scope"
    else
      run_install claude mcp add --scope user --transport http openrouter https://mcp.openrouter.ai/mcp --header 'Authorization: Bearer ${OPENROUTER_API_KEY}'
    fi
  else warn "OPENROUTER_API_KEY unset; skipping openrouter MCP"; fi
}

main() (
  local tmp url=https://mcp.context7.com/mcp agy="$HOME/.gemini/config/mcp_config.json"
  local opencode=${OPENCODE_CONFIG_DIR:-$XDG_CONFIG_HOME/opencode}
  local config="$opencode/opencode.json" key="$opencode/oxionai.key"
  if [ "$DRY_RUN" = 1 ]; then
    log 'would reconcile OpenCode 2 MCP configuration and register configured providers'
    return 0
  fi
  tmp=$(mktemp)
  trap 'rm -f "$tmp"' EXIT
  if mcp_config_writable "$config" && [ -f "$config" ] &&
    install_env jq -es 'length == 1 and (.[0].mcp | type == "object" and
      ((has("servers") | not) or (.servers | type == "object")) and
      (to_entries | any(.key != "servers" and (.value | type == "object" and (.type == "local" or .type == "remote")))))' \
      "$config" >/dev/null 2>&1; then
    # The pinned SO installer still writes OpenCode 1's flat MCP table.
    install_env jq 'def legacy: .key != "servers" and (.value | type == "object" and (.type == "local" or .type == "remote"));
      .mcp |= ((with_entries(select(legacy)) |
      with_entries(.value |= (if has("enabled") then .disabled = (.enabled | not) | del(.enabled) else . end))) as $old |
      with_entries(select(legacy | not)) | .servers = ($old + (.servers // {})))' "$config" >"$tmp"
    place_config_file "$tmp" "$config" 0600
  fi
  if [ -n "${CONTEXT7_API_KEY:-}" ]; then
    if mcp_json_slot_missing "$agy" '["mcpServers","context7"]'; then
      printf '%s' "$CONTEXT7_API_KEY" | install_env jq -Rs --arg url "$url" \
        '{mcpServers:{context7:{serverUrl:$url,headers:{CONTEXT7_API_KEY:.}}}}' >"$tmp"
      merge_json "$tmp" "$agy"
    fi
    if mcp_json_slot_missing "$config" '["mcp","servers","context7"]'; then
      printf '%s' "$CONTEXT7_API_KEY" | install_env jq -Rs --arg url "$url" \
        '{mcp:{servers:{context7:{type:"remote",oauth:false,url:$url,headers:{CONTEXT7_API_KEY:.}}}}}' >"$tmp"
      merge_json "$tmp" "$config"
    fi
    codex_context7 "$url" "$tmp"
  else
    warn "CONTEXT7_API_KEY unset; skipping Context7 in all four harnesses"
  fi
  register_claude_mcp
  if [ -n "${OXIONAI_API_KEY:-}" ]; then
    if mcp_config_writable "$config" && mcp_config_writable "$key" &&
      { [ ! -e "$key" ] || [ "$FORCE" = 1 ]; } &&
      install_env jq -es --slurpfile defaults "$AH_ROOT/config/opencode/opencode.json" '
        def binding: .providers.OxionAI | del(.name, .models);
        length == 1 and (.[0] | binding) == ($defaults[0] | binding)
        ' "$config" >/dev/null 2>&1; then
      printf '%s\n' "$OXIONAI_API_KEY" >"$tmp"
      place_config_file "$tmp" "$key" 0600
    fi
  else
    warn "OXIONAI_API_KEY unset; skipping OpenCode OxionAI credentials"
  fi
)
