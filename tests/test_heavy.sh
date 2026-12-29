#!/usr/bin/env bash
# Hermetic checks for bin/heavy (slots, caps, cleanup, nesting) and bin/heavy-gate (deny patterns).
# shellcheck disable=SC2016,SC2317,SC2329,SC2088
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }

# ---- heavy-gate ------------------------------------------------------------------------------
gate() { jq -n --arg c "$1" '{tool_name:"Bash",tool_input:{command:$c}}' | "$ROOT/bin/heavy-gate"; }

gate_denies() {
  local out
  out=$(gate "$1") || fail "gate errored on: $1"
  jq -e '.hookSpecificOutput | .hookEventName == "PreToolUse" and .permissionDecision == "deny"
    and (.permissionDecisionReason | contains("heavy "))' <<<"$out" >/dev/null || fail "gate allowed: $1"
}

gate_allows() {
  local out
  out=$(gate "$1") || fail "gate errored on: $1"
  [ -z "$out" ] || fail "gate denied: $1"
}

gate_cases() {
  local c
  for c in 'pnpm test' 'pnpm run check:changed' 'cd web && pnpm run check' 'pnpm exec vitest run foo' \
    'pnpm --filter web build' 'pnpm -r test' 'npm run lint' 'npm test' 'bun test' 'bun run typecheck' 'yarn build' \
    'vitest run' 'npx playwright test' 'playwright test --ui' 'cargo build --release' 'cargo +nightly clippy' \
    'cargo test -p core' 'cargo nextest run' 'tsc -b' 'pnpm exec tsc -b' 'FOO=1 pnpm test 2>&1 | tail -5' \
    'bash -lc "pnpm test"' 'time cargo test' 'ls && heavy true; pnpm test' 'heavy cargo build && cargo test' \
    $'cd a\npnpm test' 'go test ./...' 'next build'; do
    gate_denies "$c"
  done
  for c in 'heavy pnpm test' 'cd web && heavy pnpm run check' 'heavy bash -c "pnpm test"' 'FOO=1 heavy cargo build' \
    'grep test foo' 'echo pnpm test' 'git commit -m "run pnpm test; cargo build"' 'git log --grep=build' \
    'cat tests/test.sh' 'pnpm install' 'pnpm dev' 'cargo fmt' 'cargo --version' 'tsc --version' \
    'pnpm exec vitest --version' 'ls; cd x' 'cargo run'; do
    gate_allows "$c"
  done
  # Malformed input and non-command tools fail open.
  [ -z "$(printf 'not json' | "$ROOT/bin/heavy-gate")" ] || fail 'gate denied malformed input'
  [ -z "$(printf '{"tool_name":"Read","tool_input":{"file_path":"x"}}' | "$ROOT/bin/heavy-gate")" ] \
    || fail 'gate denied a non-command tool'
  # Already running inside heavy, and the explicit off switch, pass.
  [ -z "$(jq -n '{tool_input:{command:"pnpm test"}}' | HEAVY_ACTIVE=1 "$ROOT/bin/heavy-gate")" ] || fail 'gate denied inside heavy'
  [ -z "$(jq -n '{tool_input:{command:"pnpm test"}}' | HEAVY_GATE=off "$ROOT/bin/heavy-gate")" ] || fail 'HEAVY_GATE=off ignored'
}

# ---- heavy -----------------------------------------------------------------------------------
unset HEAVY_ACTIVE HEAVY_GATE
export HEAVY_DIR="$work/run" HOME="$work/home" XDG_CONFIG_HOME="$work/home/.config"
mkdir -p "$work/run" "$work/home"
# Plain exec (no function) so $! of a background run is heavy's own pid.
heavy() { "$ROOT/bin/heavy" "$@"; }

heavy_env() {
  local out rc=0
  out=$(heavy bash -c 'echo "$RUNNER_UP_CORES $CARGO_BUILD_JOBS $MAKEFLAGS"; pwd; exit 7' 2>&1) || rc=$?
  [ "$rc" = 7 ] || fail "heavy changed the exit code ($rc)"
  grep -Fxq '4 4 -j4' <<<"$out" || fail "heavy did not export the core limits: $out"
  grep -Fxq "$PWD" <<<"$out" || fail 'heavy changed the working directory'
  out=$(HEAVY_CPU_QUOTA=250 heavy bash -c 'echo "$RUNNER_UP_CORES $MAKEFLAGS"' 2>&1)
  grep -Fxq '3 -j3' <<<"$out" || fail "HEAVY_CPU_QUOTA did not round up to whole cores: $out"
  mkdir -p "$work/home/.config/heavy"
  printf 'HEAVY_CPU_QUOTA=200\n' >"$work/home/.config/heavy/env"
  out=$(heavy bash -c 'echo "$RUNNER_UP_CORES"' 2>&1)
  grep -Fxq 2 <<<"$out" || fail "~/.config/heavy/env was not read: $out"
  rm -f "$work/home/.config/heavy/env"
  [ "$(printf 'piped\n' | heavy cat)" = piped ] || fail 'heavy lost stdin'
}

heavy_cgroup() {
  have_scope=0
  if systemd-run --user --scope --quiet -- true >/dev/null 2>&1; then have_scope=1; fi
  if [ "$have_scope" = 0 ]; then printf 'SKIP: heavy_cgroup (no systemd-run --user)\n'; return 0; fi
  local out
  out=$(HEAVY_MEMORY_MAX=1G HEAVY_CPU_QUOTA=200 heavy bash -c \
    'd=/sys/fs/cgroup$(cut -d: -f3 /proc/self/cgroup); cat "$d/memory.max" "$d/memory.high" "$d/cpu.max"' 2>&1)
  [ "$(sed -n 1p <<<"$out")" = 1073741824 ] || fail "MemoryMax not applied: $out"
  # The kernel rounds limits down to whole pages.
  [ "$(($(sed -n 2p <<<"$out") - 966367641))" -gt -4096 ] || fail "MemoryHigh is not 90% of MemoryMax: $out"
  [ "$(sed -n 3p <<<"$out")" = '200000 100000' ] || fail "CPUQuota not applied: $out"
}

heavy_nested() {
  local out
  out=$(heavy "$ROOT/bin/heavy" "$ROOT/bin/heavy" bash -c 'echo nested-$HEAVY_ACTIVE' 2>&1)
  [ "$out" = nested-1 ] || fail "nested heavy did not just exec: $out"
}

heavy_slots() {
  local out rc=0
  "$ROOT/bin/heavy" sleep 8 & p1=$!
  "$ROOT/bin/heavy" sleep 8 & p2=$!
  sleep 1.5
  out=$(HEAVY_SLOTS=2 HEAVY_WAIT=2 heavy true 2>&1) || rc=$?
  kill "$p1" "$p2" 2>/dev/null || true
  wait "$p1" "$p2" 2>/dev/null || true
  [ "$rc" != 0 ] || fail 'heavy ran with all slots busy'
  grep -Fq 'sleep 8' <<<"$out" || fail "heavy did not name the slot holders: $out"
  grep -Fq 'gave up after 2s' <<<"$out" || fail "heavy did not report the wait timeout: $out"
  # Slots are free again once the holders are gone.
  sleep 1
  heavy true || fail 'slots were not released'
}

heavy_orphans() {
  local tag=$((9100 + RANDOM % 800)) rc=0
  heavy bash -c "sleep $tag & echo started" >/dev/null 2>&1 || fail 'heavy failed'
  sleep 1
  if pgrep -x sleep -a | grep -Fq " $tag"; then pkill -x -f "sleep $tag" || true; fail 'orphan survived the command'; fi
  "$ROOT/bin/heavy" bash -c "sleep $((tag + 1000)) & sleep $((tag + 2000))" >/dev/null 2>&1 &
  local hp=$!
  sleep 1
  kill -TERM "$hp"
  wait "$hp" 2>/dev/null || rc=$?
  sleep 1
  [ "$rc" = 143 ] || fail "interrupted heavy returned $rc"
  if pgrep -x sleep -a | grep -Eq " $((tag + 1000))| $((tag + 2000))"; then
    pkill -x -f "sleep $((tag + 1000))" || true; pkill -x -f "sleep $((tag + 2000))" || true
    fail 'orphan survived an interrupt'
  fi
}

heavy_fallback() {
  local bin="$work/nosystemd" c out
  mkdir -p "$bin"
  for c in bash env nice ionice timeout flock sleep date awk tr cat true mkdir rm kill grep sed id; do
    ln -sf "$(type -P "$c")" "$bin/$c"
  done
  out=$(env PATH="$bin" "$ROOT/bin/heavy" bash -c 'echo "cores=$RUNNER_UP_CORES"; exit 3' 2>&1) && fail 'fallback lost the exit code'
  grep -Fq 'cores=4' <<<"$out" || fail "fallback did not run the command: $out"
  grep -Fq 'nice/ionice only' <<<"$out" || fail "fallback was not announced: $out"
}

# ---- mem-guard target selection -----------------------------------------------------------------
mem_guard_targets() {
  local tag=$((7100 + RANDOM % 800)) hp py='' scoped='' esb=''
  # Node 24 renames its main thread; reproduce with a process whose comm no longer names the tool.
  python3 - "$tag" <<'PY' &
import ctypes, sys, time
ctypes.CDLL(None).prctl(15, b"MainThread", 0, 0, 0)  # PR_SET_NAME
time.sleep(int(sys.argv[1]))
PY
  py=$!
  # Copy bash, because sleep can be a multi-call binary that rejects other names.
  cp "$(type -P bash)" "$work/esbuild"
  mkfifo "$work/hold"
  # shellcheck disable=SC2016
  "$work/esbuild" -c 'read -rt "$1" _ <>"$2"' esbuild "$tag" "$work/hold" & esb=$!
  sleep 0.5
  [ "$(cat "/proc/$py/comm")" = MainThread ] || fail 'fixture did not rename its comm'
  if "$ROOT/bin/heavy" true 2>/dev/null && systemd-run --user --scope --quiet -- true >/dev/null 2>&1; then
    "$ROOT/bin/heavy" sleep "$tag" & hp=$!
    sleep 1
    scoped=$(pgrep -P "$hp" -x timeout || true)  # heavy wraps the command in timeout
  fi
  (
    # shellcheck disable=SC1090
    . <(sed '/^# On start,/,$d' "$ROOT/bin/mem-guard")
    # Only fixtures count as big, so real heavy scopes on this machine are never picked.
    tree_rss_mb() { case " $py $esb $scoped " in *" $1 "*) printf '999' ;; *) printf '0' ;; esac; }
    [[ "$(exe_name "$py")" =~ $HEAVY_RE ]] || fail "renamed-comm python not matched by exe name: $(exe_name "$py")"
    [[ "$(exe_name "$esb")" =~ $HEAVY_RE ]] || fail 'esbuild not matched by exe name'
    pick_target >"$work/target"
  )
  kill "$py" "$esb" 2>/dev/null || true
  if [ -n "$scoped" ]; then
    # With a heavy scope running, the scope's root wins over younger non-scope matches.
    [ "$(cat "$work/target")" = "$scoped" ] || fail "mem-guard did not prefer the heavy scope ($(cat "$work/target") vs $scoped)"
    kill "$hp" 2>/dev/null || true
    wait "$hp" 2>/dev/null || true
  else
    [ "$(cat "$work/target")" = "$esb" ] || fail "mem-guard picked $(cat "$work/target"), expected the esbuild process $esb"
  fi
  wait "$py" "$esb" 2>/dev/null || true
}

if [ "$#" -eq 0 ]; then set -- mem_guard_targets gate_cases heavy_env heavy_cgroup heavy_nested heavy_slots heavy_orphans heavy_fallback; fi
for test_case in "$@"; do
  "$test_case"
  printf 'PASS: %s\n' "$test_case"
done
