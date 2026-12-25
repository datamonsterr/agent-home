# shellcheck shell=bash
# Orca IDE (stablyai/orca): AppImage extracted to ~/.local/opt/orca, CLI linked as orca-ide.
main() {
  local server_bin=${ORCA_SERVER_BIN:-/opt/orca-server/bin/orca-ide}
  local orca_cmd=orca-ide
  if [ -x "$server_bin" ]; then
    ok "orca-ide provided by headless Orca server ($server_bin); skipping AppImage"
    orca_cmd=$server_bin
  else
    install_tool orca-ide
  fi
  local skills=$HOME/.agents/skills
  if ! keep_config_directory_symlink "$skills/orca-cli/SKILL.md" &&
    ! keep_config_symlink "$skills/orca-cli" && ! keep_config_symlink "$skills/orchestration"; then
    run_install "$orca_cmd" skills install --skill orca-cli --skill orchestration --agent universal
  fi
  place_config_file "$AH_ROOT/config/orca/artifacts-skill.md" "$skills/orca-artifacts/SKILL.md"
}

install_orca_ide() (
  local dir=$HOME/.local/opt/orca asset tmp
  case "$(uname -m)" in
    x86_64) asset=orca-linux.AppImage ;;
    aarch64) asset=orca-linux-arm64.AppImage ;;
    *) die "no verified Orca $1 download for $(uname -m)" ;;
  esac
  tmp=$(mktemp -d) || return
  trap 'rm -rf -- "$tmp"' EXIT
  download_github "$2" "$asset" "$tmp/orca.AppImage" || { warn "cannot download or verify Orca $1"; return 1; }
  run chmod +x "$tmp/orca.AppImage" || return
  # shellcheck disable=SC2016
  run_install bash -c 'cd -- "$1" && ./orca.AppImage --appimage-extract >/dev/null' _ "$tmp" || return
  if [ -d "$dir" ]; then backup "$dir" || return; fi
  run mkdir -p "$(dirname "$dir")" || return
  run mv "$tmp/squashfs-root" "$dir" || return
  place_link "$dir/resources/bin/orca-ide" "$AH_BIN_DIR/orca-ide" || return
  [ -x "$dir/resources/bin/orca" ] && place_link "$dir/resources/bin/orca" "$AH_BIN_DIR/orca"
  warn "start Orca once (orca-ide) and sign in; it then installs its own agent hooks into each harness"
)
