---
name: mvp-techstack
description: Bootstrap a new MVP project with CI and lint gates, Lefthook, Conventional Commits, and one local/CI check task. Select and scaffold only the needed TypeScript web, API, Expo mobile, or Bun CLI modules with Cloudflare, pnpm, mise, Biome, and real unit or smoke tests.
---

# MVP Tech Stack Initializer

## Choose modules

| Need | Module | Default |
|---|---|---|
| API or AI orchestration | `apps/api` | Hono, Zod validator, Hono RPC, Cloudflare Workers |
| Web | `apps/web` | React, Vite, TanStack Router and Query, Tailwind CSS v4, shadcn/ui, Workers Static Assets |
| Mobile | `apps/mobile` | Expo, Expo Router, NativeWind v4, TanStack Query, expo-secure-store, EAS Build |
| CLI | `apps/cli` or flat repo | TypeScript, Bun, citty or commander, @clack/prompts, picocolors, Zod |
| Shared contracts | `packages/shared` | Runtime-agnostic Zod schemas, types, errors, and typed Hono RPC client |

Provision services only as needed. Default DB to D1 + Drizzle. Use Neon + Hyperdrive for pgvector, PostGIS, or high-concurrency Postgres. Use Better Auth (+ Expo plugin for mobile) or Clerk if requested, R2 for objects, KV for cache, Durable Objects for strict coordination, and Queues/Workflows for async work. Use Vite for the SPA, Astro only if static SEO pages are required. Keep Rust for explicit startup or CPU/memory requirements.

## Scaffold

- Create under `~/dev` or an isolated workspace outside bot homes. Confirm owner and visibility. Default to private under the confirmed account or organization.
- Use [stack recipes](references/stacks.md). Verify current library/tool docs before pinning versions. Read the version flags there before copying runtime or mobile settings.
- Use host-preinstalled mise tools. Confirm trusted paths, disable implicit host installs, and share the pnpm store at `/media/storage/cache/pnpm-store` when mounted. Cap Node heap at 1024 MB.
- Add only needed workspaces or use a flat CLI layout. Commit the lockfile, narrow `.gitignore`, `.env.example`, and concise `AGENTS.md` with stack boundaries and `pnpm check`.
- Use Biome, in-process tests, and one Jest/Vitest worker when needed. Automated unit tests run without Docker, background dev servers, browsers, or LSPs.

## Day-0 gate

1. Copy the files in [templates/](templates/) using the destinations in [Day-0 setup](references/stacks.md#7-day-0-setup). In each clone run `pnpm exec lefthook install`.
2. Pre-commit checks staged files with Biome. Commit-msg runs Conventional Commits lint. Pre-push runs the same `pnpm check` that CI uses for lint, typecheck, and unit tests.
3. Run the cheap docs/path job first, then install from the frozen lockfile and run the quality gate. Cache the toolchain and pnpm store. Use timeouts, cancel superseded runs, and avoid OS matrices for private PRs.
4. Use the private-PR-only Ubuntu workflow. Open a draft PR first when authorized, keep checks active on drafts, and require the stable `ci-ok` status before merge. Add any needed expensive jobs after `check` and include them in the required status.
5. Use `agent-mistake-ladder` for **repeat mistake → hard gate**. Log in `mistakes.tsv`, promote repeat mistakes to code/templates and then a lint/test/CI failure.
6. Use `no-slop` for **no more prose**. Keep an indexed spec/runbook with runnable verification where needed. Replace enforceable prose with a check.

## Verify

- Run `pnpm install --frozen-lockfile` and `pnpm check`. Exercise hooks and prove at least one behavior per enabled module.
- Shared schema round-trip. API health via `app.request()` and D1 migration when enabled. Web unit smoke plus build. Mobile typecheck and smoke. CLI `--help` or command smoke, plus compile when distributing a binary.
- Report module choices, local path, remote if created, and the actual checks and draft PR result when available. Keep local evidence distinct from GitHub evidence.
