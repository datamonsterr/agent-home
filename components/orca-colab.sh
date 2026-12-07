# shellcheck shell=bash
# Optional Orca Colab extension.
main() {
  if [ "$DRY_RUN" != 1 ]; then
    have orca || die 'install Orca before running --only orca-colab'
    local plugins
    plugins=$(install_env orca plugin list) || die 'could not list plugins using the Orca CLI on PATH'
    if grep -Fq 'vzxxbacq.colab' <<<"$plugins"; then
      ok 'orca-colab plugin present'
      return 0
    fi
  fi
  run_sh "$(tool_field orca-colab install)"
  warn "approve the Colab plugin's fingerprint in Orca if prompted"
}
