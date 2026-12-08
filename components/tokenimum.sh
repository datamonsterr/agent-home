# shellcheck shell=bash
# tokenimum (tkm, tkmd, tkm-hook): release binaries, harness hooks via `tkm init`, tkmd user unit.
main() {
  install_component_tools tokenimum
  place_file "$AH_ROOT/config/tokenimum/config.toml" "$XDG_CONFIG_HOME/tokenimum/config.toml"
  local version unit=$XDG_CONFIG_HOME/systemd/user/tkmd.service
  version=$(tool_field tkm version)
  # An older setup wrote a unit tkm init refuses to adopt. tkm owns the replacement.
  if [ -f "$unit" ] && cmp -s "$unit" <(render "$AH_ROOT/systemd/tkmd.service.tmpl"); then
    backup "$unit"
  fi
  if ! integration_current tokenimum "$version" || [ ! -f "$unit" ] ||
    [ ! -f "$XDG_CONFIG_HOME/opencode/plugins/tokenimum.ts" ]; then
    run tkm init --yes --only agy,codex,claude,opencode --superorchestrator
    record_integration tokenimum "$version"
  fi
  local skill
  for skill in "$HOME/.codex/skills/tokenimum" "$HOME/.claude/skills/tokenimum" "$XDG_CONFIG_HOME/opencode/skills/tokenimum"; do
    if [ -f "$skill/SKILL.md" ]; then
      [ -e "$HOME/.agents/skills/tokenimum" ] || place_link "$skill" "$HOME/.agents/skills/tokenimum"
      break
    fi
  done
  systemd_user_enable tkmd.service
}
