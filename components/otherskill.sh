# shellcheck shell=bash
# OtherSkill: checkout at the pinned commit, `otherskill setup` for all harnesses.
main() {
  local dir=$AH_SRC_DIR/other-skill
  git_checkout https://github.com/datamonsterr/other-skill.git "$dir" "$(tool_field otherskill version)"
  run_install bun install --cwd "$dir" --frozen-lockfile
  place_otherskill_config "$AH_ROOT/config/otherskill/otherskill.config.json.tmpl" "$XDG_CONFIG_HOME/otherskill/otherskill.config.json" 0600
  local key_args=()
  [ -n "${OPENROUTER_API_KEY:-}" ] && key_args=(--key-env OPENROUTER_API_KEY)
  OPENROUTER_API_KEY="${OPENROUTER_API_KEY:-}" run bun "$dir/otherskill.ts" setup --non-interactive --agents claude,codex,antigravity,opencode --scope global "${key_args[@]}"
}
