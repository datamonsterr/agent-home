#!/bin/bash -p
# agent-home bootstrap: start setup with an explicit environment.
set +x
set -euo pipefail

entry=${BASH_SOURCE[0]}
case "$entry" in */*) ;; *) entry=./$entry ;; esac
lib=${entry%/*}/lib
# shellcheck source=lib/setup-env.sh
. "$lib/setup-env.sh"

# Clear all inherited exports, including names Bash cannot unset. Transfer
# only supported inputs over a descriptor, so values never become arguments.
# shellcheck disable=SC2016
exec -c "$BASH" --noprofile --norc -euo pipefail -c '
  . "$1"
  shift
  while IFS= read -r -d "" name <&3 && IFS= read -r -d "" value <&3; do
    printf -v "$name" "%s" "$value"
    case " ${AH_RUNTIME_VARS[*]} " in *" $name "*) export "$name" ;; esac
  done
  exec 3<&-
  # Without arguments, "." keeps the caller arguments, so drop the path first.
  main=$1
  shift
  . "$main" "$@"
' "$entry" "$lib/setup-env.sh" "$lib/setup-main.sh" "$@" 3< <(
  for name in "${AH_RUNTIME_VARS[@]}" $AH_SECRET_VARS $AH_SETUP_OPTIONS AH_STAMP; do
    if [[ -v $name ]]; then printf '%s\0%s\0' "$name" "${!name}"; fi
  done
)
