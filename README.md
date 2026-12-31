# agent-home

Set up a Linux coding-agent machine with Claude Code, Codex, Antigravity CLI, OpenCode, and GOAT 2. Start with curl and sudo on a systemd machine.

## Install or update

**Headless** on Debian or Ubuntu

```sh
curl -fsSL https://raw.githubusercontent.com/datamonsterr/agent-home/main/bootstrap.sh | sudo bash
```

**Laptop** on Debian 13, from the existing desktop user's terminal

```sh
curl -fsSL https://raw.githubusercontent.com/datamonsterr/agent-home/main/bootstrap.sh | sudo bash -s -- --profile laptop
```

Rerun the same command to update. Bootstrap fast-forwards the two checkouts and prints retry commands for failed steps. Commit or stash local changes before rerunning.

## Environment

Set these as needed and explicitly preserve the variables you use through sudo, for example with `sudo --preserve-env=AGENT_ENV_FILE,DOTFILES_REPO bash`.

| Variable | Purpose |
| --- | --- |
| `AGENT_USER` | Account to set up. Defaults to the sudo caller, or `agent` when run directly as root. Laptop requires an existing account. |
| `DOTFILES_REPO` | Private dotfiles repo as `owner/repo`, a Git URL, or an absolute local path. Defaults to `<GitHub login>/dotfiles`. |
| `TAILSCALE_AUTHKEY` | Optional Tailscale auth key for unattended login. |
| `GH_TOKEN` | Optional GitHub CLI login token with access to the private dotfiles repo. |
| `ENABLE_WARP_PROXY` | Set to `1` to enable the headless dotfiles installer’s WARP proxy. Defaults to `0`. |
| `AGENT_ENV_FILE` | Source for a private `~/agent-home/.env`. Bootstrap creates it with mode `0600` and keeps any existing copy. See [.env.example](.env.example) for provider and backup settings. |
| `GOAT_JOIN_CODE` | Optional invite for pairing during a fresh headless GOAT 2 installation. |

Without supplied credentials, follow the Tailscale and GitHub CLI login prompts in the terminal. Give the GitHub account access to the private dotfiles repository before running bootstrap.

## What it installs

Bootstrap installs base packages and Tailscale, sets up the agent account and systemd linger, authenticates GitHub CLI, and clones both repos. It runs the dotfiles installer as root on the `headless` branch in `~/dotfiles` (`t3os-headless` on [t3os](https://github.com/pingdotgg/t3os)), or as the desktop user on the `main` branch in `~/dotfiles-debian`.

Agent-home installs the CLIs and their configs, verified GOAT 2, the skill library and GOAT core skills, and user services for heavy jobs, memory and disk cleanup. Headless uses the GOAT 2 host service. Laptop installs the desktop app under `~/.local/opt` and adds a launcher, Rust tooling, the cargo-heavy shim, and sccache. GOAT 2 manages updates for existing installs.

Setup registers Context7 in GOAT 2. It works without a key. If you set `CONTEXT7_API_KEY`, GOAT stores it in its secret store. GOAT passes MCP servers to Claude, Codex and OpenCode. Antigravity does not receive them. Cloudflare is connected in the GOAT desktop app under Settings > Skills & MCP. The connectors of a headless machine are read-only from another machine's app.

## After setup

- As the agent user, sign into the harnesses you use with `claude`, `codex login`, `agy`, or `opencode auth login`.
- Pair the new machine from the GOAT app if it is still unpaired. On a laptop, open GOAT 2 from the application menu and run `./setup.sh --only mcp` from the checkout if setup warned that GOAT was stopped.
- Inspect the installation with `cd ~/agent-home && ./setup.sh --verify`. Add `--profile laptop` for laptop checks.

Run `./setup.sh --list` to see components, `./setup.sh --dry-run` to preview changes, and `./setup.sh --only rust` to add Rust to a headless machine. Use `./setup.sh --only backup` to configure the optional restic service after choosing backup paths and setting up a repository.

Setup adds missing managed settings while keeping existing user values. All agents share one instruction file, [config/AGENTS.md](config/AGENTS.md): setup links `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`, `~/.config/opencode/AGENTS.md` and `~/.gemini/GEMINI.md` to it, and leaves a file with your own text alone. The core skill `agent-config` holds the rules for changing it. For files such as `~/.codex/config.toml`, review the `.agent-home` copy before merging it or using `--force`. By default, setup skips writes through linked config directories and preserves file symlinks. Review your harness's permissions and hooks before using it in an unfamiliar workspace.

The [tool manifest](manifest/tools.json), [MCP manifest](manifest/mcp.json), and [skill manifest](skills/manifest.json) describe what is installed. CI runs the [hosted replication test](tests/e2e/run.sh) and the [local consistency tests](tests/test_consistency.sh). See [worker quality gates](docs/worker-gates.md) for the reusable workflows.

Original material uses the [MIT License](LICENSE). Vendored material retains its upstream licenses.
