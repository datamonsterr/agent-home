#!/usr/bin/env bash
# Consistency tests for agent-home manifests, templates, skill bank, and dry-run safety.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$ROOT"

fail=0
pass() { printf '  PASS: %s\n' "$*"; }
err()  { printf '  FAIL: %s\n' "$*" >&2; fail=$((fail + 1)); }

echo "==> 1. Validate JSON files"
b=$fail
while IFS= read -r f; do
  if ! jq empty "$f" 2>/dev/null; then err "invalid JSON: $f"; fi
done < <(find manifest skills config -name '*.json' | sort)
[ "$fail" -eq "$b" ] && pass "all static JSON files valid"

echo "==> 2. Validate JSON templates render cleanly"
b=$fail
while IFS= read -r f; do
  if ! HOME=/tmp/test-home AH_BIN_DIR=/tmp/test-home/.local/bin AH_SRC_DIR=/tmp/test-home/dev \
     XDG_CONFIG_HOME=/tmp/test-home/.config XDG_DATA_HOME=/tmp/test-home/.local/share \
     OPENROUTER_API_KEY=dummy CONTEXT7_API_KEY=dummy ZAI_API_KEY=dummy TYPESAFE_API_KEY=dummy \
     HF_TOKEN=dummy CLOUDFLARE_ACCOUNT_ID=dummy CLOUDFLARE_API_TOKEN=dummy \
     envsubst <"$f" | jq empty 2>/dev/null; then
    err "template does not render to valid JSON: $f"
  fi
done < <(find config -name '*.json.tmpl' | sort)
[ "$fail" -eq "$b" ] && pass "all *.json.tmpl templates render to valid JSON"

echo "==> 3. Validate Python scripts compile"
b=$fail
python3 -m py_compile bin/cargo-target-prune || err "py_compile failed: bin/cargo-target-prune"
python3 -m py_compile bin/disk-clean || err "py_compile failed: bin/disk-clean"
python3 -m py_compile bin/heavy-gate || err "py_compile failed: bin/heavy-gate"
python3 -m unittest -q tests/test_disk_clean.py >/dev/null 2>&1 || err "unit tests failed: tests/test_disk_clean.py"
[ "$fail" -eq "$b" ] && pass "Python helper scripts compile cleanly"

echo "==> 4. Validate manifest/tools.json components and env vars"
b=$fail
while IFS= read -r c; do
  [ -f "components/$c.sh" ] || err "manifest/tools.json references missing component: $c"
done < <(jq -r '.tools[].component' manifest/tools.json | sort -u)

env_example_vars=$(grep -E '^[A-Z0-9_]+=' .env.example | cut -d= -f1 | sort -u)
while IFS= read -r v; do
  [ -n "$v" ] || continue
  grep -qx "$v" <<<"$env_example_vars" || err "env var $v from manifests missing in .env.example"
done < <(jq -r '(.tools[]?.env[]?, .servers[]?.env[]?)' manifest/tools.json manifest/mcp.json | sort -u)
[ "$fail" -eq "$b" ] && pass "tool components and manifest env vars match .env.example"

echo "==> 5. Validate skills/manifest.json vs skills/bank/"
b=$fail
# Every vendor skill must exist on disk with SKILL.md
while IFS= read -r row; do
  name=$(jq -r .name <<<"$row")
  action=$(jq -r .action <<<"$row")
  case "$action" in
    vendor)
      p=$(jq -r .path <<<"$row")
      lic=$(jq -r '.license // ""' <<<"$row")
      up=$(jq -r '.upstream // ""' <<<"$row")
      if [ "$p" != "skills/bank/$name" ] || [ ! -f "$p/SKILL.md" ]; then
        err "vendor skill $name missing SKILL.md at its manifest path: $p"
      elif ! awk -v name="$name" '
        NR == 1 && $0 != "---" { exit }
        NR > 1 && $0 == "---" { closed = 1; exit }
        /^name:[[:blank:]]+/ { names++; matches = ($2 == name && NF == 2) }
        END { exit !(closed && names == 1 && matches) }
      ' "$p/SKILL.md"; then
        err "vendor skill $name frontmatter name does not match $p"
      fi
      if [ -z "$lic" ] || [ "$lic" = "unspecified" ]; then
        err "vendor skill $name has missing or unspecified license"
      elif [ "$lic" != "owner-authored" ]; then
        if [ ! -f "$p/LICENSE" ] && [ ! -f "$p/LICENSE.txt" ]; then
          err "third-party vendor skill $name ($lic) missing LICENSE or LICENSE.txt in $p"
        fi
      fi
      case "$name" in
        cavecrew|investigate-first|lean-build|migration|safe-refactor|surgical-patch|verify-and-stop)
          [ "$up" = "https://github.com/JuliusBrussee/caveman" ] || err "caveman skill $name has unexpected upstream: $up"
          [ -f "$p/LICENSE" ] || err "caveman vendor skill $name missing LICENSE in $p"
          [ -f "$p/NOTICE" ] || err "caveman vendor skill $name missing NOTICE in $p"
          [ -f "$p/LICENSE-MIT" ] || err "caveman vendor skill $name missing LICENSE-MIT in $p"
          ;;
        ui-styling)
          [ -f "$p/LICENSE-MIT" ] || err "ui-styling missing LICENSE-MIT for MIT skill text"
          [ -f "$p/LICENSE.txt" ] || err "ui-styling missing LICENSE.txt for Apache-2.0 canvas-design derivative"
          [ -f "$p/canvas-fonts/InstrumentSerif-OFL.txt" ] || err "ui-styling missing canvas-fonts/InstrumentSerif-OFL.txt"
          [[ "$lic" == *MIT* && "$lic" == *Apache-2.0* && "$lic" == *OFL-1.1* ]] || err "ui-styling manifest license must reflect MIT, Apache-2.0, and OFL-1.1 (got: $lic)"
          ;;
      esac
      ;;
    fetch)
      u=$(jq -r .upstream <<<"$row")
      r=$(jq -r .ref <<<"$row")
      [[ "$u" == https://* ]] || err "fetch skill $name has invalid upstream: $u"
      [[ "$r" =~ ^[0-9a-f]{40}$ ]] || err "fetch skill $name ref is not a pinned 40-char commit SHA: $r"
      ;;
    bot-local)
      while IFS= read -r bp; do
        [ -f "$bp/SKILL.md" ] || err "bot-local skill $name missing $bp/SKILL.md"
      done < <(jq -r '.paths[]' <<<"$row")
      ;;
    installer)
      [ -n "$(jq -r '.installer // ""' <<<"$row")" ] || err "installer skill $name missing installer field"
      ;;
    orca-bundle)
      if [ "$name" != orca-computer-use ] || ! jq -e '.categories == ["testing"]' <<<"$row" >/dev/null; then
        err "unexpected Orca bundled skill or category: $name"
      fi
      ;;
    *)
      err "unknown skill action for $name: $action"
      ;;
  esac
done < <(jq -c '.skills[]' skills/manifest.json)

# Every directory in skills/bank/ must be listed as a vendor skill in manifest.json
manifest_vendor_paths=$(jq -r '.skills[] | select(.action=="vendor") | .path' skills/manifest.json | sort)
for d in skills/bank/*/; do
  d=${d%/}
  grep -qx "$d" <<<"$manifest_vendor_paths" || err "orphan directory in skills/bank not in manifest: $d"
done
# Every category referenced in skills/manifest.json must exist in the OtherSkill config template
while IFS= read -r missing_cat; do
  err "skills/manifest.json uses category missing from config/otherskill/otherskill.config.json.tmpl: $missing_cat"
done < <(jq -r --slurpfile cfg config/otherskill/otherskill.config.json.tmpl '
  ($cfg[0].categories | map(.id)) as $known
  | [.skills[].categories[]?] | unique
  | map(select(. as $c | ($known | index($c)) == null))[]
' skills/manifest.json)
# Restricted Remotion skill must not be vendored
[ ! -d "skills/bank/remotion-best-practices" ] || err "remotion-best-practices must not be vendored under skills/bank/"
# Retired skills must not be restored or advertised by the repository.
if git grep --no-index --exclude-standard -IlFi 'colab-gpu' -- README.md docs manifest skills components config .github; then
  err "repository still references the retired GPU skill"
elif [ "$?" -ne 1 ]; then
  err "could not scan for references to the retired GPU skill"
fi
[ "$fail" -eq "$b" ] && pass "skills/manifest.json, notices, and skills/bank/ are 100% consistent"

# SO workflow patches must match context rather than fixed line numbers.
if grep -Eq '^@@ -[0-9]+,0 ' config/so/workflow.patch || grep -Fq -- '--unidiff-zero' components/so.sh; then
  err "SO workflow patch must retain context and use plain git apply"
fi

echo "==> 6. Validate setup.sh --list and --dry-run in clean HOME"
./setup.sh --list >/dev/null || err "setup.sh --list failed"
tmp_home=$(mktemp -d)
trap 'rm -rf "$tmp_home"' EXIT
HOME="$tmp_home" XDG_CONFIG_HOME="$tmp_home/.config" XDG_DATA_HOME="$tmp_home/.local/share" \
  ./setup.sh --dry-run >/dev/null || err "setup.sh --dry-run failed"
HOME="$tmp_home" XDG_CONFIG_HOME="$tmp_home/.config" XDG_DATA_HOME="$tmp_home/.local/share" \
  ./setup.sh --only backup,tts --dry-run >/dev/null || err "setup.sh --only backup,tts --dry-run failed"
before_fail=$fail
for target in \
  "$tmp_home/.claude/settings.json" \
  "$tmp_home/.claude/CLAUDE.md" \
  "$tmp_home/.codex/config.toml" \
  "$tmp_home/.config/so/config.toml" \
  "$tmp_home/.config/otherskill/otherskill.config.json" \
  "$tmp_home/.config/systemd/user" \
  "$tmp_home/.local/bin/mem-guard" \
  "$tmp_home/.local/bin/agent-backup" \
  "$tmp_home/.gemini/GEMINI.md"; do
  [ -e "$target" ] && err "setup.sh --dry-run wrote target path: $target"
done
[ -z "$(find "$tmp_home" -mindepth 1 -print -quit)" ] || err "setup.sh --dry-run wrote to HOME"
[ "$fail" -eq "$before_fail" ] && pass "setup.sh --dry-run succeeded cleanly without writing target configs"

echo "==> 7. Validate components/skills.sh pinned-SHA fetch behavior (regression check)"
b=$fail
skills_dry=$(HOME="$tmp_home" XDG_CONFIG_HOME="$tmp_home/.config" XDG_DATA_HOME="$tmp_home/.local/share" \
  ./setup.sh --only skills --dry-run 2>&1) || err "setup.sh --only skills --dry-run failed"
if grep -Eq 'add github:[^ ]+ .*--ref [0-9a-f]{40}' <<<"$skills_dry"; then
  err "components/skills.sh passes 40-char commit SHAs directly to otherskill add github: --ref (git clone --branch rejects commit SHAs)"
fi
if ! grep -Eq 'git .*fetch .*https://github.com/remotion-dev/skills [0-9a-f]{40}' <<<"$skills_dry"; then
  err "components/skills.sh dry-run does not show pinned git fetch for remotion-best-practices"
fi
# Exercise real local git checkout + stub otherskill import + cleanup + idempotent rerun
fx_root=$(mktemp -d)
fx_repo="$fx_root/upstream"
fx_home="$fx_root/home"
fx_bin="$fx_root/bin"
fx_cache_base="$fx_root/tmp"
mkdir -p "$fx_repo/skills/demo" "$fx_home/.local/share/otherskill/bank" "$fx_bin" "$fx_cache_base"
printf 'MIT License\n' >"$fx_repo/LICENSE"
printf -- '---\nname: demo\ndescription: fixture\n---\n' >"$fx_repo/skills/demo/SKILL.md"
git -C "$fx_repo" init --quiet
git -C "$fx_repo" -c user.name=test -c user.email=test@example.com add .
git -C "$fx_repo" -c user.name=test -c user.email=test@example.com commit --quiet -m "init"
fx_sha=$(git -C "$fx_repo" rev-parse HEAD)
cat >"$fx_bin/otherskill" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
src=$2; cat_id=$4; home_dir=$6
dst="$home_dir/.local/share/otherskill/bank/$cat_id/$(basename "$src")--stub"
mkdir -p "$dst"
cp -r "$src"/. "$dst"/
STUB
chmod +x "$fx_bin/otherskill"
mkdir -p "$fx_root/repo/skills"
jq -n --arg up "$fx_repo" --arg ref "$fx_sha" \
  '{skills:[{name:"demo",action:"fetch",categories:["testing"],upstream:$up,subpath:"skills/demo",ref:$ref,license:"MIT"}]}' \
  >"$fx_root/repo/skills/manifest.json"
# shellcheck disable=SC2016
env PATH="$fx_bin:$PATH" HOME="$fx_home" XDG_CONFIG_HOME="$fx_home/.config" \
  XDG_DATA_HOME="$fx_home/.local/share" TMPDIR="$fx_cache_base" AH_ROOT="$fx_root/repo" DRY_RUN=0 \
  bash -c 'set -euo pipefail; . "$1/lib/common.sh"; . "$1/components/skills.sh"; main' _ "$ROOT" >/dev/null \
  || err "components/skills.sh fixture fetch failed"
[ -f "$fx_home/.local/share/otherskill/bank/testing/demo--stub/SKILL.md" ] || err "fixture skill SKILL.md not imported"
[ -f "$fx_home/.local/share/otherskill/bank/testing/demo--stub/LICENSE" ] || err "fixture skill missing copied root LICENSE"
[ -z "$(ls -A "$fx_cache_base")" ] || err "components/skills.sh leaked temp fetch cache dir in TMPDIR"
# shellcheck disable=SC2016
rerun_out=$(env PATH="$fx_bin:$PATH" HOME="$fx_home" XDG_CONFIG_HOME="$fx_home/.config" \
  XDG_DATA_HOME="$fx_home/.local/share" TMPDIR="$fx_cache_base" AH_ROOT="$fx_root/repo" DRY_RUN=0 \
  bash -c 'set -euo pipefail; . "$1/lib/common.sh"; . "$1/components/skills.sh"; main' _ "$ROOT" 2>&1)
grep -q '0 skill installs queued' <<<"$rerun_out" || err "components/skills.sh fixture rerun was not idempotent"
rm -rf "$fx_root"
[ "$fail" -eq "$b" ] && pass "components/skills.sh fetches pinned commit SHAs, preserves root LICENSE, cleans temp cache, and reruns idempotently"

echo "==> 8. Validate OtherSkill manifest default and config placement (regression check)"
b=$fail
os_ver=$(jq -r '.tools[] | select(.name=="otherskill") | .version' manifest/tools.json)
os_chk=$(jq -r '.tools[] | select(.name=="otherskill") | .check' manifest/tools.json)
[ "$os_ver" = "latest" ] \
  || err "manifest/tools.json otherskill version must be latest (got: $os_ver)"
[[ "$os_chk" == *"rev-parse HEAD"* ]] \
  || err "manifest/tools.json otherskill check must use rev-parse HEAD (got: $os_chk)"
grep -q 'place_otherskill_config' components/otherskill.sh \
  || err "components/otherskill.sh does not use place_otherskill_config"
grep -q 'place_otherskill_config' components/orca-bots.sh \
  || err "components/orca-bots.sh does not use place_otherskill_config"

os_root=$(mktemp -d)
os_home="$os_root/home"
mkdir -p "$os_home/.config" "$os_home/.local/share"
os_dest="$os_home/.config/otherskill/otherskill.config.json"
os_dest_empty="$os_home/.config/otherskill/empty-cf.json"
os_dest_cf="$os_home/.config/otherskill/with-cf.json"
os_dest_dry="$os_home/.config/otherskill/dry-run.json"
os_dest_bot="$os_home/.orca/bots/designer/otherskill.config.json"

run_place_otherskill() {
  local cf_mode=$1 dry=$2 force=$3 tmpl=$4 dest=$5
  # shellcheck disable=SC2016
  local cmd='set -euo pipefail; . "$1/lib/common.sh"; place_otherskill_config "$2" "$3" 0600'
  if [ "$cf_mode" = "unset" ]; then
    env -u CLOUDFLARE_ACCOUNT_ID HOME="$os_home" XDG_CONFIG_HOME="$os_home/.config" \
      XDG_DATA_HOME="$os_home/.local/share" AH_ROOT="$ROOT" DRY_RUN="$dry" FORCE="$force" \
      bash -c "$cmd" _ "$ROOT" "$tmpl" "$dest"
  else
    env CLOUDFLARE_ACCOUNT_ID="$cf_mode" HOME="$os_home" XDG_CONFIG_HOME="$os_home/.config" \
      XDG_DATA_HOME="$os_home/.local/share" AH_ROOT="$ROOT" DRY_RUN="$dry" FORCE="$force" \
      bash -c "$cmd" _ "$ROOT" "$tmpl" "$dest"
  fi
}

# DRY_RUN=1 writes nothing
run_place_otherskill unset 1 0 "$ROOT/config/otherskill/otherskill.config.json.tmpl" "$os_dest_dry" >/dev/null \
  || err "place_otherskill_config DRY_RUN=1 failed"
[ ! -e "$os_dest_dry" ] || err "place_otherskill_config DRY_RUN=1 wrote $os_dest_dry"

# Unset CLOUDFLARE_ACCOUNT_ID strips cloudflare fallback, enforces 0600, and is idempotent
run_place_otherskill unset 0 0 "$ROOT/config/otherskill/otherskill.config.json.tmpl" "$os_dest" >/dev/null \
  || err "place_otherskill_config with unset CLOUDFLARE_ACCOUNT_ID failed"
if [ -f "$os_dest" ]; then
  jq empty "$os_dest" 2>/dev/null || err "rendered otherskill config is invalid JSON"
  jq -e '[.fallback[]? | select(.provider == "cloudflare")] | length == 0' "$os_dest" >/dev/null 2>&1 \
    || err "rendered otherskill config still has cloudflare fallback when CLOUDFLARE_ACCOUNT_ID is unset"
  jq -e '[.. | objects | select(has("accountId") and (.accountId == "" or .accountId == null))] | length == 0' "$os_dest" >/dev/null 2>&1 \
    || err "rendered otherskill config contains empty accountId when CLOUDFLARE_ACCOUNT_ID is unset"
  [ "$(stat -c '%a' "$os_dest")" = "600" ] \
    || err "otherskill config mode expected 600, got $(stat -c '%a' "$os_dest")"
  os_rerun=$(run_place_otherskill unset 0 0 "$ROOT/config/otherskill/otherskill.config.json.tmpl" "$os_dest" 2>&1) \
    || err "place_otherskill_config rerun failed"
  grep -q 'unchanged' <<<"$os_rerun" || err "place_otherskill_config rerun was not idempotent (expected unchanged)"
  [ ! -e "$os_dest.agent-home" ] || err "place_otherskill_config rerun wrote unexpected .agent-home sidecar"
else
  err "place_otherskill_config did not create $os_dest"
fi

# Empty CLOUDFLARE_ACCOUNT_ID="" also strips cloudflare fallback
run_place_otherskill "" 0 0 "$ROOT/config/otherskill/otherskill.config.json.tmpl" "$os_dest_empty" >/dev/null \
  || err "place_otherskill_config with empty CLOUDFLARE_ACCOUNT_ID failed"
jq -e '[.fallback[]? | select(.provider == "cloudflare")] | length == 0' "$os_dest_empty" >/dev/null 2>&1 \
  || err "rendered otherskill config still has cloudflare fallback when CLOUDFLARE_ACCOUNT_ID is empty"

# Set CLOUDFLARE_ACCOUNT_ID preserves cloudflare fallback with that accountId
run_place_otherskill "00000000000000000000000000000000" 0 0 "$ROOT/config/otherskill/otherskill.config.json.tmpl" "$os_dest_cf" >/dev/null \
  || err "place_otherskill_config with synthetic CLOUDFLARE_ACCOUNT_ID failed"
if [ -f "$os_dest_cf" ]; then
  jq empty "$os_dest_cf" 2>/dev/null || err "rendered otherskill config (with CF) is invalid JSON"
  jq -e '.fallback[] | select(.provider == "cloudflare" and .accountId == "00000000000000000000000000000000")' "$os_dest_cf" >/dev/null 2>&1 \
    || err "rendered otherskill config missing cloudflare fallback with expected accountId"
  [ "$(stat -c '%a' "$os_dest_cf")" = "600" ] \
    || err "otherskill config (with CF) mode expected 600, got $(stat -c '%a' "$os_dest_cf")"
else
  err "place_otherskill_config did not create $os_dest_cf"
fi

# DRY_RUN=1 against an existing differing file writes no sidecar or backup
run_place_otherskill "00000000000000000000000000000000" 1 0 "$ROOT/config/otherskill/otherskill.config.json.tmpl" "$os_dest" >/dev/null \
  || err "place_otherskill_config DRY_RUN=1 on existing file failed"
[ ! -e "$os_dest.agent-home" ] || err "place_otherskill_config DRY_RUN=1 wrote $os_dest.agent-home"

# Credential-dependent changes go directly into the active config, backed up.
run_place_otherskill "00000000000000000000000000000000" 0 0 "$ROOT/config/otherskill/otherskill.config.json.tmpl" "$os_dest" >/dev/null 2>&1 \
  || err "place_otherskill_config credential update failed"
[ ! -e "$os_dest.agent-home" ] || err "credential update wrote a sidecar"
[ "$(stat -c '%a' "$os_dest")" = "600" ] || err "otherskill config must retain mode 600"
run_place_otherskill "00000000000000000000000000000000" 0 1 "$ROOT/config/otherskill/otherskill.config.json.tmpl" "$os_dest" >/dev/null 2>&1 \
  || err "place_otherskill_config FORCE=1 overwrite failed"
jq -e '.fallback[] | select(.provider == "cloudflare" and .accountId == "00000000000000000000000000000000")' "$os_dest" >/dev/null 2>&1 \
  || err "place_otherskill_config FORCE=1 did not update $os_dest"
compgen -G "$os_dest.agent-home-bak.*" >/dev/null || err "place_otherskill_config FORCE=1 did not create backup"

OPENROUTER_API_KEY=fixture-router run_place_otherskill unset 0 0 \
  "$ROOT/config/otherskill/otherskill.config.json.tmpl" "$os_dest" >/dev/null
jq -e '.provider == "openrouter" and (.model | endswith(":free"))' "$os_dest" >/dev/null \
  || err "OpenRouter-only setup must use an explicit free model supported by OtherSkill"
TYPESAFE_API_KEY=fixture-typesafe run_place_otherskill unset 0 0 \
  "$ROOT/config/otherskill/otherskill.config.json.tmpl" "$os_dest" >/dev/null
jq -e '.provider == "typesafe" and .model == "jev-latest"' "$os_dest" >/dev/null \
  || err "Typesafe added later must restore the default OtherSkill route"

# Existing categories: template wins per id in template order, local extras preserved
cat >"$os_dest" <<'JSON'
{"agent":"codex","categories":[{"id":"testing","description":"stale-testing"},{"id":"custom/local","description":"Local extra"}]}
JSON
chmod 0600 "$os_dest"
run_place_otherskill unset 0 0 "$ROOT/config/otherskill/otherskill.config.json.tmpl" "$os_dest" >/dev/null 2>&1 \
  || err "place_otherskill_config category merge failed"
jq -e --slurpfile tmpl "$ROOT/config/otherskill/otherskill.config.json.tmpl" '
  (.categories | map(.id)) == (($tmpl[0].categories | map(.id)) + ["custom/local"])
  and (.categories[] | select(.id == "testing") | .description) == ($tmpl[0].categories[] | select(.id == "testing") | .description)
  and (.categories[] | select(.id == "custom/local") | .description) == "Local extra"
  and .agent == "codex"
' "$os_dest" >/dev/null 2>&1 \
  || err "place_otherskill_config category merge did not preserve template order, template wins, or local extras"

# Bot template works identically via orca-bots placement path
run_place_otherskill unset 0 0 "$ROOT/config/orca/bots/designer/otherskill.config.json.tmpl" "$os_dest_bot" >/dev/null \
  || err "place_otherskill_config failed for bot template"
jq -e '[.fallback[]? | select(.provider == "cloudflare")] | length == 0' "$os_dest_bot" >/dev/null 2>&1 \
  || err "bot otherskill config still has cloudflare fallback when CLOUDFLARE_ACCOUNT_ID is unset"

rm -rf "$os_root"
[ "$fail" -eq "$b" ] && pass "OtherSkill manifest default and config placement behave cleanly"

echo "==> 9. Validate checkout, installation and backup safety"
b=$fail
safe_root=$(mktemp -d)
if ! env -i PATH=/usr/bin:/bin HOME="$safe_root" AH_ROOT="$ROOT" bash -seu -o pipefail -s "$safe_root" <<'FIXTURE'
. "$AH_ROOT/lib/common.sh"
work=$1
upstream=$work/upstream
git init -q -b main "$upstream"
printf '%s\n' version > "$upstream/source.txt"
git -C "$upstream" add source.txt
git -C "$upstream" -c user.name=Fixture -c user.email=fixture@example.invalid commit -q -m initial
pin=$(git -C "$upstream" rev-parse HEAD)
mkdir "$work/unmanaged"
printf '%s\n' local > "$work/unmanaged/local.txt"
if (git_checkout "$upstream" "$work/unmanaged" "$pin"); then
  echo 'accepted an unmanaged nonempty source directory' >&2
  exit 1
fi
test ! -e "$work/unmanaged/.git"
if (git_checkout "$upstream" "$work/checkout" missing-ref); then
  echo 'accepted an unavailable source revision' >&2
  exit 1
fi
git_checkout "$upstream" "$work/checkout" "$pin"
test "$(git -C "$work/checkout" rev-parse HEAD)" = "$pin"
test -f "$work/checkout/source.txt"
if (git_checkout "$work/other" "$work/checkout" "$pin"); then
  echo 'accepted a checkout from a different origin' >&2
  exit 1
fi
printf 'local file\n' > "$work/checkout/local.txt"
if (git_checkout "$upstream" "$work/checkout" "$pin"); then
  echo 'accepted a dirty source checkout' >&2
  exit 1
fi
test -f "$work/checkout/local.txt"
for version in first second; do
  printf '%s\n' "$version" > "$work/config"
  backup "$work/config"
done
grep -qx first "$work"/config.agent-home-bak.*
grep -qx second "$work"/config.agent-home-bak.*
export OPENROUTER_API_KEY=fixture-value
printf '%s\n' 'CONTEXT7_API_KEY=fixture-context' > "$work/setup.env"
printf '\r\n  \r\n%s\r\n' 'TYPESAFE_API_KEY=fixture-typesafe' >> "$work/setup.env"
printf '%s\n' '${CONTEXT7_API_KEY}' > "$work/template"
load_env "$work/setup.env"
bash -c 'test -z "${OPENROUTER_API_KEY+x}${CONTEXT7_API_KEY+x}"'
test "$(render "$work/template")" = fixture-context
test "$TYPESAFE_API_KEY" = fixture-typesafe
run_sh 'test -z "${OPENROUTER_API_KEY+x}"'
(
  # shellcheck source=components/mcp.sh
  . "$AH_ROOT/components/mcp.sh"
  CONTEXT7_API_KEY=fixture-context7
  OPENROUTER_API_KEY=fixture-openrouter
  mkdir -p "$work/claude-bin"
  cat >"$work/claude-bin/claude" <<'CLAUDE'
#!/bin/bash
if [ "$2" = list ]; then exit 0; fi
printf '%s\n' "$@" >>"$HOME/claude-argv"
CLAUDE
  chmod +x "$work/claude-bin/claude"
  export PATH="$work/claude-bin:$PATH"
  main
  grep -Fxq 'CONTEXT7_API_KEY: ${CONTEXT7_API_KEY}' "$work/claude-argv"
  grep -Fxq 'Authorization: Bearer ${OPENROUTER_API_KEY}' "$work/claude-argv"
  ! grep -Fq 'fixture-' "$work/claude-argv"
)
(
  export XDG_RUNTIME_DIR="$work/memory-runtime"
  # Load the functions without starting the daemon or signaling a process.
  # shellcheck disable=SC1090
  . <(sed '/^# On start,/,$d' "$AH_ROOT/bin/mem-guard")
  tr() { printf 'fixture-private-argv'; }
  tree_rss_mb() { printf '300'; }
  start_time() { printf '1'; }
  descendants() { :; }
  scope_dir() { :; } # Never stop the test runner's heavy scope.
  kill() { :; }
  notify() { printf '%s\n' "$3"; }
  notice=$(freeze "$BASHPID")
  if grep -Fq 'fixture-private-argv' <<< "$notice"; then
    echo 'included process arguments in the memory guard notification' >&2
    exit 1
  fi
)
if run_sh 'false | true'; then
  echo 'installer pipeline ignored a failing command' >&2
  exit 1
fi
write_secret_env "$work/secret.env" OPENROUTER_API_KEY
chmod 644 "$work/secret.env"
write_secret_env "$work/secret.env" OPENROUTER_API_KEY
test "$(stat -c '%a' "$work/secret.env")" = 600

tool_field() {
  case "$2" in
    check) echo 'false' ;;
    install|arch) echo 'sudo true' ;;
  esac
}
mkdir -p "$HOME/.local/bin"
printf '%s\n' '#!/bin/bash' '[ "$1" = true ]' >"$HOME/.local/bin/sudo"
chmod +x "$HOME/.local/bin/sudo"
if (ALLOW_SYSTEM_PACKAGES=0; install_tool curl-fixture); then
  echo 'allowed system package installation by default' >&2
  exit 1
fi
ALLOW_SYSTEM_PACKAGES=1 install_tool curl-fixture

mkdir -p "$HOME/.codex" "$HOME/.local/bin"
printf '%s\n' '#!/bin/bash' 'printf "%s\n" "$@" >> "$HOME/restic.log"' > "$HOME/.local/bin/restic"
chmod +x "$HOME/.local/bin/restic"
export PATH="$HOME/.local/bin:$PATH"
export RESTIC_PASSWORD_FILE="$work/password" RESTIC_LOCAL_REPO="$work/restic"
if bash "$AH_ROOT/bin/agent-backup"; then
  echo 'reported success without a backup scope' >&2
  exit 1
fi
test ! -e "$HOME/restic.log"
printf '%s\n' "$work/template" > "$work/backup-paths"
BACKUP_PATHS_FILE="$work/backup-paths" bash "$AH_ROOT/bin/agent-backup"
grep -Fxq "$work/template" "$HOME/restic.log"
if grep -Fxq '**/*.log' "$HOME/restic.log"; then
  echo 'applied agent-state exclusions to explicitly selected paths' >&2
  exit 1
fi
if grep -Fxq "$HOME/.codex" "$HOME/restic.log"; then
  echo 'included authenticated state in selected-path backup' >&2
  exit 1
fi
BACKUP_INCLUDE_AGENT_STATE=1 bash "$AH_ROOT/bin/agent-backup"
grep -Fxq "$HOME/.codex" "$HOME/restic.log"

bash "$AH_ROOT/setup.sh" --only configs >/dev/null
grep -Fxq 'approval_policy = "on-request"' "$HOME/.codex/config.toml"
grep -Fxq 'sandbox_mode = "workspace-write"' "$HOME/.codex/config.toml"
jq -e 'has("permissions") or has("remoteControlAtStartup") or has("crossSessionInbound") | not' "$HOME/.claude/settings.json" >/dev/null
jq -e '.toolPermission == null and .permissions == null and .trustedWorkspaces == null' "$HOME/.gemini/antigravity-cli/settings.json" >/dev/null
jq -e '.permissions[0].effect == "ask"' "$HOME/.config/opencode/opencode.json" >/dev/null
printf '%s\n' '{"permission":"deny","custom":true}' > "$HOME/.config/opencode/opencode.json"
bash "$AH_ROOT/setup.sh" --only configs >/dev/null
jq -e '.permission == "deny" and (.permissions | not) and .custom == true' "$HOME/.config/opencode/opencode.json" >/dev/null
FIXTURE
then
  err "checkout, installer, backup or secret-file fixture failed"
fi
rm -rf "$safe_root"
[ "$fail" -eq "$b" ] && pass "checkouts, installer environment, backups and secret modes behave safely"

bash tests/test_setup.sh || err 'setup acceptance fixtures failed'

echo "==> 10. Validate skills-sync against an isolated bank"
bash tests/test_skills_sync.sh || err "skills-sync fixture failed"

echo "==> 11. Validate installed previews and managed skill category reconciliation"
if ! bash tests/test_dry_run_verify.sh; then err "installed preview or skill category fixture failed"; fi

echo "==> 12. Validate the setup entry environment"
if ! bash tests/test_setup_environment.sh; then err "setup entry environment fixture failed"; fi

echo "==> 13. Audit public tree for private identifiers"
b=$fail
private_names='agent-home-privat[e]|duolif[y]|(^|[^[:alnum:]_])gs[m]([^[:alnum:]_]|$)|taphoa-min[i]|optimize-toke[n]|po-mento[r]|workspace-cleanup-[2]|unreviewed-agent-wor[k]'
private_values='(^|[^[:alnum:]_.-])/home/[[:alnum:]_-]+|\.ts\.net\b|\b100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.[0-9]{1,3}\.[0-9]{1,3}\b'
private_values+='|(CLOUDFLARE_ACCOUNT_ID|["]accountId["])[[:blank:]]*[:=][[:blank:]]*["]?([[:xdigit:]]{32})\b|/accounts/[[:xdigit:]]{32}\b'
if git grep --no-index --exclude-standard -Iil -E "$private_names|$private_values" -- .; then
  err "private project, bot, host or account data found"
elif [ "$?" -ne 1 ]; then
  err "could not scan for private project, bot, host and account data"
fi
if find . -name .git -prune -o -type f -print | grep -iE "$private_names"; then
  err "private project or bot identifier found in a path"
fi

contact_pattern='datamonster[r]|[[:alnum:]_.%+-]+@[[:alnum:].-]+\.[[:alpha:]]{2,}'
if candidates=$(git grep --no-index --exclude-standard -Iin -E "$contact_pattern" -- .); then
  # Keep exact public project links, upstream license credits and reserved example addresses.
  unexpected=$(sed -E \
    -e '/^LICENSE:[0-9]+:Copyright \(c\) 2026 datamonste[r]r$/d' \
    -e 's#https://github\.com/datamonste[r]r/(agent-home|so|other-skill)(\.git)?([^[:alnum:]_./-]|$)#\3#g' \
    -e 's#https://raw\.githubusercontent\.com/datamonste[r]r/agent-home/main/bootstrap\.sh([^[:alnum:]_./-]|$)#\1#g' \
    -e 's#(^|[^[:alnum:]_./-])datamonste[r]r/agent-home([/@`[:space:]]|$)#\1\2#g' \
    -e 's#[[:alnum:]_.%+-]+@example\.(com|net|org|invalid)\b##g' \
    -e '/^skills\/bank\/ui-styling\/canvas-fonts\/[^:]+-OFL\.txt:/d' \
    -e '/^skills\/bank\/design-system\/scripts\/generate-slide\.py:/s/hello[@]claudekit\.ai//g' \
    <<<"$candidates" | grep -iE "$contact_pattern" | cut -d: -f1,2 || true)
  if [ -n "$unexpected" ]; then
    printf '%s\n' "$unexpected"
    err "unapproved email or repository owner reference found"
  fi
elif [ "$?" -ne 1 ]; then
  err "could not scan for emails and repository owner references"
fi
[ "$fail" -eq "$b" ] && pass "public tree audit found no private identifiers"

if [ "$fail" -gt 0 ]; then
  echo "FAILED with $fail error(s)" >&2
  exit 1
fi
echo "ALL CONSISTENCY TESTS PASSED"
