#!/usr/bin/env bash
set -euo pipefail

usage() {
  echo "Usage: $0 <symptom-keyword> [mistakes.tsv]" >&2
  exit 2
}

if [[ $# -lt 1 || $# -gt 2 || -z "${1// }" ]]; then
  usage
fi

keyword="$1"
ledger="${2:-${MISTAKES_LEDGER:-mistakes.tsv}}"

if [[ ! -f "$ledger" ]]; then
  echo "ledger: $ledger (missing)"
  echo "current_rung: 0"
  printf '%s\n' "next_action: create row (create $ledger with header: date\tsymptom\trule\trung\tfix_location, then append rung 1)"
  exit 0
fi

matches="$(awk -F'\t' -v kw="$keyword" '
  BEGIN { lkw = tolower(kw) }
  NR == 1 && tolower($1) == "date" { next }
  /^[[:space:]]*($|#)/ { next }
  index(tolower($0), lkw) > 0 { print }
' "$ledger")"

if [[ -z "$matches" ]]; then
  echo "keyword: $keyword"
  echo "matches: 0"
  echo "current_rung: 0"
  echo "next_action: create row (append rung 1: one short rule + trigger in AGENTS.md or owning skill)"
  exit 0
fi

max_rung="$(printf '%s\n' "$matches" | awk -F'\t' '
  BEGIN { max = 0 }
  {
    r = $4 + 0
    if (r > max) max = r
  }
  END { print max }
')"
match_count="$(printf '%s\n' "$matches" | wc -l | tr -d ' ')"

echo "keyword: $keyword"
echo "matches: $match_count"
echo "current_rung: $max_rung"
printf '%s\n' "$matches"

case "$max_rung" in
  0)
    echo "next_action: create row (append rung 1: one short rule + trigger in AGENTS.md or owning skill)"
    ;;
  1)
    echo "next_action: promote -> rung 2 (convert rule to script, typed constant, or template; append rung 2 row)"
    ;;
  2)
    echo "next_action: promote -> rung 3 (add failing lint/test/CI/lefthook gate, prove failure on past mistake, append rung 3 row, delete prose rule)"
    ;;
  *)
    echo "next_action: hard gate active (verify gate fails on violation and delete any remaining prose rule)"
    ;;
esac
