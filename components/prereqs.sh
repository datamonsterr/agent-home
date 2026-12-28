# shellcheck shell=bash
# Base tools every other component needs (git, curl, jq, envsubst, node, pnpm, bun).
install_mise() (
  if have mise; then return 0; fi
  local platform digest tmp=/tmp/agent-home-mise-dryrun
  case "$(uname -m):$(linux_libc)" in
    x86_64:gnu) platform=linux-x64; digest=afd33f0ecd6682a1760541af388d3b3edb005b7b225193af87221cba0bc45128 ;;
    aarch64:gnu) platform=linux-arm64; digest=ddf0f92897d024ee839a6c06358df6a7a2563cf04f33f7fd4d27618dfa525a46 ;;
    x86_64:musl) platform=linux-x64-musl; digest=52016c621e637018a57a2c04c8a750f889710fee81071f8ba196c2923bd5dad3 ;;
    aarch64:musl) platform=linux-arm64-musl; digest=e68f4fab0148fc8b9ac8dd8be91bd1a448b09baf8ce18b26817cd6d317376e4e ;;
    *) die "no verified mise download for this platform" ;;
  esac
  if [ "$DRY_RUN" != 1 ]; then tmp=$(mktemp -d) || return; trap 'rm -rf -- "$tmp"' EXIT; fi
  download_verified "https://github.com/jdx/mise/releases/download/v2026.12.4/mise-v2026.12.4-$platform" "$tmp/mise" "$digest" || { warn 'cannot download or verify mise'; return 1; }
  run_install install -Dm755 "$tmp/mise" "$AH_BIN_DIR/mise"
)

install_node() {
  install_mise
  run_install mise use -g node@24.23.0
}

main() {
  is_arch || have apt-get || warn "neither pacman nor apt-get found; install prerequisites by hand"
  # jq reads the installer manifest, so it needs to be bootstrapped directly.
  if ! have jq; then
    [ "$DRY_RUN" != 1 ] || die "install jq to preview the installer manifest"
    [ "$ALLOW_SYSTEM_PACKAGES" = 1 ] || die 'install jq manually or rerun with --allow-system-packages'
    if is_arch; then run_install sudo pacman -S --needed --noconfirm jq
    else run_install sudo apt-get install -y jq; fi
  fi
  install_component_tools prereqs
  case ":$PATH:" in *":$AH_BIN_DIR:"*) ;; *) warn "$AH_BIN_DIR is not on PATH; add it in your shell rc" ;; esac
}
