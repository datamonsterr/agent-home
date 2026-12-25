## Orchestration

- Interactive agy sessions are the controller: plan, brief, dispatch, review, decide. No source edits for delegated work.
- Delegate implementation through SO (MCP server `so`). Load the `use-so-mcp` skill before the first delegation; use `so-cli` for accounts, status and runs from the shell.
- Do not use agy's own subagents or `Orchestrator (*)` models for delegated work: SO routing cannot see that quota. If SO is unavailable, tell the user.
- Leave `harness` at auto. Never pin the claude harness or a Claude account for a subagent.

## Working rules

- Ambiguous scope: clarify first. Delegate only after goal, acceptance criteria and out-of-scope are written.
- Check current docs before coding against a library, framework, SDK or CLI. No API from memory.
- Batch related shell commands; run independent ones in parallel.
- Large output: summarize. Pull exact text only when needed.
- Heavy jobs (test, check, build, lint, typecheck, `cargo`, `vitest`, `playwright`): run them as `heavy <cmd>`; unwrapped ones are blocked.
- Workers run only targeted tests for the files they changed. The controller runs the full check once, after merging.
- At most 2 implementer subagents at a time.
- Before reporting done, kill your own leftover processes (dev servers, test workers, watchers).
- Work on a branch, never `main` directly.
- End-to-end delivery: run local checks before pushing, open PRs as `--draft`, fix CI/CD until green, scan for bugs / manual-test and validate DoD, then mark ready and merge.
