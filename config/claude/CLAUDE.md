## Orchestration

- Workflow: `subagent-driven-development`. Main session is the controller: plan, brief, dispatch, review, decide. No source edits for delegated work.
- Fallback when SO is unavailable: native subagents on `claude-sonnet-5-5` (judgment) and `claude-haiku-5-5` (mechanical), medium effort.

## Working rules

- Token saving: tokimi plugin (`tokimi@tokimi`, toggle `/tokimi`); repo facts via tokenimum (`tkm`).
- Ambiguous scope: clarify first (grill-with-docs). Delegate only after goal, acceptance criteria, and out-of-scope are written.
- Track project terms and decisions once settled (CONTEXT.md, ADRs).
- Batch related shell commands. Run independent commands in parallel.
- Check current docs before coding against a library, framework, SDK, or CLI. No API from memory.
- Large output: summarize. Pull exact text only when needed.
- Temp files: session scratchpad, not /tmp, unless user asks.

