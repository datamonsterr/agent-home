# shellcheck shell=bash
# tokimi: checkout at the pinned commit; installer wires every detected agent;
# Claude Code reads the plugin from this checkout (directory marketplace).
main() {
  local dir=$AH_SRC_DIR/tokimi rev=${TOKIMI_REF:-} url=${TOKIMI_REPO:-} tmp hook
  if [ -z "$url" ]; then log "TOKIMI_REPO unset; skipping optional tokimi integration"; return 0; fi
  if [[ ! "$rev" =~ ^[0-9a-fA-F]{40}$ ]]; then die "TOKIMI_REF must be a pinned 40-character commit SHA"; fi
  if [ "$DRY_RUN" = 1 ]; then log "would install tokimi from the configured checkout"; return 0; fi
  if ! GIT_TERMINAL_PROMPT=0 git_checkout "$url" "$dir" "$rev" 2>/dev/null; then
    if ! GIT_TERMINAL_PROMPT=0 GIT_CONFIG_COUNT=2 \
      GIT_CONFIG_KEY_0=credential.https://github.com.helper GIT_CONFIG_VALUE_0='' \
      GIT_CONFIG_KEY_1=credential.https://github.com.helper GIT_CONFIG_VALUE_1='!gh auth git-credential' \
      git_checkout "$url" "$dir" "$rev" 2>/dev/null; then
      warn "tokimi checkout unavailable; sign in with gh or set GH_TOKEN with repo access, then rerun"
      return 0
    fi
  fi
  write_secret_env "$XDG_CONFIG_HOME/tokimi/cloudflare.env" CLOUDFLARE_ACCOUNT_ID CLOUDFLARE_API_TOKEN
  if ! integration_current tokimi "$rev" || [ ! -f "$XDG_CONFIG_HOME/opencode/plugins/tokimi/index.js" ]; then
    run node "$dir/bin/install.js" --only claude --only codex --only opencode --plugin-source "$dir"
    record_integration tokimi "$rev"
  fi
  for tmp in "$AH_ROOT"/config/opencode/plugins/tokimi/*; do
    place_file "$tmp" "$XDG_CONFIG_HOME/opencode/plugins/tokimi/${tmp##*/}"
  done
  # Upstream agy installer is workspace-scoped. Use the same runner globally.
  hook=$(printf 'node %q' "$dir/hooks/tokimi-run.js")
  tmp=$(mktemp)
  jq -n --arg hook "$hook" '{tokimi:{PreToolUse:[{matcher:"run_command",hooks:[{type:"command",command:$hook,timeout:10}]}]}}' >"$tmp"
  merge_json "$tmp" "$HOME/.gemini/config/hooks.json"
  rm -f "$tmp"
  place_file "$dir/.agents/rules/tokimi.md" "$HOME/.gemini/config/rules/tokimi.md"
}
