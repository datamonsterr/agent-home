# shellcheck shell=bash
# Tokimi updates detected harnesses and installs Copilot's hook on first use.
tokimi_paths_writable() {
  local path
  for path; do
    if keep_config_directory_symlink "$path" || keep_config_symlink "$path"; then return 1; fi
  done
}

tokimi_trees_writable() {
  [ "$FORCE" != 1 ] || return 0
  local dir link
  for dir; do
    tokimi_paths_writable "$dir" || return 1
    [ -d "$dir" ] || continue
    link=$(find "$dir" -type l -print -quit) || { warn "cannot inspect Tokimi destination $dir"; return 1; }
    if [ -n "$link" ]; then keep_config_symlink "$link"; return 1; fi
  done
}

tokimi_skills_writable() {
  local source=$1 dest=$2 skill path
  tokimi_paths_writable "$dest" || return 1
  for skill in "$source"/skills/*/SKILL.md; do
    [ -f "$skill" ] || continue
    path=${skill%/SKILL.md}
    tokimi_trees_writable "$dest/${path##*/}" || return 1
  done
}

# Match the pinned installer's destinations. Check only owned trees recursively.
tokimi_target_writable() {
  local home=${TOKIMI_HOME:-$HOME} root
  case "$1" in
    claude)
      root=${CLAUDE_CONFIG_DIR:-$HOME/.claude}
      tokimi_paths_writable "$HOME/.claude.json" "$root/.claude.json" "$root/settings.json" "$root/settings.json.bak" \
        "$root/plugins/installed_plugins.json" "$root/plugins/known_marketplaces.json" &&
        tokimi_trees_writable "$root/tokimi-hooks" "$root/plugins/cache/tokimi" "$root/plugins/marketplaces/tokimi" ;;
    codex) tokimi_paths_writable "$home/.codex/AGENTS.md" ;;
    copilot-cli)
      root=${COPILOT_HOME:-$home/.copilot}
      tokimi_paths_writable "$root/copilot-instructions.md" "$root/hooks/tokimi.json" &&
        tokimi_trees_writable "$root/tokimi-hooks" ;;
    gemini)
      root=$HOME/.gemini
      tokimi_paths_writable "$root/settings.json" "$root/extensions/extension-enablement.json" &&
        tokimi_trees_writable "$root/extensions/tokimi" ;;
    pi)
      root=${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}
      tokimi_paths_writable "$root/settings.json" "$root/git/.gitignore" &&
        tokimi_trees_writable "$root/git/github.com/datamonsterr/tokimi" ;;
    opencode)
      root=${OPENCODE_CONFIG_DIR:-$XDG_CONFIG_HOME/opencode}
      tokimi_paths_writable "$root/AGENTS.md" "$root/plugins/tokimi.js" &&
        tokimi_trees_writable "$root/plugins/tokimi" "$root/plugins/tokimi-hooks" &&
        tokimi_skills_writable "$2" "$root/skills" ;;
    hermes) tokimi_skills_writable "$2" "$home/.hermes/skills" ;;
    antigravity)
      tokimi_paths_writable "$PWD/.agents/rules/tokimi.md" "$PWD/.agents/hooks.json" &&
        tokimi_trees_writable "$PWD/.agents/tokimi-hooks" ;;
    cursor) tokimi_paths_writable "$PWD/.cursor/rules/tokimi.mdc" ;;
    windsurf) tokimi_paths_writable "$PWD/.windsurf/rules/tokimi.md" ;;
    cline) tokimi_paths_writable "$PWD/.clinerules/tokimi.md" ;;
    kiro) tokimi_paths_writable "$PWD/.kiro/steering/tokimi.md" ;;
    copilot) tokimi_paths_writable "$PWD/.github/copilot-instructions.md" ;;
    *) return 1 ;;
  esac
}

main() {
  local dir=$AH_SRC_DIR/tokimi
  local copilot_home=${COPILOT_HOME:-${TOKIMI_HOME:-$HOME}/.copilot}
  git_checkout https://github.com/datamonsterr/tokimi.git "$dir" "$(tool_field tokimi version)" "${GH_TOKEN:-}"
  write_secret_env "$XDG_CONFIG_HOME/tokimi/cloudflare.env" CLOUDFLARE_ACCOUNT_ID CLOUDFLARE_API_TOKEN
  if [ "$DRY_RUN" = 1 ]; then
    log 'detect and update Tokimi for harnesses with writable config paths, including first-time Copilot setup'
    return 0
  fi

  local detected mark label agent fresh_copilot=0 claude=0
  local -a update=()
  detected=$(install_env node "$dir/bin/install.js" --list --no-color)
  while read -r mark label; do
    [ "$mark" = '✓' ] || continue
    case "$label" in
      'Claude Code') agent=claude ;;
      'Codex CLI') agent=codex ;;
      'Copilot CLI') agent=copilot-cli ;;
      'Gemini CLI') agent=gemini ;;
      Pi) agent=pi ;;
      OpenCode) agent=opencode ;;
      'Hermes Agent') agent=hermes ;;
      'Antigravity (project-scoped)') agent=antigravity ;;
      'Cursor (project-scoped)') agent=cursor ;;
      'Windsurf (project-scoped)') agent=windsurf ;;
      'Cline (project-scoped)') agent=cline ;;
      'Kiro (project-scoped)') agent=kiro ;;
      'GitHub Copilot (project-scoped)') agent=copilot ;;
      *) die "unknown harness in pinned Tokimi inventory: $label" ;;
    esac
    tokimi_target_writable "$agent" "$dir" || { warn "skipping Tokimi setup for $agent"; continue; }
    if [ "$agent" = copilot-cli ] && [ ! -e "$copilot_home/hooks/tokimi.json" ]; then
      fresh_copilot=1
      continue
    fi
    if [ "$agent" = claude ]; then claude=1; fi
    update+=(--only "$agent")
  done <<<"$detected"

  if [ "${#update[@]}" -gt 0 ]; then
    CI=1 run_install node "$dir/bin/install.js" --update "${update[@]}" --plugin-source "$dir"
  fi
  if [ "$fresh_copilot" = 1 ]; then
    CI=1 run_install node "$dir/bin/install.js" --only copilot-cli --plugin-source "$dir"
  fi
  if [ "$claude" = 1 ] && have claude; then
    run_install claude plugin marketplace add "$dir" || true
    run_install claude plugin install tokimi@tokimi || true
  fi
}
