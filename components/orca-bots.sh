# shellcheck shell=bash
# Orca bots: SOUL.md, bot-local skills, OtherSkill config and bot tools.
# Orca itself writes AGENTS.md, CLAUDE.md and bot.json; memory and chats are never restored.
main() {
  local src dest bot f
  for src in "$AH_ROOT"/config/orca/bots/*/; do
    bot=$(basename "$src"); dest=$HOME/.orca/bots/$bot
    if [ ! -d "$dest" ]; then
      warn "bot $bot does not exist yet: create it in Orca as \"$(jq -r .name "$src/bot.json")\" (agent $(jq -r .agent "$src/bot.json")), folder name $bot, then rerun --only orca-bots"
      continue
    fi
    place_once "$src/SOUL.md" "$dest/SOUL.md"
    if [ -d "$src/skills" ]; then
      while IFS= read -r f; do
        place_config_file "$f" "$dest/skills/${f#"$src/skills/"}"
      done < <(find "$src/skills" -type f)
    fi
    [ -f "$src/otherskill.config.json.tmpl" ] && place_otherskill_config "$src/otherskill.config.json.tmpl" "$dest/otherskill.config.json" 0600
    if [ -f "$src/bot-tools.json" ] && have orca; then
      local have_tools='' bot_name srv name url cmd
      bot_name=$(jq -r .name "$src/bot.json")
      [ "$DRY_RUN" = 1 ] || have_tools=$(install_env orca bot tools --bot "$bot_name" 2>/dev/null || true)
      while IFS= read -r srv; do
        name=$(jq -r .name <<<"$srv")
        if awk -v n="$name" '$1 == n {found=1} END{exit !found}' <<<"$have_tools"; then
          ok "$bot tool $name present"; continue
        fi
        url=$(jq -r '.url // ""' <<<"$srv")
        if [ -n "$url" ]; then
          run orca bot tools add "$url" --name "$name" --bot "$bot_name"
        else
          cmd=$(jq -r .command <<<"$srv")
          local srv_args=()
          mapfile -t srv_args < <(jq -r '.args[]? // empty' <<<"$srv")
          run orca bot tools add "$cmd" "${srv_args[@]}" --name "$name" --bot "$bot_name"
        fi
      done < <(
        if [ "$DRY_RUN" = 1 ]; then cat "$src/bot-tools.json"; else render "$src/bot-tools.json"; fi | jq -c '.servers[]'
      )
    fi
  done
  log "automations: recreate from config/orca/automations.json (see docs/orca.md)"
}
