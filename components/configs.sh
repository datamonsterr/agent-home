# shellcheck shell=bash
# Agent configs: Claude Code, Codex, OpenCode, agy. Tool-written sections
# (Orca/tokenimum/OtherSkill hooks, SO/tokimi blocks) are left to those tools.
main() {
  local c=$AH_ROOT/config
  # Claude Code
  merge_json "$c/claude/settings.json.tmpl" "$HOME/.claude/settings.json"
  place_config_file "$c/claude/hooks/mem-admission.sh" "$HOME/.claude/hooks/mem-admission.sh" 0755
  place_config_file "$c/claude/keybindings.json" "$HOME/.claude/keybindings.json"
  merge_markdown "$c/claude/CLAUDE.md" "$HOME/.claude/CLAUDE.md"
  # Codex
  place_once "$c/codex/config.toml.tmpl" "$HOME/.codex/config.toml"
  # OpenCode (provider keys use OpenCode's own {env:VAR} syntax, resolved at runtime)
  merge_json "$c/opencode/opencode.json" "$XDG_CONFIG_HOME/opencode/opencode.json" permission
  merge_json "$c/opencode/cli.json" "$XDG_CONFIG_HOME/opencode/cli.json"
  local f
  for f in "$c"/opencode/agents/*.md "$c"/opencode/commands/*.md; do
    place_config_file "$f" "$XDG_CONFIG_HOME/opencode/$(basename "$(dirname "$f")")/$(basename "$f")"
  done
  # Antigravity CLI (agy)
  merge_json "$c/agy/settings.json.tmpl" "$HOME/.gemini/antigravity-cli/settings.json"
  merge_json "$c/agy/mcp_config.json.tmpl" "$HOME/.gemini/config/mcp_config.json"
  merge_markdown "$c/agy/GEMINI.md" "$HOME/.gemini/GEMINI.md"
}

place_config_file() {
  keep_config_symlink "$2" || place_file "$@"
}

# merge_markdown SRC DEST: own the part of DEST above the first tool-managed
# block (<!-- so:begin -->, <!-- tokimi-begin -->); keep those blocks as they are.
merge_markdown() {
  local src=$1 dest=$2 tmp
  if keep_config_symlink "$dest"; then return 0; fi
  tmp=$(mktemp)
  cat "$src" >"$tmp"
  if [ -f "$dest" ]; then
    awk 'f || /<!-- (so:begin|tokimi-begin) -->/ {f=1; print}' "$dest" | { read -r first && { echo; echo "$first"; cat; }; } >>"$tmp" || true
  fi
  if [ -f "$dest" ] && cmp -s "$tmp" "$dest"; then rm -f "$tmp"; ok "unchanged $dest"; return 0; fi
  if [ "$DRY_RUN" = 1 ]; then printf '  [dry-run] write %s (keeping tool-managed blocks)\n' "$dest"; rm -f "$tmp"; return 0; fi
  mkdir -p "$(dirname "$dest")"
  backup "$dest"
  install -m 0644 "$tmp" "$dest"; rm -f "$tmp"
  ok "wrote $dest"
}
