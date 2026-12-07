# shellcheck shell=bash
# Helper CLIs agents call: uv, hf, shellcheck, gitleaks, orca-colab (Orca plugin).
install_uv() (
  local target digest tmp=/tmp/agent-home-uv-dryrun
  case "$(uname -m):$(linux_libc)" in
    x86_64:gnu) target=x86_64-unknown-linux-gnu; digest=f5721ccf97321af0b405ca7d615a830a332848e3dfb293bcd93e95c829ab37a9 ;;
    aarch64:gnu) target=aarch64-unknown-linux-gnu; digest=0fde2c32458c8679c6abfd391a99a3c313527d777859ac2331aa9882bff0aa9e ;;
    x86_64:musl) target=x86_64-unknown-linux-musl; digest=926d1122d4033fc7ff0d710d65430d98fdb2fad1fd527ee7fb78ad244910a271 ;;
    aarch64:musl) target=aarch64-unknown-linux-musl; digest=f6eab0649a3544e687ef5ecacac27130054fbbb53251f9bc97302bd10cd95fbe ;;
    *) run_sh 'curl -fsSL https://astral.sh/uv/0.13.13/install.sh | sh'; return ;;
  esac
  if [ "$DRY_RUN" != 1 ]; then tmp=$(mktemp -d); trap 'rm -rf -- "$tmp"' EXIT; fi
  download_verified "https://github.com/astral-sh/uv/releases/download/0.13.13/uv-$target.tar.gz" "$tmp/uv.tar.gz" "$digest" || die 'cannot download or verify uv'
  run tar -xzf "$tmp/uv.tar.gz" -C "$tmp" --strip-components=1 "uv-$target/uv" "uv-$target/uvx"
  run mkdir -p "$AH_BIN_DIR"
  run install -m 0755 "$tmp/uv" "$tmp/uvx" "$AH_BIN_DIR/"
)

install_gitleaks() (
  local version arch digest tmp=/tmp/agent-home-gitleaks-dryrun
  version=$(tool_field gitleaks version)
  case "$version:$(uname -m)" in
    8.30.1:x86_64) arch=x64; digest=551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb ;;
    8.30.1:aarch64) arch=arm64; digest=e4a487ee7ccd7d3a7f7ec08657610aa3606637dab924210b3aee62570fb4b080 ;;
    *) die "no verified Gitleaks $version download for this architecture" ;;
  esac
  if [ "$DRY_RUN" != 1 ]; then tmp=$(mktemp -d); trap 'rm -rf -- "$tmp"' EXIT; fi
  download_verified "https://github.com/gitleaks/gitleaks/releases/download/v$version/gitleaks_${version}_linux_$arch.tar.gz" "$tmp/gitleaks.tar.gz" "$digest" || die 'cannot download or verify Gitleaks'
  run tar -xzf "$tmp/gitleaks.tar.gz" -C "$tmp" gitleaks
  run install -Dm755 "$tmp/gitleaks" "$AH_BIN_DIR/gitleaks"
)

main() {
  local t
  for t in uv hf shellcheck gitleaks; do install_tool "$t"; done
  if have orca; then
    if [ "$DRY_RUN" != 1 ] && orca plugin list 2>/dev/null | grep -q vzxxbacq.colab; then ok "orca-colab plugin present"
    else run orca plugin install vzxxbacq.colab; warn "approve the colab plugin's fingerprint in Orca if prompted"; fi
  fi
}
