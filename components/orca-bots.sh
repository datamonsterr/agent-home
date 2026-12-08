# shellcheck shell=bash
# Bot data lives on the local Orca host. Orca owns bot creation and runtime state.

copy_skill_tree() {
  local source=$1 target=$2 file
  while IFS= read -r -d '' file; do
    place_config_file "$file" "$target/${file#"$source"/}"
  done < <(find -H "$source" -type f ! -name .otherskill.json -print0)
}

restore_bot_skills() {
  local source=$1 dest=$2 name dir
  local bank=${OTHERSKILL_BANK_PATH:-$XDG_DATA_HOME/otherskill/bank}
  place_config_file "$source/skills.txt" "$dest/skills.txt"
  while IFS= read -r name || [ -n "$name" ]; do
    [[ "$name" =~ ^[a-z0-9][a-z0-9-]*$ ]] || continue
    if [ -f "$source/skills/$name/SKILL.md" ]; then
      dir=$source/skills/$name
    elif [ -f "$HOME/.agents/skills/$name/SKILL.md" ]; then
      dir=$HOME/.agents/skills/$name
    else
      dir=$(find "$bank" -path "*/$name--*/SKILL.md" -print -quit 2>/dev/null || true)
      dir=${dir%/SKILL.md}
    fi
    if [ -n "$dir" ]; then
      copy_skill_tree "$dir" "$dest/skills/$name"
    elif [ "$DRY_RUN" != 1 ]; then
      warn "${dest##*/} skill $name missing from bank and native skills"
    fi
  done <"$source/skills.txt"
}

restore_bot_tools() {
  local src=$1 bot_name=$2 existing srv name url cmd arg
  if [ "$DRY_RUN" = 1 ]; then
    existing='{"result":{"own":[]}}'
  elif ! existing=$(install_env timeout 10 orca-ide --environment local bot tools --bot "$bot_name" --json 2>/dev/null); then
    warn "start Orca to restore tools for $bot_name"; return 0
  fi
  while IFS= read -r srv; do
    name=$(jq -r .name <<<"$srv")
    if jq -e --arg n "$name" 'any(.result.own[]?; .name == $n)' <<<"$existing" >/dev/null; then continue; fi
    url=$(jq -r '.url // ""' <<<"$srv")
    if [ -z "$url" ]; then
      cmd=$(jq -r .command <<<"$srv")
      if [ ! -x "$cmd" ] && [ "$DRY_RUN" != 1 ]; then
        warn "$bot_name tool $name skipped; install its local executable first"; continue
      fi
      printf -v url '%q' "$cmd"
      while IFS= read -r arg; do printf -v url '%s %q' "$url" "$arg"; done < <(jq -r '.args[]?' <<<"$srv")
    fi
    run_install orca-ide --environment local bot tools add "$url" --name "$name" --bot "$bot_name" >/dev/null ||
      warn "$bot_name tool $name could not be restored"
  done < <(if [ "$DRY_RUN" = 1 ]; then cat "$src"; else render "$src"; fi | jq -c '.servers[]')
}

restore_automations() {
  local source=${ORCA_AUTOMATIONS_FILE:-$AH_ROOT/config/orca/automations.json}
  local rows known row name bot id args=()
  rows=$(jq -c '.automations[]' "$source") || return 1
  [ -n "$rows" ] || return 0
  if [ "$DRY_RUN" = 1 ]; then
    log "would restore missing Orca automations for installed bots"
    return
  fi
  if ! known=$(install_env timeout 10 orca-ide --environment local automations list --json 2>/dev/null); then
    warn "start Orca and rerun --only orca-bots to restore automations"; return 0
  fi
  while IFS= read -r row; do
    name=$(jq -r .name <<<"$row"); id=$(jq -r .bot <<<"$row")
    if [[ ! "$id" =~ ^[a-z0-9][a-z0-9-]*$ ]] || [ ! -f "$AH_ROOT/config/orca/bots/$id/bot.json" ]; then
      warn "Orca automation references an unknown bot template"; continue
    fi
    [ -d "$HOME/.orca/bots/$id" ] || continue
    if jq -e --arg n "$name" 'any(.result.automations[]?; .name == $n)' <<<"$known" >/dev/null; then continue; fi
    bot=$(jq -r .name "$AH_ROOT/config/orca/bots/$id/bot.json")
    mapfile -t args < <(jq -r '["--trigger",.rrule,"--timezone",.timezone,
      "--runs-in",.runsIn,"--results-to",.resultsTo,"--agent",.agent,
      "--missed-run-grace-minutes",(.missedRunGraceMinutes|tostring)][]' <<<"$row")
    run_install orca-ide --environment local automations create --name "$name" --bot "$bot" \
      --prompt "$(jq -r .prompt <<<"$row")" "${args[@]}" --json >/dev/null ||
      warn "could not restore Orca automation $name"
  done <<<"$rows"
}

main() {
  local src dest bot bot_name
  for src in "$AH_ROOT"/config/orca/bots/*; do
    bot=${src##*/}; dest=$HOME/.orca/bots/$bot
    bot_name=$(jq -r .name "$src/bot.json")
    if [ ! -d "$dest" ]; then
      warn "create bot $bot_name (folder $bot) in Orca, then rerun --only orca-bots"
      continue
    fi
    place_once "$src/SOUL.md" "$dest/SOUL.md"
    if [ -d "$src/skills" ]; then copy_skill_tree "$src/skills" "$dest/skills"; fi
    restore_bot_skills "$src" "$dest"
    if [ -f "$src/otherskill.config.json.tmpl" ]; then
      place_otherskill_config "$src/otherskill.config.json.tmpl" "$dest/otherskill.config.json" 0600
    fi
    if [ -f "$src/bot-tools.json" ] && { have orca-ide || [ "$DRY_RUN" = 1 ]; }; then
      restore_bot_tools "$src/bot-tools.json" "$bot_name"
    fi
  done
  restore_automations
}
