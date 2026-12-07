# agent-home

One repository to reproduce a complete multi-agent Linux coding workstation from scratch — harnesses, orchestrator, token-saving layer, unified skill bank, MCP servers, Orca bots, and host resource guards.

`agent-home` is intentionally separate from `~/dotfiles`: dotfiles own shell, editor, terminal, and SSH; `agent-home` owns everything coding-agent related.

> **Safe by design:** Zero secrets, OAuth tokens, emails, Tailscale IPs, or chat histories live in this repo. Config templates use `${ENV_VAR}` placeholders populated at setup time from a gitignored `.env` file, and every commit and CI run is scanned with [gitleaks](https://github.com/gitleaks/gitleaks).

---

## Components

| Component | What it does | Repo / Docs |
| --- | --- | --- |
| **Orca IDE** | Multi-agent desktop/server workspace manager: worktrees, coordinator bots, Items, automations, and embedded browser QA. | [stablyai/orca](https://github.com/stablyai/orca) |
| **SO** | Multi-harness, multi-account subagent orchestrator (MCP server + supervisor daemon + web UI). Routes tasks via Clef complexity scoring across accounts with headroom tracking and worktree isolation. | [datamonsterr/so](https://github.com/datamonsterr/so) |
| **OtherSkill** | Categorized skill bank with automatic per-prompt skill selection across Claude Code, Codex, Antigravity, and OpenCode. | [datamonsterr/other-skill](https://github.com/datamonsterr/other-skill) |
| **tokimi** | In-session token-compression layer: compresses bulky CLI/MCP output (spilling full output to disk for targeted follow-ups) and injects concise coding rules. | [datamonsterr/tokimi](https://github.com/datamonsterr/tokimi) |
| **tokenimum** | Cross-session observability daemon (`tkm` / `tkmd` / `tkm-hook`): records repo facts, usage, repeated failures, and tool-pruning suggestions. | [datamonsterr/tokenimum](https://github.com/datamonsterr/tokenimum) |
| **Claude Code** | Anthropic's CLI coding agent (`claude`). | [Claude Code docs](https://docs.claude.com/en/docs/claude-code) |
| **Codex** | OpenAI's CLI coding agent (`codex`). | [openai/codex](https://github.com/openai/codex) |
| **Antigravity CLI (`agy`)** | Google's CLI coding agent (`agy`). | [Antigravity CLI docs](https://antigravity.google/docs/cli/install) |
| **OpenCode** | Open-source multi-provider terminal coding agent (`opencode`). | [opencode.ai](https://opencode.ai) |
| **Context7 MCP** | Live library & framework documentation lookup over MCP. | [upstash/context7](https://github.com/upstash/context7) |
| **OpenRouter MCP** | Model discovery, routing, and eval tools over MCP. | [openrouter.ai/docs](https://openrouter.ai/docs) |
| **Host Guards** | `mem-guard` (freezes heavy build trees under memory pressure before thrashing) and `cargo-target-prune` (bounds shared Rust incremental caches) as systemd user units. | [`bin/`](bin/) & [`systemd/`](systemd/) |
| **Backup (optional)** | Nightly `restic` backup of agent state with optional `rclone` offsite copy. | [restic.net](https://restic.net) · [rclone.org](https://rclone.org) |
| **Local TTS (optional)** | Local GPU VieNeu-TTS HTTP service (`127.0.0.1:8765`) + MCP `speak` tool for narrated demo videos. | [`components/tts.sh`](components/tts.sh) |

See [`manifest/tools.json`](manifest/tools.json) for pinned versions and install commands, [`manifest/mcp.json`](manifest/mcp.json) for MCP server definitions, and [`skills/manifest.json`](skills/manifest.json) for the unified 136-skill bank.

---

## Prerequisites

- Linux (tested on Arch Linux and Ubuntu 24.04) with `bash`, `git`, `curl`, `jq`, `gettext` (`envsubst`), and `systemd --user` (optional inside containers).
- `./setup.sh --only prereqs` installs base runtimes (`node`, `pnpm`, `bun`, `cargo`, `gh`) if missing.
- Interactive sign-in is required once per harness (`claude`, `codex login`, `agy`, `opencode auth login`), for `orca-ide`, and for SO accounts (`so account login <name>`).

---

## API Keys & Credentials

Copy `.env.example` to `.env` and fill in only the keys for components you use. Never commit `.env`.

| Variable | Provider | Where to obtain | Used by |
| --- | --- | --- | --- |
| `OPENROUTER_API_KEY` | OpenRouter | [openrouter.ai/settings/keys](https://openrouter.ai/settings/keys) | SO (router/supervisor), OtherSkill, OpenRouter MCP |
| `TYPESAFE_API_KEY` | Typesafe | [typesafe.ai](https://typesafe.ai) | SO router fallback, OtherSkill (`jev-latest`) |
| `CONTEXT7_API_KEY` | Upstash Context7 | [context7.com/dashboard](https://context7.com/dashboard) | Context7 MCP (Claude, Codex, OpenCode, agy) |
| `CLOUDFLARE_ACCOUNT_ID` | Cloudflare | [dash.cloudflare.com](https://dash.cloudflare.com/profile/api-tokens) | SO, tokimi, OtherSkill Workers AI fallback |
| `CLOUDFLARE_API_TOKEN` | Cloudflare | [dash.cloudflare.com/profile/api-tokens](https://dash.cloudflare.com/profile/api-tokens) | SO, tokimi |
| `ZAI_API_KEY` | Z.ai | [z.ai](https://z.ai) | Optional agent/eval provider |
| `OXIONAI_API_KEY` | OxionAI | OxionAI dashboard | OpenCode custom provider (`{env:OXIONAI_API_KEY}`) |
| `HF_TOKEN` | Hugging Face | [huggingface.co/settings/tokens](https://huggingface.co/settings/tokens) | `hf` CLI, local model downloads |
| `GH_TOKEN` | GitHub | [github.com/settings/tokens](https://github.com/settings/tokens) (or `gh auth login`) | `gh` CLI, OtherSkill GitHub fetches |
| `TTS_SERVER_REPO` | Git host | Private/custom repo URL (optional) | `components/tts.sh` |
| `RESTIC_PASSWORD_FILE` | Local file | Path to `chmod 0600` password file | `components/backup.sh` |
| `RESTIC_LOCAL_REPO` | Local/NAS path | Local restic repo directory | `components/backup.sh` |
| `RESTIC_OFFSITE_REPO` | rclone remote | `rclone config` remote path (optional) | `components/backup.sh` |

---

## Quick Start

```bash
git clone https://github.com/datamonsterr/agent-home.git ~/agent-home
cd ~/agent-home

# 1. Enable the gitleaks pre-commit hook
git config core.hooksPath .githooks

# 2. Configure secrets (gitignored)
cp .env.example .env
$EDITOR .env

# 3. Preview everything without changing a file
./setup.sh --dry-run

# 4. Run full bootstrap (default components)
./setup.sh
```

### Per-component & safety flags

```bash
./setup.sh --list                     # List default and optional components
./setup.sh --only so,tokenimum,tokimi # Run specific components
./setup.sh --skip orca,orca-bots      # Skip components on a headless box
./setup.sh --only backup              # Opt into nightly restic backups
./setup.sh --only tts                 # Opt into local GPU TTS service
./setup.sh --force                    # Replace tool-managed files after backing them up
```

Existing files are **never** clobbered: every modified file is backed up to `<file>.agent-home-bak.<timestamp>`, and files actively mutated by harnesses (such as `~/.codex/config.toml`) are written alongside as `*.agent-home` for manual merge unless `--force` is passed.

### Manual steps & optional private integrations

- **Interactive authentication:** sign in once per harness (`claude`, `codex login`, `agy`, `opencode auth login`), start `orca-ide` once to sign in and install its hooks, and authenticate SO accounts (`so account login <name>`).
- **Orca bots & automations:** create bot folders in Orca first, then rerun `./setup.sh --only orca-bots`, and recreate automations from `config/orca/automations.json` (see [`docs/orca.md`](docs/orca.md)).
- **`datamonsterr/tokimi` (private repo):** currently private on GitHub; pass `--skip tokimi` if you do not have access.
- **Local GPU TTS (`--only tts`):** requires setting `TTS_SERVER_REPO` to a private/custom repo URL (skipped automatically when unset).
- **Offsite backups (`--only backup`):** requires configuring a `restic` password file (`RESTIC_PASSWORD_FILE`) and running `rclone config` once for `RESTIC_OFFSITE_REPO`.
- **Source-available skills (`remotion-best-practices`):** not vendored in `skills/bank/`; fetched directly from `remotion-dev/skills` at a pinned commit SHA by `./setup.sh --only skills` (requires a configured OtherSkill setup first via `./setup.sh --only otherskill`) under Remotion's upstream license terms.
- **OtherSkill Cloudflare fallback:** omitted automatically from `otherskill.config.json` (and Orca bot configs) when `CLOUDFLARE_ACCOUNT_ID` is unset, and enabled when set.

See [`docs/orca.md`](docs/orca.md) for Orca bot bootstrapping, automations import, and project hook policy (`shared-only`).

---

## How We Work

### Delivery workflow

```text
Owner
  └─► Techlead bot (Orca) — clarifies scope, tracks Items, owns merge gate
        ├─► SO (Clef complexity router) — picks harness, model, effort & account by headroom
        │     ├─► Worker in isolated git worktree (TDD: tests first → implementation → local checks)
        │     └─► Cross-model reviewer (different model/harness reviews PR diff & CI)
        ├─► Blind Tester bot (Orca) — tests the live build against acceptance criteria without reading code
        │     └─► Captures QA report + narrated video preview (via local TTS MCP)
        └─► Owner reviews evidence & merges (or authorizes Techlead to land)
```

1. **Interactive sessions stay controllers:** They plan, brief, dispatch, review, and decide — rather than burning main-context tokens on bulk edits.
2. **Worktree isolation:** Every task runs on its own branch in a dedicated worktree with reproducible `orca.yaml` setup hooks (`shared-only` policy).
3. **End-to-end PR ownership:** Workers open draft PRs, watch CI until green, address cross-model review comments, and report compact structured results.

### Token-saving layer

Three complementary tools keep long multi-agent sessions fast and affordable:

- **OtherSkill** dynamically selects only the 5–10 relevant skills from the unified 136-skill bank for each prompt, instead of stuffing every skill into every system prompt.
- **tokimi** compresses verbose shell and MCP outputs in-session (preserving full logs in spill files for targeted queries) and provides concise coding guidelines.
- **tokenimum** runs in the background (`tkmd`) to record repository facts, surface repeated failure loops, and track real token/cost metrics across sessions.

---

## Real-World Use Cases

Anonymized examples from recent host sessions showing how these components work together:

1. **Parallel epic fan-out across worktrees with SO:** Breaking a multi-part feature (backend API, mobile UI, background worker, and integration tests) into independent worktrees, routing trivial slices to fast models and complex debugging to high-reasoning models via Clef, while Techlead tracks Items and coordinates merge waves.
2. **Blind QA loop with narrated video demos:** After an epic's PRs pass CI, dispatching the blind **Tester** bot against a fresh test environment with only the acceptance criteria; Tester records reproduction steps, screenshots, and narrated demo clips (via the local TTS MCP), and any bugs loop straight back into targeted fix PRs.
3. **Swapping routing & decider providers across the stack:** Upgrading the routing decider across SO and OtherSkill (primary decider + Workers AI fallback) while keeping existing harnesses untouched, verifying with `so route --explain` and `otherskill doctor --live`.
4. **Clearing a multi-PR bugfix backlog with post-merge review:** Running a wave of 5–8 focused bugfix PRs (disk cleanup, structured-output schemas, flaky tests, CI emulator crashes) in parallel worktrees, followed by an automated post-merge review pass checking for regressions across the combined diff.
5. **Standardizing worktree setup hooks across multiple repositories:** Rolling out `orca.yaml` setup/archive hooks and switching Orca's per-project hook policy to `shared-only` across several active repos in one coordinated sweep so every spawned worktree boots identically.
6. **Host stability tuning for 10+ concurrent agents:** Adding `mem-guard` (freezing heavy Rust/Node build trees under PSI memory pressure before the OOM killer fires) and `cargo-target-prune` (bounding shared incremental caches) so multi-agent batches never starve the workstation.
7. **Unifying and migrating skills across four harnesses:** Consolidating scattered skills from Claude Code, Codex, Antigravity, OpenCode, and Orca bots into one categorized OtherSkill bank — vendoring owner-authored skills and pinning third-party skills by GitHub commit SHA.

---

## Repository Layout

```text
agent-home/
├── setup.sh                  # Main idempotent bootstrapper (--dry-run, --only, --skip, --force)
├── lib/common.sh             # Shared helpers (backup, envsubst templating, JSON merge, dry-run)
├── components/               # Modular installers (prereqs, agents, orca, so, tokenimum, tokimi, otherskill, skills, configs, mcp, orca-bots, services, extras, backup, tts)
├── config/                   # Templated configs for Claude Code, Codex, OpenCode, agy, SO, OtherSkill, tokenimum, and Orca bots
├── manifest/
│   ├── tools.json            # Pinned CLI tools, check commands, Arch/Debian install commands, env vars
│   └── mcp.json              # MCP server registry and harness bindings
├── skills/
│   ├── manifest.json         # Unified 136-skill catalog (vendor / fetch / installer / bot-local)
│   └── bank/                 # Vendored owner-authored & permissively licensed skills
├── bin/                      # Host scripts (mem-guard, cargo-target-prune, agent-backup)
├── systemd/                  # User systemd units and timers
├── docs/orca.md              # Orca setup, automations, and shared-only hook policy
├── tests/test_consistency.sh # Automated JSON, template, manifest, skill-bank, and dry-run tests
├── .githooks/pre-commit      # Local gitleaks pre-commit hook
├── .gitleaks.toml            # Secret + PII detection rules
└── .github/workflows/ci.yml  # ShellCheck, consistency tests, Arch & Ubuntu dry-run containers, gitleaks
```

---

## Verification & Secret Scanning

```bash
# Lint all shell scripts
shellcheck -x setup.sh lib/common.sh components/*.sh bin/agent-backup bin/mem-guard config/claude/hooks/*.sh tests/*.sh .githooks/pre-commit

# Run manifest, template, skill-bank, and dry-run consistency tests
bash tests/test_consistency.sh

# Scan full git history for secrets or leaked host paths
gitleaks detect --source . --config .gitleaks.toml --redact --verbose
```

## License

Original material in this repository is licensed under the [MIT License](LICENSE). Third-party material retains its upstream license terms and notices.
