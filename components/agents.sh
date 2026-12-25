# shellcheck shell=bash
# Agent harnesses: Claude Code, Codex, Antigravity CLI (agy), OpenCode.
install_agy() (
  local url digest tmp
  url=$(jq -er '.url | select(startswith("https://"))' <<<"$2") || return
  digest=$(jq -er '.sha512' <<<"$2") || return
  [[ "$digest" =~ ^[[:xdigit:]]{128}$ ]] || { warn 'missing or invalid agy SHA512'; return 1; }
  tmp=$(mktemp -d) || return
  trap 'rm -rf -- "$tmp"' EXIT
  download_verified "$url" "$tmp/agy.tar.gz" "$digest" sha512sum || { warn 'cannot download or verify agy'; return 1; }
  run tar -xzf "$tmp/agy.tar.gz" -C "$tmp" antigravity || return
  run_install install -Dm755 "$tmp/antigravity" "$AH_BIN_DIR/agy"
)

main() {
  install_component_tools agents
  warn "sign in once per harness (interactive): claude, codex login, agy, opencode auth login"
}
