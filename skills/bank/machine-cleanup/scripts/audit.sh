#!/usr/bin/env bash
# Read-only classification of cleanup candidates. Deletes nothing.
# Usage: audit.sh <out_dir> [current_session_uuid]
# Writes <out_dir>/scratch.tsv and <out_dir>/worktrees.tsv, prints summaries.
set -uo pipefail
OUT="${1:?usage: audit.sh <out_dir> [current_session_uuid]}"
ME="${2:-none}"
H="${HOME:?HOME must be set}"
SCR="$H/.cache/tmp/claude-1000"
mkdir -p -- "$OUT"
now=$(date +%s)

# --- Scratchpads: idle hours of the session transcript ---
: > "$OUT/scratch.tsv"
if [ -d "$SCR" ]; then
  for d in "$SCR"/*/*/; do
    [ -d "$d" ] || continue
    s=$(basename -- "$d"); p=$(basename -- "$(dirname -- "$d")")
    [[ "$s" =~ ^[0-9a-f]{8}-[0-9a-f-]{27}$ ]] || continue   # session dirs only
    [ "$s" = "$ME" ] && continue
    j="$H/.claude/projects/$p/$s.jsonl"
    if [ -f "$j" ]; then age=$(( (now - $(stat -c %Y -- "$j")) / 3600 )); else age=9999; fi
    printf '%s\t%s\t%s\n' "$age" "$(du -s -- "$d" | cut -f1)" "${d%/}" >> "$OUT/scratch.tsv"
  done
fi
echo "== Scratchpads (done = idle >= 24h)"
awk -F'\t' '{k=($1>=24)?"done":"recent"; n[k]++; s[k]+=$2} END{for(k in n) printf "%s: %d dirs, %.1fG\n",k,n[k],s[k]/1048576}' "$OUT/scratch.tsv"

# --- Worktrees ---
for p in /proc/[0-9]*; do readlink "$p/cwd"; done 2>/dev/null | sed 's/ (deleted)$//' | sort -u > "$OUT/cwds.txt"
printf 'repo\tmerged\tdirty_files\tbusy\tsize\tpath\tbranch\n' > "$OUT/worktrees.tsv"
for r in "$H"/dev/*/; do
  r=${r%/}; [ -d "$r/.git" ] || continue
  base=$(git -C "$r" symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null || echo main)
  git -C "$r" worktree list --porcelain | awk '/^worktree /{w=substr($0,10)} /^branch /{b=$2} /^detached/{b="DETACHED"} /^$/{print w"\t"b; b=""}' |
    tail -n +2 | while IFS=$'\t' read -r w b; do
      if [ ! -d "$w" ]; then printf '%s\tmissing\t-\t-\t-\t%s\t%s\n' "$(basename -- "$r")" "$w" "$b" >> "$OUT/worktrees.tsv"; continue; fi
      br=${b#refs/heads/}
      dirty=$(git -C "$w" status --porcelain 2>/dev/null | wc -l)
      if [ "$br" = DETACHED ]; then
        git -C "$r" merge-base --is-ancestor "$(git -C "$w" rev-parse HEAD)" "$base" && m=y || m=n
      else
        ahead=$(git -C "$r" rev-list --count "$base..$br" 2>/dev/null || echo 1)
        plus=$(git -C "$r" cherry "$base" "$br" 2>/dev/null | grep -c '^+')
        { [ "$ahead" = 0 ] || [ "$plus" = 0 ]; } && m=y || m=n
      fi
      grep -q -- "^$w\(/\|$\)" "$OUT/cwds.txt" && busy=y || busy=n
      printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$(basename -- "$r")" "$m" "$dirty" "$busy" "$(du -sh -- "$w" 2>/dev/null | cut -f1)" "$w" "$br" >> "$OUT/worktrees.tsv"
    done
done
echo; echo "== Worktrees (removable = merged=y, dirty_files=0, busy=n; missing = prune)"
awk -F'\t' 'NR>1{k=($2=="missing")?"missing":($2=="y"&&$3==0&&$4=="n")?"removable":"keep"; n[k]++} END{for(k in n) print k": "n[k]}' "$OUT/worktrees.tsv"
echo; echo "Details: $OUT/scratch.tsv  $OUT/worktrees.tsv"
