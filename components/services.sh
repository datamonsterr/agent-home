# shellcheck shell=bash
# Host guards for many parallel agents: heavy/heavy-gate (cap concurrent builds and tests),
# mem-guard (freeze heavy builds under memory pressure), cargo-target-prune (trim Rust
# incremental caches) and disk-clean (hourly: idle build output, stale agent scratchpads,
# merged SO run worktrees).
main() {
  place_file "$AH_ROOT/bin/heavy" "$AH_BIN_DIR/heavy" 0755
  place_file "$AH_ROOT/bin/heavy-gate" "$AH_BIN_DIR/heavy-gate" 0755
  place_file "$AH_ROOT/bin/mem-guard" "$AH_BIN_DIR/mem-guard" 0755
  place_file "$AH_ROOT/bin/cargo-target-prune" "$AH_BIN_DIR/cargo-target-prune" 0755
  place_file "$AH_ROOT/bin/disk-clean" "$AH_BIN_DIR/disk-clean" 0755
  local u
  for u in mem-guard.service cargo-target-prune.service cargo-target-prune.timer \
    disk-clean.service disk-clean.timer; do
    place_config_file "$AH_ROOT/systemd/$u" "$XDG_CONFIG_HOME/systemd/user/$u"
  done
  systemd_user_enable mem-guard.service
  systemd_user_enable cargo-target-prune.timer
  systemd_user_enable disk-clean.timer
}
