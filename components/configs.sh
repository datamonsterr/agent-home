# shellcheck shell=bash
# Agent configs: Claude Code, Codex, OpenCode, agy.
main() {
  local c=$AH_ROOT/config
  # heavy-gate is registered as a hook below, so it must exist before the settings merge.
  place_file "$AH_ROOT/bin/heavy" "$AH_BIN_DIR/heavy" 0755
  place_file "$AH_ROOT/bin/heavy-gate" "$AH_BIN_DIR/heavy-gate" 0755
  # Claude Code
  configure_claude_settings "$c/claude"
  # Codex
  place_once "$c/codex/config.toml.tmpl" "${CODEX_HOME:-$HOME/.codex}/config.toml" 0600
  configure_codex_hooks "${CODEX_HOME:-$HOME/.codex}/hooks.json"
  local opencode=${OPENCODE_CONFIG_DIR:-$XDG_CONFIG_HOME/opencode}
  merge_json "$c/opencode/opencode.json" "$opencode/opencode.json" permissions
  merge_json "$c/opencode/cli.json" "$opencode/cli.json"
  local f
  for f in "$c"/opencode/agents/*.md "$c"/opencode/commands/*.md; do
    place_once "$f" "$opencode/$(basename "$(dirname "$f")")/$(basename "$f")"
  done
  # Antigravity CLI (agy)
  merge_json "$c/agy/settings.json.tmpl" "$HOME/.gemini/antigravity-cli/settings.json"
  # One instruction file for every harness
  link_instructions "$HOME/.claude/CLAUDE.md"
  link_instructions "${CODEX_HOME:-$HOME/.codex}/AGENTS.md"
  link_instructions "$opencode/AGENTS.md"
  link_instructions "$HOME/.gemini/GEMINI.md"
}

# Link DEST to config/AGENTS.md. A file with your own text stays unless --force.
link_instructions() {
  local src=$AH_ROOT/config/AGENTS.md dest=$1
  if [ "$(readlink -- "$dest")" = "$src" ]; then ok "unchanged $dest"; return 0; fi
  if keep_config_directory_symlink "$dest" || keep_config_symlink "$dest"; then return 0; fi
  if [ "$FORCE" != 1 ] && [ -f "$dest" ] && grep -q '[^[:space:]]' "$dest"; then
    warn "keeping your own $dest; move it away and rerun to use $src"
    return 0
  fi
  if [ "$DRY_RUN" = 1 ]; then printf '  [dry-run] link %s -> %s\n' "$dest" "$src"; return 0; fi
  mkdir -p "$(dirname "$dest")"
  backup "$dest"
  ln -s -- "$src" "$dest"
  ok "linked $dest"
}

configure_claude_settings() (
  local src=$1 settings=$HOME/.claude/settings.json hook=$HOME/.claude/hooks/mem-admission.sh command='' tmp
  local clean_hook=$HOME/.claude/hooks/disk-clean-trigger.sh clean_command='' gate_command=''
  printf -v gate_command '%q' "$AH_BIN_DIR/heavy-gate"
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
  render "$src/settings.json.tmpl" | install_env jq --arg command "$command" --arg clean "$clean_command" --arg gate "$gate_command" '
    (if $command == "" then . else
      .hooks.PreToolUse += [{matcher:"Bash",hooks:[{type:"command",command:$command,timeout:5}]}]
    end)
    | .hooks.PreToolUse += [{matcher:"Bash",hooks:[{type:"command",command:$gate,timeout:5}]}]
    | (if $clean == "" then . else
      .hooks.SessionEnd += [{hooks:[{type:"command",command:$clean,timeout:5}]}]
    end)' >"$tmp"
  merge_json "$tmp" "$settings"
)

# Codex PreToolUse hook that sends unwrapped heavy commands back to `heavy`. Other tools' hooks
# in hooks.json are kept by merge_json. Codex asks you to trust new hooks (/hooks).
configure_codex_hooks() (
  local dest=$1 command tmp
  if [ "$DRY_RUN" = 1 ]; then printf '  [dry-run] merge heavy-gate hook into %s\n' "$dest"; return 0; fi
  printf -v command '%q' "$AH_BIN_DIR/heavy-gate"
  tmp=$(mktemp)
  trap 'rm -f -- "$tmp"' EXIT
  jq -n --arg command "$command" '{hooks:{PreToolUse:[{matcher:"Bash",hooks:[{type:"command",command:$command,timeout:5,statusMessage:"Checking for heavy commands"}]}]}}' >"$tmp"
  merge_json "$tmp" "$dest"
)
