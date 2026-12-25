#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT
mkdir -p "$fixture"/{home,bin,tmp}
bank="$fixture/test bank"
calls="$fixture/calls"
cat >"$fixture/bin/otherskill" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
[[ $1 == add && "$2" == */skills/bank/gpu-cv-research ]]
src=$2
shift 2
categories=()
while [ "$#" -gt 0 ]; do
  case "$1" in
    --category) categories+=("$2") ;;
    --config) bank=$(jq -er .bankPath "$2") ;;
    --home) [ "$2" = "$HOME" ] ;;
    --scope) [ "$2" = global ] ;;
    *) exit 2 ;;
  esac
  shift 2
done
[ "$bank" = "${HOME%/home}/test bank" ]
printf '%s\n' "${categories[*]}" >>"${HOME%/home}/calls"
for category in "${categories[@]}"; do
  dst="$bank/$category/${src##*/}--stub"
  rm -rf "$dst"
  mkdir -p "$dst"
  cp -a "$src/." "$dst/"
  printf '{}\n' >"$dst/.otherskill.json"
done
STUB
chmod +x "$fixture/bin/otherskill"

sync() {
  env -i PATH="$fixture/bin:$PATH" HOME="$fixture/home" TMPDIR="$fixture/tmp" \
    "$root/bin/skills-sync" --bank-dir "$bank" --only gpu-cv-research "$@"
}

# Empty categories keep the vendor source available without installing the skill.
preview=$(env -i PATH="$fixture/bin:$PATH" HOME="$fixture/home" TMPDIR="$fixture/tmp" \
  "$root/bin/skills-sync" --bank-dir "$bank" --dry-run)
[[ $preview == *'/skills/bank/gpu-cv-research'* && $preview != *'/skills/bank/cavecrew'* ]]
env -i PATH="$fixture/bin:$PATH" HOME="$fixture/home" TMPDIR="$fixture/tmp" \
  "$root/bin/skills-sync" --bank-dir "$bank" --only cavecrew
[[ ! -e "$bank" && ! -e "$calls" ]]
echo "  PASS: skills-sync skips retired vendor skills on full sync and --only"

dry=$(sync --dry-run)
[[ "$dry" == *'otherskill add '*'/skills/bank/gpu-cv-research'* ]]
[[ ! -e "$bank" && ! -e "$calls" ]]
[ -z "$(find "$fixture/home" "$fixture/tmp" -mindepth 1 -print -quit)" ]
echo "  PASS: skills-sync dry-run prints the install without changing the bank or HOME"

sync >/dev/null
for category in ai-data devops management; do
  for reference in colab.md kaggle.md; do
    cmp "$root/skills/bank/gpu-cv-research/references/$reference" \
      "$bank/$category/gpu-cv-research--stub/references/$reference"
  done
done
check_ok=$(sync --check)
[[ "${check_ok##*$'\n'}" == *'3 ok, 0 missing/drifted' ]]
sync >/dev/null
[ "$(cat "$calls")" = "ai-data devops management" ]
[ -z "$(ls -A "$fixture/tmp")" ]
echo "  PASS: skills-sync installs once and skips a matching second run"

# A nested file change in one category must fail even when the other copies match.
printf '\n# drift\n' >>"$bank/ai-data/gpu-cv-research--stub/references/colab.md"
if check=$(sync --check 2>&1); then
  echo "  FAIL: skills-sync --check accepted a drifted copy" >&2
  exit 1
fi
[[ "$check" == *'ai-data/gpu-cv-research missing or drifted'* ]]
[[ "${check##*$'\n'}" == *'2 ok, 1 missing/drifted' ]]
[ "$(wc -l <"$calls")" -eq 1 ]
sync >/dev/null
check_restored=$(sync --check)
[[ "${check_restored##*$'\n'}" == *'3 ok, 0 missing/drifted' ]]
[ "$(cat "$calls")" = $'ai-data devops management\nai-data' ]
echo "  PASS: skills-sync detects drift without writes, prints summary, and restores the changed category"
