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

tokenimum() {
  cat >"$fixture/bin/tkm" <<'EOF'
#!/bin/bash
if [ "$1" = --version ]; then printf 'tkm 0.1.8\n'; exit; fi
printf '%s\n' "$*" >>"$HOME/tkm.log"
EOF
  printf '#!/bin/bash\nexit 1\n' >"$fixture/bin/systemctl"
  printf '#!/bin/bash\nexit 99\n' >"$fixture/bin/curl"
  chmod +x "$fixture/bin/"*

  setup --only tokenimum || { tail -n 2 "$fixture/setup.log" >&2; fail 'setup did not use the preinstalled tkm'; }
  grep -Fxq 'init --yes' "$fixture/home/tkm.log" || fail 'preinstalled tkm did not initialize'
  grep -Fxq "ExecStart=\"$fixture/bin/tkmd\"" "$fixture/home/.config/systemd/user/tkmd.service" \
    || fail 'tokenimum service was not configured alongside the preinstalled CLI'
}

tokenimum_install() {
  cat >"$fixture/bin/curl" <<'EOF'
#!/bin/bash
cat <<'INSTALLER'
set -eu
[ "$1 $2 $3" = '--version v0.1.8 --bin-dir' ]
mkdir -p "$4"
cat >"$4/tkm" <<'TKM'
#!/bin/bash
printf '%s\n' "$*" >>"$HOME/installed-tkm.log"
TKM
chmod +x "$4/tkm"
INSTALLER
EOF
  printf '#!/bin/bash\nprintf "tkm 0.1.7\\n"\n' >"$fixture/bin/tkm"
  printf '#!/bin/bash\nexit 1\n' >"$fixture/bin/systemctl"
  chmod +x "$fixture/bin/"*

  env -i HOME="$fixture/home" TMPDIR="$fixture/tmp" PATH="$fixture/bin:/usr/bin:/bin" \
    AH_BIN_DIR="$fixture/custom bin" "$ROOT/setup.sh" --only tokenimum >"$fixture/setup.log" 2>&1 \
    || fail 'setup did not install tokenimum in the selected bin directory'
  grep -Fxq 'init --yes' "$fixture/home/installed-tkm.log" || fail 'newly installed tkm did not initialize'
  grep -Fxq "ExecStart=\"$fixture/custom bin/tkmd\"" "$fixture/home/.config/systemd/user/tkmd.service" \
    || fail 'tokenimum service was not configured alongside the newly installed CLI'
}

tokenimum_symlink() {
  local config="$fixture/home/.config/tokenimum/config.toml" target="$fixture/settings.toml"
  mkdir -p "$(dirname "$config")"
  printf 'custom = true\n' >"$target"
  cp "$target" "$fixture/settings-before.toml"
  ln -s "$target" "$config"

  tokenimum
  [ "$(readlink "$config")" = "$target" ] || fail 'setup replaced the Tokenimum config symlink'
  cmp -s "$target" "$fixture/settings-before.toml" || fail 'setup changed the Tokenimum config target'
  grep -Fq 'keeping config symlink' "$fixture/setup.log" || fail 'setup did not explain the preserved Tokenimum link'
}

skip() {
  if setup --only configs --skip tokenimum,configz; then
    fail 'setup accepted an unknown component mixed into --skip'
  fi
  if ! grep -Fq 'configz' "$fixture/setup.log" || ! grep -Fq -- '--list' "$fixture/setup.log"; then
    fail 'the skip error should name the typo and point to --list'
  fi
  [ -z "$(ls -A "$fixture/home")" ] || fail 'setup wrote files before rejecting --skip'
  if setup --dry-run --only configs --skip configz --skip=tokenimum; then
    fail 'a later --skip hid an invalid exclusion'
  fi
  if setup --dry-run --only configs '--skip=tokenimum tokimi'; then
    fail 'setup treated space-separated names as one valid exclusion'
  fi

  setup --only configs,tokenimum --skip tokenimum || fail 'valid --skip failed'
  [ -f "$fixture/home/.claude/settings.json" ] || fail 'valid --skip excluded a different component'
  [ ! -e "$fixture/home/.config/tokenimum" ] || fail 'setup ran a skipped component'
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
  [ "$(readlink "$codex_dir/config.toml")" = "$fixture/missing.toml" ] \
    && [ -f "$codex_dir/config.toml.agent-home" ] && [ ! -e "$fixture/missing.toml" ] \
    || fail 'setup did not preserve the dangling Codex symlink and write a sidecar'
  [ "$(cat "$fixture/settings.json")" = '{"custom":true}' ] \
    && [ "$(cat "$fixture/instructions.md")" = dotfiles ] && [ ! -e "$fixture/missing.json" ] \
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
if [ "$3" = config ]; then printf 'https://github.com/datamonsterr/tokimi.git\n'; fi
EOF
  cat >"$fixture/bin/node" <<'EOF'
#!/bin/bash
set -eu
root=$HOME/.copilot
case "$2" in
  --update) [ -f "$root/hooks/tokimi.json" ] || exit 0 ;;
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
  [ -f "$root/hooks/tokimi.json" ] && [ -f "$root/tokimi-hooks/tokimi-compress-output.js" ] \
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
}

if [ "$#" -eq 0 ]; then
  set -- tokenimum tokenimum_install tokenimum_symlink skip symlink colab colab_without_orca dry_run_probes tokimi_copilot
fi
for test_case in "$@"; do
  reset_fixture
  case "$test_case" in
    tokenimum|tokenimum_install|tokenimum_symlink|skip|symlink|colab|colab_without_orca|dry_run_probes|tokimi_copilot) "$test_case" ;;
    *) fail "unknown fixture: $test_case" ;;
  esac
  printf 'PASS: %s\n' "$test_case"
done
