---
name: no-slop
description: Eliminate documentation slop and CI waste by converting prose rules, notes, and runbooks into typed code, lint rules, tests, and lean CI gates while keeping only specs, reliability docs, and simple-strategy skills. Use when cleaning up docs, trimming AGENTS.md/READMEs, or cutting CI/CD and test resource cost.
---

# No-Slop

## Principles

- **Docs are ONLY spec or reliability** (PRDs, ADRs, API/data contracts, glossary, technical design, incident/deploy runbooks). Everything else is candidate waste.
- **Skills and instructions state only simple strategy** — no multi-page manuals or duplicated checklists.
- **Code over prose**: anything expressible as code becomes code; anything enforceable moves into lint, tests (unit -> integration -> e2e), or CI.

## 1. Inventory Unstructured Docs

Run the bundled `scripts/inventory-docs.sh <repo>` or inspect directly:

```bash
find . \( -name node_modules -o -name .git -o -name target -o -name dist \) -prune \
  -o -type f \( -name '*.md' -o -name '*.txt' \) -print0 | xargs -0 wc -l | sort -nr
rg -n -g '*.md' '(TODO|FIXME|\bMUST\b|\bNEVER\b|\bALWAYS\b|\bDO NOT\b|runbook|checklist)' .
```

Example (`autoresearch-loop`): separate living specs/contracts (`CONTEXT.md`, `docs/specs/`, `docs/adr/`, `docs/architecture.md`, `docs/data-model.md`, `docs/operations/barcode-integrity.md`) from prose/snapshot candidates (`docs/plans/roadmap-2026-11.md`, `docs/design/audit-2026-11-07.md`, `ml/reports/`, `packages/eval/results/`, and rule sections in `AGENTS.md`/`README.md`).

## 2. Classify Every Claim

Map each statement in inventoried docs to the lowest-cost enforceable layer:

1. **Code** (types, constants, schemas, CLI scripts): static rules, configs, env defaults, generated clients.
2. **Lint / static check**: banned patterns or syntax rules (e.g., `scripts/ci/lint-maestro.sh` bans `hideKeyboard`). Write diagnostics that name the supported replacement or exact remediation.
3. **Tests** (unit -> integration -> e2e): behavioral invariants, performance/size budgets, migration checks.
4. **CI gate**: cross-package contract drift, schema validation (`redocly lint` / OpenAPI), security/budget checks.
5. **Keep as spec/reliability doc**: architecture/ADRs, telemetry contracts, PRD/glossary, active ops runbooks.
6. **Delete**: completed plans, stale audits, TODO lists, duplicated setup steps already in scripts.

## 3. Convert and Delete Prose

1. Implement the replacement code, lint rule, test, or CI check.
2. Run the replacement on a real past violation and confirm it fails for the intended reason. Rerun on the corrected case and confirm it passes.
3. Delete the superseded prose. If operators still need the command, keep a one-line pointer. Keep operational and security guardrails until their replacement is verified.
4. Move remaining task-specific judgment into the owning skill or path-scoped instructions. In retained prose, name the actor, condition, and action. Delete sentences that add no decision or observable fact.

## 4. Minimize CI/CD, Test, and Script Cost

Treat CI as the final gate, not a scratchpad:

- **Local pre-push gate**: enforce fast checks in `lefthook.yml` (`pre-commit`: formatters; `commit-msg`: `commitlint`; `pre-push`: `pnpm lint && pnpm lint:api && pnpm typecheck && pnpm test`) so broken commits never consume CI minutes.
- **Workflow hygiene**: require `concurrency: { group: ..., cancel-in-progress: true }`, `timeout-minutes` on every job, and path filters (`dorny/paths-filter`, as in `.github/workflows/ci.yml`).
- **Cheap-first ordering & fail-fast**: run `lint -> unit -> integration -> e2e` via dependencies (`needs:`); set `fail-fast: true` on matrices and gate heavy jobs behind labels or `main` pushes (like `android-e2e.yml`).
- **Affected-only & caching**: use `turbo run <task> --affected` (or `nx affected`) on the `turbo.json` task DAG, plus `actions/cache` for dependencies, Rust `target` / `nextest` archives, and browser/model weights.
- **Runner discipline**: never run `macos-*` or `windows-*` jobs on private PR triggers (`AGENTS.md`); use `ubuntu-latest` and keep test setup cheap (cached fixtures/keys, not per-test regeneration).

Ideas from poteto/pstack (MIT)
