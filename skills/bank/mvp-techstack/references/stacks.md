# MVP Tech Stack — Reference Templates

Minimal, copy-ready starting templates for `mvp-techstack`. Always verify current major versions via `pnpm view <pkg> version` or Context7 before pinning.

---

## 1. Root Monorepo Files

### `mise.toml`
Pin only pre-installed major/standard versions + memory cap. Keep scripts in `package.json` (no duplicate `[tasks]` for TS-only repos).
```toml
[tools]
node = "22"
pnpm = "11"
bun = "1.3.14"

[env]
NODE_OPTIONS = "--max-old-space-size=1024"
```

### `pnpm-workspace.yaml`
```yaml
packages:
  - "apps/*"
  - "packages/*"
```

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
    "check": "pnpm lint && pnpm typecheck",
    "test": "NODE_OPTIONS=--max-old-space-size=1024 bun test",
    "build": "pnpm -r build"
  },
  "devDependencies": {
    "@biomejs/biome": "latest",
    "typescript": "latest"
  }
}
```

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
  "$schema": "https://biomejs.dev/schemas/2.0.0/schema.json",
  "vcs": { "enabled": true, "clientKind": "git", "useIgnoreFile": true },
  "formatter": { "enabled": true, "indentStyle": "space", "indentWidth": 2 },
  "linter": { "enabled": true, "rules": { "recommended": true } },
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
  - `nativewind`, `tailwindcss` (Tailwind styling shared mentally with `apps/web`)
  - `@tanstack/react-query`, `expo-secure-store` (auth token storage)
  - Consume `@<project>/shared` via workspace dependency (`"workspace:*"`) and configure `metro.config.js` to watch the monorepo root `packages/shared`.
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

## 7. `.github/workflows/ci.yml`

```yaml
name: CI
on:
  pull_request:
  push:
    branches: [main]

jobs:
  check-and-test:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: jdx/mise-action@v2
      - run: pnpm install --frozen-lockfile
      - run: pnpm check
      - run: pnpm test
```
