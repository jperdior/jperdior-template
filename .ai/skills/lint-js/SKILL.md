---
name: lint-js
description: Run all frontend quality checks locally — TypeScript typecheck and ESLint — across apps/web, apps/admin, and packages. Triggers on "run eslint", "js lint", "frontend quality", "typecheck", "check typescript", "ts errors", "lint frontend", "check frontend".
---

# Frontend Quality Checks

Run the JS/TS lint suite of the `js-lint` CI job over what the branch changed; CI runs it whole.

## CRITICAL: Always run inside Docker containers

**Never** invoke `pnpm`, `tsc`, or `eslint` directly on the host machine.
All JS tooling runs inside ephemeral `web` / `admin` containers via `make` targets.

## Worktree setup

`make lint-web` runs **standalone** — no postgres, no api, no shared stack. Each step is a
`docker compose run --rm --no-deps` invocation that mounts the worktree's code and reuses the
per-worktree cached `node_modules` volumes, so `pnpm install` is a fast no-op once populated. No manual stack management is needed — the command works from
anywhere inside the worktree without `make start` or `make up-test`.

## Scope

| Target | Tool | Runs on |
|--------|------|---------|
| `apps/web`, `apps/admin`, `packages/*` | TypeScript (`tsc --noEmit`) | each workspace whose files changed, or that imports a changed package |
| `apps/web`, `apps/admin` | ESLint | the changed files of each app |

A change to `pnpm-lock.yaml`, or to a workspace's `package.json`, `tsconfig*.json` or
`eslint.config.*`, runs that tool whole. `SCOPE=all make lint-web` runs everything, as CI does.

## Quick one-liner (from repo root or worktree root)

```bash
make lint-web
```

This runs typecheck + ESLint on what the branch changed, inside the correct containers, and prints
each step's scope before it runs.

## Step-by-step (if you need to isolate a failure)

There is no persistent, named `web`/`admin` container to `docker exec` into for a
standalone gate — each `make lint-web` step is a fresh ephemeral container.
`make lint-web` prints `lint-web: typecheck …` or `lint-web: eslint …` before each step; isolate a
failure by the last line it printed, not by exec-ing into a container that no longer persists.

## Error handling

- **TypeScript errors**: fix the types in the source file. Never use `@ts-ignore` or `as any` — find the correct type.
- **ESLint errors**: fix the source. If a rule fires on a legitimate pattern (e.g. `react/no-unescaped-entities`), escape the character properly (`&apos;`, `&quot;`) — don't disable rules.

## Pre-PR gate

Run `make lint-web` and confirm it passes before offering to create a PR.
