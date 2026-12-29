#!/bin/bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT
mkdir "$fixture"/{src,home,tmp,bin,config,data,runtime}
cp "$root/setup.sh" "$fixture/src/"
for path in lib components config manifest systemd bin skills; do ln -s "$root/$path" "$fixture/src/$path"; done
: >"$fixture/src/.env"

# Record variable names only. Keep executing the real utilities.
for utility in dirname date jq; do
  cat >"$fixture/bin/$utility" <<'SH'
#!/bin/bash
set -eu
tool=${0##*/}
printf '%s\n' "$tool" >>"${HOME%/*}/utility-calls"
for name in ANTHROPIC_API_KEY NPM_TOKEN AWS_SECRET_ACCESS_KEY FIXTURE_ARBITRARY_SECRET CONTEXT7_API_KEY OPENROUTER_API_KEY GH_TOKEN; do
  if [[ -v $name ]]; then printf '%s %s\n' "$tool" "$name" >>"${HOME%/*}/utility-inherited"; fi
done
if /usr/bin/printenv fixture.arbitrary >/dev/null; then printf '%s %s\n' "$tool" fixture.arbitrary >>"${HOME%/*}/utility-inherited"; fi
test "$XDG_CONFIG_HOME" = "${HOME%/*}/config"
test "$XDG_DATA_HOME" = "${HOME%/*}/data"
test "$XDG_RUNTIME_DIR" = "${HOME%/*}/runtime"
exec "/usr/bin/$tool" "$@"
SH
  chmod +x "$fixture/bin/$utility"
done

printf '#!/bin/bash\nexit 1\n' >"$fixture/bin/systemctl"
chmod +x "$fixture/bin/systemctl"

mkdir -p "$fixture/home/.gemini/config"
printf '%s\n' '{"mcpServers":{"context7":{"headers":{"CONTEXT7_API_KEY":"fixture-configured"}}}}' >"$fixture/home/.gemini/config/mcp_config.json"
setup() {
  env -i HOME="$fixture/home" TMPDIR="$fixture/tmp" PATH="$fixture/bin:/usr/bin:/bin" \
    XDG_CONFIG_HOME="$fixture/config" XDG_DATA_HOME="$fixture/data" XDG_RUNTIME_DIR="$fixture/runtime" \
    ANTHROPIC_API_KEY=fixture-ambient NPM_TOKEN=fixture-ambient AWS_SECRET_ACCESS_KEY=fixture-ambient \
    FIXTURE_ARBITRARY_SECRET=fixture-ambient fixture.arbitrary=fixture-ambient \
    CONTEXT7_API_KEY=fixture-context OPENROUTER_API_KEY=fixture-router GH_TOKEN=fixture-github \
    "$fixture/src/setup.sh" "$@"
}

# Use a stub entry point: a real run without options would install everything.
mkdir -p "$fixture/args/lib"
cp "$root/setup.sh" "$fixture/args/"
cp "$root/lib/setup-env.sh" "$fixture/args/lib/"
printf '%s\n' 'printf "<%s>" "$#" "$@"' >"$fixture/args/lib/setup-main.sh"
test "$("$fixture/args/setup.sh")" = '<0>' || { printf 'FAIL: setup without options received arguments\n' >&2; exit 1; }
test "$("$fixture/args/setup.sh" --only 'a b')" = '<2><--only><a b>' || { printf 'FAIL: setup changed its arguments\n' >&2; exit 1; }
printf 'PASS: setup arguments\n'

failures=0
if [ "$#" -eq 0 ]; then set -- list verify preview; fi
for name in "$@"; do
  rm -f "$fixture"/utility-{calls,inherited}
  if [ "$name" = preview ]; then
    find "$fixture"/{home,tmp,config,data,runtime} -printf '%p %s %T@\n' | sort >"$fixture/before"
    setup --dry-run --only configs,services >"$fixture/$name.log" 2>&1
    find "$fixture"/{home,tmp,config,data,runtime} -printf '%p %s %T@\n' | sort >"$fixture/after"
    cmp "$fixture/before" "$fixture/after"
  else
    setup "--$name" >"$fixture/$name.log" 2>&1
  fi
  grep -Fxq dirname "$fixture/utility-calls"
  case "$name" in
    list) grep -Fxq configs "$fixture/$name.log" ;;
    preview) grep -Fq "merge heavy-gate hook" "$fixture/$name.log" ;;
    verify)
      grep -Fxq date "$fixture/utility-calls"
      grep -Fxq jq "$fixture/utility-calls"
      grep -Fq 'ok agy authenticated Context7 MCP' "$fixture/$name.log" ;;
  esac
  if grep -Eq 'fixture-(ambient|context|router|github)' "$fixture/$name.log"; then
    printf 'FAIL: %s printed a setup value\n' "$name" >&2
    failures=$((failures + 1))
  fi
  if [ -s "$fixture/utility-inherited" ]; then
    printf 'FAIL: --%s inherited setup values in utility processes\n' "$name" >&2
    sort -u "$fixture/utility-inherited" >&2
    failures=$((failures + 1))
  else
    printf 'PASS: --%s utility environment\n' "$name"
  fi
done
test "$failures" -eq 0
