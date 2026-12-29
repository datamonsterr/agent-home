---
name: agent-config
description: Change the shared agent setup in agent-home. Use before editing AGENTS.md, CLAUDE.md, GEMINI.md, or the global settings, hooks, MCP servers or skills of Claude Code, Codex, OpenCode or Antigravity.
---

# Agent configuration

The shared setup lives in the `agent-home` repository, normally `~/agent-home`. Change it there, not in a tool's own folder.

## Shared instructions

`config/AGENTS.md` is the only global instruction file. Setup links these to it:

| Tool | Link |
| --- | --- |
| Claude Code | `~/.claude/CLAUDE.md` |
| Codex | `~/.codex/AGENTS.md` |
| OpenCode | `~/.config/opencode/AGENTS.md` |
| Antigravity | `~/.gemini/GEMINI.md` |

A project's own `AGENTS.md` or `CLAUDE.md` adds to it and wins where they differ.

Every session of every tool loads this file, so keep it short:

- Add a rule only if it is important, applies to every project, and an agent would get it wrong without it.
- Put project rules in the project, and how-to detail in a skill.
- One rule per line. Replace or remove an old rule before adding a similar one.
- No background, file locations or notes about the file itself. Those belong here.

## Other configuration

| What | Where |
| --- | --- |
| Tool settings and hooks | `config/<tool>/`, applied by `components/configs.sh` |
| MCP servers | Register in GOAT. See `manifest/mcp.json`. Never add them to an agent's own config. Antigravity does not receive them from GOAT. |
| Skills | `skills/manifest.json` |

The repository is public. Never add hostnames, IP addresses, emails, tokens or private project names.

## Making a change

1. Edit on a branch in a separate worktree. The links point into the main checkout, so an edit there is live at once.
2. Show the user the exact change and wait for approval. Do not merge before that.
3. Run `heavy tests/test_consistency.sh` and `heavy tests/test_setup.sh`, open a PR, and merge when CI is green.
4. On each machine, run `git pull --ff-only` in the checkout. Linked instructions update by themselves. For other changes, rerun `./setup.sh --only configs`, `mcp` or `skills`.
