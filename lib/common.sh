# shellcheck shell=bash
# Shared helpers for setup.sh and components/*.sh.
# Every state-changing action goes through `run` or one of the place_* helpers,
# so --dry-run prints the plan and changes nothing.

: "${AH_ROOT:?AH_ROOT must be set}"
# shellcheck source=lib/setup-env.sh
. "${BASH_SOURCE[0]%/*}/setup-env.sh"
: "${DRY_RUN:=0}"
: "${FORCE:=0}"
: "${AH_STAMP:=$(date +%Y%m%d-%H%M%S)}"
: "${XDG_CONFIG_HOME:=$HOME/.config}"
: "${XDG_DATA_HOME:=$HOME/.local/share}"
: "${AH_BIN_DIR:=$HOME/.local/bin}"
: "${AH_SRC_DIR:=$HOME/dev}"
export XDG_CONFIG_HOME XDG_DATA_HOME AH_BIN_DIR AH_SRC_DIR

# Ensure tools installed by earlier components are immediately discoverable.
for _p in "$HOME/.local/bin" "$AH_BIN_DIR" "$HOME/.cargo/bin" "$HOME/.bun/bin" "$HOME/.local/share/mise/shims" "$XDG_DATA_HOME/otherskill/bin"; do
  case ":$PATH:" in *":$_p:"*) ;; *) PATH="$_p:$PATH" ;; esac
done
unset _p
export PATH

if [ -t 1 ]; then C_B=$'\e[1m' C_G=$'\e[32m' C_Y=$'\e[33m' C_R=$'\e[31m' C_0=$'\e[0m'; else C_B='' C_G='' C_Y='' C_R='' C_0=''; fi

log()  { printf '%s==>%s %s\n' "$C_B" "$C_0" "$*"; }
ok()   { printf '  %sok%s %s\n' "$C_G" "$C_0" "$*"; }
warn() { printf '  %swarn%s %s\n' "$C_Y" "$C_0" "$*" >&2; }
die()  { printf '%serror:%s %s\n' "$C_R" "$C_0" "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

# redact TEXT: replace the value of every secret variable with ${NAME}, so
# dry-run output and logs never show a key.
redact() {
  local s=$1 v val
  for v in $AH_SECRET_VARS; do
    val=${!v:-}
    [ -n "$val" ] && s=${s//"$val"/"\${$v}"}
  done
  printf '%s' "$s"
}

# run CMD...: execute, or print (redacted) in dry-run mode.
run() {
  if [ "$DRY_RUN" = 1 ]; then printf '  [dry-run] %s\n' "$(redact "$*")"; return 0; fi
  "$@"
}

# Forward runtime paths and explicit config locations to setup subprocesses.
install_env() {
  local name
  local -a vars=()
  for name in "${AH_RUNTIME_VARS[@]}"; do
    if [[ -v $name ]]; then vars+=("$name=${!name}"); fi
  done
  env -i "${vars[@]}" "$@"
}

run_install() {
  if [ "$DRY_RUN" = 1 ]; then run "$@"; else install_env "$@"; fi
}

# run_sh 'shell string': run a manifest installer pipeline in the install environment.
run_sh() {
  if [ "$DRY_RUN" = 1 ]; then printf '  [dry-run] %s\n' "$(redact "$1")"; return 0; fi
  install_env bash -o pipefail -c "$1"
}

download_verified() {
  local url=$1 dest=$2 digest=$3 checksum=${4:-sha256sum}
  # shellcheck disable=SC2016
  run_install curl --proto '=https' --proto-redir '=https' -fsSL -o "$dest" "$url" &&
    run_install bash -o pipefail -c 'printf "%s  %s\n" "$1" "$2" | "$3" --check --status' _ "$digest" "$dest" "$checksum"
}

# backup PATH: move an existing file/link aside with a timestamped suffix.
backup() {
  local p=$1
  [ -e "$p" ] || [ -L "$p" ] || return 0
  if [ "$DRY_RUN" = 1 ]; then log "would back up $p -> $p.agent-home-bak.$AH_STAMP"; return 0; fi
  mv --backup=numbered --no-target-directory -- "$p" "$p.agent-home-bak.$AH_STAMP"
  warn "backed up $p -> $p.agent-home-bak.$AH_STAMP"
}

# place_link SRC DEST: symlink DEST -> SRC (repo file). Backs up anything else at DEST.
place_link() {
  local src=$1 dest=$2
  if keep_config_directory_symlink "$dest"; then return 0; fi
  if [ -L "$dest" ] && [ "$(readlink "$dest")" = "$src" ]; then ok "linked $dest"; return 0; fi
  if keep_config_symlink "$dest"; then return 0; fi
  run mkdir -p "$(dirname "$dest")"
  backup "$dest"
  run ln -s "$src" "$dest"
  ok "link $dest -> $src"
}

# Variables allowed in templates. Only these are substituted; any other `$`
# text (shell snippets inside JSON, etc.) is left untouched.
# shellcheck disable=SC2016
AH_TEMPLATE_VARS='${HOME} ${AH_BIN_DIR} ${AH_SRC_DIR} ${XDG_CONFIG_HOME} ${XDG_DATA_HOME} ${OPENROUTER_API_KEY} ${CONTEXT7_API_KEY} ${ZAI_API_KEY} ${TYPESAFE_API_KEY} ${HF_TOKEN} ${CLOUDFLARE_ACCOUNT_ID} ${CLOUDFLARE_API_TOKEN} ${RESTIC_PASSWORD_FILE} ${RESTIC_LOCAL_REPO} ${RESTIC_OFFSITE_REPO}'

# render TEMPLATE: print the template with allowed ${VARS} substituted.
render() {
  have envsubst || die "envsubst not found (install gettext)"
  local template=$1 contents name
  local -a allowed selected=()
  contents=$(<"$template") || return
  read -ra allowed <<< "${AH_TEMPLATE_VARS//[\$\{\}]/}"
  for name in "${allowed[@]}"; do
    if [[ "$contents" == *"\${$name}"* || "$contents" =~ \$"$name"([^[:alnum:]_]|$) ]]; then
      selected+=("$name")
    fi
  done
  # Send only referenced variables over a private descriptor, never in argv.
  # shellcheck disable=SC2016
  env -i PATH="$PATH" bash -c '
    while IFS= read -r -d "" name <&3 && IFS= read -r -d "" value <&3; do
      export "$name=$value"
    done
    exec 3<&-
    exec envsubst "$1"' _ "$AH_TEMPLATE_VARS" <"$template" 3< <(
      for name in "${selected[@]}"; do printf '%s\0%s\0' "$name" "${!name:-}"; done
    )
}

# place_file SRC DEST [MODE]: copy (rendering *.tmpl) to DEST.
# Same content -> no-op. Different content -> backup, then write.
place_file() {
  local src=$1 dest=$2 mode=${3:-0644} tmp
  if [ "$DRY_RUN" = 1 ]; then
    if [ -e "$dest" ] || [ -L "$dest" ]; then
      printf '  [dry-run] update %s with backup if different\n' "$dest"
    else
      printf '  [dry-run] write %s\n' "$dest"
    fi
    return 0
  fi
  tmp=$(mktemp)
  case "$src" in *.tmpl) render "$src" >"$tmp" ;; *) cat "$src" >"$tmp" ;; esac
  if [ -f "$dest" ] && cmp -s "$tmp" "$dest"; then rm -f "$tmp"; ok "unchanged $dest"; return 0; fi
  mkdir -p "$(dirname "$dest")"
  backup "$dest"
  run_install install -m "$mode" "$tmp" "$dest"
  rm -f "$tmp"
  ok "wrote $dest"
}

keep_config_symlink() {
  [ "$FORCE" != 1 ] && [ -L "$1" ] || return 1
  warn "keeping config symlink at $1; update it through your dotfiles or rerun with --force"
}

keep_config_directory_symlink() {
  [ "$FORCE" != 1 ] || return 1
  local dir boundary=/ home=${HOME%/}
  # Trust the selected home path. Inspect every ancestor of external destinations.
  case "$1" in "$home"/*) boundary=$home ;; esac
  dir=$(dirname -- "$1")
  while [ "$dir" != "$boundary" ] && [ "$dir" != / ] && [ "$dir" != . ]; do
    if [ -L "$dir" ]; then
      warn "keeping config directory symlink at $dir; update it through your dotfiles or rerun with --force"
      return 0
    fi
    dir=$(dirname -- "$dir")
  done
  return 1
}

place_config_file() {
  if keep_config_directory_symlink "$2" || keep_config_symlink "$2"; then return 0; fi
  place_file "$@"
}

# place_once SRC DEST [MODE]: for files the tools themselves keep editing
# (codex config.toml, ...). Absent -> write. Present and different -> write
# DEST.agent-home next to it for a manual merge, unless --force.
place_once() {
  local src=$1 dest=$2 mode=${3:-0644}
  if keep_config_directory_symlink "$dest"; then return 0; fi
  if { [ ! -e "$dest" ] && [ ! -L "$dest" ]; } || [ "$FORCE" = 1 ]; then
    place_file "$src" "$dest" "$mode"; return
  fi
  if keep_config_symlink "$dest.agent-home"; then return 0; fi
  if [ "$DRY_RUN" = 1 ]; then
    printf '  [dry-run] keep %s, write %s.agent-home for manual merge if different\n' "$dest" "$dest"
    return 0
  fi
  local tmp; tmp=$(mktemp)
  case "$src" in *.tmpl) render "$src" >"$tmp" ;; *) cat "$src" >"$tmp" ;; esac
  if cmp -s "$tmp" "$dest"; then rm -f "$tmp"; ok "unchanged $dest"; return 0; fi
  place_file "$tmp" "$dest.agent-home" "$mode"; rm -f "$tmp"
  warn "$dest exists and differs; wrote $dest.agent-home (merge by hand or rerun with --force)"
}

# Apply credential-dependent routing settings while preserving local options.
place_otherskill_config() {
  local src=$1 dest=$2 mode=${3:-0600} raw tmp rc=0 account=${CLOUDFLARE_ACCOUNT_ID:-}
  if keep_config_directory_symlink "$dest" || keep_config_symlink "$dest"; then return 0; fi
  if [ "$DRY_RUN" = 1 ]; then printf '  [dry-run] reconcile OtherSkill routing in %s\n' "$dest"; return 0; fi
  if [ -n "$account" ] && [[ ! "$account" =~ ^[a-fA-F0-9]{32}$ ]]; then
    warn "CLOUDFLARE_ACCOUNT_ID must be 32 hex characters; skipping OtherSkill Cloudflare routing"
    account=''
  fi
  have jq || die "jq not found"
  raw=$(mktemp)
  tmp=$(mktemp)
  case "$src" in *.tmpl) render "$src" >"$raw" ;; *) cat "$src" >"$raw" ;; esac || { rm -f "$raw" "$tmp"; return 1; }
  CLOUDFLARE_ACCOUNT_ID="$account" jq --arg openrouter "${OPENROUTER_API_KEY:+yes}" \
    --arg typesafe "${TYPESAFE_API_KEY:+yes}" '
    if (.fallback? | type) == "array" then
      .fallback |= map(if .provider == "cloudflare" then
        select((env.CLOUDFLARE_ACCOUNT_ID // "") != "") | .accountId = env.CLOUDFLARE_ACCOUNT_ID else . end)
    else . end
    | if $openrouter == "yes" and $typesafe == "" and .provider == "typesafe" then
        .provider = "openrouter" | .model = "inception/mercury-decide:free"
        | .fallback |= map(select(.provider != "typesafe"))
      else . end' "$raw" >"$tmp" || { rm -f "$raw" "$tmp"; return 1; }
  # Existing OtherSkill settings retain their local fields. Reconcile provider
  # options owned by the template without a sidecar on the keys-added run.
  if [ -f "$dest" ] && [ "$FORCE" != 1 ]; then
    jq -s --arg typesafe "${TYPESAFE_API_KEY:+yes}" '.[0] as $old | .[1] as $new | ($new * $old)
      | if ($new | has("enabledCategories") | not) and .enabledCategories ==
          ["backend","frontend/react","frontend/ui-ux","devops","testing","management"]
        then del(.enabledCategories) else . end
      | if ($new.categories? | type) == "array" then
          (($new.categories | map(.id)) as $tids
          | .categories = $new.categories + (($old.categories? | if type == "array" then . else [] end)
              | map(select(.id as $id | ($tids | index($id)) == null))))
        else . end
      | .fallback = (($old.fallback // []) | map(select(.provider != "cloudflare"))
          | if $new.provider == "openrouter" then map(select(.provider != "typesafe")) else . end)
        + ($new.fallback | map(select(.provider == "cloudflare")))
      | if $old.provider == "typesafe" and $old.model == "jev-latest" and $new.provider == "openrouter"
        then .provider = $new.provider | .model = $new.model
        elif $old.model == "inception/mercury-decide:free" and $new.provider == "typesafe" and
          $typesafe == "yes"
        then .provider = $new.provider | .model = $new.model |
          .fallback += ($new.fallback | map(select(.provider == "typesafe")))
        else . end' "$dest" "$tmp" >"$raw" \
      || { rm -f "$raw" "$tmp"; return 1; }
    place_file "$raw" "$dest" "$mode" || rc=$?
  else
    place_file "$tmp" "$dest" "$mode" || rc=$?
  fi
  rm -f "$raw" "$tmp"
  return "$rc"
}

# merge_json SRC DEST: add missing defaults, or apply managed values with --force.
# Hooks from both sources survive, including hooks from other installers.
merge_json() {
  local src=$1 dest=$2 preserve=${3:-} precedence=${4:-$FORCE} tmp new
  if keep_config_directory_symlink "$dest" || keep_config_symlink "$dest"; then return 0; fi
  if [ "$DRY_RUN" = 1 ]; then printf '  [dry-run] merge into %s\n' "$dest"; return 0; fi
  have jq || die "jq not found"
  tmp=$(mktemp); new=$(mktemp)
  case "$src" in *.tmpl) render "$src" >"$tmp" ;; *) cat "$src" >"$tmp" ;; esac
  if [ ! -f "$dest" ]; then run_install cp "$tmp" "$new"; else
    # shellcheck disable=SC2016
    install_env jq -s --arg preserve "$preserve" --arg force "$precedence" '
      .[0] as $old | .[1] as $tpl
      | (if $force == "1" then $old * $tpl else $tpl * $old end)
      | if ($old.hooks // null) != null and ($tpl.hooks // null) != null then
          .hooks = (( ($old.hooks | keys) + ($tpl.hooks | keys) | unique
                     | map({ (.): ((($old.hooks[.] // []) + ($tpl.hooks[.] // [])) | unique) }) | add ) // {})
        else . end
      | if ($old | has($preserve)) and ($preserve != "") then .[$preserve] = $old[$preserve]
        elif $preserve == "permissions" and ($old | has("permission")) then del(.permissions)
        else . end' "$dest" "$tmp" >"$new"
  fi
  rm -f "$tmp"
  # shellcheck disable=SC2016
  if [ -f "$dest" ] && install_env jq -e --slurpfile a "$new" '. == $a[0]' "$dest" >/dev/null 2>&1; then rm -f "$new"; ok "unchanged $dest"; return 0; fi
  mkdir -p "$(dirname "$dest")"
  [ -f "$dest" ] && run_install cp -p --backup=numbered --no-target-directory -- "$dest" "$dest.agent-home-bak.$AH_STAMP"
  run_install install -m 0600 "$new" "$dest"; rm -f "$new"
  ok "merged $dest"
}

# Scope private credentials to the remote operation.
git_remote() {
  local token=$1 helper=$2
  shift 2
  if [ "$DRY_RUN" = 1 ] || [ -z "$token$helper" ]; then
    run_install "$@"
  else
    # Pass the credential on a private descriptor instead of a command argument.
    # shellcheck disable=SC2016
    install_env bash -c '
      if [ "$1" = gh ]; then
        export GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=credential.https://github.com.helper GIT_CONFIG_VALUE_0=
        export GIT_CONFIG_KEY_1=credential.https://github.com.helper GIT_CONFIG_VALUE_1="!gh auth git-credential"
      fi
      shift
      IFS= read -r -d "" GH_TOKEN <&3 || exit
      if [ -n "$GH_TOKEN" ]; then export GH_TOKEN; fi
      exec 3<&-
      exec "$@"' _ "$helper" "$@" 3< <(printf '%s\0' "$token")
  fi
}

# git_checkout URL DIR REF [GH_TOKEN [gh [quiet-fetch]]]: scope private auth to fetch.
git_checkout() {
  local url=$1 dir=$2 ref=$3 token=${4:-} helper=${5:-} fetch_output=${6:-}
  if [ -e "$dir/.git" ]; then
    if [ "$DRY_RUN" = 1 ]; then
      if [[ "$ref" =~ ^[[:xdigit:]]{40}$ ]] &&
        [ "$(install_env git --no-optional-locks -C "$dir" config --local --get-all remote.origin.url 2>/dev/null)" = "$url" ] &&
        [ "$(install_env git --no-optional-locks -C "$dir" rev-parse HEAD 2>/dev/null)" = "${ref,,}" ]; then return 0; fi
    else
      local origin status
      origin=$(install_env git -C "$dir" config --local --get-all remote.origin.url) || die "$dir has no configured origin"
      [ "$origin" = "$url" ] || die "$dir has a different origin; choose a clean source directory"
      status=$(install_env git -C "$dir" status --porcelain) || die "cannot inspect $dir"
      [ -z "$status" ] || die "$dir has local changes; use a clean source checkout"
      if [[ "$ref" =~ ^[[:xdigit:]]{40}$ ]] &&
        [ "$(install_env git -C "$dir" rev-parse HEAD 2>/dev/null)" = "${ref,,}" ]; then return 0; fi
    fi
  else
    if [ -d "$dir" ] && [ "$DRY_RUN" != 1 ]; then
      local children
      children=$(find "$dir" -mindepth 1 -maxdepth 1 -print -quit) || die "cannot inspect $dir"
      [ -z "$children" ] || die "$dir is not an empty source directory"
    fi
    run_install git init --quiet -- "$dir" || return
    run_install git -C "$dir" remote add -- origin "$url" || return
  fi
  local -a fetch=(git -C "$dir" fetch --quiet --no-tags -- origin "$ref")
  (
    if [ "$fetch_output" = quiet-fetch ]; then exec 2>/dev/null; fi
    git_remote "$token" "$helper" "${fetch[@]}"
  ) || return
  run_install git -C "$dir" checkout --quiet --detach FETCH_HEAD
}

# tool_field NAME FIELD: read a field of manifest/tools.json.
tool_field() { jq -r --arg n "$1" --arg f "$2" '.tools[] | select(.name==$n) | .[$f] // empty' "$AH_ROOT/manifest/tools.json"; }

# Emit the concrete version, followed by release metadata for verified downloads.
resolve_version() {
  local name=$1 pin version repo tag=v release='' arch url cmd
  pin=$(tool_field "$name" version) || return
  if [ "$DRY_RUN" = 1 ]; then printf '%s\n' "$pin"; return; fi
  case "$name" in
    so|tokimi|otherskill)
      version=$pin
      if [ "$pin" = latest ]; then
        version=$(GIT_TERMINAL_PROMPT=0 git_remote "${3:-}" "${4:-}" git ls-remote -- "$2" HEAD 2>/dev/null) || return
        version=${version%%[[:space:]]*}
      fi
      [[ "$version" =~ ^[[:xdigit:]]{40}$ ]] || return 1
      printf '%s\n' "${version,,}"
      return ;;
    agy)
      [ "$(linux_libc)" = gnu ] || { warn 'agy requires glibc'; return 1; }
      case "$(uname -m)" in
        x86_64|amd64) arch=amd64 ;;
        aarch64|arm64) arch=arm64 ;;
        *) return 1 ;;
      esac
      url="https://antigravity-cli-auto-updater-974169037036.us-central1.run.app/manifests/linux_$arch.json"
      release=$(install_env curl -fsS "$url") || return
      version=$(jq -er '.version' <<<"$release") || return ;;
    orca-ide|gitleaks|uv)
      case "$name" in
        orca-ide) repo=stablyai/orca ;;
        gitleaks) repo=gitleaks/gitleaks ;;
        uv) repo=astral-sh/uv; tag='' ;;
      esac
      url="https://api.github.com/repos/$repo/releases"
      if [ "$pin" = latest ]; then url+=/latest; else url+="/tags/$tag$pin"; fi
      if [ -n "${GH_TOKEN:-}" ]; then
        release=$(install_env curl -fsS -H @- "$url" <<<"Authorization: Bearer $GH_TOKEN") || return
      else
        release=$(install_env curl -fsS "$url") || return
      fi
      version=$(jq -er '.tag_name' <<<"$release") || return
      version=${version#"$tag"} ;;
    *)
      version=$pin
      if [ "$pin" = latest ]; then
        cmd=$(tool_field "$name" install) || return
        version=$(install_env npm view "${cmd##* }" version) || return
      fi ;;
  esac
  [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || return 1
  [ "$pin" = latest ] || [ "$version" = "$pin" ] || return 1
  printf '%s\n%s\n' "$version" "$release"
}

download_github() {
  local release=$1 asset=$2 dest=$3 digest url
  digest=$(jq -er --arg asset "$asset" '.assets[] | select(.name == $asset) | .digest' <<<"$release") || return
  [[ "$digest" =~ ^sha256:[[:xdigit:]]{64}$ ]] || return 1
  url=$(jq -er --arg asset "$asset" '.assets[] | select(.name == $asset) | .browser_download_url' <<<"$release") || return
  [[ "$url" == https://* ]] || return 1
  download_verified "$url" "$dest" "${digest#sha256:}"
}

at_pinned_version() {
  local current=$1 pin=$2 version=$3
  [[ "$current" =~ [0-9]+\.[0-9]+\.[0-9]+ ]] || return 1
  current=${BASH_REMATCH[0]}
  [ "$current" = "$version" ] || { [ "$pin" = latest ] && printf '%s\n' "$version" "$current" | sort -VC; }
}

is_arch() { [ -f /etc/arch-release ]; }

linux_libc() {
  if [ "$DRY_RUN" = 1 ]; then
    if compgen -G '/lib/ld-musl-*.so.1' >/dev/null; then printf '%s\n' musl; else printf '%s\n' gnu; fi
    return
  fi
  case "$(ldd --version 2>&1 || true)" in
    *musl*) printf '%s\n' musl ;;
    *) printf '%s\n' gnu ;;
  esac
}

# install_tool NAME: install a manifest tool unless already at its pin
# (or, for unpinned tools, present at all). Prefers the `arch` command on Arch.
install_tool() {
  local name=$1 pin check cmd version='' release='' current='' present=0
  pin=$(tool_field "$name" version); check=$(tool_field "$name" check)
  if [ "$DRY_RUN" = 1 ]; then
    if [ -n "$check" ] && have "${check%% *}"; then
      if [ -n "$pin" ]; then log "would install $name ($pin) if the installed version differs"
      else ok "$name present"
      fi
      return 0
    fi
  elif [ -n "$check" ] && current=$(install_env bash -c "$check" 2>/dev/null); then
    present=1
    if [ -z "$pin" ]; then ok "$name already installed"; return 0; fi
    if [ "$pin" = latest ] && [[ ! "$current" =~ [0-9]+\.[0-9]+\.[0-9]+ ]]; then
      warn "cannot determine installed $name version; keeping it"
      return 0
    fi
  fi
  if [ -n "$pin" ]; then
    if ! release=$(resolve_version "$name"); then
      if [ "$present" = 1 ]; then warn "cannot resolve $name $pin; keeping installed version"; return 0; fi
      die "cannot resolve $name $pin"
    fi
    version=${release%%$'\n'*}
    release=${release#*$'\n'}
    if [ "$present" = 1 ] && at_pinned_version "$current" "$pin" "$version"; then
      ok "$name already installed"; return 0
    fi
  fi
  cmd=$(tool_field "$name" install)
  if [ -z "$pin" ] && is_arch && [ -n "$(tool_field "$name" arch)" ]; then cmd=$(tool_field "$name" arch); fi
  if [[ "$cmd" == npm\ install\ * && -n "$version" ]]; then cmd+="@$version"; fi
  local -a command=(run_sh "$cmd")
  if [ "$cmd" = builtin ]; then
    local installer="install_${name//-/_}"
    declare -F "$installer" >/dev/null || die "install_tool: $name is installed by its component"
    if [ -n "$version" ] && [ "$DRY_RUN" = 1 ]; then log "would install $name ($version)"; return 0; fi
    command=("$installer" "$version" "$release")
  fi
  if [[ "$cmd" == sudo\ * ]] && [ "${ALLOW_SYSTEM_PACKAGES:-0}" != 1 ]; then
    [ "$DRY_RUN" = 1 ] || die "install $name manually or rerun with --allow-system-packages"
    warn "installing $name requires --allow-system-packages"
  fi
  log "install $name ${version:+($version)}"
  if ! "${command[@]}"; then
    if [ "$present" = 1 ]; then
      warn "$(redact "$name upgrade to ${version:-pin} failed; keeping ${current:-installed version}")"
    else
      die "failed to install $name${version:+ ($version)}"
    fi
  elif [ "$DRY_RUN" != 1 ] && [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] && [ -n "$check" ]; then
    hash -r
    current=$(install_env bash -c "$check" 2>/dev/null) || :
    if ! at_pinned_version "$current" "$pin" "$version"; then
      local path
      # shellcheck disable=SC2016
      path=$(install_env bash -c 'command -v "$1"' _ "${check%% *}") || path=unknown
      warn "$name: ${current:-unknown} at $path hides the new copy in $AH_BIN_DIR; update or remove it"
    fi
  fi
}

# systemd_user_enable UNIT: daemon-reload + enable --now, skipped when no user bus (containers).
systemd_user_enable() {
  if keep_config_directory_symlink "$XDG_CONFIG_HOME/systemd/user/$1"; then return 0; fi
  if [ "$DRY_RUN" != 1 ] && ! install_env systemctl --user show-environment >/dev/null 2>&1; then
    warn "no systemd user session; enable $1 later with: systemctl --user enable --now $1"; return 0
  fi
  if [ "$DRY_RUN" != 1 ] && [ "${2:-}" != restart ] &&
    install_env systemctl --user is-enabled --quiet "$1" && install_env systemctl --user is-active --quiet "$1"; then return 0; fi
  run_install systemctl --user daemon-reload
  run_install systemctl --user enable --now "$1"
  if [ "$DRY_RUN" != 1 ] && [ "${2:-}" = restart ]; then run_install systemctl --user restart "$1"; fi
}

integration_current() {
  [ "$DRY_RUN" != 1 ] && [ "$FORCE" != 1 ] &&
    [ -f "$XDG_DATA_HOME/agent-home/$1" ] && [ "$(cat "$XDG_DATA_HOME/agent-home/$1")" = "$2" ]
}

record_integration() (
  local dest=$XDG_DATA_HOME/agent-home/$1 tmp
  [ "$DRY_RUN" != 1 ] || return 0
  if keep_config_directory_symlink "$dest" || keep_config_symlink "$dest"; then return 0; fi
  tmp=$(mktemp)
  trap 'rm -f -- "$tmp"' EXIT
  printf '%s\n' "$2" >"$tmp"
  place_config_file "$tmp" "$dest"
)

# Read supported .env settings without passing provider credentials to child processes.
load_env() {
  local f=${1:-$AH_ROOT/.env} line k val
  local secrets
  read -ra secrets <<< "$AH_SECRET_VARS"
  export -n "${secrets[@]}"
  [ -f "$f" ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    line=${line%$'\r'}
    [[ "$line" =~ ^[[:space:]]*(#.*)?$ ]] && continue
    [[ "$line" == *=* ]] || die 'expected KEY=VALUE in .env'
    k=${line%%=*}
    case " $AH_SECRET_VARS $AH_SETUP_OPTIONS " in
      *" $k "*) ;;
      *) die 'unsupported variable in .env (see .env.example)' ;;
    esac
    [[ "$k" =~ ^[A-Z_][A-Z0-9_]*$ ]] || die 'invalid variable name in .env'
    [ -n "${!k+x}" ] && continue
    val=${line#*=}
    # shellcheck disable=SC2088
    case "$val" in '~/'*) val="$HOME/${val#\~/}" ;; esac
    printf -v "$k" '%s' "$val"
  done <"$f"
}

# component_tools C: names of manifest tools owned by component C.
component_tools() { jq -r --arg c "$1" '.tools[] | select(.component==$c) | .name' "$AH_ROOT/manifest/tools.json"; }

# install_component_tools C: install each tool managed by component C.
install_component_tools() {
  local t
  for t in $(component_tools "$1"); do install_tool "$t"; done
}

# write_secret_env FILE VAR...: write VAR=value lines (0600) for vars that are set.
write_secret_env() {
  local f=$1 v body=''; shift
  if keep_config_directory_symlink "$f" || keep_config_symlink "$f"; then return 0; fi
  for v in "$@"; do [ -n "${!v:-}" ] && body+="$v=${!v}"$'\n'; done
  if [ -z "$body" ]; then warn "none of $* set; skipping $f"; return 0; fi
  if [ "$DRY_RUN" = 1 ]; then printf '  [dry-run] write %s (0600) with %s\n' "$f" "$*"; return 0; fi
  mkdir -p "$(dirname "$f")"
  if [ ! -L "$f" ] && [ -f "$f" ] && [ "$(cat "$f")"$'\n' = "$body" ]; then
    chmod 0600 -- "$f"
    ok "unchanged $f"
    return 0
  fi
  backup "$f"
  ( umask 077; printf '%s' "$body" >"$f" )
  ok "wrote $f"
}
