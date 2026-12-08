# MVP Tech Stack — Reference Templates

Minimal starting recipes for `mvp-techstack`. Check official release notes and package docs before pinning. Keep the `mise.toml` pnpm pin and `packageManager` in sync.

## 0. Version and compatibility flags

- **Bun 1.3.14** is an old host pin. The example uses the verified 1.4.5 security release. Pre-provision a current patched Bun before workers start. [Bun release notes](https://bun.com/blog/bun-v1.4.5)
- **Node 22 and pnpm 11.5.0** are older host baselines. Node 22 remains supported in Maintenance LTS, while pnpm 12 is the current major. Check project engines and agree on upgrades before changing the pins. [Node.js releases](https://nodejs.org/en/about/previous-releases) · [pnpm installation](https://pnpm.io/installation)
- **NativeWind v4** remains the stable mobile choice and uses Tailwind CSS 3. Keep Tailwind CSS 4 in the web app. NativeWind v5 with Tailwind 4 is prerelease. [NativeWind v5 status](https://www.nativewind.dev/v5)
- **Manual Expo Metro workspace watching** is legacy for SDK 52+ with `expo/metro-config`. Add overrides only for a reproduced project need. [Expo monorepos](https://docs.expo.dev/guides/monorepos/)
- **Next.js and Prisma on Workers** now have official deployment paths. Keep Vite and Drizzle as defaults for this scaffold. [Cloudflare Next.js](https://developers.cloudflare.com/workers/framework-guides/web-apps/nextjs/) · [Prisma on Cloudflare Workers](https://docs.prisma.io/docs/orm/prisma-client/deployment/edge/deploy-to-cloudflare)
- **KV-backed sessions and rate limits** require tolerance for eventual consistency. Use Durable Objects for strict coordination and state. [How Workers KV works](https://developers.cloudflare.com/kv/concepts/how-kv-works/)

---

## 1. Root Monorepo Files

### `mise.toml`
Provision the selected pins before creating worktrees. Keep scripts in `package.json` for TS-only repos and use mise tasks only for polyglot orchestration.
```toml
[tools]
node = "22"
pnpm = "11.5.0"
bun = "1.4.5"

[env]
NODE_OPTIONS = "--max-old-space-size=1024"
```

### `pnpm-workspace.yaml`
```yaml
packages:
  - "apps/*"
  - "packages/*"
allowBuilds:
  lefthook: false
```

For a flat CLI repo keep `allowBuilds` and omit `packages`. Hooks are installed explicitly, so Lefthook's package install script can stay disabled. Review any other dependency build scripts before adding them to `allowBuilds`.

### Root `package.json`
```json
{
  "name": "<project>",
  "private": true,
  "type": "module",
  "packageManager": "pnpm@11.5.0",
  "scripts": {
    "lint": "biome check .",
    "format": "biome format --write .",
    "typecheck": "pnpm -r typecheck",
    "check": "node scripts/ci/check-docs.mjs && pnpm lint && pnpm typecheck && pnpm test",
    "test": "bun test",
    "build": "pnpm -r build"
  },
  "devDependencies": {
    "@biomejs/biome": "latest",
    "@commitlint/cli": "latest",
    "@commitlint/config-conventional": "latest",
    "lefthook": "latest",
    "typescript": "latest"
  }
}
```

For a flat CLI repo use `tsc --noEmit` for `typecheck` and the CLI build script below. In workspaces, each enabled package needs its own `typecheck` script. If mobile component tests use Jest, keep them outside Bun's test discovery and include the single-worker Jest command in the root `test` script. Commit the resolved lockfile. Format the scaffold once with `pnpm format`.

### `tsconfig.base.json`
```json
{
  "compilerOptions": {
    "target": "ES2022",
    "module": "ESNext",
    "moduleResolution": "Bundler",
    "lib": ["ES2022"],
    "strict": true,
    "noUncheckedIndexedAccess": true,
    "noEmit": true,
    "skipLibCheck": true,
    "isolatedModules": true,
    "verbatimModuleSyntax": true,
    "resolveJsonModule": true
  }
}
```

### `biome.json`
```json
{
  "$schema": "./node_modules/@biomejs/biome/configuration_schema.json",
  "vcs": { "enabled": true, "clientKind": "git", "useIgnoreFile": true },
  "formatter": { "enabled": true, "indentStyle": "space", "indentWidth": 2 },
  "linter": { "enabled": true },
  "files": { "ignoreUnknown": true }
}
```

---

## 2. `packages/shared` (Zod Contracts + Typed API Client)

- Dependencies: `zod`, `hono` (types/client only, `hono/client`).
- Structure:
  - `src/schemas/*.ts` — Zod input/output schemas shared across API, Web, Mobile, and CLI.
  - `src/index.ts` — barrel export.
- Rule: keep `packages/shared` 100% runtime-agnostic (works in Cloudflare Workers, Browser, React Native/Hermes, and Bun).

---

## 3. `apps/api` (Hono + Cloudflare Workers + Drizzle D1)

### Key Packages
- Runtime: `hono`, `@hono/zod-validator`, `zod`, `drizzle-orm` (and `better-auth` if auth enabled).
- Dev: `wrangler`, `@cloudflare/workers-types`, `drizzle-kit`.

### `wrangler.jsonc`
```jsonc
{
  "$schema": "node_modules/wrangler/config-schema.json",
  "name": "<project>-api",
  "main": "src/index.ts",
  "compatibility_date": "2026-01-01",
  "compatibility_flags": ["nodejs_compat"],
  // Serve apps/web build directly from the same Worker when web is enabled:
  "assets": {
    "directory": "../web/dist",
    "not_found_handling": "single-page-application",
    "run_worker_first": ["/api/*"]
  }
  // Add d1_databases / r2_buckets / kv_namespaces / queues only when required.
}
```

### In-Memory Smoke Test Pattern (`apps/api/tests/health.test.ts`)
```ts
import { describe, expect, it } from "bun:test";
import { app } from "../src/app";

describe("GET /api/health", () => {
  it("returns ok", async () => {
    const res = await app.request("/api/health");
    expect(res.status).toBe(200);
    expect(await res.json()).toEqual({ ok: true });
  });
});
```

---

## 4. `apps/web` (React + Vite + TanStack + Tailwind v4 + shadcn/ui)

- Bootstrap:
  - `vite`, `@vitejs/plugin-react`, `react`, `react-dom`
  - `@tanstack/react-router`, `@tanstack/react-query`
  - `tailwindcss`, `@tailwindcss/vite`
  - Add `shadcn/ui` components on demand (`pnpm dlx shadcn@latest add button ...`).
- API calls: use Hono RPC client `hc<AppType>('/')` (same origin via Workers Static Assets; Vite `server.proxy['/api']` -> `http://127.0.0.1:8787` for local dev).

---

## 5. `apps/mobile` (Expo + Expo Router + NativeWind + EAS)

- Bootstrap with Expo minimal TypeScript template (avoid bloated boilerplate):
  ```bash
  pnpm dlx create-expo-app@latest apps/mobile --template blank-typescript --no-install
  ```
- Core packages:
  - `expo-router`, `react-native-safe-area-context`, `react-native-screens`, `expo-linking`, `expo-constants`, `expo-status-bar`
  - NativeWind v4 with Tailwind CSS 3 in `apps/mobile`, independent of Tailwind CSS 4 in `apps/web`.
  - `@tanstack/react-query`, `expo-secure-store` (auth token storage)
  - Consume `@<project>/shared` via workspace dependency (`"workspace:*"`) and use Expo's default Metro monorepo configuration on SDK 52+.
- Build & preview:
  - Add `eas.json` with `development`, `preview` (internal APK / ad-hoc), and `production` profiles.
- Testing guardrail:
  - Keep unit/logic tests in `bun test` (pure TS hooks/services).
  - If using `jest-expo` for component tests, always pass `--runInBand` (or `--maxWorkers=1`) so parallel agents don't exhaust RAM/CPU.

---

## 6. `apps/cli` (TypeScript + Bun CLI)

- Core packages:
  - `citty` (lightweight typed subcommand router) or `commander`
  - `@clack/prompts` (clean interactive prompts when TTY; always support `--json` / non-interactive flags for agent/CI use!)
  - `picocolors` (tiny ANSI coloring)
  - `zod` (config & env validation)
- `package.json` essentials:
  ```json
  {
    "name": "@<project>/cli",
    "type": "module",
    "bin": { "<cmd>": "./dist/cli.js" },
    "scripts": {
      "dev": "bun run src/cli.ts",
      "typecheck": "tsc --noEmit",
      "build": "bun build src/cli.ts --outdir dist --target bun",
      "build:bin": "bun build src/cli.ts --compile --outfile dist/<cmd>",
      "test": "bun test"
    }
  }
  ```
- Design rules for CLIs:
  - Always support `--json` output and clean exit codes (`0` ok, `1` error, `2` usage) so both humans and coding agents can drive it.
  - Keep pure command logic separated from TTY I/O so `bun test` tests commands without spawning shells.

---

## 7. Day-0 setup

| Template | Destination |
|---|---|
| `lefthook.yml` | `lefthook.yml` |
| `commitlint.config.mjs` | `commitlint.config.mjs` |
| `commitlint.sh` | `.lefthook/commit-msg/commitlint.sh` |
| `ci.yml` | `.github/workflows/ci.yml` |
| `check-docs.mjs` | `scripts/ci/check-docs.mjs` |
| `mistakes.tsv` | `mistakes.tsv` |

Initialize `main`, add `README.md`, and run `chmod +x .lefthook/commit-msg/commitlint.sh` before staging. Install dependencies and run `pnpm exec lefthook install`. Ensure Git hooks can find the mise toolchain on `PATH`. For a new authorized remote, seed `main` with a minimal README commit, put the scaffold on a change branch, push it, and open a draft with `gh pr create --draft`. Mark ready after `ci-ok` and review. Enable `ci-ok` as a required check on the protected branch when available. The workflow intentionally targets PRs in private repos.

`pnpm check` is the pre-push and CI entry point. The workflow checks docs before restoring tools and dependencies. README and `docs/**/*.md` changes keep `ci-ok` active but skip the code job when those files are documentation only. Narrow the exclusions if code/builds consume those files. For projects that need build, integration, or E2E jobs, make them depend on `check` and include their results in `ci-ok`.

The docs gate permits standard root docs and specs/runbooks under `docs/specs/` or `docs/runbooks/`. Use inline relative Markdown links from `README.md` or a reachable doc. Each spec/runbook needs `## Verification` with a fenced shell command or a repository link to a test or CI script. CI fails on stray Markdown/MDX, broken local links, missing verification, and orphaned specs/runbooks.

The CI baseline uses a required status, explicit dependencies, and caching. The checker and verification conventions draw from [Cursor plugins and pstack](https://github.com/cursor/plugins), [noodle](https://github.com/poteto/noodle), [brainmaxxing](https://github.com/poteto/brainmaxxing), and [verification-skill-example](https://github.com/poteto/verification-skill-example). Action pins checked against [checkout](https://github.com/actions/checkout/releases), [paths-filter](https://github.com/dorny/paths-filter), [mise-action](https://github.com/jdx/mise-action), and [cache](https://github.com/actions/cache).
