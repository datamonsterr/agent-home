# shellcheck shell=bash
# Helper CLIs agents call: uv, hf, shellcheck, gitleaks.
install_uv() (
  local target tmp
  target="$(uname -m)-unknown-linux-$(linux_libc)"
  tmp=$(mktemp -d) || return
  trap 'rm -rf -- "$tmp"' EXIT
  download_github "$2" "uv-$target.tar.gz" "$tmp/uv.tar.gz" || { warn 'cannot download or verify uv'; return 1; }
  run tar -xzf "$tmp/uv.tar.gz" -C "$tmp" --strip-components=1 "uv-$target/uv" "uv-$target/uvx" || return
  run mkdir -p "$AH_BIN_DIR" || return
  run_install install -m 0755 "$tmp/uv" "$tmp/uvx" "$AH_BIN_DIR/"
)

install_gitleaks() (
  local arch tmp
  case "$(uname -m)" in
    x86_64) arch=x64 ;;
    aarch64) arch=arm64 ;;
    *) warn "no verified Gitleaks $1 download for this architecture"; return 1 ;;
  esac
  tmp=$(mktemp -d) || return
  trap 'rm -rf -- "$tmp"' EXIT
  download_github "$2" "gitleaks_${1}_linux_$arch.tar.gz" "$tmp/gitleaks.tar.gz" || { warn 'cannot download or verify Gitleaks'; return 1; }
  run tar -xzf "$tmp/gitleaks.tar.gz" -C "$tmp" gitleaks || return
  run_install install -Dm755 "$tmp/gitleaks" "$AH_BIN_DIR/gitleaks"
)

main() {
  local t
  for t in uv hf shellcheck gitleaks; do install_tool "$t"; done
}
