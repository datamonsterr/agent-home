# agent-home

Scripted setup for a Linux coding-agent workstation. It installs the agent CLIs (Claude Code, Codex, Antigravity, OpenCode), applies their settings, installs a skill library, registers MCP servers and sets up user services. Agents work together through GOAT 2, which you install separately.

Use your dotfiles for shell, editor, terminal, and SSH settings. This repo manages the agent tools and templates. Sign in separately to create local accounts and session state.

## New headless machine

On a fresh Debian 12/13 or Ubuntu 24.04/26.04 host with systemd, run as root (or pipe to `sudo bash`):

```sh
apt-get update && apt-get install -y curl && curl -fsSL https://raw.githubusercontent.com/datamonsterr/agent-home/main/bootstrap.sh | bash
```

For an unattended run:

```sh
curl -fsSL https://raw.githubusercontent.com/datamonsterr/agent-home/main/bootstrap.sh | sudo TAILSCALE_AUTHKEY=... GH_TOKEN=... bash
```

Interactive runs prompt for Tailscale login (URL) and GitHub CLI login (device code) over `/dev/tty`, then clone and run `dotfiles` (if accessible) and `agent-home`, and print the Tailscale SSH target and the remaining CLI sign-ins. Rerunning is safe.

Supported variables: `TAILSCALE_AUTHKEY`, `GH_TOKEN`, `AGENT_USER` (default `SUDO_USER` or `agent`), `DOTFILES_REPO` (default `<gh login>/dotfiles`), `DOTFILES_BRANCH` (default `headless`), `ENABLE_WARP_PROXY` (default `0`).

## Preview and install

Use Linux with Bash, Git, curl, jq, and gettext (`envsubst`). The package commands target Arch and Debian/Ubuntu. A systemd user session is needed to start the included services and timers.

```sh
git clone https://github.com/datamonsterr/agent-home.git
cd agent-home
./setup.sh --list
./setup.sh --dry-run
```

Run setup as your regular user. It writes to your home directory and uses upstream packages and installers. The preview lists candidate installs without running tool version checks or creating temporary files. Review it and the [tool manifest](manifest/tools.json) first. For a smaller install, use `--only` and include any prerequisites you need. You can preinstall a tool yourself before running setup.

Tools marked `latest` use the newest release and keep newer installed versions. Set `version` to an exact release to force a pin. Downloads require a matching upstream checksum.

```sh
./setup.sh --only prereqs,agents
./setup.sh --skip services
./setup.sh --verify
```

Add `--allow-system-packages` if setup needs to use sudo for distro packages. Otherwise install those packages yourself. Add `~/.local/bin` to your shell's PATH if needed.

Setup starts with selected runtime paths and tool configuration locations. It supplies configured keys only to steps that use them. Programs it launches retain the filesystem access of your user account.

The optional TTS component is a Git checkout. Setup stops if that checkout has local changes or a different origin. Set `AH_SRC_DIR` in your environment to choose a directory other than `~/dev`.

Setup adds missing managed settings while keeping existing user values. All agents share one instruction file, [config/AGENTS.md](config/AGENTS.md): setup links `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`, `~/.config/opencode/AGENTS.md` and `~/.gemini/GEMINI.md` to it, and leaves a file with your own text alone. The core skill `agent-config` holds the rules for changing it. For files such as `~/.codex/config.toml`, review the `.agent-home` copy before merging it or using `--force`. By default, setup skips writes through linked config directories and preserves file symlinks. Review your harness's permissions and hooks before using it in an unfamiliar workspace.

## Sign-in and optional components

[.env.example](.env.example) lists supported variables and where to get API keys. To configure a provider, create a private copy with `install -m 600 .env.example .env`. Fill in only the values you need, using one unquoted `KEY=VALUE` per line. Keep `.env` out of Git. Some components save configured values in local tool settings.

- Sign in with `claude`, `codex login`, `agy`, or `opencode auth login` for the CLIs you use.
- `--only tts` requires a compatible `TTS_SERVER_REPO` and a GPU. Use `TTS_SERVER_REF` to select a specific source revision.
- `--only backup` installs a restic timer. Set `RESTIC_PASSWORD_FILE` and `RESTIC_LOCAL_REPO`, and initialize the repository with `restic init`. Use `BACKUP_PATHS_FILE` for a list of absolute paths to include. Set `BACKUP_INCLUDE_AGENT_STATE=1` to also include harness homes, which may contain credentials and chats. Choose a scope before enabling the timer, including on upgrades. For an offsite copy, configure rclone and set `RESTIC_OFFSITE_REPO`.

The [MCP manifest](manifest/mcp.json) shows which harnesses use each service. Adding Context7 to Codex requires Python 3.11 or newer to read the existing TOML safely. For Claude's Context7 or OpenRouter MCP server, set the matching key in the environment that launches Claude. Setup registers a reference to the variable. To migrate an existing user-scoped entry, remove it with `claude mcp remove <name> --scope user` and rerun `./setup.sh --only mcp`.

## Skills

`./setup.sh --only skills` runs `bin/skills-install`. It puts every skill from [skills/manifest.json](skills/manifest.json) in one library, `~/.local/share/skill-library`. Skills listed under `core` are also linked into `~/.goat2/skills`, so every GOAT session lists them. Agents find the rest with the core skill `skill-library`, which searches by set or by words, offline. If GOAT is not installed yet, install it and rerun the command to link the core skills.

To add a skill, add an entry to `skills` in the manifest with a `name`, one or more `sets`, and a `license`:

- your own skill: put the folder in `skills/bank/<name>` and set `path`;
- a third-party skill: set `upstream`, `subpath` and `ref` (a full commit SHA). It is fetched, not copied into this repo.

Add the name to `core` only if every session should list it. Check with `bin/skills-install --check`, then rerun the component.

## Heavy jobs

Parallel agents that each run a full test or build can overload the machine. `bin/heavy <command...>` (installed to `~/.local/bin`) lets at most `HEAVY_SLOTS` (default 2) heavy commands run at once, waits for a slot for up to `HEAVY_WAIT` seconds (default 1800), and runs the command in a `systemd-run --user --scope` with `MemoryMax` (default 35% of RAM), `MemoryHigh` (90% of that), and `CPUQuota` (default 400%). It exports `RUNNER_UP_CORES`, `CARGO_BUILD_JOBS`, and `MAKEFLAGS` from the quota and kills everything left in the scope when the command ends. Override the limits in `~/.config/heavy/env`; see the header of `bin/heavy`. Without a systemd user session it falls back to `nice`/`ionice`.

`bin/heavy-gate` is a PreToolUse hook for Claude Code and Codex. `./setup.sh --only configs` registers it next to your other hooks. It denies unwrapped test, check, build, lint, and typecheck commands and tells the agent to rerun them with `heavy`. Codex asks you to trust a new hook the first time (`/hooks`). Set `HEAVY_GATE=off` to disable it for a shell. `mem-guard` freezes `heavy-*` scopes first when memory runs low.

## Quality gates for other repos

Two reusable workflows (`workflow_call`) that any repo can pin by tag:

- [`mutation.yml`](.github/workflows/mutation.yml): StrykerJS on changed files in PRs (incremental), full run otherwise. Fails when changed **critical** files score under the threshold (default 80).
- [`screens.yml`](.github/workflows/screens.yml): Playwright sweep of routes x viewports. Fails on horizontal overflow, clipped text, tap targets under 24x24, console errors, failed requests, and blurry images. Uploads screenshots and a contact sheet.

Adoption and failure reading: [`quality-gates` skill](skills/bank/quality-gates/SKILL.md). Lines for worker specs: [`docs/worker-gates.md`](docs/worker-gates.md).

## Checks

[CI](.github/workflows/ci.yml) runs ShellCheck, consistency and skill tests, Arch and Ubuntu dry runs, Gitleaks, the quality-gate tests, and self-tests of both reusable workflows. Run the consistency tests with `bash tests/test_consistency.sh`. To enable the local commit hook, install Gitleaks and run `git config core.hooksPath .githooks`.

## License

Original material in this repository is licensed under the [MIT License](LICENSE). Third-party material retains its upstream license terms and notices.
