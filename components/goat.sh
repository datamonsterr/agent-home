# shellcheck shell=bash

goat_download() {
  local asset=$1 digest
  digest=$(awk -v name="$asset" '$2 == name { print $1 }' "$tmp/SHA256SUMS")
  [[ "$digest" =~ ^[[:xdigit:]]{64}$ ]] || die "no unique GOAT checksum for $asset"
  download_verified "$release/$asset" "$tmp/$asset" "$digest" || die "cannot download or verify $asset"
}

goat_desktop_entry() {
  local launch=$1 icon=$2 entry=$XDG_DATA_HOME/applications/goat2-desktop.desktop
  if [ -e "$entry" ] || [ -L "$entry" ] || keep_config_directory_symlink "$entry"; then return 0; fi
  local exec_path=${launch//\\/\\\\\\\\}
  exec_path=${exec_path//\"/\\\\\"}
  exec_path=${exec_path//\$/\\\\\$}
  exec_path=${exec_path//\`/\\\\\`}
  exec_path=${exec_path//%/%%}
  icon=${icon//\\/\\\\}
  printf '[Desktop Entry]\nType=Application\nName=GOAT 2\nExec="%s" %%U\nIcon=%s\nTerminal=false\nCategories=Development;Utility;\nMimeType=x-scheme-handler/goat2;\n' \
    "$exec_path" "$icon" >"$tmp/goat2-desktop.desktop"
  mkdir -p -- "${entry%/*}"
  install -m 0644 -- "$tmp/goat2-desktop.desktop" "$entry"
}

main() (
  local repo=https://github.com/goat-si/goat2-releases
  local tmp tag release arch asset cli desktop="$HOME/.local/opt/goat2"
  if [ "$DRY_RUN" = 1 ]; then log "would install verified GOAT 2 ($PROFILE) if missing"; return 0; fi
  if [ "$PROFILE" = headless ]; then
    if have goat2-host || [ -e "$HOME/.local/share/goat2-host/current" ]; then
      install_env systemctl --user is-active --quiet goat2-host.service ||
        die "existing GOAT 2 host service is inactive; inspect it with systemctl --user status goat2-host.service"
      ok "GOAT 2 host already installed"
      return 0
    fi
  elif [ ! -x "$desktop/goat2-desktop.sh" ] && cli=$(command -v goat2) && cli=$(readlink -f "$cli") &&
    [[ "$cli" == */resources/bin/goat2 ]] && [ -x "${cli%/resources/bin/goat2}/goat2-desktop" ]; then
    ok "GOAT 2 desktop already installed"
    return 0
  else
    # A desktop archive unpacked by hand keeps its versioned folder name.
    for cli in "${desktop%/*}"/GOAT-2-*/goat2-desktop; do
      if [ -x "$cli" ]; then ok "GOAT 2 desktop already installed at ${cli%/*}"; return 0; fi
    done
  fi

  tmp=$(mktemp -d)
  trap 'rm -rf -- "$tmp"' EXIT
  if [ "$PROFILE" = laptop ] && [ -x "$desktop/goat2-desktop.sh" ]; then
    goat_desktop_entry "$desktop/goat2-desktop.sh" "$desktop/icon.png"
    mkdir -p -- "$HOME/.goat2"
    return
  fi
  if [ "$PROFILE" = headless ]; then
    install_env systemctl --user show-environment >/dev/null 2>&1 || die "GOAT 2 needs a running systemd user manager"
  fi

  # Resolve latest once so the installer, archive and checksum list use one tag.
  tag=$(install_env curl --proto '=https' -fsS -o /dev/null -w '%{redirect_url}' "$repo/releases/latest")
  case "$tag" in "$repo/releases/tag/"*) tag=${tag##*/} ;; *) die "cannot resolve the stable GOAT 2 release" ;; esac
  [[ "$tag" =~ ^[[:alnum:]_.-]+$ ]] || die "invalid GOAT 2 release tag"
  release="$repo/releases/download/$tag"
  run_install curl --proto '=https' --proto-redir '=https' -fsSL -o "$tmp/SHA256SUMS" "$release/SHA256SUMS"

  if [ "$PROFILE" = headless ]; then
    goat_download install-goat2-server.sh
    local -a args=(sh "$tmp/install-goat2-server.sh" --channel stable --base-url "$repo/releases/latest/download" --version "$tag")
    if [ -n "${GOAT_JOIN_CODE:-}" ]; then
      # An upstream error may include its arguments. Keep invite-bearing output private.
      install_env "${args[@]}" --join "$GOAT_JOIN_CODE" >/dev/null 2>&1 ||
        die "GOAT 2 install or pairing failed; check the host and use a fresh invite if needed"
    else
      install_env "${args[@]}"
    fi
    install_env systemctl --user is-active --quiet goat2-host.service ||
      die "GOAT 2 host service is inactive; inspect it with systemctl --user status goat2-host.service"
  else
    case "$(uname -m)" in
      x86_64) arch=x64 ;; aarch64) arch=arm64 ;; *) die "no GOAT 2 desktop archive for this architecture" ;;
    esac
    asset=$(awk -v arch="$arch" '$2 ~ ("^GOAT-2-stable-[[:alnum:].-]+-linux-" arch "\\.tar\\.gz$") { print $2 }' "$tmp/SHA256SUMS")
    [[ "$asset" =~ ^GOAT-2-stable-[[:alnum:].-]+-linux-$arch\.tar\.gz$ ]] || die "no unique GOAT 2 desktop archive"
    goat_download "$asset"
    mkdir -p "${desktop%/*}"
    local staging
    staging=$(mktemp -d "${desktop%/*}/.goat2.XXXXXXXX")
    trap 'rm -rf -- "$tmp" "$staging"' EXIT
    tar -xzf "$tmp/$asset" -C "$staging" --strip-components=1
    if [ ! -x "$staging/goat2-desktop.sh" ] || [ ! -x "$staging/goat2-desktop" ] || [ ! -f "$staging/icon.png" ]; then
      die "GOAT 2 desktop archive is missing its launcher or icon"
    fi
    mv -T --no-clobber -- "$staging" "$desktop"
    [ ! -d "$staging" ] || die "$desktop already exists"
    goat_desktop_entry "$desktop/goat2-desktop.sh" "$desktop/icon.png"
    mkdir -p -- "$HOME/.goat2"
  fi
)
