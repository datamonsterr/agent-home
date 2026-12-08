# shellcheck shell=bash
# OtherSkill: checkout at the pinned commit, `otherskill setup` for all harnesses.
main() {
  local dir=$AH_SRC_DIR/other-skill rev tmp credentials=$HOME/.config/otherskill/credentials.json
  local config=$HOME/.config/otherskill/otherskill.config.json
  rev=$(tool_field otherskill version)
  git_checkout https://github.com/datamonsterr/other-skill.git "$dir" "$rev"
  place_otherskill_config "$AH_ROOT/config/otherskill/otherskill.config.json.tmpl" "$config" 0600
  if ! integration_current otherskill "$rev" || [ ! -x "$HOME/.local/share/otherskill/bin/otherskill" ]; then
    run bun install --cwd "$dir" --frozen-lockfile
    run bun --no-env-file "$dir/otherskill.ts" setup --non-interactive --agents claude,codex,antigravity,opencode --scope global
    record_integration otherskill "$rev"
  fi
  if [ -n "${OPENROUTER_API_KEY:-}${TYPESAFE_API_KEY:-}${CLOUDFLARE_API_TOKEN:-}" ]; then
    tmp=$(mktemp)
    jq -n '{openrouter:env.OPENROUTER_API_KEY,typesafe:env.TYPESAFE_API_KEY,cloudflare:env.CLOUDFLARE_API_TOKEN}
          | with_entries(select(.value != null and .value != ""))' >"$tmp"
    merge_json "$tmp" "$credentials"
    rm -f "$tmp"
  elif [ ! -s "$credentials" ]; then
    warn "OtherSkill provider keys unset; installed hooks and bank, skipping authenticated routing"
  fi
}
