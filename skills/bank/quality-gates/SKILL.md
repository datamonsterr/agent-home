---
name: quality-gates
description: Add, run, or read the agent-home mutation (StrykerJS) and screens (Playwright screen-size sweep) quality gates. Use when a worker spec asks for a mutation score on changed money/scoring/auth code, a screens sweep for a UI change, or when one of these CI gates fails.
---

# Quality Gates

Two reusable GitHub Actions workflows in `datamonsterr/agent-home`, pinned by tag:

- `mutation.yml`: StrykerJS on changed files in PRs (incremental), plus fresh runs of the caller's `mutate` globs outside PRs or with `full-run: true`. Fails when the **critical** score is under the threshold (default 80) or a selected critical file is missing from the report.
- `screens.yml`: Playwright sweep of every route x viewport (default 360x800, 768x1024, 1280x800, 1920x1080). Fails on horizontal overflow, clipped text, tap targets under 24x24 CSS px, console errors, failed requests (incl. HTTP >= 400), blurry images, unexpected redirects, and cell errors.

## The rule

A test, property, or check counts only once it has caught a planted bug. Before you trust a new test, break the code it guards (flip a comparison, drop a rounding step) and watch it fail. Surviving mutants are exactly the bugs your tests would not catch.

## Adopt in a repo (3 steps)

1. Mutation: add devDeps `@stryker-mutator/core` + the runner (`@stryker-mutator/vitest-runner` or `jest-runner`) and a `stryker.config.json` with `testRunner` set. Screens: add `.quality/routes.json` (array of paths or `{path, name, waitFor, ignore, allowRedirect}` objects; for signed-in pages use the object form `{storageState, initScript, routes}` with paths relative to the routes file to seed a mock session).
2. Add `.github/workflows/quality.yml` calling the workflows. Pin the same existing tag in `uses:` and `gates-ref`. The `v1` defaults resolve once the first `v1` release tag exists. This example uses the published release candidate. To use newer options, pin a revision that includes them.
   ```yaml
   on: { pull_request: {}, schedule: [{ cron: "0 3 * * 1" }] }
   permissions: { contents: read, pull-requests: write }
   jobs:
     mutation:
       uses: datamonsterr/agent-home/.github/workflows/mutation.yml@v1.0.0-rc.3
       with: { gates-ref: v1.0.0-rc.3, working-directory: ., critical: "src/billing/**" }
     screens:
       uses: datamonsterr/agent-home/.github/workflows/screens.yml@v1.0.0-rc.3
       with: { gates-ref: v1.0.0-rc.3, base-url: "http://localhost:4173", install-command: "npm ci && npm run build", start-command: "npm run preview" }
   ```
3. Open a PR, read both reports, fix or ignore (with a reason) each finding, then make the jobs required checks.

Set the `timeout-minutes` input to override the job limit (60 minutes for mutation, 30 for screens). Give repeated calls distinct `artifact-name` values.

Run locally: `node <agent-home>/quality/screens/sweep.mjs --base-url URL --routes .quality/routes.json` and `npx stryker run` then `node <agent-home>/quality/mutation/gate.mjs check --report reports/mutation/mutation.json --critical "src/billing/**"`.

## Reading failures

- **Mutation**: open the `mutation-report` artifact (HTML). Each Survived mutant is a code change no test noticed: add an assertion that fails for it. NoCoverage = no test runs that line at all. Do not lower the threshold or remove files from `critical` to go green.
- **Screens**: open `screens` artifact `index.html` (contact sheet, failing cells in red). Use `overflow` and `text-clip` to locate layout bugs, `tap-target` to locate small hit areas, `console` and `network` to locate runtime errors, and `blurry-image` to locate undersized assets. `error` records a cell's navigation, wait, scan, or screenshot failure. `redirect` records a pathname change. Set `"allowRedirect": true` on routes where redirects are expected.
- Ignore only real false positives, per route, in `routes.json` `ignore` (`"tap-target:.legal a"`), and say why in the PR.
