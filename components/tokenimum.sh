# shellcheck shell=bash
# tokenimum (tkm, tkmd, tkm-hook): release binaries, harness hooks via `tkm init`, tkmd user unit.
main() {
  install_component_tools tokenimum
  place_file "$AH_ROOT/config/tokenimum/config.toml" "$XDG_CONFIG_HOME/tokenimum/config.toml"
  place_file "$AH_ROOT/systemd/tkmd.service.tmpl" "$XDG_CONFIG_HOME/systemd/user/tkmd.service"
  run "$AH_BIN_DIR/tkm" init --yes
  systemd_user_enable tkmd.service
}
