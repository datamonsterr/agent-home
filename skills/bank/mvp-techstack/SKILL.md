---
name: mvp-techstack
description: Select a lean TypeScript + Cloudflare + pnpm/Bun + mise MVP stack (Web, API, Mobile/Expo, CLI) from product requirements and initialize a clean, multi-agent-safe repository with CI, Biome, Drizzle, Hono, mise.toml, and passing smoke tests. Use when starting a new MVP project, scaffolding a repo from requirements, or standardizing a new web/mobile/CLI stack.
---

# MVP Tech Stack Initializer

Turn a product requirement into an initialized, verified TypeScript repository optimized for:
1. **Low token burn** — single language (TypeScript), large LLM-native ecosystem, minimal boilerplate, shared Zod contracts + Hono RPC.
2. **Fast iteration** — `bun test`, Biome (<100ms), Vite, Miniflare in-memory D1, single-command Cloudflare deploy.
3. **30-subagent host safety** — hardlinked `pnpm` store, ~700 MB RAM budget per agent, no Docker-per-worktree, no ESLint, no background LSPs/dev servers in unit tests.

> **Do not** scaffold project code inside a bot's home folder (`~/.orca/bots/*`). Create repos in `~/dev/<project-name>` (or in a dedicated worker workspace).

---

## Step 1: Triage Requirements into Modules

Read the requirement and enable **only** the modules actually needed. Do not add unused apps or services.

| Requirement | Module | Stack |
|---|---|---|
| API / Backend / AI orchestration | `apps/api` | **Hono** + **Zod** (`@hono/zod-validator`) on **Cloudflare Workers**. Exports `AppType` for Hono RPC (`hc`). |
| Web App / Dashboard / SaaS | `apps/web` | **React + Vite + TanStack Router + TanStack Query + Tailwind CSS v4 + shadcn/ui**, served via **Cloudflare Workers Static Assets** from `apps/api` (single deploy, zero CORS). |
| Mobile App (iOS / Android) | `apps/mobile` | **Expo** + **Expo Router** + **NativeWind v4** + **TanStack Query** + `expo-secure-store` + **EAS Build**. Consumes `packages/shared` + Hono RPC client. |
| CLI Tool / Local Utility | `apps/cli` *(or standalone repo if CLI-only)* | **TypeScript + Bun** (`bun build --compile` for single binary, or npm bin) + **`citty`** (or `commander`) + **`@clack/prompts`** + **`picocolors`** + **Zod**. |
| Shared Contracts | `packages/shared` | **Zod** schemas, domain types, error codes, and typed Hono RPC client factory. Pure TS, zero Node-only APIs. |

### Cloudflare Data & Infra Defaults

Pick only what the requirement asks for:
- **Database (default)**: **Cloudflare D1 (SQLite) + Drizzle ORM** — zero Docker, in-process Miniflare/SQLite tests.
  - *Escalate to **Neon Postgres + Hyperdrive*** only if the requirement explicitly needs `pgvector`, PostGIS, or high-concurrency multi-writer Postgres features.
- **Auth**: **Better Auth** (Hono + Drizzle + D1/Postgres; add `@better-auth/expo` when `apps/mobile` is enabled) or **Clerk** if zero-setup SaaS is requested.
- **File / Media Storage**: **Cloudflare R2** (S3-compatible, zero egress).
- **Cache / Rate Limits / Sessions**: **Cloudflare KV**.
- **Realtime / Stateful Rooms / Strict Locks**: **Cloudflare Durable Objects**.
- **Async Jobs / AI Pipelines**: **Cloudflare Queues** + **Cloudflare Workflows**.

### Explicitly Avoid (Token & Resource Traps)
- **No Next.js on Cloudflare** (heavy RAM, edge polyfill bugs). Use Vite + React SPA (+ Astro only if static SEO landing pages are required).
- **No Prisma** on Workers (heavy client, adapter friction). Use Drizzle.
- **No ESLint + Prettier**. Use **Biome**.
- **No Docker-per-worktree** for unit/API tests. Use in-memory SQLite/Miniflare and `app.request()`.
- **No `npm` or `yarn`**. Always **`pnpm`**.
- **No Rust for MVP web/SaaS/mobile/CLI** unless single-binary startup or raw CPU/memory is the core product requirement (port hot paths to Rust/WASM only after PMF).

---

## Step 2: Pre-Flight Host & Multi-Agent Checks

Before creating files:
1. Confirm toolchain: `mise`, `node`, `pnpm`, `bun`, `wrangler`, `gh` (and `eas` if mobile).
2. Check host `mise` guardrails (prevents `mise trust` errors and 30-agent download stampedes):
   - `~/.config/mise/config.toml` has `trusted_config_paths` covering `~/dev`, `~/orca`, `~/.orca`, plus `auto_install = false` and `not_found_auto_install = false`.
   - Pin only versions already pre-installed in `mise` (e.g. `node = "22"`, `pnpm = "11"`, `bun = "1.3.14"`) so spawned worktrees never trigger runtime downloads.
3. Check disk & `pnpm` store:
   ```bash
   pnpm config get store-dir
   ```
   Ensure `store-dir` points to `/media/storage/cache/pnpm-store` when `/media/storage` exists so 30 worktrees share one hardlinked store off the NVMe root.
4. Confirm repo visibility & GitHub owner (default: private under `datamonsterr` unless the owner specifies otherwise; never switch global `gh` account).

---

## Step 3: Initialize the Repository

Read `references/stacks.md` in this skill folder for the exact config templates (`mise.toml`, `package.json`, `pnpm-workspace.yaml`, `tsconfig.base.json`, `biome.json`, `wrangler.jsonc`, Drizzle, Expo, CLI, and CI).

### 3.1 Create Layout
- **Multi-app (Web/API/Mobile/CLI)**:
  ```text
  <project>/
  ├── mise.toml                 # pinned node/pnpm/bun + NODE_OPTIONS (no duplicate TS tasks)
  ├── package.json              # root scripts: check, lint, typecheck, test, build
  ├── pnpm-workspace.yaml       # packages: ["apps/*", "packages/*"]
  ├── tsconfig.base.json        # strict TS, bundler moduleResolution, noUncheckedIndexedAccess
  ├── biome.json                # lint + format (single fast binary)
  ├── AGENTS.md                 # stack rules, verify commands, 30-agent resource guardrails
  ├── .env.example
  ├── .gitignore
  ├── .github/workflows/ci.yml
  ├── packages/shared/          # Zod schemas + shared types + API client helper
  ├── apps/api/                 # Hono + Drizzle + wrangler.jsonc (if backend)
  ├── apps/web/                 # React + Vite + Tailwind + shadcn/ui (if web)
  ├── apps/mobile/              # Expo + Expo Router + NativeWind + eas.json (if mobile)
  └── apps/cli/                 # Bun + citty + @clack/prompts (if CLI)
  ```
- **CLI-only**: skip `pnpm-workspace.yaml` and `apps/`; use a flat single-package repo (`mise.toml`, `src/cli.ts`, `src/commands/`, `tests/`, `package.json`, `biome.json`, `tsconfig.json`).

### 3.2 Mandatory Multi-Agent Guardrails in `mise.toml`, Root `package.json` & `AGENTS.md`
Every initialized repo **must** bake in these defaults:
- `mise.toml` pins `[tools]` (`node`, `pnpm`, `bun`) matching the host's pre-installed versions and sets `[env] NODE_OPTIONS = "--max-old-space-size=1024"`. Do **not** mirror `package.json` scripts into `mise` `[tasks]` for TS-only repos (only use `mise` tasks when a repo is polyglot).
- `pnpm check` runs `biome check .` + `pnpm -r typecheck` (fast, <5s, zero LSPs).
- `pnpm test` runs `bun test` (in-memory Hono `app.request()`, in-memory SQLite/D1, **no** dev servers, **no** Docker, **no** Playwright).
- Any Vitest/Jest usage (e.g. React Native / Expo tests) caps concurrency: `--maxWorkers=1` (or `--runInBand`).
- `AGENTS.md` documents:
  - Exact stack & boundaries (where schemas, routes, UI, mobile screens, CLI commands live).
  - Exact verify commands (`pnpm check && pnpm test`).
  - Rule: never start background `wrangler dev`, `vite`, or `expo start` inside automated tests; set `NODE_OPTIONS=--max-old-space-size=1024`.

### 3.3 Check Docs Before Writing Library Configs
Before pinning versions or writing framework configs (Hono, Drizzle, Better Auth, Tailwind v4, Expo Router, NativeWind, Wrangler), check current package versions or Context7 docs so no stale APIs are scaffolded.

### 3.4 Git & Optional GitHub Remote
1. `git init -b main`
2. Add `.gitignore` (node_modules, dist, .wrangler, .expo, .env, *.db-wal, etc.).
3. Run `pnpm install` so `pnpm-lock.yaml` is committed.
4. Create initial commit on `main` (or feature branch if adding to an existing repo).
5. If requested, create remote with `gh repo create datamonsterr/<name> --private --source=. --remote=origin --push`.

---

## Step 4: Verify Before Reporting

Never report a repo as initialized until all of these pass cleanly:
1. `pnpm install --frozen-lockfile` succeeds.
2. `pnpm check` (Biome + `tsc --noEmit` across all workspaces) exits `0`.
3. `pnpm test` exits `0` with at least **one real passing test per enabled module**:
   - `packages/shared`: Zod schema round-trip test.
   - `apps/api`: Hono `app.request('/api/health')` returns `200` JSON (and Drizzle/SQLite migration smoke test if D1 enabled).
   - `apps/web`: `pnpm --filter web build` succeeds.
   - `apps/mobile`: TypeScript typecheck + smoke test passes.
   - `apps/cli`: `--help` / smoke command test passes (and `bun build --compile` if binary distribution is enabled).
4. Summarize the chosen stack, repo path/remote URL, enabled modules, and verification output.
