# shellcheck shell=bash
# SO (datamonsterr/so): built from the pinned commit, web UI embedded, so.service user unit.
main() {
  local dir=$AH_SRC_DIR/so rev
  rev=$(tool_field so version)
  git_checkout https://github.com/datamonsterr/so.git "$dir" "$rev"
  if [ "$DRY_RUN" != 1 ] && [ -x "$AH_BIN_DIR/so" ] && [ "$(install_env git -C "$dir" rev-parse HEAD)" = "$rev" ] \
     && [ "$AH_BIN_DIR/so" -nt "$dir/.git/HEAD" ]; then
    ok "so at $rev already built"
  else
    run_install pnpm -C "$dir/web" install --frozen-lockfile
    run_install pnpm -C "$dir/web" build
    run_install cargo build --release --locked --manifest-path "$dir/Cargo.toml" -p so
    run install -Dm755 "$dir/target/release/so" "$AH_BIN_DIR/so"
  fi
  # Secrets the router reads (key_file paths in config.toml).
  write_secret_env "$XDG_CONFIG_HOME/typesafe/typesafe.env" TYPESAFE_API_KEY
  write_secret_env "$XDG_CONFIG_HOME/so/openrouter.env" OPENROUTER_API_KEY
  write_secret_env "$XDG_CONFIG_HOME/so/supervisor.env" OPENROUTER_API_KEY
  place_once "$AH_ROOT/config/so/config.toml.tmpl" "$XDG_CONFIG_HOME/so/config.toml"
  local f
  for f in "$AH_ROOT"/config/so/agents/*/AGENT.md; do
    place_config_file "$f" "$XDG_CONFIG_HOME/so/agents/$(basename "$(dirname "$f")")/AGENT.md"
  done
  for f in "$AH_ROOT"/config/so/accounts/*.toml; do
    place_once "$f" "$XDG_CONFIG_HOME/so/accounts/$(basename "$f")"
  done
  place_config_file "$AH_ROOT/systemd/so.service.tmpl" "$XDG_CONFIG_HOME/systemd/user/so.service"
  run_install "$AH_BIN_DIR/so" install --yes
  systemd_user_enable so.service
  warn "sign in SO accounts: so account login <name> (see so account list)"
}
