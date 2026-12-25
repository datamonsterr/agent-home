# shellcheck shell=bash
# SO: built from the resolved commit, web UI embedded, so.service user unit.
main() {
  local dir=$AH_SRC_DIR/so rev target_dir
  local workflow=$AH_ROOT/config/so/workflow.patch build_id
  if ! rev=$(resolve_version so https://github.com/datamonsterr/so.git); then
    [ -x "$AH_BIN_DIR/so" ] || have so || die 'could not resolve SO version and SO is not installed'
    warn 'could not resolve SO version; keeping installed binary'
    return 0
  fi
  build_id=$(sha256sum <"$workflow") || die 'cannot hash SO workflow'
  build_id="$rev-${build_id%% *}"
  git_checkout https://github.com/datamonsterr/so.git "$dir" "$rev"
  local -a git_cmd=(git)
  if [ "$DRY_RUN" = 1 ]; then git_cmd+=(--no-optional-locks); fi
  # The build marker is read-only and also predicts rebuilds during preview.
  if DRY_RUN=0 integration_current so-build "$build_id" && [ -x "$AH_BIN_DIR/so" ] && [ -e "$dir/.git" ] &&
    [ "$(install_env "${git_cmd[@]}" -C "$dir" rev-parse HEAD 2>/dev/null)" = "$rev" ] \
     && [ "$AH_BIN_DIR/so" -nt "$dir/.git/HEAD" ]; then
    ok "so at $rev already built"
  else
    run_install pnpm -C "$dir/web" install --frozen-lockfile
    run_install pnpm -C "$dir/web" build
    (
      run_install git -C "$dir" apply "$workflow" || exit 1
      trap 'run_install git -C "$dir" apply --reverse "$workflow" || exit 1' EXIT
      run_install cargo build --release --locked --manifest-path "$dir/Cargo.toml" -p so
    ) || die 'SO workflow patch, build or cleanup failed; installed binary preserved'
    target_dir=${CARGO_TARGET_DIR:-$dir/target}
    if [ "$DRY_RUN" = 1 ]; then
      log 'would resolve the Cargo target directory during setup'
    else
      target_dir=$(install_env cargo metadata --locked --offline --format-version 1 --no-deps \
        --manifest-path "$dir/Cargo.toml" | jq -er '.target_directory | strings | select(length > 0)') \
        || die 'could not resolve the SO Cargo target directory'
    fi
    run_install install -Dm755 "$target_dir/release/so" "$AH_BIN_DIR/so"
    record_integration so-build "$build_id"
  fi
  # Secrets the router reads (key_file paths in config.toml).
  write_secret_env "$XDG_CONFIG_HOME/typesafe/typesafe.env" TYPESAFE_API_KEY
  write_secret_env "$XDG_CONFIG_HOME/so/openrouter.env" OPENROUTER_API_KEY
  local env_file=$XDG_CONFIG_HOME/so/supervisor.env reload=''
  if [ -n "${OPENROUTER_API_KEY:-}" ] &&
    ! keep_config_directory_symlink "$env_file" && ! keep_config_symlink "$env_file" &&
    { [ ! -f "$env_file" ] || [ "$(cat "$env_file")" != "OPENROUTER_API_KEY=$OPENROUTER_API_KEY" ]; }; then
    reload=restart
  fi
  write_secret_env "$env_file" OPENROUTER_API_KEY
  place_once "$AH_ROOT/config/so/config.toml.tmpl" "$XDG_CONFIG_HOME/so/config.toml"
  local f
  for f in "$AH_ROOT"/config/so/agents/*/AGENT.md; do
    place_config_file "$f" "$XDG_CONFIG_HOME/so/agents/$(basename "$(dirname "$f")")/AGENT.md"
  done
  local shared=$HOME/.agents/skills
  place_config_file "$dir/integrations/orca/skills/so-orca/SKILL.md" "$shared/so-orca/SKILL.md"
  place_config_file "$AH_ROOT/systemd/so.service.tmpl" "$XDG_CONFIG_HOME/systemd/user/so.service"
  local codex_config=${CODEX_HOME:-$HOME/.codex}/config.toml
  if ! integration_current so "$build_id" ||
    { [ -f "$codex_config" ] && ! keep_config_directory_symlink "$codex_config" &&
      ! keep_config_symlink "$codex_config" && ! grep -qs '^[[:space:]]*\[mcp_servers\.so\]' "$codex_config"; }; then
    run_install "$AH_BIN_DIR/so" install --yes
    record_integration so "$build_id"
  fi
  systemd_user_enable so.service "$reload"
}
