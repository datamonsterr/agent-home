## Orchestration

- Delegate through GOAT: `task.create` for a bounded slice of work, `thread.launch` for a separate thread. Main session is the controller: plan, brief, dispatch, review, decide. No source edits for delegated work.
- Fallback when GOAT is unavailable: native subagents on `claude-sonnet-5-5` (judgment) and `claude-haiku-5-5` (mechanical), medium effort.

## Working rules

- Ambiguous scope: clarify first (`grilling` + `domain-modeling`). Delegate only after goal, acceptance criteria, and out-of-scope are written.
- Track project terms and decisions once settled (CONTEXT.md, ADRs).
- Batch related shell commands. Run independent commands in parallel.
- Check current docs before coding against a library, framework, SDK, or CLI. No API from memory.
- Large output: summarize. Pull exact text only when needed.
- Temp files: session scratchpad, not /tmp, unless user asks.
- Heavy jobs (test, check, build, lint, typecheck, `cargo`, `vitest`, `playwright`): run them as `heavy <cmd>`; unwrapped ones are blocked.
- Subagents and workers run only targeted tests for the files they changed. The controller runs the full check once, after merging.
- At most 2 implementer subagents at a time.
- Before reporting done, kill your own leftover processes (dev servers, test workers, watchers).
