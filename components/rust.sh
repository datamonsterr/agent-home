# shellcheck shell=bash

install_cargo() (
  local target digest tmp=/tmp/agent-home-rustup-dryrun
  case "$(uname -m):$(linux_libc)" in
    x86_64:gnu) target=x86_64-unknown-linux-gnu; digest=4acc9acc76d5079515b46346a485974457b5a79893cfb01112423c89aeb5aa10 ;;
    aarch64:gnu) target=aarch64-unknown-linux-gnu; digest=9732d6c5e2a098d3521fca8145d826ae0aaa067ef2385ead08e6feac88fa5792 ;;
    x86_64:musl) target=x86_64-unknown-linux-musl; digest=9cd3fda5fd293890e36ab271af6a786ee22084b5f6c2b83fd8323cec6f0992c1 ;;
    aarch64:musl) target=aarch64-unknown-linux-musl; digest=88761caacddb92cd79b0b1f939f3990ba1997d701a38b3e8dd6746a562f2a759 ;;
    *) die "no verified rustup download for this platform" ;;
  esac
  if [ "$DRY_RUN" != 1 ]; then tmp=$(mktemp -d) || return; trap 'rm -rf -- "$tmp"' EXIT; fi
  download_verified "https://static.rust-lang.org/rustup/archive/1.29.0/$target/rustup-init" "$tmp/rustup-init" "$digest" || { warn 'cannot download or verify rustup'; return 1; }
  run chmod 0700 "$tmp/rustup-init" || return
  run_install "$tmp/rustup-init" -y --no-modify-path
)

main() {
  install_tool cargo
  if [ ! -x "$HOME/.local/share/mise/shims/sccache" ]; then
    if ! have mise; then
      # shellcheck source=components/prereqs.sh
      . "$AH_ROOT/components/prereqs.sh"
      install_mise
    fi
    run_install env MISE_DATA_DIR="$HOME/.local/share/mise" mise use -g sccache
  fi
  if [ "$DRY_RUN" != 1 ]; then
    "$HOME/.local/share/mise/shims/sccache" --version >/dev/null
  fi
  place_file "$AH_ROOT/bin/cargo-heavy" "$HOME/.local/bin/cargo-heavy" 0755
  if [ "$(readlink -- "$HOME/.local/bin/cargo" || :)" != cargo-heavy ]; then
    backup "$HOME/.local/bin/cargo"
    run ln -s -- cargo-heavy "$HOME/.local/bin/cargo"
  fi
  place_config_file "$AH_ROOT/systemd/sccache.service" "$XDG_CONFIG_HOME/systemd/user/sccache.service"
  systemd_user_enable sccache.service
}
