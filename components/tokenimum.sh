# shellcheck shell=bash
# tokenimum (tkm, tkmd, tkm-hook): release binaries, harness hooks via `tkm init`, tkmd user unit.
main() {
  local tkm bin_dir
  if at_pinned_version tkm; then
    tkm=$(type -P tkm)
  else
    AH_BIN_DIR="$AH_BIN_DIR" install_tool tkm
    tkm=$AH_BIN_DIR/tkm
  fi
  [ "$DRY_RUN" = 1 ] || [ -x "$tkm" ] || die "tokenimum CLI not executable: $tkm"
  bin_dir=$(dirname -- "$tkm")
  case "$bin_dir" in /*) ;; *) bin_dir=$PWD/$bin_dir ;; esac
  place_config_file "$AH_ROOT/config/tokenimum/config.toml" "$XDG_CONFIG_HOME/tokenimum/config.toml"
  AH_BIN_DIR="$bin_dir" place_config_file "$AH_ROOT/systemd/tkmd.service.tmpl" "$XDG_CONFIG_HOME/systemd/user/tkmd.service"
  run "$bin_dir/tkm" init --yes
  systemd_user_enable tkmd.service
}
