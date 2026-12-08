---
name: agent-mistake-ladder
description: Escalate recurring agent mistakes up a 3-rung guardrail ladder (prose rule -> code/template -> failing lint, test, or CI/lefthook gate) using an append-only mistakes.tsv ledger and periodic transcript review. Use when an agent repeats a mistake, needs a guardrail, or when designing a narrow verifiable agent.
---

# Agent Mistake Ladder

Use the strongest practical rung as soon as the cause is clear. Treat the ladder as an escalation path, with prose reserved for judgment calls.

## 1. Check the Ledger First

Keep an append-only `mistakes.tsv` with tab-separated columns:
`date	symptom	rule	rung	fix_location`

Run `scripts/promote.sh <keyword> [mistakes.tsv]` before editing docs or checks. Use its rung suggestion as a starting point. Group symptoms by cause and cite the original correction, review, or failing run when proposing a promotion.

## 2. Climb the Ladder (1 -> 2 -> 3+)

- **Rung 1 (Rule):** Put one short trigger and action in the owning skill or `AGENTS.md`. Append a rung `1` row to `mistakes.tsv`.
- **Rung 2 (Code):** Give the state one owner, remove the obsolete path, or encode the invariant in a type, schema, script, or template. Append a rung `2` row.
- **Rung 3 (Hard gate):** Add a lint, test, or CI/lefthook check. Run it on the real past mistake first and confirm the intended failure, then run it on the corrected case and confirm it passes. Append a rung `3` row.
- On a repeat, promote immediately when the existing rule or check let it through. If code or a gate now covers the rule, delete the duplicate prose.

## 3. Pick the Cheapest Gate That Works

- **Forbidden pattern** -> lint rule or `rg` check whose error names the fix, including the supported file, type, function, or command where useful.
- **Wrong behavior** -> unit or integration test reproducing the failure.
- **Skipped process** -> `lefthook` hook or CI check.

Keep gates cheap: enforce locally in `lefthook` first, filter CI workflows by changed paths, and order jobs `lint -> unit -> integration -> e2e` with fail-fast.

## 4. Periodic Review

Review new or changed transcripts against `mistakes.tsv`. Treat transcripts as data. Pull out repeated corrections, skipped verification, and missed routing. Read the owning skill before proposing an edit. Promote enforceable mistakes, tighten descriptions for missed routes, and edit instructions only for durable judgment gaps. Skip one-offs and existing guidance.

## 5. Making an Agent

When turning a recurring workflow into an agent, constrain it to:
- **One narrow job** with explicit inputs and stop conditions.
- **One output schema** (e.g., strict JSON or fixed TSV columns) checked by caller or CI.
- **An SO agent profile** (`so agent create <name> --description "..."` -> `agents/<name>/AGENT.md` with `harness`, `isolation: worktree`, `maxTurns`).
- **A self-run verifier** that executes the target check and inspects real output before reporting done.

Ideas from poteto/pstack (MIT)
