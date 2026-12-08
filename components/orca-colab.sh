# shellcheck shell=bash
# Optional Orca Colab extension.
main() {
  local -a cli=(orca)
  if have orca-ide; then cli=(orca-ide --environment local); fi
  if [ "$DRY_RUN" != 1 ]; then
    have "${cli[0]}" || die 'install Orca before running --only orca-colab'
    local plugins
    plugins=$(install_env "${cli[@]}" plugin list) || die 'could not list plugins using the Orca CLI on PATH'
    if grep -Fq 'vzxxbacq.colab' <<<"$plugins"; then
      ok 'orca-colab plugin present'
      return 0
    fi
  fi
  run_install "${cli[@]}" plugin install vzxxbacq.colab
  warn "approve the Colab plugin's fingerprint in Orca if prompted"
}
