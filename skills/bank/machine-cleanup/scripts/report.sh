#!/usr/bin/env bash
# Read-only disk usage overview for dat's workstation. Deletes nothing.
set -uo pipefail
H="${HOME:?HOME must be set}"

echo "== Disks"
df -h / /media/storage 2>/dev/null

echo; echo "== Top-level home usage (same filesystem)"
du -xh --max-depth=1 "$H" 2>/dev/null | sort -rh | head -20

echo; echo "== Biggest under ~/dev, ~/.cache, ~/.local/share"
du -xh --max-depth=1 "$H/dev" "$H/.cache" "$H/.local/share" 2>/dev/null | sort -rh | head -20

echo; echo "== Claude scratchpads"
du -sh -- "$H/.cache/tmp/claude-1000" 2>/dev/null

echo; echo "== Docker"
docker system df 2>/dev/null || echo "docker unavailable"

echo; echo "== Local cargo target/ dirs on root disk (shared target-dir: $(grep -h target-dir "$H/.cargo/config.toml" 2>/dev/null))"
find "$H/dev" -xdev \( -name node_modules -o -name .git \) -prune -o -type d -name target -print -prune 2>/dev/null |
  while read -r t; do [ -f "$(dirname -- "$t")/Cargo.toml" ] && du -sh -- "$t"; done | sort -rh | head -20

echo; echo "== Largest node_modules / .venv under ~/dev"
find "$H/dev" -xdev -maxdepth 7 -type d \( -name node_modules -o -name .venv \) -prune -print0 2>/dev/null |
  xargs -0 -r du -s 2>/dev/null | sort -rn | head -20 | awk '{printf "%.1fG\t%s\n", $1/1048576, $2}'
