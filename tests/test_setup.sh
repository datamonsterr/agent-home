#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }

setup() {
  env -i HOME="$fixture/home" TMPDIR="$fixture/tmp" PATH="$fixture/bin:/usr/bin:/bin" \
    "$ROOT/setup.sh" "$@" >"$fixture/setup.log" 2>&1
}

reset_fixture() {
  rm -rf -- "${fixture:?}"/{home,bin,tmp}
  mkdir "$fixture/home" "$fixture/bin" "$fixture/tmp"
}

heavy_gate_hooks() {
  mkdir -p "$fixture/home/.codex" "$fixture/home/.claude"
  printf '%s\n' '{"hooks":{"PreToolUse":[{"hooks":[{"type":"command","command":"agent-hook"}]}]}}' \
    >"$fixture/home/.codex/hooks.json"
  printf '%s\n' '{"hooks":{"PreToolUse":[{"matcher":"*","hooks":[{"type":"command","command":"other-hook"}]}]}}' \
    >"$fixture/home/.claude/settings.json"
  setup --only configs || { tail -n 3 "$fixture/setup.log" >&2; fail 'setup --only configs failed'; }
  { [ -x "$fixture/home/.local/bin/heavy" ] && [ -x "$fixture/home/.local/bin/heavy-gate" ]; } \
    || fail 'setup did not install heavy and heavy-gate'
  local gate="$fixture/home/.local/bin/heavy-gate" file
  for file in "$fixture/home/.codex/hooks.json" "$fixture/home/.claude/settings.json"; do
    jq -e --arg gate "$gate" '[.hooks.PreToolUse[] | select(.matcher == "Bash") | .hooks[].command] | index($gate) != null' "$file" >/dev/null \
      || fail "heavy-gate was not registered in $file"
  done
  jq -e '[.hooks.PreToolUse[].hooks[].command] | index("agent-hook") != null' "$fixture/home/.codex/hooks.json" >/dev/null \
    || fail 'setup dropped another tool'"'"'s Codex hook'
  jq -e '[.hooks.PreToolUse[].hooks[].command] | index("other-hook") != null' "$fixture/home/.claude/settings.json" >/dev/null \
    || fail 'setup dropped another tool'"'"'s Claude hook'
  setup --only configs || fail 'setup --only configs failed on rerun'
  [ "$(jq '[.hooks.PreToolUse[].hooks[].command | select(endswith("heavy-gate"))] | length' "$fixture/home/.codex/hooks.json")" = 1 ] \
    || fail 'rerun duplicated the Codex heavy-gate hook'
  [ "$(jq '[.hooks.PreToolUse[].hooks[].command | select(endswith("heavy-gate"))] | length' "$fixture/home/.claude/settings.json")" = 1 ] \
    || fail 'rerun duplicated the Claude heavy-gate hook'
}

skip() {
  if setup --only configs --skip mcp,configz; then
    fail 'setup accepted an unknown component mixed into --skip'
  fi
  if ! grep -Fq 'configz' "$fixture/setup.log" || ! grep -Fq -- '--list' "$fixture/setup.log"; then
    fail 'the skip error should name the typo and point to --list'
  fi
  [ -z "$(ls -A "$fixture/home")" ] || fail 'setup wrote files before rejecting --skip'
  if setup --dry-run --only configs --skip configz --skip=mcp; then
    fail 'a later --skip hid an invalid exclusion'
  fi
  if setup --dry-run --only configs '--skip=mcp services'; then
    fail 'setup treated space-separated names as one valid exclusion'
  fi

  setup --only configs,services --skip services || fail 'valid --skip failed'
  [ -f "$fixture/home/.claude/settings.json" ] || fail 'valid --skip excluded a different component'
  [ ! -e "$fixture/home/.config/systemd" ] || fail 'setup ran a skipped component'
}

symlink() {
  local claude_dir="$fixture/home/.claude" opencode_dir="$fixture/home/.config/opencode"
  local codex_dir="$fixture/home/.codex"
  mkdir -p "$claude_dir" "$opencode_dir" "$codex_dir"
  printf '{"custom":true}\n' >"$fixture/settings.json"
  printf 'dotfiles\n' >"$fixture/instructions.md"
  ln -s "$fixture/settings.json" "$claude_dir/settings.json"
  ln -s "$fixture/settings.json" "$opencode_dir/opencode.json"
  ln -s "$fixture/instructions.md" "$claude_dir/CLAUDE.md"
  ln -s "$fixture/missing.toml" "$codex_dir/config.toml"

  setup --only configs || fail 'setup could not handle linked configuration'
  [ "$(readlink "$claude_dir/settings.json")" = "$fixture/settings.json" ] \
    || fail 'setup replaced the Claude settings symlink'
  [ "$(readlink "$opencode_dir/opencode.json")" = "$fixture/settings.json" ] \
    || fail 'setup replaced the OpenCode settings symlink'
  [ "$(readlink "$claude_dir/CLAUDE.md")" = "$fixture/instructions.md" ] \
    || fail 'setup replaced the Claude instructions symlink'
  { [ "$(readlink "$codex_dir/config.toml")" = "$fixture/missing.toml" ] \
    && [ -f "$codex_dir/config.toml.agent-home" ] && [ ! -e "$fixture/missing.toml" ]; } \
    || fail 'setup did not preserve the dangling Codex symlink and write a sidecar'
  { [ "$(cat "$fixture/settings.json")" = '{"custom":true}' ] \
    && [ "$(cat "$fixture/instructions.md")" = dotfiles ]; } \
    || fail 'setup changed a symlink target'
  grep -Fq 'symlink' "$fixture/setup.log" || fail 'setup did not explain why linked configs were preserved'
}

dry_run_probes() {
  local tool
  for tool in opencode node ldd; do
    cat >"$fixture/bin/$tool" <<'EOF'
#!/bin/bash
printf '%s\n' "$0" >>"$HOME/version-probe.log"
printf 'version 2.4.4\n'
EOF
    chmod +x "$fixture/bin/$tool"
  done

  setup --dry-run --only prereqs,agents || fail 'preview failed with version-command fixtures on PATH'
  [ ! -e "$fixture/home/version-probe.log" ] || fail 'preview executed a version command that wrote to HOME'
  grep -Fq 'install opencode' "$fixture/setup.log" || fail 'preview omitted the OpenCode install plan'
}

tool_versions() (
  export HOME=$fixture/home PATH=$fixture/bin:/usr/bin:/bin TMPDIR=$fixture/tmp AH_ROOT=$fixture
  export AH_BIN_DIR=$HOME/.local/bin XDG_DATA_HOME=$HOME/.local/share
  mkdir -p "$fixture/manifest"
  cp "$ROOT/manifest/tools.json" "$fixture/manifest/"
  # shellcheck source=lib/common.sh
  . "$ROOT/lib/common.sh"
  # shellcheck source=components/extras.sh
  . "$ROOT/components/extras.sh"
  # shellcheck source=components/agents.sh
  . "$ROOT/components/agents.sh"
  cat >"$fixture/bin/npm" <<'EOF'
#!/bin/bash
case "$1" in
  view) [ "$*" = 'view @anthropic-ai/claude-code version' ] && cat "$HOME/latest" ;;
  install) echo "${!#}" >>"$HOME/installed" ;;
  *) exit 1 ;;
esac
EOF
  cat >"$fixture/bin/curl" <<'EOF'
#!/bin/bash
case "${!#}" in
  https://api.github.com/repos/gitleaks/gitleaks/releases/latest)
    printf '%s\n' "$*" >>"$HOME/curl-argv"
    header=''
    if [[ " $* " == *' -H @- '* ]]; then read -r header; fi
    [ "$header" = "$(cat "$HOME/expected-header")" ] || exit 1
    cat "$HOME/release" ;;
  */manifests/linux_amd64.json|*/manifests/linux_arm64.json) cat "$HOME/release" ;;
  https://example.invalid/asset)
    while [ "$1" != -o ]; do shift; done
    cp "$HOME/archive" "$2" ;;
  *) exit 1 ;;
esac
EOF
  # shellcheck disable=SC2016
  printf '#!/bin/bash\ncat "$HOME/current"\n' >"$fixture/bin/claude"
  printf '#!/bin/bash\nexit 1\n' >"$fixture/bin/gitleaks"
  cp "$fixture/bin/gitleaks" "$fixture/bin/agy"
  chmod +x "$fixture/bin/"*
  echo 2.1.9 >"$HOME/latest"
  install_tool claude
  grep -Fxq '@anthropic-ai/claude-code@2.1.9' "$HOME/installed"
  echo '2.1.10 (Claude Code)' >"$HOME/current"
  install_tool claude
  rm "$HOME/latest"
  install_tool claude 2>"$HOME/log"
  grep -Fq 'cannot resolve claude' "$HOME/log"
  rm "$HOME/current"
  if (install_tool claude) 2>"$HOME/log"; then fail 'installed without resolving'; fi
  grep -Fq 'error: cannot resolve claude' "$HOME/log"
  [ "$(wc -l <"$HOME/installed")" = 1 ]
  echo '2.1.10 (Claude Code)' >"$HOME/current"
  sed -i '/"name": "claude"/s/"latest"/"2.1.1"/' "$fixture/manifest/tools.json"
  install_tool claude
  [ "$(tail -1 "$HOME/installed")" = '@anthropic-ai/claude-code@2.1.1' ]

  export GH_TOKEN=fixture
  echo 'Authorization: Bearer fixture' >"$HOME/expected-header"
  local arch=x64 digest value
  if [ "$(uname -m)" = aarch64 ]; then arch=arm64; fi
  echo fixture >"$HOME/gitleaks"
  tar -czf "$HOME/archive" -C "$HOME" gitleaks
  digest=$(sha256sum <"$HOME/archive")
  for value in null "$(printf '"sha256:%064d"' 0)" "\"sha256:${digest%% *}\""; do
    cat >"$HOME/release" <<EOF
{"tag_name":"v1.2.3","assets":[{"name":"gitleaks_1.2.3_linux_$arch.tar.gz","digest":$value,"browser_download_url":"https://example.invalid/asset"}]}
EOF
    if [ "$value" = "\"sha256:${digest%% *}\"" ]; then
      install_tool gitleaks
      cmp "$HOME/gitleaks" "$AH_BIN_DIR/gitleaks"
    else
      if (install_tool gitleaks); then fail 'accepted missing or incorrect digest'; fi
      [ ! -e "$AH_BIN_DIR/gitleaks" ]
    fi
  done
  # Without GH_TOKEN, use the GitHub CLI login. Without a login, ask anonymously.
  unset GH_TOKEN
  cat >"$fixture/bin/gh" <<'EOF'
#!/bin/bash
[ "$*" = 'auth token -h github.com' ] && [ -e "$HOME/gh-token" ] && cat "$HOME/gh-token"
EOF
  chmod +x "$fixture/bin/gh"
  echo cli-secret >"$HOME/gh-token"
  echo 'Authorization: Bearer cli-secret' >"$HOME/expected-header"
  value=$(resolve_version gitleaks 2>&1) || fail 'did not use the GitHub CLI login'
  [[ "$value" == 1.2.3$'\n'* && "$value" != *cli-secret* ]] || fail 'GitHub CLI token leaked into output'
  if grep -Fq cli-secret "$HOME/curl-argv"; then fail 'GitHub CLI token leaked into argv'; fi
  rm "$HOME/gh-token"
  : >"$HOME/expected-header"
  value=$(resolve_version gitleaks 2>&1) || fail 'lookup without a GitHub login failed'

  echo fixture >"$HOME/antigravity"
  tar -czf "$HOME/archive" -C "$HOME" antigravity
  digest=$(sha512sum <"$HOME/archive")
  printf '{"version":"1.2.3","url":"https://example.invalid/asset","sha512":"%s"}\n' "${digest%% *}" >"$HOME/release"
  install_tool agy
  cmp "$HOME/antigravity" "$AH_BIN_DIR/agy"

  PATH=$fixture/bin:$PATH
  cat >"$fixture/bin/npm" <<'EOF'
#!/bin/bash
case "$1" in
  view) echo 0.180.0 ;;
  install)
    mkdir -p "$AH_BIN_DIR"
    printf '#!/bin/bash\necho "codex 0.180.0"\n' >"$AH_BIN_DIR/codex"
    chmod +x "$AH_BIN_DIR/codex" ;;
  *) exit 1 ;;
esac
EOF
  printf '#!/bin/bash\necho "codex 0.179.0"\n' >"$fixture/bin/codex"
  chmod +x "$fixture/bin/"*
  hash codex
  install_tool codex 2>"$HOME/log"
  grep -Fq "warn codex: codex 0.179.0 at $fixture/bin/codex hides the new copy in $AH_BIN_DIR" "$HOME/log" \
    || fail 'shadow warning omitted the tool, version, or paths'
  grep -Fq 'update or remove' "$HOME/log" || fail 'shadow warning omitted remediation'
  [ "$("$AH_BIN_DIR/codex" --version)" = 'codex 0.180.0' ] || fail 'shadowed install failed'
  rm "$fixture/bin/codex" "$AH_BIN_DIR/codex"
  install_tool codex 2>"$HOME/log"
  [ ! -s "$HOME/log" ] || fail 'normal install warned about shadowing'
  [ "$(codex --version)" = 'codex 0.180.0' ] || fail 'normal install not found on PATH'
)

installer_environment() {
  local tool
  cat >"$fixture/bin/npm" <<'EOF'
#!/bin/bash
set -eu
tool=${0##*/}
case "$tool" in
  npm)
    test "$NPM_CONFIG_USERCONFIG" = "$HOME/custom-npmrc"
    test "$CARGO_HOME" = "$HOME/custom-cargo"
    if [ "$1" = view ]; then echo 1.0.0; fi ;;
esac
test "$XDG_CONFIG_HOME" = "$HOME/custom-config"
test "$TMPDIR" = "${HOME%/*}/tmp"
printf '%s\n' "$tool" >>"$HOME/tools.log"
for name in AWS_SECRET_ACCESS_KEY GITHUB_TOKEN ANTHROPIC_API_KEY OPENAI_API_KEY ARBITRARY_MARKER_SECRET; do
  if [[ -v $name ]]; then printf '%s:%s\n' "$tool" "$name" >>"$HOME/inherited.log"; fi
done
EOF
  cat >"$fixture/bin/curl" <<'EOF'
#!/bin/bash
echo '{"version":"1.5.25"}'
EOF
  printf '#!/bin/bash\nprintf "1.5.25\\n"\n' >"$fixture/bin/agy"
  printf '#!/bin/bash\nexit 1\n' >"$fixture/bin/systemctl"
  for tool in claude codex opencode; do printf '#!/bin/bash\nexit 1\n' >"$fixture/bin/$tool"; done
  cat >"$fixture/bin/install" <<'EOF'
#!/bin/bash
set -eu
case "$1:$2" in
  -m:*) tool=config-copy ;;
  *) exit 2 ;;
esac
printf '%s\n' "$tool" >>"$HOME/tools.log"
for name in AWS_SECRET_ACCESS_KEY ANTHROPIC_API_KEY ARBITRARY_MARKER_SECRET; do
  if [[ -v $name ]]; then printf '%s:%s\n' "$tool" "$name" >>"$HOME/inherited.log"; fi
done
exec /usr/bin/install "$@"
EOF
  chmod +x "$fixture/bin/"*

  env -i HOME="$fixture/home" TMPDIR="$fixture/tmp" PATH="$fixture/bin:/usr/bin:/bin" \
    XDG_CONFIG_HOME="$fixture/home/custom-config" CARGO_HOME="$fixture/home/custom-cargo" \
    NPM_CONFIG_USERCONFIG="$fixture/home/custom-npmrc" \
    AWS_SECRET_ACCESS_KEY=fixture-ambient-value GITHUB_TOKEN=fixture-ambient-value \
    ANTHROPIC_API_KEY=fixture-ambient-value OPENAI_API_KEY=fixture-ambient-value \
    ARBITRARY_MARKER_SECRET=fixture-ambient-value "$ROOT/setup.sh" --only agents,configs \
    >"$fixture/setup.log" 2>&1 || fail 'npm and config fixture did not complete'
  for tool in npm config-copy; do
    grep -Fxq "$tool" "$fixture/home/tools.log" || fail "missing installer call: $tool"
  done
  if [ -e "$fixture/home/inherited.log" ]; then
    sort -u "$fixture/home/inherited.log" >&2
    fail 'installer or file-copy command inherited ambient credentials'
  fi
  if grep -Fq 'fixture-ambient-value' "$fixture/setup.log"; then fail 'setup logged a credential value'; fi
}

template_render_environment() {
  cat >"$fixture/bin/envsubst" <<'EOF'
#!/bin/bash
set -eu
test "$HF_TOKEN" = fixture-render-only
test "$HOME" != ''
printf 'renderer invoked\n' >"$HOME/render-proof"
for name in AWS_SECRET_ACCESS_KEY NPM_TOKEN CONTEXT7_API_KEY ARBITRARY_MARKER_SECRET; do
  if [[ -v $name ]]; then printf '%s\n' "$name" >>"$HOME/render-inherited"; fi
done
case "$*" in *fixture-*) exit 2 ;; esac
exec /usr/bin/envsubst "$@"
EOF
  chmod +x "$fixture/bin/envsubst"
  # shellcheck disable=SC2016
  printf '%s\n' '{"path":"$HOME","key":"${HF_TOKEN}"}' >"$fixture/input.tmpl"
  # shellcheck disable=SC2016
  env -i HOME="$fixture/home" PATH="$fixture/bin:/usr/bin:/bin" TMPDIR="$fixture/tmp" AH_ROOT="$ROOT" \
    AWS_SECRET_ACCESS_KEY=fixture-ambient NPM_TOKEN=fixture-ambient CONTEXT7_API_KEY=fixture-unused \
    ARBITRARY_MARKER_SECRET=fixture-ambient HF_TOKEN=fixture-render-only \
    bash -euc '. "$AH_ROOT/lib/common.sh"; place_config_file "$1" "$HOME/config.json" 0600' _ "$fixture/input.tmpl" \
    >"$fixture/setup.log" 2>&1 || fail 'template fixture could not render'
  [ -f "$fixture/home/render-proof" ] || fail 'template fixture never reached envsubst'
  if [ -f "$fixture/home/render-inherited" ]; then
    sort -u "$fixture/home/render-inherited" >&2
    fail 'envsubst inherited variables outside the selected template'
  fi
  jq -e --arg home "$fixture/home" '.path == $home and .key == "fixture-render-only"' "$fixture/home/config.json" >/dev/null \
    || fail 'configured template variables were not rendered'
  [ "$(stat -c %a "$fixture/home/config.json")" = 600 ] || fail 'rendered private config lost its mode'
  if grep -Fq 'fixture-render-only' "$fixture/setup.log"; then fail 'template rendering printed a fixture secret'; fi
}

claude_admission() {
  local claude="$fixture/home/.claude" target="$fixture/linked-hooks"
  mkdir -p "$claude" "$target"
  ln -s "$target" "$claude/hooks"
  printf '%s\n' '{"hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"user-hook"},{"type":"command","command":"agent-hook"}]}]}}' \
    >"$claude/settings.json"
  setup --only configs || fail 'setup could not handle a protected Claude hook path'
  { [ "$(readlink "$claude/hooks")" = "$target" ] && [ -z "$(ls -A "$target")" ]; } \
    || fail 'setup modified Claude linked hooks'
  jq -e '[.hooks.PreToolUse[].hooks[].command | select(endswith("/heavy-gate") | not)] | sort == ["agent-hook","user-hook"]' "$claude/settings.json" >/dev/null \
    || fail 'setup registered the admission hook despite the protected destination'

  unlink "$claude/hooks"
  local hook="$claude/hooks/mem-admission.sh"
  mkdir "$claude/hooks"
  install -m 0755 "$ROOT/config/claude/hooks/mem-admission.sh" "$target/admission.sh"
  ln -s "$target/admission.sh" "$hook"
  setup --only configs || fail 'setup could not handle a protected Claude hook file'
  [ "$(readlink "$hook")" = "$target/admission.sh" ] || fail 'setup replaced the linked Claude hook file'
  cmp -s "$ROOT/config/claude/hooks/mem-admission.sh" "$target/admission.sh" \
    || fail 'setup modified the linked Claude hook file'
  jq -e '[.hooks.PreToolUse[].hooks[].command | select(endswith("/heavy-gate") | not)] | sort == ["agent-hook","user-hook"]' "$claude/settings.json" >/dev/null \
    || fail 'setup registered a linked admission hook'

  unlink "$hook"
  setup --only configs || fail 'fresh managed hook setup failed'
  { cmp -s "$ROOT/config/claude/hooks/mem-admission.sh" "$hook" && [ -x "$hook" ]; } \
    || fail 'fresh managed hook was not installed as an executable'
  setup --only configs || fail 'setup rejected an existing usable admission hook'
  jq -e --arg hook "$hook" '[.hooks.PreToolUse[].hooks[].command | select(endswith("/heavy-gate") | not)] | sort == ([$hook,"agent-hook","user-hook"] | sort)' \
    "$claude/settings.json" >/dev/null || fail 'usable hook or existing user hooks were lost or duplicated'
}

config_directory_links() {
  local config="$fixture/xdg" opencode="$fixture/linked-opencode" hooks="$fixture/linked-hooks"
  mkdir -p "$config" "$opencode" "$hooks" "$fixture/home/.claude"
  ln -s "$opencode" "$config/opencode"
  ln -s "$hooks" "$fixture/home/.claude/hooks"
  printf '{"custom":true}\n' >"$opencode/opencode.json"
  cp "$opencode/opencode.json" "$fixture/opencode.before"

  env -i HOME="$fixture/home" TMPDIR="$fixture/tmp" PATH="$fixture/bin:/usr/bin:/bin" \
    XDG_CONFIG_HOME="$config" "$ROOT/setup.sh" --only configs >"$fixture/setup.log" 2>&1 \
    || fail 'setup could not handle linked configuration directories'
  [ "$(readlink "$config/opencode")" = "$opencode" ] || fail 'setup replaced the OpenCode config directory link'
  cmp -s "$opencode/opencode.json" "$fixture/opencode.before" || fail 'setup merged through the OpenCode config directory link'
  [ "$(ls -A "$opencode")" = opencode.json ] || fail 'setup wrote generated children through the OpenCode config directory link'
  { [ "$(readlink "$fixture/home/.claude/hooks")" = "$hooks" ] && [ -z "$(ls -A "$hooks")" ]; } \
    || fail 'setup wrote through the Claude hooks directory link'
  grep -Fq 'keeping config directory symlink' "$fixture/setup.log" || fail 'setup did not explain directory protection'

  unlink "$config/opencode"
  env -i HOME="$fixture/home" TMPDIR="$fixture/tmp" PATH="$fixture/bin:/usr/bin:/bin" \
    XDG_CONFIG_HOME="$config" "$ROOT/setup.sh" --only configs >"$fixture/setup.log" 2>&1 \
    || fail 'setup rejected an explicit unlinked XDG config location'
  [ -f "$config/opencode/opencode.json" ] || fail 'setup ignored the explicit XDG config location'
}

config_root_aliases() {
  local alias="$fixture/alias" linked_root
  mkdir -p "$fixture/roots/home" "$fixture/roots/xdg" "$fixture/linked-root"
  ln -s "$fixture/roots" "$alias"
  ln -s "$fixture/linked-root" "$alias/linked-xdg"

  env -i HOME="$alias/home" TMPDIR="$fixture/tmp" PATH="$fixture/bin:/usr/bin:/bin" \
    XDG_CONFIG_HOME="$fixture/roots/xdg" "$ROOT/setup.sh" --only configs >"$fixture/setup.log" 2>&1 \
    || fail 'setup failed with a system alias above HOME and a regular external XDG config root'
  [ -f "$fixture/roots/home/.claude/settings.json" ] || fail 'setup refused a regular config under the selected HOME'
  [ -f "$fixture/roots/xdg/opencode/opencode.json" ] || fail 'setup refused a regular explicit XDG config root'

  for linked_root in "$alias/linked-xdg" "$alias/linked-xdg/."; do
    env -i HOME="$alias/home" TMPDIR="$fixture/tmp" PATH="$fixture/bin:/usr/bin:/bin" \
      XDG_CONFIG_HOME="$linked_root" "$ROOT/setup.sh" --only configs >"$fixture/setup.log" 2>&1 \
      || fail 'setup could not handle an explicit symlinked XDG config root'
    [ -z "$(ls -A "$fixture/linked-root")" ] || fail 'setup wrote through an explicit linked XDG config root'
  done
  [ "$(readlink "$alias/linked-xdg")" = "$fixture/linked-root" ] || fail 'setup replaced the explicit XDG config root link'
}

active_claude_config() {
  local dir="$fixture/home/.claude" active template
  mkdir -p "$dir"
  active="$dir/CLAUDE.md"
  template="$ROOT/config/AGENTS.md"
  printf 'User instructions\n' >"$active"
  cp "$active" "$fixture/before"
  setup --only configs || fail 'active Claude config fixture failed to run'
  cmp -s "$fixture/before" "$active" || fail "default setup changed the active $test_case file"
  grep -Fq "keeping your own $active" "$fixture/setup.log" || fail "default setup did not explain the kept $test_case file"
  local other
  for other in .codex/AGENTS.md .config/opencode/AGENTS.md .gemini/GEMINI.md; do
    [ "$(readlink "$fixture/home/$other")" = "$template" ] || fail "setup did not link $other"
  done

  setup --only configs --force || fail "forced $test_case setup failed"
  cmp -s "$fixture/before" "$active" && fail "forced setup did not replace $test_case"
  local backups=("$active".agent-home-bak.*)
  cmp -s "$fixture/before" "${backups[0]}" || fail "forced setup omitted the $test_case backup"
  [ "$(readlink "$active")" = "$template" ] || fail 'forced setup did not link the shared instructions'
}

active_opencode_config() {
  local active="$fixture/home/.config/opencode/opencode.json"
  mkdir -p "$(dirname "$active")"
  printf '{"model":"fixture/user-model","agents":{"explorer":{"model":"fixture/agent-model"}},"mcp":{"servers":{"context7":{"type":"remote","disabled":true}}}}\n' >"$active"
  setup --only configs || fail 'active OpenCode config fixture failed to run'
  jq -e '.model == "fixture/user-model" and .agents.explorer.model == "fixture/agent-model" and .mcp.servers.context7.disabled == true' "$active" >/dev/null \
    || fail 'default setup changed the active OpenCode model or user MCP value'
  jq -e '.agents.explorer.description != null and .permissions[0].effect == "ask"' "$active" >/dev/null \
    || fail 'default setup omitted missing nested OpenCode defaults'

  setup --only configs --force || fail 'forced OpenCode setup failed'
  jq -e --slurpfile defaults "$ROOT/config/opencode/opencode.json" \
    '.model == $defaults[0].model and .agents.explorer.model == $defaults[0].agents.explorer.model' "$active" >/dev/null \
    || fail 'forced setup did not apply managed OpenCode values'
}

nested_config_root() {
  local link="$fixture/linked" target="$fixture/target"
  mkdir -p "$target"
  printf 'keep\n' >"$target/sentinel"
  ln -s "$target" "$link"
  env -i HOME="$fixture/home" TMPDIR="$fixture/tmp" PATH="$fixture/bin:/usr/bin:/bin" \
    XDG_CONFIG_HOME="$link/nested/xdg" "$ROOT/setup.sh" --only configs >"$fixture/setup.log" 2>&1 \
    || fail 'setup could not handle a nested XDG location below a directory link'
  [ "$(readlink "$link")" = "$target" ] || fail 'setup replaced an XDG ancestor link'
  [ "$(ls -A "$target")" = sentinel ] || fail 'setup created child directories below an XDG ancestor link'
  [ "$(cat "$target/sentinel")" = keep ] || fail 'setup changed the linked target'
}

systemd_environment() {
  mkdir -p "$fixture/runtime"
  cat >"$fixture/bin/process-fixture" <<'EOF'
#!/bin/bash
set -eu
name=$1
shift
test "$XDG_RUNTIME_DIR" = "${HOME%/*}/runtime"
test "$DBUS_SESSION_BUS_ADDRESS" = "unix:path=$XDG_RUNTIME_DIR/bus"
printf '%s\n' "$name" >>"$HOME/processes.log"
for key in AWS_SECRET_ACCESS_KEY NPM_TOKEN ARBITRARY_MARKER_SECRET; do
  if [[ -v $key ]]; then printf '%s\n' "$name" >>"$HOME/ambient.log"; fi
done
if [[ -v GH_TOKEN ]]; then printf '%s\n' "$name" >>"$HOME/github-scope.log"; fi
EOF
  printf '#!/bin/bash\nprocess-fixture systemctl\n' >"$fixture/bin/systemctl"
  chmod +x "$fixture/bin/"*

  env -i HOME="$fixture/home" TMPDIR="$fixture/tmp" PATH="$fixture/bin:/usr/bin:/bin" \
    XDG_RUNTIME_DIR="$fixture/runtime" DBUS_SESSION_BUS_ADDRESS="unix:path=$fixture/runtime/bus" \
    AWS_SECRET_ACCESS_KEY=fixture-ambient-value NPM_TOKEN=fixture-ambient-value \
    ARBITRARY_MARKER_SECRET=fixture-ambient-value GH_TOKEN=fixture-token-input \
    "$ROOT/setup.sh" --only services >"$fixture/setup.log" 2>&1 \
    || fail 'the subprocess fixture failed to complete'
  grep -Fxq systemctl "$fixture/home/processes.log" || fail 'setup did not execute systemctl'
  [ ! -e "$fixture/home/ambient.log" ] || fail 'a subprocess inherited unrelated variables'
  [ ! -e "$fixture/home/github-scope.log" ] || fail 'an unrelated subprocess received the GitHub token'
  if grep -Eq 'fixture-ambient-value|fixture-token-input' "$fixture/setup.log"; then fail 'setup logged a fixture secret'; fi
}

goat_mcp_registration() {
  local home="$fixture/home" state="$fixture/home/servers.json"
  local unpacked="$fixture/home/.local/opt/GOAT-2-fixture/resources/bin"
  local bundled="$fixture/home/.local/opt/goat2/resources/bin"
  local repo="$fixture/repo" tool url='https://mcp.context7.com/mcp'
  mkdir -p "$fixture/runtime" "$repo" "$unpacked" "$bundled"
  cp "$ROOT/setup.sh" "$repo/"
  for tool in lib components manifest; do ln -s "$ROOT/$tool" "$repo/$tool"; done
  for tool in date dirname env jq; do ln -s "$(type -P "$tool")" "$fixture/bin/$tool"; done
  cat >"$unpacked/goat2" <<'EOF'
#!/bin/bash
set -eu
printf '%s\n' "$@" >>"$HOME/goat-argv"
test "$XDG_RUNTIME_DIR" = "${HOME%/*}/runtime"
test "$DBUS_SESSION_BUS_ADDRESS" = "unix:path=$XDG_RUNTIME_DIR/bus"
for name in AWS_SECRET_ACCESS_KEY NPM_TOKEN GH_TOKEN ARBITRARY_MARKER_SECRET; do
  test ! -v "$name"
done
mode=''
if [ -f "$HOME/goat-mode" ]; then read -r mode <"$HOME/goat-mode"; fi
case "$*" in
  'mcp list --json')
    test ! -v CONTEXT7_API_KEY
    if [ "$mode" = stopped ]; then
      printf '%s\n' '{"status":"error","code":"host_not_running"}' >&2
      exit 1
    fi
    if [ -f "$HOME/servers.json" ]; then
      printf '%s\n' "$(<"$HOME/servers.json")"
    else
      printf '%s\n' '{"status":"ok","servers":[]}'
    fi ;;
  'mcp add context7 --http https://mcp.context7.com/mcp '*)
    test "${!#}" = --json
    header_keys='[]'
    headers='{}'
    case "$#" in
      6) test ! -v CONTEXT7_API_KEY ;;
      8)
        test "$6 $7" = '--header-from-env Context7-API-Key=CONTEXT7_API_KEY'
        test "$CONTEXT7_API_KEY" = fixture-context-secret
        header_keys='["Context7-API-Key"]'
        headers='{"Context7-API-Key":"[redacted]"}' ;;
      *) exit 2 ;;
    esac
    if [ "$mode" = add-error ]; then
      printf '{"status":"error","code":"registration_failed","message":"%s"}\n' "$CONTEXT7_API_KEY" >&2
      exit 1
    fi
    printf '{"status":"ok","servers":[{"name":"context7","transport":"http","enabled":true,"url":"%s","headerKeys":%s,"headers":%s}]}\n' \
      "$5" "$header_keys" "$headers" >"$HOME/servers.json"
    printf '%s\n' '{"status":"ok"}' ;;
  *) exit 2 ;;
esac
EOF
  chmod +x "$unpacked/goat2"

  mcp_setup() {
    local pass=$1 key=$2
    shift 2
    printf 'CONTEXT7_API_KEY=%s\n' "$key" >"$repo/.env"
    env -i HOME="$home" TMPDIR="$fixture/tmp" PATH="$fixture/bin" \
      XDG_RUNTIME_DIR="$fixture/runtime" DBUS_SESSION_BUS_ADDRESS="unix:path=$fixture/runtime/bus" \
      AWS_SECRET_ACCESS_KEY=fixture-ambient NPM_TOKEN=fixture-ambient GH_TOKEN=fixture-ambient \
      ARBITRARY_MARKER_SECRET=fixture-ambient \
      "$repo/setup.sh" --only mcp "$@" >"$fixture/mcp-$pass.log" 2>&1
  }
  mcp_setup preview fixture-context-secret --dry-run || fail 'MCP preview failed'
  [[ ! -e "$home/goat-argv" && ! -e "$state" ]] || fail 'MCP preview called GOAT'
  mcp_setup keyless '' || fail 'keyless GOAT registration failed'
  jq -e --arg url "$url" '.servers[0] | .enabled and .url == $url and .headerKeys == []' "$state" >/dev/null \
    || fail 'keyless setup did not enable Context7'

  mv "$unpacked/goat2" "$bundled/goat2"
  mcp_setup keyed fixture-context-secret || fail 'GOAT registration did not accept the key'
  jq -e '.servers[0].headerKeys == ["Context7-API-Key"]' "$state" >/dev/null || fail 'GOAT did not receive the key header'
  mv "$bundled/goat2" "$fixture/bin/goat2"
  cp "$state" "$fixture/registered"
  mcp_setup repeat fixture-context-secret || fail 'GOAT registration failed on rerun'
  cmp -s "$state" "$fixture/registered" || fail 'rerun changed the registration'

  local variant
  for variant in '.enabled = false' '.url = "https://example.invalid/custom"'; do
    jq ".servers[0] |= (.headerKeys = [] | .headers = {} | $variant)" "$fixture/registered" >"$state"
    cp "$state" "$fixture/before"
    mcp_setup existing fixture-context-secret || fail 'setup failed with a custom or disabled server'
    cmp -s "$state" "$fixture/before" || fail 'setup replaced a custom or disabled server'
  done
  [ "$(grep -Fxc add "$home/goat-argv")" = 2 ] || fail 'setup called add after the keyed upgrade'

  printf 'stopped\n' >"$home/goat-mode"
  mcp_setup stopped fixture-context-secret || fail 'setup failed when the GOAT host was stopped'
  grep -Fq 'GOAT 2 is not running' "$fixture/mcp-stopped.log" || fail 'setup omitted the stopped-host warning'
  grep -Fq './setup.sh --only mcp' "$fixture/mcp-stopped.log" || fail 'setup omitted the retry command'
  printf 'add-error\n' >"$home/goat-mode"
  printf '%s\n' '{"status":"ok","servers":[]}' >"$state"
  if mcp_setup failure fixture-context-secret; then fail 'setup hid an add failure'; fi
  grep -Fq 'registration_failed' "$fixture/mcp-failure.log" || fail 'setup omitted the error code'
  mv "$fixture/bin/goat2" "$fixture/goat2.off"
  mcp_setup missing '' || fail 'setup failed without the GOAT CLI'
  grep -Fq './setup.sh --only mcp' "$fixture/mcp-missing.log" || fail 'setup omitted the missing-CLI retry command'
  if grep -Fq 'fixture-context-secret' "$home/goat-argv" "$fixture"/mcp-*.log; then
    fail 'setup exposed the Context7 key in argv or logs'
  fi
}

backup_preview() {
  local tool
  for tool in bash date dirname jq cat rm; do ln -s "$(type -P "$tool")" "$fixture/bin/$tool"; done
  if [ "$test_case" = backup_preview ]; then ln -s "$(type -P envsubst)" "$fixture/bin/envsubst"; fi
  local mktemp_path
  mktemp_path=$(type -P mktemp)
  cat >"$fixture/bin/mktemp" <<EOF
#!/bin/bash
printf 'allocation\\n' >>"\${HOME%/*}/allocations.log"
exec "$mktemp_path" "\$@"
EOF
  chmod +x "$fixture/bin/mktemp"
  local status=0
  env -i HOME="$fixture/home" TMPDIR="$fixture/tmp" PATH="$fixture/bin" \
    RESTIC_LOCAL_REPO="$fixture/restic" BACKUP_INCLUDE_AGENT_STATE=1 \
    "$ROOT/setup.sh" --dry-run --only backup >"$fixture/setup.log" 2>&1 || status=$?

  [ ! -e "$fixture/allocations.log" ] || fail 'backup preview allocated temporary files'
  [ "$status" -eq 0 ] || fail 'backup preview requires a render dependency'
  [ -z "$(ls -A "$fixture/home")$(ls -A "$fixture/tmp")" ] || fail 'backup preview changed HOME or TMPDIR'
  grep -Fq 'agent-backup.service' "$fixture/setup.log" || fail 'backup preview omitted its service plan'
}

component_lists() {
  local csv
  for csv in 'configs,' ',configs' 'configs,,backup'; do
    if [ "$test_case" = only_csv ]; then
      if setup "--only=$csv"; then fail "setup accepted an empty --only element: $csv"; fi
    else
      if setup --only configs --skip "$csv"; then fail "setup accepted an empty --skip element: $csv"; fi
    fi
    [ -z "$(ls -A "$fixture/home")$(ls -A "$fixture/tmp")" ] || fail 'setup made writes before rejecting the list'
  done
  setup --only=configs,backup --skip=backup || fail 'setup rejected valid component lists'
  [ -f "$fixture/home/.claude/settings.json" ] || fail 'setup skipped a selected component'
  [ ! -e "$fixture/home/.local/bin/agent-backup" ] || fail 'setup ran an excluded optional component'
}

if [ "$#" -eq 0 ]; then
  set -- heavy_gate_hooks skip symlink dry_run_probes tool_versions installer_environment \
    config_directory_links config_root_aliases backup_preview backup_preview_no_envsubst only_csv skip_csv \
    claude_instructions active_opencode_config nested_config_root systemd_environment \
    goat_mcp_registration claude_admission template_render_environment
fi
for test_case in "$@"; do
  reset_fixture
  case "$test_case" in
    heavy_gate_hooks|skip|symlink|dry_run_probes|tool_versions|installer_environment) "$test_case" ;;
    config_directory_links|config_root_aliases|active_opencode_config|nested_config_root) "$test_case" ;;
    goat_mcp_registration|claude_admission|template_render_environment) "$test_case" ;;
    claude_instructions) active_claude_config ;;
    systemd_environment) systemd_environment ;;
    backup_preview|backup_preview_no_envsubst) backup_preview ;;
    only_csv|skip_csv) component_lists ;;
    *) fail "unknown fixture: $test_case" ;;
  esac
  printf 'PASS: %s\n' "$test_case"
done
