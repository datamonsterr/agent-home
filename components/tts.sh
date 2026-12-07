# shellcheck shell=bash
# Optional: local GPU TTS service (HTTP on 127.0.0.1:8765 + MCP `speak` tool for bots).
main() {
  [ -n "${TTS_SERVER_REPO:-}" ] || { warn "TTS_SERVER_REPO unset (the tts-server repo is not public yet); skipping"; return 0; }
  local dir=$AH_SRC_DIR/tts-server
  git_checkout "$TTS_SERVER_REPO" "$dir" "${TTS_SERVER_REF:-HEAD}"
  run_install uv venv "$dir/.venv"
  run_install uv pip install --python "$dir/.venv/bin/python" -r "$dir/requirements.txt"
  place_config_file "$AH_ROOT/systemd/tts-server.service" "$XDG_CONFIG_HOME/systemd/user/tts-server.service"
  systemd_user_enable tts-server.service
}
