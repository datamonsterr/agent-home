# shellcheck shell=bash
# Agent harnesses: Claude Code, Codex, Antigravity CLI (agy), OpenCode.
main() {
  install_component_tools agents
  warn "sign in once per harness (interactive): claude, codex login, agy, opencode auth login"
}
