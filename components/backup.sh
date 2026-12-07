# shellcheck shell=bash
# Optional: nightly restic backup of agent state (local repo + rclone offsite copy).
main() {
  install_tool restic
  if [ -n "${RESTIC_OFFSITE_REPO:-}" ]; then
    install_tool rclone
    warn "configure the offsite remote once: rclone config"
  fi
  write_secret_env "$XDG_CONFIG_HOME/agent-home/backup.env" RESTIC_PASSWORD_FILE RESTIC_LOCAL_REPO RESTIC_OFFSITE_REPO BACKUP_MOUNTPOINT BACKUP_PATHS_FILE BACKUP_INCLUDE_AGENT_STATE
  place_file "$AH_ROOT/bin/agent-backup" "$AH_BIN_DIR/agent-backup" 0755
  place_config_file "$AH_ROOT/systemd/agent-backup.service.tmpl" "$XDG_CONFIG_HOME/systemd/user/agent-backup.service"
  place_config_file "$AH_ROOT/systemd/agent-backup.timer" "$XDG_CONFIG_HOME/systemd/user/agent-backup.timer"
  if [ -n "${BACKUP_PATHS_FILE:-}" ] || [ "${BACKUP_INCLUDE_AGENT_STATE:-0}" = 1 ]; then
    systemd_user_enable agent-backup.timer
  else
    warn 'set BACKUP_PATHS_FILE or BACKUP_INCLUDE_AGENT_STATE=1 before enabling the backup timer'
  fi
}
