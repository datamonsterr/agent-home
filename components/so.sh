# shellcheck shell=bash
# SO: built from the pinned commit, web UI embedded, so.service user unit.
main() {
  local dir=$AH_SRC_DIR/so rev target_dir
  rev=$(tool_field so version)
  git_checkout https://github.com/datamonsterr/so.git "$dir" "$rev"
  if [ "$DRY_RUN" != 1 ] && [ -x "$AH_BIN_DIR/so" ] && [ "$(git -C "$dir" rev-parse HEAD)" = "$rev" ] \
     && [ "$AH_BIN_DIR/so" -nt "$dir/.git/HEAD" ]; then
    ok "so at $rev already built"
  else
    run pnpm -C "$dir/web" install --frozen-lockfile
    run pnpm -C "$dir/web" build
    run cargo build --release --locked --manifest-path "$dir/Cargo.toml" -p so
    target_dir=$dir/target
    if [ "$DRY_RUN" != 1 ]; then
      target_dir=$(cargo metadata --format-version 1 --no-deps --manifest-path "$dir/Cargo.toml" | jq -er '.target_directory // empty') \
        || die "could not resolve cargo target_directory for $dir"
    elif [ -f "$dir/Cargo.toml" ] && have cargo; then
      target_dir=$(cargo metadata --format-version 1 --no-deps --manifest-path "$dir/Cargo.toml" 2>/dev/null | jq -r '.target_directory // empty') || true
      : "${target_dir:=$dir/target}"
    fi
    run install -Dm755 "$target_dir/release/so" "$AH_BIN_DIR/so"
  fi
  # Secrets the router reads (key_file paths in config.toml).
  write_secret_env "$XDG_CONFIG_HOME/typesafe/typesafe.env" TYPESAFE_API_KEY
  write_secret_env "$XDG_CONFIG_HOME/so/openrouter.env" OPENROUTER_API_KEY
  local env_file=$XDG_CONFIG_HOME/so/supervisor.env reload=''
  if [ -n "${OPENROUTER_API_KEY:-}" ] &&
    { [ ! -f "$env_file" ] || ! grep -Fxq -- "OPENROUTER_API_KEY=$OPENROUTER_API_KEY" "$env_file"; }; then
    reload=restart
  fi
  write_secret_env "$env_file" OPENROUTER_API_KEY
  place_once "$AH_ROOT/config/so/config.toml.tmpl" "$XDG_CONFIG_HOME/so/config.toml"
  local f
  for f in "$AH_ROOT"/config/so/agents/*/AGENT.md; do
    place_file "$f" "$XDG_CONFIG_HOME/so/agents/$(basename "$(dirname "$f")")/AGENT.md"
  done
  for f in "$AH_ROOT"/config/so/accounts/*.toml; do
    place_once "$f" "$XDG_CONFIG_HOME/so/accounts/$(basename "$f")"
  done
  local shared=$HOME/.agents/skills
  place_file "$dir/integrations/orca/skills/so-orca/SKILL.md" "$shared/so-orca/SKILL.md"
  place_file "$AH_ROOT/systemd/so.service.tmpl" "$XDG_CONFIG_HOME/systemd/user/so.service"
  if ! integration_current so "$rev" || ! grep -q '\[mcp_servers.so\]' "${CODEX_HOME:-$HOME/.codex}/config.toml"; then
    run "$AH_BIN_DIR/so" install --yes
    record_integration so "$rev"
  fi
  systemd_user_enable so.service "$reload"
  warn "sign in SO accounts: so account login <name> (see so account list)"
}
