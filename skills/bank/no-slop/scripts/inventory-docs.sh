#!/usr/bin/env bash
set -euo pipefail

root="${1:-.}"
if [[ ! -d "$root" ]]; then
  echo "Usage: $0 [repo-root]" >&2
  exit 2
fi

echo "=== Doc inventory (lines, path) ==="
find "$root" \
  \( -name node_modules -o -name .git -o -name target -o -name dist -o -name .next -o -name .turbo -o -name .venv \) -prune \
  -o -type f \( -name '*.md' -o -name '*.mdx' -o -name '*.txt' \) -print0 \
  | xargs -0 -r wc -l \
  | sed '$ { /^ *[0-9]* total$/d; }' \
  | sort -nr

echo ""
echo "=== Enforceable rules / TODOs / checklist hits ==="
rg -n --no-heading \
  -g '*.md' -g '*.mdx' -g '*.txt' \
  -g '!**/node_modules/**' -g '!**/.git/**' -g '!**/target/**' -g '!**/dist/**' \
  '(TODO|FIXME|\bMUST\b|\bNEVER\b|\bALWAYS\b|\bDO NOT\b|before pushing|runbook|checklist)' \
  "$root" || true
