#!/usr/bin/env bash
# Hermetic checks for --dry-run accuracy, backup wording, and the skill checks of --verify.
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
sandbox=$(mktemp -d)
trap 'rm -rf "$sandbox"' EXIT
export HOME=$sandbox/home XDG_CONFIG_HOME=$sandbox/home/.config XDG_DATA_HOME=$sandbox/home/.local/share
export AH_SRC_DIR=$HOME/dev AH_BIN_DIR=$HOME/.local/bin TMPDIR=$sandbox/tmp
unset CODEX_HOME CLAUDE_CONFIG_DIR OPENCODE_CONFIG_DIR SKILL_LIBRARY
mkdir -p "$HOME" "$TMPDIR" "$sandbox/stubs"
M=$root/manifest/tools.json
pin() { jq -er --arg n "$1" '.tools[]|select(.name==$n)|.version' "$M"; }

# Installed executables can write even for informational commands.
stub() { printf '#!/usr/bin/env bash\n%s\n' "$2" >"$sandbox/stubs/$1"; chmod +x "$sandbox/stubs/$1"; }
for t in claude codex agy opencode uv hf shellcheck gitleaks; do
  # shellcheck disable=SC2016
  stub "$t" 'touch "$HOME/probe" "$TMPDIR/probe"; echo "unexpected tool probe" >&2; exit 1'
done
for t in curl sudo npm pnpm cargo; do stub "$t" 'echo "unexpected installer/network call" >&2; exit 1'; done
sysbin=$sandbox/sysbin; mkdir -p "$sysbin"
for cmd in awk basename bash cat chmod cmp cp cut date dirname env envsubst find git grep head install jq ln mkdir mktemp mv readlink realpath rm rmdir sed sh sha256sum sort stat tail tee test timeout touch tr uname wc; do
  if p=$(command -v "$cmd" 2>/dev/null); then ln -sf "$p" "$sysbin/$cmd"; fi
done
export PATH=$sandbox/stubs:$sysbin

snapshot() { find "$HOME" "$TMPDIR" -printf '%p %T@ %s\n' | sort; }

# 1. Preview gives conditional plans for installed tools without probing them.
snapshot >"$sandbox/before"
"$root/setup.sh" --dry-run --only agents,extras >"$sandbox/dry.log" 2>&1
snapshot >"$sandbox/after"
cmp "$sandbox/before" "$sandbox/after"
for t in claude codex opencode; do
  grep -Fq "would install $t ($(pin "$t")) if the installed version differs" "$sandbox/dry.log"
done
if grep -Eq '==> install |curl|unexpected' "$sandbox/dry.log"; then
  cat "$sandbox/dry.log" >&2; echo 'dry-run assumed a version or invoked a probe' >&2; exit 1
fi
echo '  PASS: dry-run previews changed or missing versions without probing installed tools'

# 2. backup wording in dry-run.
touch "$HOME/victim"
out=$(AH_ROOT=$root DRY_RUN=1 AH_STAMP=T bash -c '. "$AH_ROOT/lib/common.sh"; backup "$HOME/victim"' 2>"$sandbox/err")
[ -e "$HOME/victim" ] && [ ! -e "$HOME/victim.agent-home-bak.T" ]
grep -q "would back up $HOME/victim -> $HOME/victim.agent-home-bak.T" <<<"$out"
[ ! -s "$sandbox/err" ]
if grep -q 'backed up' <<<"$out"; then echo "unexpected match" >&2; exit 1; fi
AH_ROOT=$root DRY_RUN=0 AH_STAMP=T bash -c '. "$AH_ROOT/lib/common.sh"; backup "$HOME/victim"' 2>"$sandbox/err" >/dev/null
grep -q 'backed up' "$sandbox/err"
test -e "$HOME/victim.agent-home-bak.T"
echo '  PASS: backup says "would back up" in dry-run and warns only when it moves a file'

# 3. verify names the GOAT core skills that are missing, and only those.
core=$(jq -r '.core[]' "$root/skills/manifest.json")
first=${core%%$'\n'*}
for name in $core; do
  [ "$name" = "$first" ] || { mkdir -p "$HOME/.goat2/skills/$name"; touch "$HOME/.goat2/skills/$name/SKILL.md"; }
done
"$root/setup.sh" --verify >"$sandbox/verify.log" 2>&1
grep -Fq "GOAT core skills missing: $first" "$sandbox/verify.log"
[ "$(grep -F 'GOAT core skills missing:' "$sandbox/verify.log" | wc -w)" = 6 ]
mkdir -p "$HOME/.goat2/skills/$first" "$XDG_DATA_HOME/skill-library"
touch "$HOME/.goat2/skills/$first/SKILL.md"
echo '{"skills":{"a":{}}}' >"$XDG_DATA_HOME/skill-library/index.json"
"$root/setup.sh" --verify >"$sandbox/verify.log" 2>&1
grep -Fq 'ok GOAT core skills' "$sandbox/verify.log"
grep -Fq 'ok skill library index' "$sandbox/verify.log"
echo '  PASS: verify reports the skill library and missing core skills'
