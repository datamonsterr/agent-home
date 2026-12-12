# shellcheck shell=bash
# Agent configs: Claude Code, Codex, OpenCode, agy. Tool-written sections
# (Orca/tokenimum/OtherSkill hooks, SO/tokimi blocks) are left to those tools.
main() {
  local c=$AH_ROOT/config
  # Claude Code
  configure_claude_settings "$c/claude"
  place_once "$c/claude/keybindings.json" "$HOME/.claude/keybindings.json"
  merge_markdown "$c/claude/CLAUDE.md" "$HOME/.claude/CLAUDE.md"
  # Codex
  place_once "$c/codex/config.toml.tmpl" "${CODEX_HOME:-$HOME/.codex}/config.toml" 0600
  local opencode=${OPENCODE_CONFIG_DIR:-$XDG_CONFIG_HOME/opencode}
  merge_json "$c/opencode/opencode.json" "$opencode/opencode.json" permissions
  merge_json "$c/opencode/cli.json" "$opencode/cli.json"
  local f
  for f in "$c"/opencode/agents/*.md "$c"/opencode/commands/*.md; do
    place_once "$f" "$opencode/$(basename "$(dirname "$f")")/$(basename "$f")"
  done
  for f in "$c"/opencode/plugins/agent-home/*; do
    place_config_file "$f" "$opencode/plugins/agent-home/${f##*/}"
  done
  # Antigravity CLI (agy)
  merge_json "$c/agy/settings.json.tmpl" "$HOME/.gemini/antigravity-cli/settings.json"
  merge_markdown "$c/agy/GEMINI.md" "$HOME/.gemini/GEMINI.md"
}

configure_claude_settings() (
  local src=$1 settings=$HOME/.claude/settings.json hook=$HOME/.claude/hooks/mem-admission.sh command='' tmp
  local clean_hook=$HOME/.claude/hooks/disk-clean-trigger.sh clean_command=''
  place_config_file "$src/hooks/mem-admission.sh" "$hook" 0755
  place_config_file "$src/hooks/disk-clean-trigger.sh" "$clean_hook" 0755
  if [ "$DRY_RUN" = 1 ]; then merge_json "$src/settings.json.tmpl" "$settings"; return; fi
  if keep_config_directory_symlink "$settings" || keep_config_symlink "$settings"; then return 0; fi
  if ! keep_config_directory_symlink "$hook" && ! keep_config_symlink "$hook" &&
    [ -f "$hook" ] && [ -x "$hook" ] && cmp -s "$src/hooks/mem-admission.sh" "$hook"; then
    printf -v command '%q' "$hook"
  fi
  if [ -x "$clean_hook" ] && cmp -s "$src/hooks/disk-clean-trigger.sh" "$clean_hook"; then
    printf -v clean_command '%q' "$clean_hook"
  fi
  tmp=$(mktemp)
  trap 'rm -f -- "$tmp"' EXIT
  # shellcheck disable=SC2016
  render "$src/settings.json.tmpl" | install_env jq --arg command "$command" --arg clean "$clean_command" '
    (if $command == "" then . else
      .hooks.PreToolUse += [{matcher:"Bash",hooks:[{type:"command",command:$command,timeout:5}]}]
    end)
    | (if $clean == "" then . else
      .hooks.SessionEnd += [{hooks:[{type:"command",command:$clean,timeout:5}]}]
    end)' >"$tmp"
  merge_json "$tmp" "$settings"
)

# With --force, replace the instructions above the first tool-managed block.
merge_markdown() {
  local src=$1 dest=$2 tmp
  if keep_config_directory_symlink "$dest" || keep_config_symlink "$dest"; then return 0; fi
  if [ "$FORCE" != 1 ]; then place_once "$src" "$dest"; return; fi
  if [ "$DRY_RUN" = 1 ]; then printf '  [dry-run] write %s (keeping tool-managed blocks)\n' "$dest"; return 0; fi
  tmp=$(mktemp)
  cat "$src" >"$tmp"
  if [ -f "$dest" ]; then
    awk 'f || /<!-- (so:begin|tokimi-begin) -->/ {f=1; print}' "$dest" | { read -r first && { echo; echo "$first"; cat; }; } >>"$tmp" || true
  fi
  if [ -f "$dest" ] && cmp -s "$tmp" "$dest"; then rm -f "$tmp"; ok "unchanged $dest"; return 0; fi
  mkdir -p "$(dirname "$dest")"
  backup "$dest"
  run_install install -m 0644 "$tmp" "$dest"; rm -f "$tmp"
  ok "wrote $dest"
}
