#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }

setup() {
  env -i HOME="$fixture/home" TMPDIR="$fixture/tmp" PATH="$fixture/bin:/usr/bin:/bin" \
    TOKIMI_REPO=https://github.com/example/tokimi.git "$ROOT/setup.sh" "$@" >"$fixture/setup.log" 2>&1
}

reset_fixture() {
  rm -rf -- "${fixture:?}"/{home,bin,tmp}
  mkdir "$fixture/home" "$fixture/bin" "$fixture/tmp"
}

heavy_gate_hooks() {
  mkdir -p "$fixture/home/.codex" "$fixture/home/.claude"
  printf '%s\n' '{"hooks":{"PreToolUse":[{"hooks":[{"type":"command","command":"orca-hook"}]}]}}' \
    >"$fixture/home/.codex/hooks.json"
  printf '%s\n' '{"hooks":{"PreToolUse":[{"matcher":"*","hooks":[{"type":"command","command":"otherskill-hook"}]}]}}' \
    >"$fixture/home/.claude/settings.json"
  setup --only configs || { tail -n 3 "$fixture/setup.log" >&2; fail 'setup --only configs failed'; }
  { [ -x "$fixture/home/.local/bin/heavy" ] && [ -x "$fixture/home/.local/bin/heavy-gate" ]; } \
    || fail 'setup did not install heavy and heavy-gate'
  local gate="$fixture/home/.local/bin/heavy-gate" file
  for file in "$fixture/home/.codex/hooks.json" "$fixture/home/.claude/settings.json"; do
    jq -e --arg gate "$gate" '[.hooks.PreToolUse[] | select(.matcher == "Bash") | .hooks[].command] | index($gate) != null' "$file" >/dev/null \
      || fail "heavy-gate was not registered in $file"
  done
  jq -e '[.hooks.PreToolUse[].hooks[].command] | index("orca-hook") != null' "$fixture/home/.codex/hooks.json" >/dev/null \
    || fail 'setup dropped another tool'"'"'s Codex hook'
  jq -e '[.hooks.PreToolUse[].hooks[].command] | index("otherskill-hook") != null' "$fixture/home/.claude/settings.json" >/dev/null \
    || fail 'setup dropped another tool'"'"'s Claude hook'
  setup --only configs || fail 'setup --only configs failed on rerun'
  [ "$(jq '[.hooks.PreToolUse[].hooks[].command | select(endswith("heavy-gate"))] | length' "$fixture/home/.codex/hooks.json")" = 1 ] \
    || fail 'rerun duplicated the Codex heavy-gate hook'
  [ "$(jq '[.hooks.PreToolUse[].hooks[].command | select(endswith("heavy-gate"))] | length' "$fixture/home/.claude/settings.json")" = 1 ] \
    || fail 'rerun duplicated the Claude heavy-gate hook'
}

skip() {
  if setup --only configs --skip so,configz; then
    fail 'setup accepted an unknown component mixed into --skip'
  fi
  if ! grep -Fq 'configz' "$fixture/setup.log" || ! grep -Fq -- '--list' "$fixture/setup.log"; then
    fail 'the skip error should name the typo and point to --list'
  fi
  [ -z "$(ls -A "$fixture/home")" ] || fail 'setup wrote files before rejecting --skip'
  if setup --dry-run --only configs --skip configz --skip=so; then
    fail 'a later --skip hid an invalid exclusion'
  fi
  if setup --dry-run --only configs '--skip=so tokimi'; then
    fail 'setup treated space-separated names as one valid exclusion'
  fi

  setup --only configs,so --skip so || fail 'valid --skip failed'
  [ -f "$fixture/home/.claude/settings.json" ] || fail 'valid --skip excluded a different component'
  [ ! -e "$fixture/home/.config/so" ] || fail 'setup ran a skipped component'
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
  ln -s "$fixture/missing.json" "$claude_dir/keybindings.json"
  ln -s "$fixture/missing.toml" "$codex_dir/config.toml"

  setup --only configs || fail 'setup could not handle linked configuration'
  [ "$(readlink "$claude_dir/settings.json")" = "$fixture/settings.json" ] \
    || fail 'setup replaced the Claude settings symlink'
  [ "$(readlink "$opencode_dir/opencode.json")" = "$fixture/settings.json" ] \
    || fail 'setup replaced the OpenCode settings symlink'
  [ "$(readlink "$claude_dir/CLAUDE.md")" = "$fixture/instructions.md" ] \
    || fail 'setup replaced the Claude instructions symlink'
  [ "$(readlink "$claude_dir/keybindings.json")" = "$fixture/missing.json" ] \
    || fail 'setup replaced the dangling Claude keybindings symlink'
  { [ "$(readlink "$codex_dir/config.toml")" = "$fixture/missing.toml" ] \
    && [ -f "$codex_dir/config.toml.agent-home" ] && [ ! -e "$fixture/missing.toml" ]; } \
    || fail 'setup did not preserve the dangling Codex symlink and write a sidecar'
  { [ "$(cat "$fixture/settings.json")" = '{"custom":true}' ] \
    && [ "$(cat "$fixture/instructions.md")" = dotfiles ] && [ ! -e "$fixture/missing.json" ]; } \
    || fail 'setup changed a symlink target'
  grep -Fq 'symlink' "$fixture/setup.log" || fail 'setup did not explain why linked configs were preserved'
}

colab() {
  local tool
  for tool in uv hf shellcheck gitleaks; do
    printf '#!/bin/bash\nprintf "8.30.1\\n"\n' >"$fixture/bin/$tool"
  done
  cat >"$fixture/bin/orca" <<'EOF'
#!/bin/bash
printf '%s\n' "$*" >>"$HOME/orca.log"
if [ "$*" = 'plugin list' ] && [ -f "$HOME/colab-installed" ]; then
  printf 'vzxxbacq.colab\n'
elif [ "$*" = 'plugin install vzxxbacq.colab' ]; then
  touch "$HOME/colab-installed"
fi
EOF
  chmod +x "$fixture/bin/"*

  setup --dry-run || fail 'default setup preview failed'
  if grep -Fq 'plugin install vzxxbacq.colab' "$fixture/setup.log"; then
    fail 'default setup includes a Colab plugin installation'
  fi
  setup --only extras || fail 'default extras failed'
  [ ! -e "$fixture/home/orca.log" ] || fail 'default extras invoked the Orca plugin CLI'
  setup --only orca-colab || fail 'explicit Colab installation failed'
  grep -Fxq 'plugin install vzxxbacq.colab' "$fixture/home/orca.log" || fail 'Colab selection did not install the plugin'
  setup --only orca-colab || fail 'explicit Colab rerun failed'
  [ "$(grep -Fxc 'plugin install vzxxbacq.colab' "$fixture/home/orca.log")" = 1 ] \
    || fail 'explicit Colab rerun reinstalled an existing plugin'
}

colab_without_orca() {
  local tool
  for tool in bash date dirname jq uname; do
    ln -s "$(type -P "$tool")" "$fixture/bin/$tool"
  done

  env -i HOME="$fixture/home" TMPDIR="$fixture/tmp" PATH="$fixture/bin" \
    "$ROOT/setup.sh" --dry-run --only orca,orca-colab >"$fixture/setup.log" 2>&1 \
    || fail 'combined Orca and Colab preview requires Orca to be installed'
  grep -Fq 'plugin install vzxxbacq.colab' "$fixture/setup.log" || fail 'combined preview omitted Colab'
  [ -z "$(ls -A "$fixture/home")" ] || fail 'combined preview wrote into HOME'
  if env -i HOME="$fixture/home" TMPDIR="$fixture/tmp" PATH="$fixture/bin" \
    "$ROOT/setup.sh" --only orca-colab >"$fixture/setup.log" 2>&1; then
    fail 'a real Colab install accepted a missing Orca CLI'
  fi
  grep -Fq 'install Orca' "$fixture/setup.log" || fail 'missing Orca error was not actionable'
}

orca_probe_environment() {
  local component=$1
  mkdir -p "$fixture/runtime" "$fixture/home/.orca/bots/techlead"
  cat >"$fixture/bin/orca" <<'EOF'
#!/bin/bash
set -eu
test "$XDG_RUNTIME_DIR" = "${HOME%/*}/runtime"
for name in AWS_SECRET_ACCESS_KEY NPM_TOKEN ARBITRARY_MARKER_SECRET; do
  if [[ -v $name ]]; then printf '%s\n' "$name" >>"$HOME/orca-ambient.log"; fi
done
if [ "$1" = --environment ]; then shift 2; fi
case "$1 $2" in
  'plugin list') printf '%s\n' 'vzxxbacq.colab' ;;
  'bot tools') printf '%s\n' '{"result":{"own":[{"name":"context7"},{"name":"cloudflare"},{"name":"tts"}]}}' ;;
  *) exit 2 ;;
esac
printf '%s\n' "$1 $2" >>"$HOME/orca-probe.log"
EOF
  chmod +x "$fixture/bin/orca"
  ln -s orca "$fixture/bin/orca-ide"
  env -i HOME="$fixture/home" TMPDIR="$fixture/tmp" PATH="$fixture/bin:/usr/bin:/bin" \
    XDG_RUNTIME_DIR="$fixture/runtime" AWS_SECRET_ACCESS_KEY=fixture-ambient-value \
    NPM_TOKEN=fixture-ambient-value ARBITRARY_MARKER_SECRET=fixture-ambient-value \
    "$ROOT/setup.sh" --only "$component" >"$fixture/setup.log" 2>&1 \
    || fail "$component inventory fixture did not complete"
  [ -s "$fixture/home/orca-probe.log" ] || fail "$component did not use the runtime socket for its probe"
  [ ! -e "$fixture/home/orca-ambient.log" ] || fail "$component inventory inherited unrelated credentials"
  if grep -Fq 'fixture-ambient-value' "$fixture/setup.log"; then fail 'setup logged a fixture secret'; fi
}

dry_run_probes() {
  local tool
  for tool in opencode orca-ide node ldd; do
    cat >"$fixture/bin/$tool" <<'EOF'
#!/bin/bash
printf '%s\n' "$0" >>"$HOME/version-probe.log"
printf 'version 2.4.4\n'
EOF
    chmod +x "$fixture/bin/$tool"
  done

  setup --dry-run --only prereqs,agents,orca || fail 'preview failed with version-command fixtures on PATH'
  [ ! -e "$fixture/home/version-probe.log" ] || fail 'preview executed a version command that wrote to HOME'
  grep -Fq 'install opencode' "$fixture/setup.log" || fail 'preview omitted the OpenCode install plan'
}

tokimi_copilot() {
  local root="$fixture/home/.copilot"
  mkdir -p "$fixture/home/dev/tokimi/.git"
  cat >"$fixture/bin/git" <<'EOF'
#!/bin/bash
if [ "$1" = ls-remote ]; then printf '%040d\tHEAD\n' 1; exit; fi
if [ "$3" = config ]; then printf 'https://github.com/example/tokimi.git\n'; fi
EOF
  cat >"$fixture/bin/node" <<'EOF'
#!/bin/bash
set -eu
root=$HOME/.copilot
case "$2" in
  --list) printf '  ✓ Copilot CLI\n'; exit 0 ;;
  --update)
    test "$3 $4" = '--only copilot-cli'
    test -f "$root/hooks/tokimi.json"
    printf 'update\n' >>"$HOME/copilot-update.log" ;;
  --only) [ "$3" = copilot-cli ] && command -v copilot >/dev/null && printf 'install\n' >>"$HOME/copilot-install.log" ;;
  *) exit 2 ;;
esac
mkdir -p "$root/hooks" "$root/tokimi-hooks"
touch "$root/hooks/tokimi.json" "$root/tokimi-hooks/tokimi-compress-output.js"
if ! grep -Fq '<!-- tokimi-begin -->' "$root/copilot-instructions.md" 2>/dev/null; then
  printf '\n<!-- tokimi-begin -->\nFixture Tokimi rules\n<!-- tokimi-end -->\n' >>"$root/copilot-instructions.md"
fi
EOF
  printf '#!/bin/bash\nexit 0\n' >"$fixture/bin/copilot"
  chmod +x "$fixture/bin/"*

  setup --only tokimi || fail 'fresh Tokimi setup failed'
  { [ -f "$root/hooks/tokimi.json" ] && [ -f "$root/tokimi-hooks/tokimi-compress-output.js" ]; } \
    || fail 'fresh Tokimi setup did not install the Copilot hook and compressor'

  rm -rf -- "$root"
  mkdir -p "$root/hooks"
  printf 'Existing user instructions\n' >"$root/copilot-instructions.md"
  printf '{"fixture":"orca"}\n' >"$root/hooks/orca.json"
  cp "$root/hooks/orca.json" "$fixture/orca-before.json"
  setup --only tokimi || fail 'Tokimi setup failed with an existing Copilot configuration'
  setup --only tokimi || fail 'Tokimi rerun failed'
  cmp -s "$root/hooks/orca.json" "$fixture/orca-before.json" || fail 'Tokimi changed the existing Orca hook'
  grep -Fxq 'Existing user instructions' "$root/copilot-instructions.md" || fail 'Tokimi removed existing instructions'
  [ "$(grep -Fxc '<!-- tokimi-begin -->' "$root/copilot-instructions.md")" = 1 ] \
    || fail 'Tokimi rules were missing or duplicated on rerun'
  [ "$(wc -l < "$fixture/home/copilot-install.log")" = 2 ] || fail 'Tokimi reran the first-install mode'
  grep -Fxq update "$fixture/home/copilot-update.log" || fail 'Tokimi skipped an ordinary installed Copilot update'
}

tokimi_selective_targets() {
  mkdir -p "$fixture/home/dev/tokimi/.git" "$fixture/claude-target" "$fixture/plugin-target" \
    "$fixture/opencode/plugins/tokimi" "$fixture/home/.gemini/antigravity-cli" \
    "$fixture/home/dev/tokimi/.agents/rules"
  printf 'fixture\n' >"$fixture/home/dev/tokimi/.agents/rules/tokimi.md"
  ln -s "$fixture/claude-target" "$fixture/claude"
  ln -s "$fixture/plugin-target" "$fixture/opencode/plugins/tokimi/tokimi-hooks"
  cat >"$fixture/bin/git" <<'EOF'
#!/bin/bash
if [ "$1" = ls-remote ]; then printf '%040d\tHEAD\n' 1; exit; fi
if [ "$3" = config ]; then printf 'https://github.com/example/tokimi.git\n'; fi
EOF
  cat >"$fixture/bin/node" <<'EOF'
#!/bin/bash
set -eu
test "$OPENCODE_CONFIG_DIR" = "$HOME/../opencode"
case "$2" in
  --list) printf '  ✓ Claude Code\n  ✓ OpenCode\n  ✓ Copilot CLI\n' ;;
  --only) test "$3" = copilot-cli; printf 'installed\n' >"$HOME/copilot.log" ;;
  *) exit 2 ;;
esac
EOF
  cat >"$fixture/bin/claude" <<'EOF'
#!/bin/bash
printf 'unexpected\n' >"$HOME/claude.log"
EOF
  chmod +x "$fixture/bin/"*
  env -i HOME="$fixture/home" TMPDIR="$fixture/tmp" PATH="$fixture/bin:/usr/bin:/bin" \
    TOKIMI_REPO=https://github.com/example/tokimi.git CLAUDE_CONFIG_DIR="$fixture/claude" OPENCODE_CONFIG_DIR="$fixture/home/../opencode" \
    "$ROOT/setup.sh" --only tokimi >"$fixture/setup.log" 2>&1 \
    || fail 'Tokimi did not skip the linked harness destinations independently'
  [ -f "$fixture/home/copilot.log" ] || fail 'linked harnesses blocked the safe Copilot setup'
  [ ! -e "$fixture/home/claude.log" ] || fail 'linked Claude config still invoked the plugin installer'
  [ ! -e "$fixture/home/.gemini/config/hooks.json" ] || fail 'Tokimi registered an unavailable AgY user hook'
  [ -z "$(ls -A "$fixture/claude-target")$(ls -A "$fixture/plugin-target")" ] || fail 'Tokimi modified a linked harness target'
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
    read -r header
    [ "$header" = 'Authorization: Bearer fixture' ] || exit 1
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
  mkdir -p "$fixture/home/dev/so/.git" "$fixture/home/dev/so/integrations/orca/skills/so-orca"
  printf 'fixture\n' > "$fixture/home/dev/so/integrations/orca/skills/so-orca/SKILL.md"
  cat >"$fixture/bin/git" <<'EOF'
#!/bin/bash
if [ "$1" = ls-remote ]; then printf '%040d\tHEAD\n' 1; exit; fi
case "$3" in
  config) printf 'https://github.com/datamonsterr/so.git\n' ;;
  status|fetch|checkout) ;;
  apply) [ ! -e "$HOME/reject-patch" ] || exit 1; printf '%s\n' "$*" >>"$HOME/workflow.log" ;;
  *) exit 1 ;;
esac
EOF
  cat >"$fixture/bin/npm" <<'EOF'
#!/bin/bash
set -eu
tool=${0##*/}
case "$tool" in
  npm) test "$NPM_CONFIG_USERCONFIG" = "$HOME/custom-npmrc"; if [ "$1" = view ]; then echo 1.0.0; fi ;;
  pnpm) tool+=-$3 ;;
  cargo) test "$CARGO_HOME" = "$HOME/custom-cargo" ;;
esac
test "$XDG_CONFIG_HOME" = "$HOME/custom-config"
test "$TMPDIR" = "${HOME%/*}/tmp"
printf '%s\n' "$tool" >>"$HOME/tools.log"
for name in AWS_SECRET_ACCESS_KEY GITHUB_TOKEN ANTHROPIC_API_KEY OPENAI_API_KEY ARBITRARY_MARKER_SECRET; do
  if [[ -v $name ]]; then printf '%s:%s\n' "$tool" "$name" >>"$HOME/inherited.log"; fi
done
if [ "$tool" = cargo ]; then
  if [ "$1" = metadata ]; then printf '{"target_directory":"%s/dev/so/target"}\n' "$HOME"; exit 0; fi
  mkdir -p "$HOME/dev/so/target/release"
  printf '#!/bin/bash\nexit 0\n' >"$HOME/dev/so/target/release/so"
fi
EOF
  cat >"$fixture/bin/curl" <<'EOF'
#!/bin/bash
echo '{"version":"1.5.25"}'
EOF
  ln -s npm "$fixture/bin/pnpm"
  ln -s npm "$fixture/bin/cargo"
  printf '#!/bin/bash\nprintf "1.5.25\\n"\n' >"$fixture/bin/agy"
  printf '#!/bin/bash\nexit 1\n' >"$fixture/bin/systemctl"
  for tool in claude codex opencode; do printf '#!/bin/bash\nexit 1\n' >"$fixture/bin/$tool"; done
  cat >"$fixture/bin/install" <<'EOF'
#!/bin/bash
set -eu
case "$1:$2" in
  -Dm755:*/target/release/so) tool=so-copy ;;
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
    ARBITRARY_MARKER_SECRET=fixture-ambient-value "$ROOT/setup.sh" --only agents,so \
    >"$fixture/setup.log" 2>&1 || fail 'npm or SO build fixture did not complete'
  grep -q 'apply .*/workflow.patch' "$fixture/home/workflow.log" || fail 'SO workflow was not applied'
  grep -q 'apply --reverse .*/workflow.patch' "$fixture/home/workflow.log" || fail 'SO workflow was not restored'
  for tool in npm pnpm-install pnpm-build cargo so-copy config-copy; do
    grep -Fxq "$tool" "$fixture/home/tools.log" || fail "missing installer/build call: $tool"
  done
  if [ -e "$fixture/home/inherited.log" ]; then
    sort -u "$fixture/home/inherited.log" >&2
    fail 'installer, build or file-copy command inherited ambient credentials'
  fi
  if grep -Fq 'fixture-ambient-value' "$fixture/setup.log"; then fail 'setup logged a credential value'; fi
  touch "$fixture/home/reject-patch"
  printf 'preserve\n' >"$fixture/home/.local/bin/so"
  if env -i HOME="$fixture/home" TMPDIR="$fixture/tmp" PATH="$fixture/bin:/usr/bin:/bin" \
    XDG_CONFIG_HOME="$fixture/home/custom-config" "$ROOT/setup.sh" --only so >"$fixture/setup.log" 2>&1; then fail 'accepted incompatible SO workflow patch'; fi
  grep -Fq 'SO workflow patch' "$fixture/setup.log"
  grep -Fxq preserve "$fixture/home/.local/bin/so"
}

template_render_environment() {
  cat >"$fixture/bin/envsubst" <<'EOF'
#!/bin/bash
set -eu
test "$OPENROUTER_API_KEY" = fixture-render-only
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
  printf '%s\n' '{"path":"$HOME","key":"${OPENROUTER_API_KEY}"}' >"$fixture/input.tmpl"
  # shellcheck disable=SC2016
  env -i HOME="$fixture/home" PATH="$fixture/bin:/usr/bin:/bin" TMPDIR="$fixture/tmp" AH_ROOT="$ROOT" \
    AWS_SECRET_ACCESS_KEY=fixture-ambient NPM_TOKEN=fixture-ambient CONTEXT7_API_KEY=fixture-unused \
    ARBITRARY_MARKER_SECRET=fixture-ambient OPENROUTER_API_KEY=fixture-render-only \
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
  printf '%s\n' '{"hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"user-hook"},{"type":"command","command":"orca-hook"}]}]}}' \
    >"$claude/settings.json"
  setup --only configs || fail 'setup could not handle a protected Claude hook path'
  { [ "$(readlink "$claude/hooks")" = "$target" ] && [ -z "$(ls -A "$target")" ]; } \
    || fail 'setup modified Claude linked hooks'
  jq -e '[.hooks.PreToolUse[].hooks[].command | select(endswith("/heavy-gate") | not)] | sort == ["orca-hook","user-hook"]' "$claude/settings.json" >/dev/null \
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
  jq -e '[.hooks.PreToolUse[].hooks[].command | select(endswith("/heavy-gate") | not)] | sort == ["orca-hook","user-hook"]' "$claude/settings.json" >/dev/null \
    || fail 'setup registered a linked admission hook'

  unlink "$hook"
  setup --only configs || fail 'fresh managed hook setup failed'
  { cmp -s "$ROOT/config/claude/hooks/mem-admission.sh" "$hook" && [ -x "$hook" ]; } \
    || fail 'fresh managed hook was not installed as an executable'
  setup --only configs || fail 'setup rejected an existing usable admission hook'
  jq -e --arg hook "$hook" '[.hooks.PreToolUse[].hooks[].command | select(endswith("/heavy-gate") | not)] | sort == ([$hook,"orca-hook","user-hook"] | sort)' \
    "$claude/settings.json" >/dev/null || fail 'usable hook or existing user hooks were lost or duplicated'
}

mcp_destinations() {
  local agy="$fixture/home/.gemini/config/mcp_config.json"
  local oc="$fixture/home/.config/opencode/opencode.json" codex="$fixture/home/.codex/config.toml"
  local path changed=0
  mkdir -p "$(dirname "$agy")" "$(dirname "$oc")" "$(dirname "$codex")"
  printf '#!/bin/bash\nexit 0\n' >"$fixture/bin/claude"
  chmod +x "$fixture/bin/claude"
  printf '%s\n' '{"mcpServers":{"context7":{"serverUrl":"https://example.invalid/agy","headers":{"CONTEXT7_API_KEY":"user-defined"},"oauth":true}}}' >"$agy"
  printf '%s\n' '{"mcp":{"servers":{"context7":{"type":"remote","url":"https://example.invalid/opencode","headers":{"CONTEXT7_API_KEY":"user-defined"},"oauth":{"clientId":"example"}}}}}' >"$oc"
  printf '%s\n' '[mcp_servers.context7]' 'url = "https://example.invalid/codex"' 'bearer_token_env_var = "USER_AUTH"' \
    '[mcp_servers.context7.http_headers]' 'CONTEXT7_API_KEY = "user-defined"' >"$codex"
  for path in "$agy" "$oc" "$codex"; do cp "$path" "$path.before"; done
  mcp_setup() {
    env -i HOME="$fixture/home" TMPDIR="$fixture/tmp" PATH="$fixture/bin:/usr/bin:/bin" \
      CONTEXT7_API_KEY="$1" "$ROOT/setup.sh" --only mcp >"$fixture/setup.log" 2>&1
  }
  mcp_setup fixture-provider-key || fail 'MCP destination fixture failed'
  for path in "$agy" "$oc" "$codex"; do
    if ! cmp -s "$path" "$path.before"; then printf 'Custom entry changed: %s\n' "${path##*/}" >&2; changed=1; fi
  done
  [ "$changed" -eq 0 ] || fail 'setup changed custom MCP endpoints or auth policy'

  # An official URL with existing OAuth is also a user choice.
  jq '.mcp.servers.context7.url = "https://mcp.context7.com/mcp"' "$oc.before" >"$oc"
  cp "$oc" "$oc.before"
  mcp_setup fixture-provider-key || fail 'MCP setup rejected an existing OAuth entry'
  cmp -s "$oc" "$oc.before" || fail 'official URL did not preserve existing OAuth policy'

  # Legacy schema migration must keep a custom destination and existing auth.
  printf '%s\n' '{"mcp":{"context7":{"type":"remote","url":"https://example.invalid/legacy","enabled":false,"headers":{"Authorization":"user-defined"}}}}' >"$oc"
  mcp_setup fixture-provider-key || fail 'legacy MCP migration failed'
  jq -e '.mcp.servers.context7 | .url == "https://example.invalid/legacy" and .disabled and .headers == {Authorization:"user-defined"}' "$oc" >/dev/null \
    || fail 'legacy migration changed custom destination or auth'

  printf '%s\n' '{"mcp":{"context7":{"type":"remote","url":"https://example.invalid/legacy","headers":{"Authorization":"legacy-auth"}},"servers":{"context7":{"type":"remote","url":"https://example.invalid/current","oauth":true}}}}' >"$oc"
  mcp_setup fixture-provider-key || fail 'overlapping OpenCode MCP migration failed'
  jq -e '.mcp.servers.context7 == {type:"remote",url:"https://example.invalid/current",oauth:true}' "$oc" >/dev/null \
    || fail 'legacy migration mixed auth between distinct OpenCode endpoints'

  printf '%s\n' 'mcp_servers."context7" = { url = "https://example.invalid/codex", http_headers = { Authorization = "user-auth" } }' >"$codex"
  cp "$codex" "$codex.before"
  mcp_setup fixture-provider-key || fail 'MCP setup failed on a quoted Codex declaration'
  cmp -s "$codex" "$codex.before" || fail 'setup changed a quoted Codex declaration'

  unlink "$agy"
  printf '%s\n' '{}' >"$oc"
  printf '%s\n' 'model = "user-model"' >"$codex"
  mcp_setup fixture-provider-key || fail 'setup failed to configure missing MCP entries'
  jq -e '.mcpServers.context7 | .serverUrl == "https://mcp.context7.com/mcp" and .headers.CONTEXT7_API_KEY == "fixture-provider-key"' "$agy" >/dev/null \
    || fail 'missing Antigravity provider was not registered on the trusted endpoint'
  jq -e '.mcp.servers.context7 | .url == "https://mcp.context7.com/mcp" and (.oauth == false) and .headers.CONTEXT7_API_KEY == "fixture-provider-key"' "$oc" >/dev/null \
    || fail 'missing OpenCode provider was not registered with the intended auth policy'
  python3 - "$codex" <<'PY' || fail 'missing Codex provider was not registered on the trusted endpoint'
import sys, tomllib
with open(sys.argv[1], 'rb') as file:
    config = tomllib.load(file)
server = config['mcp_servers']['context7']
assert config['model'] == 'user-model'
assert server['url'] == 'https://mcp.context7.com/mcp'
assert server['http_headers'] == {'CONTEXT7_API_KEY': 'fixture-provider-key'}
PY
  for path in "$agy" "$oc" "$codex"; do
    [ "$(stat -c %a "$path")" = 600 ] || fail 'keyed MCP config lost its private mode'
    cp "$path" "$path.before"
  done
  mcp_setup fixture-other-key || fail 'MCP rerun failed'
  for path in "$agy" "$oc" "$codex"; do
    cmp -s "$path" "$path.before" || fail 'MCP rerun changed an existing credential policy'
  done
  if grep -Eq 'fixture-(provider|other)-key' "$fixture/setup.log"; then fail 'MCP setup logged a fixture credential'; fi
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
  if [ "$test_case" = claude_instructions ]; then
    active="$dir/CLAUDE.md"
    template="$ROOT/config/claude/CLAUDE.md"
    printf 'User instructions\n\n<!-- tokimi-begin -->\nOwned instructions\n<!-- tokimi-end -->\n' >"$active"
  else
    active="$dir/keybindings.json"
    template="$ROOT/config/claude/keybindings.json"
    printf '{"bindings":[]}\n' >"$active"
  fi
  cp "$active" "$fixture/before"
  setup --only configs || fail 'active Claude config fixture failed to run'
  cmp -s "$fixture/before" "$active" || fail "default setup changed the active $test_case file"
  cmp -s "$template" "$active.agent-home" || fail "default setup omitted the $test_case sidecar"

  setup --only configs --force || fail "forced $test_case setup failed"
  cmp -s "$fixture/before" "$active" && fail "forced setup did not replace $test_case"
  local backups=("$active".agent-home-bak.*)
  cmp -s "$fixture/before" "${backups[0]}" || fail "forced setup omitted the $test_case backup"
  if [ "$test_case" = claude_instructions ]; then
    grep -Fxq 'Owned instructions' "$active" || fail 'forced setup dropped the managed instruction block'
  else
    cmp -s "$template" "$active" || fail 'forced setup did not apply managed keybindings'
  fi
}

active_opencode_config() {
  local active="$fixture/home/.config/opencode/opencode.json"
  mkdir -p "$(dirname "$active")"
  printf '{"model":"fixture/user-model","agents":{"explorer":{"model":"fixture/agent-model"}},"mcp":{"context7":{"type":"remote","enabled":false}}}\n' >"$active"
  setup --only configs,mcp || fail 'active OpenCode config fixture failed to run'
  jq -e '.model == "fixture/user-model" and .agents.explorer.model == "fixture/agent-model" and .mcp.servers.context7.disabled == true and (.mcp | has("context7") | not)' "$active" >/dev/null \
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

subprocess_environment() {
  local component tool calls=1 i
  case "$test_case" in
    so_checkout_environment|so_without_codex) component=so; tool=git ;;
    tokimi_environment) component=tokimi; tool=node ;;
    systemd_environment) component=services; tool=systemctl ;;
  esac
  mkdir -p "$fixture/home/dev/$component/.git" "$fixture/home/.local/bin" "$fixture/runtime"
  printf '%040d\n' 1 >"$fixture/home/so-revision"
  if [ "$component" = so ]; then
    mkdir -p "$fixture/home/dev/so/integrations/orca/skills/so-orca"
    mkdir -p "$fixture/home/.local/share/agent-home"
    workflow_hash=$(sha256sum <"$ROOT/config/so/workflow.patch")
    printf '%s-%s\n' "$(cat "$fixture/home/so-revision")" "${workflow_hash%% *}" >"$fixture/home/.local/share/agent-home/so-build"
    printf 'fixture\n' > "$fixture/home/dev/so/integrations/orca/skills/so-orca/SKILL.md"
  fi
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
if [ "$name" = git-fetch ] && [[ -v GH_TOKEN ]]; then test "$GH_TOKEN" = fixture-token-input; fi
EOF
  cat >"$fixture/bin/git" <<'EOF'
#!/bin/bash
set -eu
if [ "$1" = ls-remote ]; then process-fixture git-ls-remote; cat "$HOME/so-revision"; exit; fi
process-fixture "git-$3"
case "$3" in
  config)
    if [ "${2##*/}" = tokimi ]; then printf '%s\n' 'https://github.com/example/tokimi.git'
    else printf '%s\n' 'https://github.com/datamonsterr/so.git'; fi ;;
  rev-parse) if [ "${2##*/}" = tokimi ]; then echo old; else cat "$HOME/so-revision"; fi ;;
  status|fetch|checkout) ;;
  *) exit 1 ;;
esac
EOF
  cat >"$fixture/bin/node" <<'EOF'
#!/bin/bash
process-fixture node
if [ "$2" = --list ]; then printf '  ✓ Claude Code\n'; fi
EOF
  printf '#!/bin/bash\nprocess-fixture systemctl\n' >"$fixture/bin/systemctl"
  cat >"$fixture/home/.local/bin/so" <<'EOF'
#!/bin/bash
test "$*" = 'install --yes' || exit 2
printf 'installed\n' >>"$HOME/so-install.log"
EOF
  printf '#!/bin/bash\nexit 0\n' >"$fixture/bin/claude"
  chmod +x "$fixture/bin/"* "$fixture/home/.local/bin/so"

  if [ "$test_case" = so_without_codex ]; then calls=2; fi
  for ((i = 0; i < calls; i++)); do
    env -i HOME="$fixture/home" TMPDIR="$fixture/tmp" PATH="$fixture/bin:/usr/bin:/bin" \
    XDG_RUNTIME_DIR="$fixture/runtime" DBUS_SESSION_BUS_ADDRESS="unix:path=$fixture/runtime/bus" \
    AWS_SECRET_ACCESS_KEY=fixture-ambient-value NPM_TOKEN=fixture-ambient-value \
    ARBITRARY_MARKER_SECRET=fixture-ambient-value GH_TOKEN=fixture-token-input \
    TOKIMI_REPO=https://github.com/example/tokimi.git "$ROOT/setup.sh" --only "$component" >"$fixture/setup.log" 2>&1 \
      || fail 'the subprocess fixture failed to complete'
  done
  if [ "$test_case" = so_without_codex ]; then
    [ "$(cat "$fixture/home/so-install.log")" = installed ] || fail 'SO reinstalled on a rerun without Codex config'
    if grep -Fq 'No such file or directory' "$fixture/setup.log"; then fail 'SO probed a missing Codex config'; fi
  fi
  grep -Eq "^$tool(-.*)?$" "$fixture/home/processes.log" || fail "setup did not execute $tool"
  if [ -f "$fixture/home/ambient.log" ] && grep -Eq "^$tool(-.*)?$" "$fixture/home/ambient.log"; then
    fail "$tool inherited unrelated variables"
  fi
  if [ "$component" = tokimi ]; then
    [ "$(cat "$fixture/home/github-scope.log")" = $'git-ls-remote\ngit-fetch' ] || fail 'the private source token was not scoped to the Tokimi fetch'
  else
    [ ! -e "$fixture/home/github-scope.log" ] || fail 'an unrelated subprocess received the private source token'
  fi
  if grep -Eq 'fixture-ambient-value|fixture-token-input' "$fixture/setup.log"; then fail 'setup logged a fixture secret'; fi
}

claude_mcp_environment() {
  mkdir -p "$fixture/runtime" "$fixture/claude-config"
  cat >"$fixture/bin/claude" <<'EOF'
#!/bin/bash
set -eu
test "$CLAUDE_CONFIG_DIR" = "${HOME%/*}/claude-config"
test "$XDG_RUNTIME_DIR" = "${HOME%/*}/runtime"
test "$DBUS_SESSION_BUS_ADDRESS" = "unix:path=$XDG_RUNTIME_DIR/bus"
test "$1" = mcp
case "$2" in
  list) phase=list ;;
  add)
    test "$3 $4 $5 $6 $9" = '--scope user --transport http --header'
    case "$7 $8 ${10}" in
      'context7 https://mcp.context7.com/mcp CONTEXT7_API_KEY: ${CONTEXT7_API_KEY}') phase=add-context7 ;;
      'openrouter https://mcp.openrouter.ai/mcp Authorization: Bearer ${OPENROUTER_API_KEY}') phase=add-openrouter ;;
      *) exit 2 ;;
    esac ;;
  *) exit 2 ;;
esac
printf '%s\n' "$phase" >>"$HOME/claude-calls"
for name in AWS_SECRET_ACCESS_KEY NPM_TOKEN ARBITRARY_MARKER_SECRET CONTEXT7_API_KEY OPENROUTER_API_KEY; do
  if [[ -v $name ]]; then printf '%s %s\n' "$phase" "$name" >>"$HOME/claude-inherited"; fi
done
if [ "$phase" != list ]; then
  config="$CLAUDE_CONFIG_DIR/.claude.json"
  [ -f "$config" ] || printf '{}\n' >"$config"
  jq --arg name "$7" --arg url "$8" --arg header "${10}"     '.mcpServers[$name] = {url:$url, header:$header}' "$config" >"$config.next"
  mv "$config.next" "$config"
fi
EOF
  chmod +x "$fixture/bin/claude"
  local pass config="$fixture/claude-config/.claude.json"
  for pass in first rerun malformed unknown linked; do
    case "$pass" in
      malformed) printf '{broken\n' >"$config" ;;
      unknown) printf '{"mcpServers":null}\n' >"$config" ;;
      linked)
        mv "$config" "$fixture/external-claude-config"
        ln -s "$fixture/external-claude-config" "$config" ;;
    esac
    if [ -f "$config" ] && [ "$pass" != rerun ]; then cp "$config" "$fixture/config.before"; fi
    env -i HOME="$fixture/home" TMPDIR="$fixture/tmp" PATH="$fixture/bin:/usr/bin:/bin" \
      CLAUDE_CONFIG_DIR="$fixture/claude-config" XDG_RUNTIME_DIR="$fixture/runtime" \
      DBUS_SESSION_BUS_ADDRESS="unix:path=$fixture/runtime/bus" \
      AWS_SECRET_ACCESS_KEY=fixture-ambient-value NPM_TOKEN=fixture-ambient-value \
      ARBITRARY_MARKER_SECRET=fixture-ambient-value CONTEXT7_API_KEY=fixture-context \
      OPENROUTER_API_KEY=fixture-openrouter "$ROOT/setup.sh" --only mcp \
      >"$fixture/setup-$pass.log" 2>&1 || fail 'Claude MCP fixture failed to register'
    case "$pass" in
      malformed|unknown|linked)
        cmp -s "$config" "$fixture/config.before" || fail 'setup changed protected or unreadable Claude MCP inventory' ;;
    esac
  done
  [ -L "$config" ] || fail 'setup replaced a linked Claude inventory'
  [ "$(cat "$fixture/home/claude-calls")" = $'add-context7\nadd-openrouter' ] \
    || fail 'Claude MCP inventory did not preserve regular and repeat registration'
  if [ -e "$fixture/home/claude-inherited" ]; then
    printf 'Inherited variable names by operation:\n' >&2
    sort -u "$fixture/home/claude-inherited" >&2
    fail 'Claude MCP setup inherited credentials'
  fi
  if grep -Eq 'fixture-(ambient-value|context|openrouter)' "$fixture"/setup-*.log; then
    fail 'Claude MCP setup logged a fixture secret'
  fi
}

tokimi_checkout_diagnostics() {
  mkdir -p "$fixture/home/dev/tokimi/.git"
  cat >"$fixture/bin/git" <<'EOF'
#!/bin/bash
if [ "$1" = ls-remote ]; then printf '%040d\tHEAD\n' 1; exit; fi
case "$3" in
  config)
    if [ -f "$HOME/expected-origin" ]; then printf '%s\n' 'https://github.com/example/tokimi.git'
    else printf '%s\n' 'https://example.com/unrelated.git'; fi ;;
  status) ;;
  rev-parse) exit 1 ;;
  fetch) printf '%s\n' fixture-auth-error-marker >&2; exit 2 ;;
  *) exit 1 ;;
esac
EOF
  chmod +x "$fixture/bin/git"
  if setup --only tokimi; then fail 'Tokimi accepted a mismatched origin'; fi
  grep -Fq 'different origin' "$fixture/setup.log" || fail 'Tokimi suppressed the safe checkout diagnostic'
  touch "$fixture/home/expected-origin"
  setup --only tokimi || fail 'Tokimi turned an optional fetch failure into a setup failure'
  grep -Fq 'Tokimi checkout unavailable' "$fixture/setup.log" || fail 'Tokimi omitted the fallback notice'
  if grep -Fq fixture-auth-error-marker "$fixture/setup.log"; then fail 'Tokimi logged a raw fetch diagnostic'; fi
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

orca_headless_server() {
  local server_bin="$fixture/opt/orca-server/bin/orca-ide"
  mkdir -p "$(dirname "$server_bin")"
  cat >"$server_bin" <<'EOF'
#!/bin/bash
printf '%s\n' "$*" >>"$HOME/orca-server.log"
EOF
  chmod +x "$server_bin"
  printf '#!/bin/bash\nprintf "unexpected curl call: %%s\\n" "$*" >&2\nexit 1\n' >"$fixture/bin/curl"
  chmod +x "$fixture/bin/curl"
  # shellcheck disable=SC2016
  env -i HOME="$fixture/home" TMPDIR="$fixture/tmp" PATH="$fixture/bin:/usr/bin:/bin" \
    AH_ROOT="$ROOT" DRY_RUN=0 FORCE=0 ORCA_SERVER_BIN="$server_bin" \
    bash -c 'set -euo pipefail; . "$1/lib/common.sh"; . "$1/components/orca.sh"; main' _ "$ROOT" >"$fixture/setup.log" 2>&1 \
    || { tail -n 5 "$fixture/setup.log" >&2; fail 'headless orca component failed'; }
  [ ! -e "$fixture/home/.local/opt/orca" ] || fail 'headless orca extracted desktop AppImage'
  grep -Fxq 'skills install --skill orca-cli --skill orchestration --agent universal' "$fixture/home/orca-server.log" \
    || fail 'headless orca did not install orca-cli and orchestration skills'
  [ -f "$fixture/home/.agents/skills/orca-artifacts/SKILL.md" ] \
    || fail 'headless orca did not install orca-artifacts skill'
}

if [ "$#" -eq 0 ]; then
  set -- heavy_gate_hooks skip symlink colab colab_without_orca colab_probe_environment orca_bots_probe_environment orca_headless_server dry_run_probes tokimi_copilot tokimi_selective_targets \
    tool_versions installer_environment config_directory_links config_root_aliases backup_preview backup_preview_no_envsubst only_csv skip_csv \
    claude_instructions claude_keybindings active_opencode_config nested_config_root \
    so_checkout_environment tokimi_environment systemd_environment so_without_codex claude_mcp_environment tokimi_checkout_diagnostics \
    claude_admission mcp_destinations template_render_environment
fi
for test_case in "$@"; do
  reset_fixture
  case "$test_case" in
    heavy_gate_hooks|skip|symlink|colab|colab_without_orca|orca_headless_server|dry_run_probes|tokimi_copilot|tokimi_selective_targets) "$test_case" ;;
    colab_probe_environment) orca_probe_environment orca-colab ;;
    orca_bots_probe_environment) orca_probe_environment orca-bots ;;
    tool_versions|installer_environment|config_directory_links|config_root_aliases|active_opencode_config|nested_config_root) "$test_case" ;;
    claude_instructions|claude_keybindings) active_claude_config ;;
    so_checkout_environment|tokimi_environment|systemd_environment|so_without_codex) subprocess_environment ;;
    claude_mcp_environment|tokimi_checkout_diagnostics|claude_admission|mcp_destinations|template_render_environment) "$test_case" ;;
    backup_preview|backup_preview_no_envsubst) backup_preview ;;
    only_csv|skip_csv) component_lists ;;
    *) fail "unknown fixture: $test_case" ;;
  esac
  printf 'PASS: %s\n' "$test_case"
done
