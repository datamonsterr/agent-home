# shellcheck shell=bash
# Agent harnesses: Claude Code, Codex, Antigravity CLI (agy), OpenCode.
install_agy() (
  local version asset digest tmp=/tmp/agent-home-agy-dryrun
  version=$(tool_field agy version)
  case "$version:$(uname -m):$(linux_libc)" in
    1.5.25:x86_64:gnu)
      asset=linux-x64/cli_linux_x64.tar.gz
      digest=b14aeb6be86ba4111ed327e18c6b7b624bb17d34dbf9d72b9e3abb77af7caf1108a45fe6f480764f1e95adeb684bc4112642bc0ce4d5a7637a6eef74edf85e0a ;;
    1.5.25:aarch64:gnu)
      asset=linux-arm/cli_linux_arm64.tar.gz
      digest=dc0b974affde9623b159eec34d72fd48f0d220538a7fa60c68ff78615e65b732a3e02069f0c46c3c7d25493a19f9a6da6fe60dd71d35dc3eb1dc5718b747d446 ;;
    1.5.25:x86_64:musl)
      asset=linux-x64-musl/cli_linux_x64_musl.tar.gz
      digest=2b61481376d21aae1bd1f940b23b10a84aa7c123e7fd6c07983b9de1899969eabdc1a19a480d4aa94a30eed02ab7f4a6eefae5922c67f486aea93fb8b5f8820a ;;
    1.5.25:aarch64:musl)
      asset=linux-arm-musl/cli_linux_arm64_musl.tar.gz
      digest=cb8e95157889f8b38b32eaa75b530473e602cdc800b7026ca30aae31fe3acd0ccfe7ad4f77f682350455f9507756811fe83d6835e7198eb89109cef1bf250195 ;;
    *) warn "no verified Antigravity CLI $version download for this platform"; return 1 ;;
  esac
  if [ "$DRY_RUN" != 1 ]; then tmp=$(mktemp -d) || return; trap 'rm -rf -- "$tmp"' EXIT; fi
  download_verified "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.5.25-4542227695927296/$asset" "$tmp/agy.tar.gz" "$digest" sha512sum || { warn 'cannot download or verify agy'; return 1; }
  run tar -xzf "$tmp/agy.tar.gz" -C "$tmp" antigravity || return
  run_install install -Dm755 "$tmp/antigravity" "$AH_BIN_DIR/agy"
)

main() {
  install_component_tools agents
  warn "sign in once per harness (interactive): claude, codex login, agy, opencode auth login"
}
