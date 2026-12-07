# shellcheck shell=bash
# Helper CLIs agents call: uv, hf, shellcheck, gitleaks, orca-colab (Orca plugin).
main() {
  local t
  for t in uv hf shellcheck gitleaks; do install_tool "$t"; done
  if have orca; then
    if [ "$DRY_RUN" != 1 ] && orca plugin list 2>/dev/null | grep -q vzxxbacq.colab; then ok "orca-colab plugin present"
    else run orca plugin install vzxxbacq.colab; warn "approve the colab plugin's fingerprint in Orca if prompted"; fi
  fi
}
