# shellcheck shell=bash
# Shared helpers for setup.sh and components/*.sh.
# Every state-changing action goes through `run` or one of the place_* helpers,
# so --dry-run prints the plan and changes nothing.

: "${AH_ROOT:?AH_ROOT must be set}"
: "${DRY_RUN:=0}"
: "${FORCE:=0}"
: "${AH_STAMP:=$(date +%Y%m%d-%H%M%S)}"
: "${XDG_CONFIG_HOME:=$HOME/.config}"
: "${XDG_DATA_HOME:=$HOME/.local/share}"
: "${AH_BIN_DIR:=$HOME/.local/bin}"
: "${AH_SRC_DIR:=$HOME/dev}"
export XDG_CONFIG_HOME XDG_DATA_HOME AH_BIN_DIR AH_SRC_DIR

# Ensure tools installed by earlier components are immediately discoverable.
for _p in "$AH_BIN_DIR" "$HOME/.cargo/bin" "$HOME/.bun/bin" "$HOME/.local/share/mise/shims" "$XDG_DATA_HOME/otherskill/bin"; do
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

AH_SECRET_VARS='OPENROUTER_API_KEY CONTEXT7_API_KEY ZAI_API_KEY TYPESAFE_API_KEY OXIONAI_API_KEY HF_TOKEN GH_TOKEN CLOUDFLARE_ACCOUNT_ID CLOUDFLARE_API_TOKEN'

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

# run_sh 'shell string': same as run, for pipelines (curl | sh).
run_sh() {
  if [ "$DRY_RUN" = 1 ]; then printf '  [dry-run] %s\n' "$(redact "$1")"; return 0; fi
  bash -o pipefail -c "$1"
}

# backup PATH: move an existing file/link aside with a timestamped suffix.
backup() {
  local p=$1
  [ -e "$p" ] || [ -L "$p" ] || return 0
  run mv "$p" "$p.agent-home-bak.$AH_STAMP"
  warn "backed up $p -> $p.agent-home-bak.$AH_STAMP"
}

# place_link SRC DEST: symlink DEST -> SRC (repo file). Backs up anything else at DEST.
place_link() {
  local src=$1 dest=$2
  if [ -L "$dest" ] && [ "$(readlink "$dest")" = "$src" ]; then ok "linked $dest"; return 0; fi
  run mkdir -p "$(dirname "$dest")"
  backup "$dest"
  run ln -s "$src" "$dest"
  ok "link $dest -> $src"
}

# Variables allowed in templates. Only these are substituted; any other `$`
# text (shell snippets inside JSON, etc.) is left untouched.
# shellcheck disable=SC2016
AH_TEMPLATE_VARS='${HOME} ${AH_BIN_DIR} ${AH_SRC_DIR} ${XDG_CONFIG_HOME} ${XDG_DATA_HOME} ${OPENROUTER_API_KEY} ${CONTEXT7_API_KEY} ${ZAI_API_KEY} ${TYPESAFE_API_KEY} ${OXIONAI_API_KEY} ${HF_TOKEN} ${CLOUDFLARE_ACCOUNT_ID} ${CLOUDFLARE_API_TOKEN} ${RESTIC_PASSWORD_FILE} ${RESTIC_LOCAL_REPO} ${RESTIC_OFFSITE_REPO}'

# render TEMPLATE: print the template with allowed ${VARS} substituted.
render() {
  have envsubst || die "envsubst not found (install gettext)"
  envsubst "$AH_TEMPLATE_VARS" <"$1"
}

# place_file SRC DEST [MODE]: copy (rendering *.tmpl) to DEST.
# Same content -> no-op. Different content -> backup, then write.
place_file() {
  local src=$1 dest=$2 mode=${3:-0644} tmp
  if [ "$DRY_RUN" = 1 ] && [ ! -f "$src" ]; then
    printf '  [dry-run] install %s from %s\n' "$dest" "$src"
    return 0
  fi
  tmp=$(mktemp)
  case "$src" in *.tmpl) render "$src" >"$tmp" ;; *) cat "$src" >"$tmp" ;; esac
  if [ -f "$dest" ] && cmp -s "$tmp" "$dest"; then rm -f "$tmp"; ok "unchanged $dest"; return 0; fi
  if [ "$DRY_RUN" = 1 ]; then
    printf '  [dry-run] write %s (%s)\n' "$dest" "$([ -e "$dest" ] && echo "replace, with backup" || echo new)"
    rm -f "$tmp"; return 0
  fi
  mkdir -p "$(dirname "$dest")"
  backup "$dest"
  install -m "$mode" "$tmp" "$dest"
  rm -f "$tmp"
  ok "wrote $dest"
}

# place_once SRC DEST [MODE]: for files the tools themselves keep editing
# (codex config.toml, ...). Absent -> write. Present and different -> write
# DEST.agent-home next to it for a manual merge, unless --force.
place_once() {
  local src=$1 dest=$2 mode=${3:-0644}
  if [ ! -e "$dest" ] || [ "$FORCE" = 1 ]; then place_file "$src" "$dest" "$mode"; return; fi
  local tmp; tmp=$(mktemp)
  case "$src" in *.tmpl) render "$src" >"$tmp" ;; *) cat "$src" >"$tmp" ;; esac
  if cmp -s "$tmp" "$dest"; then rm -f "$tmp"; ok "unchanged $dest"; return 0; fi
  if [ -f "$dest.agent-home" ] && cmp -s "$tmp" "$dest.agent-home"; then
    rm -f "$tmp"; warn "$dest differs; merge existing $dest.agent-home or use --force"; return 0
  fi
  if [ "$DRY_RUN" = 1 ]; then printf '  [dry-run] keep %s, write %s.agent-home for manual merge\n' "$dest" "$dest"; rm -f "$tmp"; return 0; fi
  install -m "$mode" "$tmp" "$dest.agent-home"; rm -f "$tmp"
  warn "$dest exists and differs; wrote $dest.agent-home (merge by hand or rerun with --force)"
}

# Apply credential-dependent routing settings while preserving local options.
place_otherskill_config() {
  local src=$1 dest=$2 mode=${3:-0600} raw tmp rc=0 account=${CLOUDFLARE_ACCOUNT_ID:-}
  if [ -n "$account" ] && [[ ! "$account" =~ ^[a-fA-F0-9]{32}$ ]]; then
    warn "CLOUDFLARE_ACCOUNT_ID must be 32 hex characters; skipping OtherSkill Cloudflare routing"
    account=''
  fi
  have jq || die "jq not found"
  raw=$(mktemp)
  tmp=$(mktemp)
  case "$src" in *.tmpl) render "$src" >"$raw" ;; *) cat "$src" >"$raw" ;; esac || { rm -f "$raw" "$tmp"; return 1; }
  jq --arg account "$account" --arg openrouter "${OPENROUTER_API_KEY:+yes}" \
    --arg typesafe "${TYPESAFE_API_KEY:+yes}" '
    if (.fallback? | type) == "array" then
      .fallback |= map(if .provider == "cloudflare" then
        select($account != "") | .accountId = $account else . end)
    else . end
    | if $openrouter == "yes" and $typesafe == "" and .provider == "typesafe" then
        .provider = "openrouter" | .model = "inception/mercury-decide:free"
        | .fallback |= map(select(.provider != "typesafe"))
      else . end' "$raw" >"$tmp" || { rm -f "$raw" "$tmp"; return 1; }
  # Existing OtherSkill settings retain their local fields. Reconcile provider
  # options owned by the template without a sidecar on the keys-added run.
  if [ -f "$dest" ] && [ "$FORCE" != 1 ]; then
    jq -s '.[0] as $old | .[1] as $new | ($new * $old)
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
      | if $old.provider == "typesafe" and $new.provider == "openrouter"
        then .provider = $new.provider | .model = $new.model
        elif $old.model == "inception/mercury-decide:free" and $new.provider == "typesafe" and
          (env.TYPESAFE_API_KEY // "" | length > 0)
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

# merge_json SRC DEST: deep-merge rendered SRC into existing DEST (SRC wins on
# scalars/objects). For `hooks.<event>` arrays, entries are unioned so hooks
# added by other installers (Orca, tokenimum, OtherSkill) survive.
merge_json() {
  local src=$1 dest=$2 tmp new
  have jq || die "jq not found"
  tmp=$(mktemp); new=$(mktemp)
  case "$src" in *.tmpl) render "$src" >"$tmp" ;; *) cat "$src" >"$tmp" ;; esac
  if [ ! -f "$dest" ]; then cp "$tmp" "$new"; else
    jq -s '
      .[0] as $old | .[1] as $tpl
      | ($old * $tpl)
      | if ($old.hooks // null) != null and ($tpl.hooks // null) != null then
          .hooks = (( ($old.hooks | keys) + ($tpl.hooks | keys) | unique
                     | map({ (.): ((($old.hooks[.] // []) + ($tpl.hooks[.] // [])) | unique) }) | add ) // {})
        else . end' "$dest" "$tmp" >"$new"
  fi
  rm -f "$tmp"
  if [ -f "$dest" ] && jq -e --slurpfile a "$new" '. == $a[0]' "$dest" >/dev/null 2>&1; then rm -f "$new"; ok "unchanged $dest"; return 0; fi
  if [ "$DRY_RUN" = 1 ]; then printf '  [dry-run] merge into %s\n' "$dest"; rm -f "$new"; return 0; fi
  mkdir -p "$(dirname "$dest")"
  [ -f "$dest" ] && run cp -p "$dest" "$dest.agent-home-bak.$AH_STAMP"
  install -m 0600 "$new" "$dest"; rm -f "$new"
  ok "merged $dest"
}

# git_checkout URL DIR REF: clone or fast-forward DIR to REF (tag, branch or sha).
git_checkout() {
  local url=$1 dir=$2 ref=$3
  if [ "$DRY_RUN" != 1 ] && [[ "$ref" =~ ^[a-f0-9]{40}$ ]] &&
    [ "$(git -C "$dir" rev-parse HEAD 2>/dev/null)" = "$ref" ]; then return 0; fi
  if [ -d "$dir/.git" ]; then
    run git -C "$dir" fetch --tags --quiet origin || return
  else
    run mkdir -p "$(dirname "$dir")" || return
    run git clone --quiet "$url" "$dir" || return
  fi
  if [ "$DRY_RUN" != 1 ] && [ -n "$(git -C "$dir" status --porcelain 2>/dev/null)" ]; then
    warn "$dir has local changes; leaving it at its current commit"; return 0
  fi
  run git -C "$dir" -c advice.detachedHead=false checkout --quiet "$ref"
}

# tool_field NAME FIELD: read a field of manifest/tools.json.
tool_field() { jq -r --arg n "$1" --arg f "$2" '.tools[] | select(.name==$n) | .[$f] // empty' "$AH_ROOT/manifest/tools.json"; }

# at_pinned_version NAME: return 0 when `check` output contains the pinned version.
at_pinned_version() {
  local name=$1 pin cmd out
  pin=$(tool_field "$name" version); cmd=$(tool_field "$name" check)
  [ -n "$cmd" ] && [ -n "$pin" ] || return 1
  [ "$DRY_RUN" != 1 ] || return 1
  out=$(bash -c "$cmd" 2>/dev/null | head -1) || return 1
  case "$out" in *"$pin"*) ok "$name $pin already installed"; return 0 ;; esac
  return 1
}

is_arch() { [ -f /etc/arch-release ]; }

# install_tool NAME: install a manifest tool unless already at its pin
# (or, for unpinned tools, present at all). Prefers the `arch` command on Arch.
install_tool() {
  local name=$1 pin check cmd current='' present=0
  pin=$(tool_field "$name" version); check=$(tool_field "$name" check)
  if [ -z "$pin" ]; then
    if [ "$DRY_RUN" = 1 ]; then
      if have "${check%% *}"; then ok "$name present"; return 0; fi
    elif bash -c "$check" >/dev/null 2>&1; then
      ok "$name present"; return 0
    fi
  fi
  at_pinned_version "$name" && return 0
  if [ "$DRY_RUN" != 1 ] && [ -n "$check" ] && current=$(bash -c "$check" 2>/dev/null); then
    present=1
    current=${current%%$'\n'*}
  fi
  cmd=$(tool_field "$name" install)
  if is_arch && [ -n "$(tool_field "$name" arch)" ]; then cmd=$(tool_field "$name" arch); fi
  [ "$cmd" = builtin ] && die "install_tool: $name is installed by its component"
  log "install $name ${pin:+($pin)}"
  if ! run_sh "$cmd"; then
    if [ "$present" = 1 ]; then
      warn "$name upgrade to ${pin:-pin} failed; keeping ${current:-installed version}"
      return 0
    fi
    die "failed to install $name${pin:+ ($pin)}"
  fi
}

# systemd_user_enable UNIT: daemon-reload + enable --now, skipped when no user bus (containers).
systemd_user_enable() {
  if [ "$DRY_RUN" != 1 ] && ! systemctl --user show-environment >/dev/null 2>&1; then
    warn "no systemd user session; enable $1 later with: systemctl --user enable --now $1"; return 0
  fi
  if [ "$DRY_RUN" != 1 ] && [ "${2:-}" != restart ] &&
    systemctl --user is-enabled --quiet "$1" && systemctl --user is-active --quiet "$1"; then return 0; fi
  run systemctl --user daemon-reload
  run systemctl --user enable --now "$1"
  if [ "$DRY_RUN" != 1 ] && [ "${2:-}" = restart ]; then run systemctl --user restart "$1"; fi
}

integration_current() {
  [ "$DRY_RUN" != 1 ] && [ "$FORCE" != 1 ] &&
    [ -f "$XDG_DATA_HOME/agent-home/$1" ] &&
    [ "$(cat "$XDG_DATA_HOME/agent-home/$1")" = "$2" ]
}

record_integration() {
  [ "$DRY_RUN" != 1 ] || return 0
  local tmp
  tmp=$(mktemp)
  printf '%s\n' "$2" >"$tmp"
  place_file "$tmp" "$XDG_DATA_HOME/agent-home/$1"
  rm -f "$tmp"
}

# load .env (KEY=VALUE lines) if present, without overriding the environment.
load_env() {
  local f=${1:-$AH_ROOT/.env} line k val
  [ -f "$f" ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    line=${line%$'\r'}
    [[ "$line" =~ ^[[:space:]]*(#|$) ]] && continue
    line=${line#export }
    [[ "$line" =~ ^[a-zA-Z_][a-zA-Z_0-9]*= ]] || die "invalid .env assignment"
    k=${line%%=*}
    [ -n "${!k+x}" ] && continue
    val=${line#*=}
    case "$val" in \"*\") val=${val:1:-1} ;; \'*\') val=${val:1:-1} ;; esac
    # shellcheck disable=SC2088
    case "$val" in '~/'*) val="$HOME/${val#\~/}" ;; esac
    export "$k=$val"
  done <"$f"
}

# component_tools C: names of manifest tools owned by component C.
component_tools() { jq -r --arg c "$1" '.tools[] | select(.component==$c) | .name' "$AH_ROOT/manifest/tools.json"; }

# install_component_tools C: install_tool for each tool of component C, skipping `builtin` ones.
install_component_tools() {
  local t
  for t in $(component_tools "$1"); do
    [ "$(tool_field "$t" install)" = builtin ] && continue
    install_tool "$t"
  done
}

# write_secret_env FILE VAR...: write VAR=value lines (0600) for vars that are set.
write_secret_env() {
  local f=$1 v body=''; shift
  for v in "$@"; do [ -n "${!v:-}" ] && body+="$v=${!v}"$'\n'; done
  if [ -z "$body" ]; then warn "none of $* set; skipping $f"; return 0; fi
  if [ -f "$f" ] && [ "$(cat "$f")"$'\n' = "$body" ]; then ok "unchanged $f"; return 0; fi
  if [ "$DRY_RUN" = 1 ]; then printf '  [dry-run] write %s (0600) with %s\n' "$f" "$*"; return 0; fi
  mkdir -p "$(dirname "$f")"
  backup "$f"
  ( umask 077; printf '%s' "$body" >"$f" )
  ok "wrote $f"
}
