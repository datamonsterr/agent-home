# shellcheck shell=bash
# Skill bank: restore every skill in skills/manifest.json into the OtherSkill bank.
#   vendor    -> copied from skills/bank/<name> in this repo
#   fetch     -> fetched from upstream at the pinned commit SHA (third-party, not vendored)
#   installer -> installed by its tool (so install, orca skills install, ...); nothing to do here
_SKILLS_CACHE_DIR=''
_skills_cleanup() { if [ -n "${_SKILLS_CACHE_DIR:-}" ]; then rm -rf "$_SKILLS_CACHE_DIR"; fi; }

main() {
  local m=$AH_ROOT/skills/manifest.json bank=${OTHERSKILL_BANK_PATH:-$XDG_DATA_HOME/otherskill/bank}
  local os_cmd=()
  if have otherskill; then os_cmd=(otherskill)
  elif [ -x "$XDG_DATA_HOME/otherskill/bin/otherskill" ]; then os_cmd=("$XDG_DATA_HOME/otherskill/bin/otherskill")
  elif [ -x "$AH_BIN_DIR/otherskill" ]; then os_cmd=("$AH_BIN_DIR/otherskill")
  else os_cmd=(bun "$AH_SRC_DIR/other-skill/otherskill.ts")
  fi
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
          run "${os_cmd[@]}" add "$path" --category "$c" --home "$HOME" ;;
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
            run_install git -C "$repo_dir" init --quiet
            run_install git -C "$repo_dir" fetch --quiet --depth 1 "$upstream" "$ref"
            run_install git -C "$repo_dir" -c advice.detachedHead=false checkout --quiet FETCH_HEAD
            fetched_repos[$key]=$repo_dir
          fi
          src_path=${fetched_repos[$key]}
          [ -n "$subpath" ] && src_path="$src_path/$subpath"
          if [ "$DRY_RUN" != 1 ] && [ -n "$subpath" ] && [ -d "$src_path" ]; then
            for lf in LICENSE LICENSE.txt LICENSE.md NOTICE NOTICE.txt; do
              [ -f "${fetched_repos[$key]}/$lf" ] && [ ! -f "$src_path/$lf" ] && cp "${fetched_repos[$key]}/$lf" "$src_path/$lf"
            done
          fi
          run "${os_cmd[@]}" add "$src_path" --category "$c" --home "$HOME" ;;
        *) continue ;;
      esac
      n=$((n + 1))
    done
  done < <(jq -c '.skills[]' "$m")
  ok "$n skill installs queued"
  # Bot-local skills are restored by the orca-bots component.
}
