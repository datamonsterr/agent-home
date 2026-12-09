# shellcheck shell=bash
# Base tools every other component needs (git, curl, jq, envsubst, node, pnpm, bun, cargo, gh).
install_node() (
  if have mise; then run_install mise use -g node@24.23.0; return; fi
  local platform digest tmp=/tmp/agent-home-mise-dryrun
  case "$(uname -m):$(linux_libc)" in
    x86_64:gnu) platform=linux-x64; digest=afd33f0ecd6682a1760541af388d3b3edb005b7b225193af87221cba0bc45128 ;;
    aarch64:gnu) platform=linux-arm64; digest=ddf0f92897d024ee839a6c06358df6a7a2563cf04f33f7fd4d27618dfa525a46 ;;
    x86_64:musl) platform=linux-x64-musl; digest=52016c621e637018a57a2c04c8a750f889710fee81071f8ba196c2923bd5dad3 ;;
    aarch64:musl) platform=linux-arm64-musl; digest=e68f4fab0148fc8b9ac8dd8be91bd1a448b09baf8ce18b26817cd6d317376e4e ;;
    *)
      # shellcheck disable=SC2016
      run_sh 'curl -fsSL https://mise.run | sh && "$HOME/.local/bin/mise" use -g node@24.23.0'
      return ;;
  esac
  if [ "$DRY_RUN" != 1 ]; then tmp=$(mktemp -d) || return; trap 'rm -rf -- "$tmp"' EXIT; fi
  download_verified "https://github.com/jdx/mise/releases/download/v2026.12.4/mise-v2026.12.4-$platform" "$tmp/mise" "$digest" || { warn 'cannot download or verify mise'; return 1; }
  run_install install -Dm755 "$tmp/mise" "$AH_BIN_DIR/mise" || return
  run_install "$AH_BIN_DIR/mise" use -g node@24.23.0
)

install_cargo() (
  local target digest tmp=/tmp/agent-home-rustup-dryrun
  case "$(uname -m):$(linux_libc)" in
    x86_64:gnu) target=x86_64-unknown-linux-gnu; digest=4acc9acc76d5079515b46346a485974457b5a79893cfb01112423c89aeb5aa10 ;;
    aarch64:gnu) target=aarch64-unknown-linux-gnu; digest=9732d6c5e2a098d3521fca8145d826ae0aaa067ef2385ead08e6feac88fa5792 ;;
    x86_64:musl) target=x86_64-unknown-linux-musl; digest=9cd3fda5fd293890e36ab271af6a786ee22084b5f6c2b83fd8323cec6f0992c1 ;;
    aarch64:musl) target=aarch64-unknown-linux-musl; digest=88761caacddb92cd79b0b1f939f3990ba1997d701a38b3e8dd6746a562f2a759 ;;
    *) run_sh "curl --proto '=https' --tlsv1.2 -fsSL https://sh.rustup.rs | sh -s -- -y --no-modify-path"; return ;;
  esac
  if [ "$DRY_RUN" != 1 ]; then tmp=$(mktemp -d) || return; trap 'rm -rf -- "$tmp"' EXIT; fi
  download_verified "https://static.rust-lang.org/rustup/archive/1.29.0/$target/rustup-init" "$tmp/rustup-init" "$digest" || { warn 'cannot download or verify rustup'; return 1; }
  run chmod 0700 "$tmp/rustup-init" || return
  run_install "$tmp/rustup-init" -y --no-modify-path
)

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
