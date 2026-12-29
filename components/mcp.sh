# shellcheck shell=bash

mcp_failure() {
  local operation=$1 status=$2 response=$3 code
  # CLI output can include header values. Report only the error code.
  code=$(jq -r '.code | strings | select(test("^[a-z][a-z0-9_]*$"))' <<<"$response" 2>/dev/null) || code=''
  if [ "$code" = host_not_running ]; then
    warn 'GOAT 2 is not running. Start the host or open GOAT 2 on a laptop, then run ./setup.sh --only mcp'
    return 0
  fi
  die "GOAT 2 could not $operation (exit $status${code:+, $(redact "$code")})"
}

main() {
  local cli url inventory action response
  if [ "$DRY_RUN" = 1 ]; then
    log 'would register Context7 in GOAT 2'
    return 0
  fi
  if ! cli=$(goat2_path); then
    warn 'GOAT 2 CLI is missing. Install GOAT 2, open it on a laptop, then run ./setup.sh --only mcp'
    return 0
  fi

  url=$(jq -er '.servers[] | select(.name == "context7") | .url' "$AH_ROOT/manifest/mcp.json")
  inventory=$(install_env "$cli" mcp list --json 2>&1) || {
    mcp_failure 'list MCP servers' "$?" "$inventory"
    return
  }

  # shellcheck disable=SC2016
  action=$(jq -er --arg url "$url" --arg keyed "${CONTEXT7_API_KEY:+1}" '
    if .status != "ok" or (.servers | type) != "array" then empty
    else
      [.servers[] | select(.name == "context7")] as $entries
      | if ($entries | length) == 0 then "add"
        elif ($entries | length) == 1 and $keyed == "1" and
          ($entries[0] | .enabled == true and .url == $url and .headerKeys == [] and .headers == {})
        then "add" else "keep" end
    end
  ' <<<"$inventory" 2>/dev/null) || die 'invalid GOAT 2 MCP inventory'
  if [ "$action" = keep ]; then
    ok 'keeping existing Context7 in GOAT 2'
    return 0
  fi

  local -a args=(mcp add context7 --http "$url")
  response=$(
    if [ -n "${CONTEXT7_API_KEY:-}" ]; then
      args+=(--header-from-env Context7-API-Key=CONTEXT7_API_KEY)
      export CONTEXT7_API_KEY
    fi
    exec "$cli" "${args[@]}" --json 2>&1
  ) || {
    mcp_failure 'register Context7' "$?" "$response"
    return
  }
  ok 'registered Context7 in GOAT 2'
}
