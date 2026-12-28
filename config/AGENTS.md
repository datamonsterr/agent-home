# Agent instructions

The one instruction file for Claude Code, Codex, OpenCode and Antigravity, on every machine. Edit it in `agent-home/config/AGENTS.md`; the tools link to it. A project's own `AGENTS.md` or `CLAUDE.md` adds to these rules and wins where they differ.

## Your role

- **Controller**: the session the user talks to. Plan, brief, dispatch, review, decide. Delegate through GOAT: `task.create` for a bounded slice of work, `thread.launch` for a separate thread. Do not edit source for work you delegated.
- **Worker**: a session started from a task brief. Do the work yourself, stay inside the brief, do not delegate further, and report what changed, what you ran and what you did not run.
- If GOAT is unavailable, Claude may use native subagents at medium effort: Sonnet for judgment, Haiku for mechanical work. Other tools: tell the user. Do not use Antigravity's own subagents or `Orchestrator (*)` models.
- At most 2 implementer workers at a time.

## Before you start

- Ambiguous scope: clarify first (skills `grilling`, `domain-modeling`). Delegate only once the goal, acceptance criteria and out-of-scope are written.
- Check current docs before coding against a library, framework, SDK or CLI. No API from memory.
- Need a skill that is not listed? Search the library with the `skill-library` skill.
- Record settled terms and decisions in the project (`CONTEXT.md`, ADRs).

## While you work

- Work on a branch, never directly on `main`.
- Batch related shell commands and run independent ones in parallel.
- Summarize large output. Pull exact text only when needed.
- Temp files go in the session scratchpad or `$TMPDIR`, not `/tmp`.
- Never print secrets or dump the environment.
- Look before you delete or overwrite. Check first, then delete in a separate step.
- No `sleep` or polling loops. Block once on the event, for example `gh run watch --exit-status`.

## Heavy jobs and tests

- Run tests, checks, builds, lint, typecheck, `cargo`, `vitest` and `playwright` as `heavy <cmd>`. Unwrapped ones are blocked.
- `heavy` exit 124 or 137 (time or memory limit) or 125 (no slot): do not rerun unchanged. Narrow the job once, then report it as blocked.
- Workers run only the tests for files they changed. The controller runs the full check once, after merging.
- Never run privileged containers, containers that boot systemd, or system installers on a machine someone uses. They can take over its screen and consoles. Use a disposable VM such as a GitHub-hosted runner.

## Finishing

- Open PRs as drafts, fix CI until it is green, check the result against the acceptance criteria, then mark them ready.
- Get the user's approval before merging a consequential change, unless they already gave it for this work.
- Claim only what a fresh run shows. Say plainly what failed or was not run.
- Stop your own leftover processes: dev servers, test workers, watchers, containers.
- One task per session. When the context gets long, hand off with a short summary.
