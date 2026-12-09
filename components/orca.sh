# shellcheck shell=bash
# Orca IDE (stablyai/orca): AppImage extracted to ~/.local/opt/orca, CLI linked as orca-ide.
main() {
  if [ "$DRY_RUN" = 1 ] && have orca-ide; then
    log "would install Orca $(tool_field orca-ide version) if the installed version differs"
  elif ! at_pinned_version orca-ide; then install_orca
  fi
  local skills=$HOME/.agents/skills
  if ! keep_config_directory_symlink "$skills/orca-cli/SKILL.md" &&
    ! keep_config_symlink "$skills/orca-cli" && ! keep_config_symlink "$skills/orchestration"; then
    run_install orca-ide skills install --skill orca-cli --skill orchestration --agent universal
  fi
  place_config_file "$AH_ROOT/config/orca/artifacts-skill.md" "$skills/orca-artifacts/SKILL.md"
}

install_orca() {
  local ver arch dir=$HOME/.local/opt/orca asset digest
  ver=$(tool_field orca-ide version)
  arch=$(uname -m)
  case "$ver:$arch" in
    1.4.292:x86_64) asset=orca-linux.AppImage; digest=634e9a9cac6c56165cb70eaac14523b1382d1b30d2942818a18a5e0ca0e7a915 ;;
    1.4.292:aarch64) asset=orca-linux-arm64.AppImage; digest=1493806aa8627d20b69f4265de39b794efebbf26aff059f5e7d66cb919a0b91f ;;
    *) die "no verified Orca $ver download for $arch" ;;
  esac
  log "install Orca $ver"
  local tmp
  if [ "$DRY_RUN" = 1 ]; then tmp=/tmp/orca-install-dryrun; else tmp=$(mktemp -d); fi
  if ! download_verified "https://github.com/stablyai/orca/releases/download/v$ver/$asset" "$tmp/orca.AppImage" "$digest"; then
    run rm -rf -- "$tmp"
    die "cannot download or verify Orca $ver"
  fi
  run chmod +x "$tmp/orca.AppImage"
  # shellcheck disable=SC2016
  run_install bash -c 'cd -- "$1" && ./orca.AppImage --appimage-extract >/dev/null' _ "$tmp"
  [ -d "$dir" ] && backup "$dir"
  run mkdir -p "$(dirname "$dir")"
  run mv "$tmp/squashfs-root" "$dir"
  place_link "$dir/resources/bin/orca-ide" "$AH_BIN_DIR/orca-ide"
  [ -x "$dir/resources/bin/orca" ] && place_link "$dir/resources/bin/orca" "$AH_BIN_DIR/orca"
  run rm -rf "$tmp"
  warn "start Orca once (orca-ide) and sign in; it then installs its own agent hooks into each harness"
}
