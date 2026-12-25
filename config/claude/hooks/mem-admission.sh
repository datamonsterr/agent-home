#!/usr/bin/env bash
# PreToolUse(Bash) admission control: refuse heavy commands while the machine
# is short on memory, so parallel agents back off instead of piling on.
# Exit 2 blocks the tool call and shows stderr to the agent.
input=$(cat)
cmd=$(jq -r '.tool_input.command // empty' <<<"$input" 2>/dev/null)
[ -z "$cmd" ] && exit 0

heavy='(^|[;&|[:space:]])(cargo|rustc|npm|pnpm|yarn|bun|npx|pytest|playwright|tsc|vite|next|turbo|go (build|test)|make|docker (compose|build)|docker-compose)([[:space:]]|$)'
grep -Eq "$heavy" <<<"$cmd" || exit 0
# Commands wrapped in `heavy` already queue for a slot under a memory cap; blocking them here
# only makes agents retry. (Bare cargo also goes through heavy via the cargo shim.)
grep -Eq '(^|[;&|(\[:space:]])heavy[[:space:]]' <<<"$cmd" && exit 0

min_mb=${MEM_ADMISSION_MIN_MB:-4000}
max_psi=${MEM_ADMISSION_MAX_PSI:-10}
avail=$(awk '/^MemAvailable:/{print int($2/1024)}' /proc/meminfo 2>/dev/null)
psi=$(awk '/^some/{split($2,a,"="); print int(a[2])}' /proc/pressure/memory 2>/dev/null)
avail=${avail:-999999}
psi=${psi:-0}

if [ "$avail" -lt "$min_mb" ] || [ "$psi" -ge "$max_psi" ]; then
  echo "Blocked by mem-admission: machine overloaded (MemAvailable ${avail} MB, memory PSI ${psi}%). Other agents are building. Wait 1-2 minutes, then retry; do not work around this check." >&2
  exit 2
fi
exit 0
