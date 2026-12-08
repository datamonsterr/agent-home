# shellcheck shell=bash
# Helper CLIs agents call: uv, hf, shellcheck, gitleaks, orca-colab (Orca plugin).
main() {
  local t
  for t in uv hf shellcheck gitleaks; do install_tool "$t"; done
  if have orca-ide || [ "$DRY_RUN" = 1 ]; then
    local plugins
    if [ "$DRY_RUN" = 1 ]; then run orca-ide plugin install vzxxbacq.colab
    elif plugins=$(orca-ide --environment local plugin list 2>/dev/null); then
      if grep -q vzxxbacq.colab <<<"$plugins"; then ok "orca-colab plugin present"
      else
        run orca-ide --environment local plugin install vzxxbacq.colab ||
          warn "install and approve the Colab plugin in Orca"
      fi
    else warn "start Orca to install its Colab plugin"; fi
  fi
}
