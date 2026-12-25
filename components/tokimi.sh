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
        tokimi_trees_writable "$root/git" ;;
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
  local dir=$AH_SRC_DIR/tokimi url=${TOKIMI_REPO:-} rev=${TOKIMI_REF:-} token=''
  local copilot_home=${COPILOT_HOME:-${TOKIMI_HOME:-$HOME}/.copilot}
  local opencode=${OPENCODE_CONFIG_DIR:-$XDG_CONFIG_HOME/opencode}
  if [ -z "$url" ]; then log 'TOKIMI_REPO unset; skipping optional tokimi integration'; return 0; fi
  case "$url" in https://github.com/*) token=${GH_TOKEN:-} ;; esac
  if [ -n "$rev" ]; then
    if [[ ! "$rev" =~ ^[0-9a-fA-F]{40}$ ]]; then die 'TOKIMI_REF must be a pinned 40-character commit SHA'; fi
  elif ! rev=$(GIT_TERMINAL_PROMPT=0 resolve_version tokimi "$url" "$token"); then
    if [[ "$url" != https://github.com/* ]] || ! have gh ||
      ! rev=$(GIT_TERMINAL_PROMPT=0 resolve_version tokimi "$url" "$token" gh); then
      [ -f "$dir/bin/install.js" ] || die 'could not resolve Tokimi version and Tokimi is not installed'
      warn 'could not resolve Tokimi version; keeping installed integration'
      return 0
    fi
  fi
  if [ "$DRY_RUN" = 1 ]; then log 'would check out the configured Tokimi source and update eligible harnesses'; return 0; fi
  if [[ ! "$rev" =~ ^[0-9a-fA-F]{40}$ ]]; then die 'Tokimi version must resolve to a 40-character commit SHA'; fi
  if ! GIT_TERMINAL_PROMPT=0 git_checkout "$url" "$dir" "$rev" "$token" '' quiet-fetch; then
    if [[ "$url" != https://github.com/* ]] || ! have gh ||
      ! GIT_TERMINAL_PROMPT=0 git_checkout "$url" "$dir" "$rev" "$token" gh quiet-fetch; then
      warn 'Tokimi checkout unavailable. Check Git access and the configured pin, then rerun.'
      return 0
    fi
  fi
  write_secret_env "$XDG_CONFIG_HOME/tokimi/cloudflare.env" CLOUDFLARE_ACCOUNT_ID CLOUDFLARE_API_TOKEN

  local detected mark label agent mode opencode_writable=0 piece
  local -a update=() first=() applied=()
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
    mode=update
    case "$agent" in
      copilot-cli) [ -f "$copilot_home/hooks/tokimi.json" ] || mode=first ;;
      claude) mode=first ;;
      codex) grep -Fq '<!-- tokimi-begin -->' "${TOKIMI_HOME:-$HOME}/.codex/AGENTS.md" 2>/dev/null || mode=first ;;
      opencode)
        opencode_writable=1
        [ -f "$opencode/plugins/tokimi/setup.cjs" ] || [ -f "$opencode/plugins/tokimi.js" ] || mode=first ;;
    esac
    if [ "$agent" != copilot-cli ] && integration_current "tokimi-$agent" "$rev"; then continue; fi
    if [ "$mode" = first ]; then first+=(--only "$agent"); else update+=(--only "$agent"); fi
    if [ "$agent" != copilot-cli ]; then applied+=("$agent"); fi
  done <<<"$detected"

  if [ "${#update[@]}" -gt 0 ]; then
    CI=1 run_install node "$dir/bin/install.js" --update "${update[@]}" --plugin-source "$dir"
  fi
  if [ "${#first[@]}" -gt 0 ]; then
    CI=1 run_install node "$dir/bin/install.js" "${first[@]}" --plugin-source "$dir"
  fi
  for agent in "${applied[@]}"; do record_integration "tokimi-$agent" "$rev"; done
  if [ "$opencode_writable" = 1 ] && [ -f "$opencode/plugins/tokimi/setup.cjs" ]; then
    for piece in "$AH_ROOT"/config/opencode/plugins/tokimi/*; do
      place_config_file "$piece" "$opencode/plugins/tokimi/${piece##*/}"
    done
  fi
  if have agy || have antigravity-cli || [ -d "$HOME/.gemini/antigravity-cli" ]; then
    tokimi_global_agy "$dir"
  fi
}

# Upstream Antigravity hooks are project-scoped. Also install the shared runner
# in the CLI's user config.
tokimi_global_agy() (
  local dir=$1 root=$HOME/.gemini/config tmp hook script=$1/hooks/tokimi-run.js
  tokimi_paths_writable "$root/hooks.json" "$root/rules/tokimi.md" || return 0
  if ! tokimi_paths_writable "$script" || [ ! -f "$script" ] || [ ! -r "$script" ]; then
    warn 'skipping the Tokimi user hook because its runner is unavailable'
    return 0
  fi
  tmp=$(mktemp)
  trap 'rm -f -- "$tmp"' EXIT
  hook=$(printf 'node %q' "$script")
  jq -n --arg hook "$hook" '{tokimi:{PreToolUse:[{matcher:"run_command",hooks:[{type:"command",command:$hook,timeout:10}]}]}}' >"$tmp"
  merge_json "$tmp" "$root/hooks.json" '' 1
  place_once "$dir/.agents/rules/tokimi.md" "$root/rules/tokimi.md"
)
