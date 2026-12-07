# shellcheck shell=bash
# tokimi: checkout at the pinned commit; installer wires every detected agent;
# Claude Code reads the plugin from this checkout (directory marketplace).
main() {
  local dir=$AH_SRC_DIR/tokimi
  local copilot_home=${COPILOT_HOME:-${TOKIMI_HOME:-$HOME}/.copilot}
  GH_TOKEN="${GH_TOKEN:-}" git_checkout https://github.com/datamonsterr/tokimi.git "$dir" "$(tool_field tokimi version)"
  write_secret_env "$XDG_CONFIG_HOME/tokimi/cloudflare.env" CLOUDFLARE_ACCOUNT_ID CLOUDFLARE_API_TOKEN
  run node "$dir/bin/install.js" --update --plugin-source "$dir"
  # Tokimi's update mode only refreshes Copilot after its hook is installed.
  if have copilot && [ ! -e "$copilot_home/hooks/tokimi.json" ]; then
    run node "$dir/bin/install.js" --only copilot-cli --plugin-source "$dir"
  fi
  if have claude; then
    run claude plugin marketplace add "$dir" || true
    run claude plugin install tokimi@tokimi || true
  fi
}
