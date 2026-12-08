# shellcheck shell=bash
# tokenimum (tkm, tkmd, tkm-hook): release binaries, harness hooks via `tkm init`, tkmd user unit.
main() {
  local tkm bin_dir version unit daemon skill config
  if at_pinned_version tkm; then
    tkm=$(type -P tkm)
  else
    AH_BIN_DIR="$AH_BIN_DIR" install_tool tkm
    tkm=$AH_BIN_DIR/tkm
    if [ "$DRY_RUN" != 1 ] && [ ! -x "$tkm" ]; then tkm=$(type -P tkm); fi
  fi
  [ "$DRY_RUN" = 1 ] || [ -x "$tkm" ] || die "tokenimum CLI not executable: $tkm"
  bin_dir=$(dirname -- "$tkm")
  case "$bin_dir" in /*) ;; *) bin_dir=$PWD/$bin_dir ;; esac
  config=$XDG_CONFIG_HOME/tokenimum/config.toml
  if ! keep_config_symlink "$config"; then place_once "$AH_ROOT/config/tokenimum/config.toml" "$config"; fi
  unit=$XDG_CONFIG_HOME/systemd/user/tkmd.service
  if keep_config_directory_symlink "$unit" || keep_config_symlink "$unit"; then return 0; fi
  version=$(tool_field tkm version)
  if ! integration_current tokenimum "$version" || [ ! -f "$unit" ] ||
    [ ! -f "${OPENCODE_CONFIG_DIR:-$XDG_CONFIG_HOME/opencode}/plugins/tokenimum.ts" ]; then
    # Migrate just the former setup-owned unit before tkm takes ownership.
    if [ "$DRY_RUN" != 1 ] && [ -f "$unit" ] &&
      cmp -s "$unit" <(AH_BIN_DIR="$bin_dir" render "$AH_ROOT/systemd/tkmd.service.tmpl"); then
      backup "$unit"
    fi
    daemon=$bin_dir/tkmd
    if [[ "$daemon" == *[[:space:]]* ]]; then daemon=\"$daemon\"; fi
    TKM_TKMD_BIN="$daemon" run_install "$bin_dir/tkm" init --yes --only agy,codex,claude,opencode --superorchestrator
    record_integration tokenimum "$version"
  fi
  for skill in "${CODEX_HOME:-$HOME/.codex}/skills/tokenimum" "$HOME/.claude/skills/tokenimum" \
    "${OPENCODE_CONFIG_DIR:-$XDG_CONFIG_HOME/opencode}/skills/tokenimum"; do
    if [ -f "$skill/SKILL.md" ]; then
      [ -e "$HOME/.agents/skills/tokenimum" ] || place_link "$skill" "$HOME/.agents/skills/tokenimum"
      break
    fi
  done
  systemd_user_enable tkmd.service
}
