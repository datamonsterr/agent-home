# shellcheck shell=bash
# Skill bank: restore every skill in skills/manifest.json into the OtherSkill bank.
#   vendor    -> copied from skills/bank/<name> in this repo
#   fetch     -> fetched from upstream at the pinned commit SHA (third-party, not vendored)
#   installer -> installed by its tool (so install, orca skills install, ...); nothing to do here
_SKILLS_CACHE_DIR=''
_skills_cleanup() { if [ -n "${_SKILLS_CACHE_DIR:-}" ]; then rm -rf "$_SKILLS_CACHE_DIR"; fi; }

link_core_skills() {
  local name src file
  for name in orca-cli orchestration use-so-mcp so-cli so-config so-orca use-otherskill tokenimum orca-artifacts; do
    src=$HOME/.agents/skills/$name
    [ -f "$src/SKILL.md" ] || continue
    if [ ! -f "$HOME/.claude/skills/$name/SKILL.md" ]; then
      place_link "$src" "$HOME/.claude/skills/$name"
    fi
    while IFS= read -r -d '' file; do
      place_file "$file" "$HOME/.gemini/skills/$name/${file#"$src"/}"
    done < <(find -H "$src" -type f -print0)
  done
}

skills_os_cmd() {
  if have otherskill; then os_cmd=(otherskill)
  elif [ -x "$XDG_DATA_HOME/otherskill/bin/otherskill" ]; then os_cmd=("$XDG_DATA_HOME/otherskill/bin/otherskill")
  elif [ -x "$AH_BIN_DIR/otherskill" ]; then os_cmd=("$AH_BIN_DIR/otherskill")
  else os_cmd=(bun "$AH_SRC_DIR/other-skill/otherskill.ts")
  fi
}

skills_add() {
  local path=$1 os_cmd=()
  shift
  skills_os_cmd
  run "${os_cmd[@]}" add "$path" "$@" --home "$HOME" --scope global
}

# `otherskill add --category` only adds copies; it never removes a copy filed
# under a category the manifest no longer lists (OtherSkill has no remove
# command). Delete those stale copies of manifest-managed skills so the bank
# converges to skills/manifest.json. Skills the manifest does not know are kept.
skills_prune_stale() {
  local m=$AH_ROOT/skills/manifest.json bank=${OTHERSKILL_BANK_PATH:-$XDG_DATA_HOME/otherskill/bank}
  local os_cmd=() listing stale file dir parent
  skills_os_cmd
  if ! listing=$(timeout 10 "${os_cmd[@]}" list --scope global --home "$HOME" 2>/dev/null); then
    warn "OtherSkill bank unavailable; skipping stale category cleanup"; return 0
  fi
  stale=$(jq -r --slurpfile m "$m" '
    ([$m[0].skills[] | select(.categories | length > 0) | {key: .name, value: .categories}] | from_entries) as $want
    | .[] | select($want[.name] != null and (.category as $c | $want[.name] | index($c) == null)) | .path
  ' <<<"$listing" 2>/dev/null) || { warn "could not read OtherSkill bank; skipping stale category cleanup"; return 0; }
  while IFS= read -r file; do
    [ -n "$file" ] || continue
    dir=${file%/SKILL.md}
    case "$dir" in "$bank"/*/*--*) ;; *) warn "not pruning unexpected bank path $dir"; continue ;; esac
    if [ "$DRY_RUN" = 1 ]; then log "would remove stale bank copy ${dir#"$bank"/}"; continue; fi
    rm -rf -- "$dir"
    parent=${dir%/*}
    while [ "$parent" != "$bank" ] && rmdir "$parent" 2>/dev/null; do parent=${parent%/*}; done
    ok "removed stale bank copy ${dir#"$bank"/}"
  done <<<"$stale"
}

main() {
  local m=$AH_ROOT/skills/manifest.json bank=${OTHERSKILL_BANK_PATH:-$XDG_DATA_HOME/otherskill/bank}
  trap _skills_cleanup EXIT
  declare -A fetched_repos=()
  local n=0 repo_idx=0 row name action cats path upstream subpath ref c key repo_dir src_path lf
  while IFS= read -r row; do
    name=$(jq -r .name <<<"$row"); action=$(jq -r .action <<<"$row")
    cats=$(jq -r '.categories | join(" ")' <<<"$row")
    [ -n "$cats" ] || continue   # bot-only or installer skills carry no bank category
    for c in $cats; do
      if compgen -G "$bank/$c/$name--*/SKILL.md" >/dev/null; then ok "bank has $c/$name"; continue; fi
      case "$action" in
        vendor)
          path=$AH_ROOT/$(jq -r .path <<<"$row")
          skills_add "$path" --category "$c" ;;
        orca-bundle)
          if [ "$DRY_RUN" = 1 ]; then
            run orca-ide skills get "$name" --full
          else
            [ -n "$_SKILLS_CACHE_DIR" ] || _SKILLS_CACHE_DIR=$(mktemp -d)
            path=$_SKILLS_CACHE_DIR/$name
            mkdir -p "$path"
            orca-ide skills get "$name" --full --json | jq -er '.markdown' >"$path/SKILL.md"
            skills_add "$path" --category "$c"
          fi
          ;;
        fetch)
          upstream=$(jq -r .upstream <<<"$row"); subpath=$(jq -r '.subpath // ""' <<<"$row"); ref=$(jq -r '.ref // "HEAD"' <<<"$row")
          key="$upstream@$ref"
          if [ -z "${fetched_repos[$key]:-}" ]; then
            repo_idx=$((repo_idx + 1))
            if [ "$DRY_RUN" = 1 ]; then
              repo_dir="/tmp/agent-home-skills-dryrun/repo-$repo_idx"
            else
              [ -n "$_SKILLS_CACHE_DIR" ] || _SKILLS_CACHE_DIR=$(mktemp -d)
              repo_dir="$_SKILLS_CACHE_DIR/repo-$repo_idx"
            fi
            run mkdir -p "$repo_dir"
            run git -C "$repo_dir" init --quiet
            run git -C "$repo_dir" fetch --quiet --depth 1 "$upstream" "$ref"
            run git -C "$repo_dir" -c advice.detachedHead=false checkout --quiet FETCH_HEAD
            fetched_repos[$key]=$repo_dir
          fi
          src_path=${fetched_repos[$key]}
          [ -n "$subpath" ] && src_path="$src_path/$subpath"
          if [ "$DRY_RUN" != 1 ] && [ -n "$subpath" ] && [ -d "$src_path" ]; then
            for lf in LICENSE LICENSE.txt LICENSE.md NOTICE NOTICE.txt; do
              [ -f "${fetched_repos[$key]}/$lf" ] && [ ! -f "$src_path/$lf" ] && cp "${fetched_repos[$key]}/$lf" "$src_path/$lf"
            done
          fi
          skills_add "$src_path" --category "$c" ;;
        *) continue ;;
      esac
      n=$((n + 1))
    done
  done < <(jq -c '.skills[]' "$m")
  ok "$n skill installs queued"
  skills_prune_stale
  link_core_skills
}
