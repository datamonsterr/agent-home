# shellcheck shell=bash
# Optional: nightly restic backup of agent state (local repo + rclone offsite copy).
main() {
  install_component_tools backup
  [ -n "${RESTIC_PASSWORD_FILE:-}" ] || warn "RESTIC_PASSWORD_FILE unset; the backup will fail until it is set in .env"
  write_secret_env "$XDG_CONFIG_HOME/agent-home/backup.env" RESTIC_PASSWORD_FILE RESTIC_LOCAL_REPO RESTIC_OFFSITE_REPO BACKUP_MOUNTPOINT BACKUP_PATHS_FILE BACKUP_INCLUDE_AGENT_STATE
  place_file "$AH_ROOT/bin/agent-backup" "$AH_BIN_DIR/agent-backup" 0755
  place_file "$AH_ROOT/systemd/agent-backup.service.tmpl" "$XDG_CONFIG_HOME/systemd/user/agent-backup.service"
  place_file "$AH_ROOT/systemd/agent-backup.timer" "$XDG_CONFIG_HOME/systemd/user/agent-backup.timer"
  warn "configure the offsite remote once: rclone config"
  systemd_user_enable agent-backup.timer
}
