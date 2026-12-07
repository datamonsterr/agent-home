# shellcheck shell=bash
# Base tools every other component needs (git, curl, jq, envsubst, node, pnpm, bun, cargo, gh).
main() {
  is_arch || have apt-get || warn "neither pacman nor apt-get found; install prerequisites by hand"
  install_component_tools prereqs
  case ":$PATH:" in *":$AH_BIN_DIR:"*) ;; *) warn "$AH_BIN_DIR is not on PATH; add it in your shell rc" ;; esac
}
