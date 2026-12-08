# shellcheck shell=bash
# Orca IDE (stablyai/orca): AppImage extracted to ~/.local/opt/orca, CLI linked as orca-ide.
main() {
  if ! at_pinned_version orca-ide; then install_orca; fi
  run orca-ide skills install --skill orca-cli --skill orchestration --agent universal
  place_file "$AH_ROOT/config/orca/artifacts-skill.md" "$HOME/.agents/skills/orca-artifacts/SKILL.md"
}

install_orca() {
  local ver arch dir=$HOME/.local/opt/orca asset
  ver=$(tool_field orca-ide version)
  arch=$(uname -m)
  asset=orca-linux.AppImage; [ "$arch" = aarch64 ] && asset=orca-linux-arm64.AppImage
  log "install Orca $ver"
  local tmp
  if [ "$DRY_RUN" = 1 ]; then tmp=/tmp/orca-install-dryrun; else tmp=$(mktemp -d); fi
  run curl -fsSL -o "$tmp/orca.AppImage" "https://github.com/stablyai/orca/releases/download/v$ver/$asset"
  run chmod +x "$tmp/orca.AppImage"
  run_sh "cd '$tmp' && ./orca.AppImage --appimage-extract >/dev/null"
  [ -d "$dir" ] && backup "$dir"
  run mkdir -p "$(dirname "$dir")"
  run mv "$tmp/squashfs-root" "$dir"
  place_link "$dir/resources/bin/orca-ide" "$AH_BIN_DIR/orca-ide"
  run rm -rf "$tmp"
  warn "start Orca once (orca-ide) and sign in; it then installs its own agent hooks into each harness"
}
