#!/usr/bin/env bash
# Hermetic checks for --dry-run accuracy, backup wording, verify extras and stale bank pruning.
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
sandbox=$(mktemp -d)
trap 'rm -rf "$sandbox"' EXIT
export HOME=$sandbox/home XDG_CONFIG_HOME=$sandbox/home/.config XDG_DATA_HOME=$sandbox/home/.local/share
export AH_SRC_DIR=$HOME/dev AH_BIN_DIR=$HOME/.local/bin TMPDIR=$sandbox/tmp
unset CODEX_HOME OTHERSKILL_BANK_PATH TOKIMI_REPO
mkdir -p "$HOME" "$TMPDIR" "$sandbox/stubs"
M=$root/manifest/tools.json
pin() { jq -er --arg n "$1" '.tools[]|select(.name==$n)|.version' "$M"; }

# Installed executables can write even for informational commands.
stub() { printf '#!/usr/bin/env bash\n%s\n' "$2" >"$sandbox/stubs/$1"; chmod +x "$sandbox/stubs/$1"; }
for t in claude codex agy opencode uv hf shellcheck gitleaks orca-ide; do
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
"$root/setup.sh" --dry-run --only agents,orca,extras >"$sandbox/dry.log" 2>&1
snapshot >"$sandbox/after"
cmp "$sandbox/before" "$sandbox/after"
for t in claude codex opencode; do
  grep -Fq "would install $t ($(pin "$t")) if the installed version differs" "$sandbox/dry.log"
done
grep -Fq "would install orca-ide ($(pin orca-ide)) if the installed version differs" "$sandbox/dry.log"
if grep -Eq '==> install |curl|AppImage|plugin install|unexpected' "$sandbox/dry.log"; then
  cat "$sandbox/dry.log" >&2; echo 'dry-run assumed a version or invoked a probe' >&2; exit 1
fi
echo '  PASS: dry-run previews changed or missing versions without probing installed tools'

# Known Git metadata can verify a pinned source without running the built tool.
mkdir -p "$AH_SRC_DIR/so" "$AH_BIN_DIR"
git -C "$AH_SRC_DIR/so" init -q
git -C "$AH_SRC_DIR/so" remote add origin https://github.com/datamonsterr/so.git
git -C "$AH_SRC_DIR/so" -c user.name=Fixture -c user.email=fixture@example.invalid commit --allow-empty -qm fixture
clone=$sandbox/project
mkdir -p "$clone/manifest"
cp "$root/setup.sh" "$clone/"
ln -s "$root/components" "$clone/components"
ln -s "$root/lib" "$clone/lib"
ln -s "$root/config" "$clone/config"
ln -s "$root/systemd" "$clone/systemd"
revision=$(git -C "$AH_SRC_DIR/so" rev-parse HEAD)
jq --arg revision "$revision" '(.tools[] | select(.name=="so") | .version) = $revision' "$M" >"$clone/manifest/tools.json"
# shellcheck disable=SC2016
stub so 'touch "$HOME/so-probe"; exit 1'
cp "$sandbox/stubs/so" "$AH_BIN_DIR/so"
touch -t 203601010000 "$AH_BIN_DIR/so"
mkdir -p "$XDG_DATA_HOME/agent-home"
workflow_hash=$(sha256sum <"$root/config/so/workflow.patch")
printf '%s-%s\n' "$revision" "${workflow_hash%% *}" >"$XDG_DATA_HOME/agent-home/so-build"
snapshot >"$sandbox/before"
"$clone/setup.sh" --dry-run --only so >"$sandbox/so.log" 2>&1
snapshot >"$sandbox/after"
cmp "$sandbox/before" "$sandbox/after"
grep -Fq "so at $revision already built" "$sandbox/so.log"
if grep -Eq 'fetch --|pnpm|cargo build' "$sandbox/so.log"; then
  cat "$sandbox/so.log" >&2; exit 1
fi
echo '  PASS: pinned SO checkout and build preview use read-only Git metadata'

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
mkdir -p "$sandbox/external/mvp-techstack--dddd"
touch "$sandbox/external/mvp-techstack--dddd/SKILL.md"
ln -s "$sandbox/external" "$bank/linked-category"
cat >"$sandbox/stubs/otherskill" <<STUB
#!/usr/bin/env bash
[ "\$1" = list ] || exit 2
touch "$TMPDIR/bank-inventory"
for var in AWS_SECRET_ACCESS_KEY NPM_TOKEN ARBITRARY_MARKER_SECRET; do
  if [[ -v \$var ]]; then echo 'unexpected ambient environment' >&2; exit 3; fi
done
find -L "$bank" -name SKILL.md | while read -r f; do
  d=\${f%/SKILL.md}; n=\${d##*/}; c=\${d#$bank/}; c=\${c%/*}
  jq -n --arg n "\${n%%--*}" --arg p "\$f" --arg c "\$c" '{name:\$n,path:\$p,category:\$c}'
done | jq -s .
STUB
chmod +x "$sandbox/stubs/otherskill"
prune() { AH_ROOT=$root DRY_RUN=$1 bash -c '. "$AH_ROOT/lib/common.sh"; . "$AH_ROOT/components/skills.sh"; skills_prune_stale'; }
prune 1 >"$sandbox/prune-dry.log" 2>&1 || { cat "$sandbox/prune-dry.log"; exit 1; }
grep -q "would check for stale manifest-managed copies" "$sandbox/prune-dry.log" || { cat "$sandbox/prune-dry.log" >&2; exit 1; }
test -d "$bank/frontend/ui-ux/mvp-techstack--aaaa"
test ! -e "$TMPDIR/bank-inventory"
export AWS_SECRET_ACCESS_KEY=fixture-ambient NPM_TOKEN=fixture-ambient ARBITRARY_MARKER_SECRET=fixture-ambient
prune 0 >"$sandbox/prune.log" 2>&1
test -f "$TMPDIR/bank-inventory"
test -L "$bank/linked-category"
test -f "$sandbox/external/mvp-techstack--dddd/SKILL.md"
test ! -e "$bank/frontend/ui-ux/mvp-techstack--aaaa" && test ! -e "$bank/testing/mvp-techstack--bbbb"
test -d "$bank/backend/mvp-techstack--aaaa" && test -d "$bank/frontend/ui-ux/local-only--cccc"
prune 0 >"$sandbox/prune2.log" 2>&1
if grep -q 'removed stale' "$sandbox/prune2.log"; then echo "unexpected match" >&2; exit 1; fi
echo '  PASS: stale category copies are pruned idempotently; dry-run and unmanaged skills untouched'
