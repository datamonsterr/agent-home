#!/usr/bin/env bash
# Hermetic checks for --dry-run accuracy, backup wording, verify extras and stale bank pruning.
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
sandbox=$(mktemp -d)
trap 'rm -rf "$sandbox"' EXIT
export HOME=$sandbox/home XDG_CONFIG_HOME=$sandbox/home/.config XDG_DATA_HOME=$sandbox/home/.local/share
export AH_SRC_DIR=$HOME/dev AH_BIN_DIR=$HOME/.local/bin
unset CODEX_HOME OTHERSKILL_BANK_PATH TOKIMI_REPO
mkdir -p "$HOME" "$sandbox/stubs"
M=$root/manifest/tools.json
pin() { jq -er --arg n "$1" '.tools[]|select(.name==$n)|.version' "$M"; }

# Everything an installed machine has: every agents/orca/extras tool at its pin.
stub() { printf '#!/usr/bin/env bash\n%s\n' "$2" >"$sandbox/stubs/$1"; chmod +x "$sandbox/stubs/$1"; }
stub claude "echo '$(pin claude) (Claude Code)'"
stub codex "echo 'codex-cli $(pin codex)'"
stub agy "echo 'agy 1.0.0'"
stub opencode "echo '$(pin opencode)'"
stub uv "echo uv 1"; stub hf "echo hf 1"; stub shellcheck "echo shellcheck 1"
stub gitleaks "echo 'v$(pin gitleaks)'"
stub orca-ide 'case "$*" in *"plugin list"*) echo vzxxbacq.colab ;; *) echo "'"$(pin orca-ide)"'" ;; esac'
for t in curl sudo npm pnpm cargo; do stub "$t" 'echo "unexpected installer/network call" >&2; exit 1'; done
sysbin=$sandbox/sysbin; mkdir -p "$sysbin"
for cmd in awk basename bash cat chmod cmp cp cut date dirname env envsubst find grep head install jq ln mkdir mktemp mv readlink rm rmdir sed sh sort stat tail tee test timeout touch tr uname wc; do
  if p=$(command -v "$cmd" 2>/dev/null); then ln -sf "$p" "$sysbin/$cmd"; fi
done
export PATH=$sandbox/stubs:$sysbin

snapshot() { find "$HOME" -printf '%p %T@ %s\n' | sort; }

# 1. dry-run on a fully installed machine reports "already installed" and plans no installs.
snapshot >"$sandbox/before"
"$root/setup.sh" --dry-run --only agents,orca,extras >"$sandbox/dry.log" 2>&1
snapshot >"$sandbox/after"
cmp "$sandbox/before" "$sandbox/after"
for t in claude codex opencode orca-ide; do grep -q "ok $t $(pin "$t") already installed" "$sandbox/dry.log"; done
grep -q 'ok orca-colab plugin present' "$sandbox/dry.log"
if grep -Eq '==> install |curl|AppImage|plugin install|unexpected' "$sandbox/dry.log"; then
  cat "$sandbox/dry.log" >&2; echo 'dry-run planned an install for an up-to-date tool' >&2; exit 1
fi
echo '  PASS: dry-run on an installed fixture prints already-installed, plans no installs, changes nothing'

# An out-of-date tool is still planned in dry-run.
stub claude "echo '0.0.1-old (Claude Code)'"
"$root/setup.sh" --dry-run --only agents >"$sandbox/old.log" 2>&1
grep -q "==> install claude ($(pin claude))" "$sandbox/old.log"
echo '  PASS: dry-run still plans an upgrade for an outdated tool'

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

# 3. verify allows the Orca-provided skill but still flags unknown ones.
mkdir -p "$HOME/.agents/skills/orca-computer-use" "$HOME/.agents/skills/bogus-skill"
touch "$HOME/.agents/skills/orca-computer-use/SKILL.md" "$HOME/.agents/skills/bogus-skill/SKILL.md"
"$root/setup.sh" --verify >"$sandbox/verify.log" 2>&1 || true
if grep -q 'extra shared native skill orca-computer-use' "$sandbox/verify.log"; then echo "unexpected match" >&2; exit 1; fi
grep -q 'extra shared native skill bogus-skill' "$sandbox/verify.log"
echo '  PASS: verify does not warn for orca-computer-use but still warns for unknown skills'

# 4. stale bank category copies of manifest skills are pruned; unmanaged skills stay.
bank=$XDG_DATA_HOME/otherskill/bank
mk() { mkdir -p "$bank/$1/$2"; touch "$bank/$1/$2/SKILL.md"; }
mk backend mvp-techstack--aaaa; mk frontend/ui-ux mvp-techstack--aaaa; mk testing mvp-techstack--bbbb
mk frontend/ui-ux local-only--cccc
cat >"$sandbox/stubs/otherskill" <<STUB
#!/usr/bin/env bash
[ "\$1" = list ] || exit 2
find "$bank" -name SKILL.md | while read -r f; do
  d=\${f%/SKILL.md}; n=\${d##*/}; c=\${d#$bank/}; c=\${c%/*}
  jq -n --arg n "\${n%%--*}" --arg p "\$f" --arg c "\$c" '{name:\$n,path:\$p,category:\$c}'
done | jq -s .
STUB
chmod +x "$sandbox/stubs/otherskill"
prune() { AH_ROOT=$root DRY_RUN=$1 bash -c '. "$AH_ROOT/lib/common.sh"; . "$AH_ROOT/components/skills.sh"; skills_prune_stale'; }
prune 1 >"$sandbox/prune-dry.log" 2>&1 || { cat "$sandbox/prune-dry.log"; exit 1; }
grep -q "would remove stale bank copy frontend/ui-ux/mvp-techstack--aaaa" "$sandbox/prune-dry.log" || { cat "$sandbox/prune-dry.log" >&2; exit 1; }
test -d "$bank/frontend/ui-ux/mvp-techstack--aaaa"
prune 0 >"$sandbox/prune.log" 2>&1
test ! -e "$bank/frontend/ui-ux/mvp-techstack--aaaa" && test ! -e "$bank/testing/mvp-techstack--bbbb"
test -d "$bank/backend/mvp-techstack--aaaa" && test -d "$bank/frontend/ui-ux/local-only--cccc"
prune 0 >"$sandbox/prune2.log" 2>&1
if grep -q 'removed stale' "$sandbox/prune2.log"; then echo "unexpected match" >&2; exit 1; fi
echo '  PASS: stale category copies are pruned idempotently; dry-run and unmanaged skills untouched'
