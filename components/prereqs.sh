# shellcheck shell=bash
# Base tools every other component needs (git, curl, jq, envsubst, node, pnpm, bun, cargo, gh).
main() {
  is_arch || have apt-get || warn "neither pacman nor apt-get found; install prerequisites by hand"
  # jq reads the installer manifest, so it needs to be bootstrapped directly.
  if ! have jq; then
    [ "$DRY_RUN" != 1 ] || die "install jq to preview the installer manifest"
    if is_arch; then run sudo pacman -S --needed --noconfirm jq
    else run sudo apt-get install -y jq; fi
  fi
  install_component_tools prereqs
  case ":$PATH:" in *":$AH_BIN_DIR:"*) ;; *) warn "$AH_BIN_DIR is not on PATH; add it in your shell rc" ;; esac
}
