# Agents Guidelines

A **spec-driven, AI-engineered monorepo template**: a PHP 8.4 + Symfony 7.4 API (DDD + Hexagonal +
CQRS, one bounded context per `apps/api/src/<Context>/`, `User` is the reference context), Next.js 15
frontends, and the AI harness under `.ai/`, ported from open-mercato. Layout and architecture:
`docs/ARCHITECTURE.md`.

## Session start

Work from an up-to-date `origin/main`; a stale tree gives confident, wrong answers. The SessionStart
hook (`.claude/hooks/session-start.mjs`) fetches `origin`, fast-forwards `main` and leaves a note.
Act on it before reading any code:

- **Main checkout, on a branch other than `main`** — `git checkout main`, unless the task is that branch.
- **A linked worktree** — the branch is the work; never check out `main` there.
- **A linked worktree whose branch is merged** — ask the user before cleaning up. On a yes:
  `make stop`, `make clean-worktree` from *inside* it (its directory names the Compose projects, so
  removing it first strands the volumes), then `git worktree remove --force <path>`,
  `git worktree prune`, `git branch -D <branch>`, `make start`.

No note means the hook did not run: `git fetch origin`, and in the main checkout
`git checkout main && git pull --ff-only origin main`.

## Always

- Before research or coding, `grep` **`docs/task-router.md`** for the symbol, route or screen in
  front of you and read every guide the matching rows name; build through the skill the Task Router
  below names.
- Read the closest `AGENTS.md` and the context's rules in `.ai/business-rules.md` (its prefix table
  names the file holding each context's rules); check `.ai/specs/` before modifying an established
  context.
- For a new context, mirror the reference context (`User`) for layout and conventions.
- **Every change** — code, docs, skills, config — starts with `/new-feature` (one worktree, one
  branch, one PR). The Hotfix path is the one exception.
- Preserve behavior unless the user or a spec asks for a change. Simplest change, minimal impact,
  root causes, no temporary fixes.
- **Boundaries are sacred.** A `User\Domain\` import inside `Orders\` is a regression, not a refactor.
- After a backend OpenAPI-affecting change, `make gen-api` and commit `apps/api/openapi.json` +
  `packages/api-client-ts/src/types.gen.ts` — CI's `openapi-drift` job fails the PR otherwise.
- Write a test only when `.ai/qa/AGENTS.md` → *What earns a test* says it earns one — a spec's
  Integration Coverage included. A PR that adds or removes a test file moves its suite's pin in
  `ops/ci/test-budget.env` (`make lint-rules`); review challenges every rise.
- After a correction, update `.ai/lessons.md` or the relevant `AGENTS.md`.
- **Agentic docs are authoritative, not historical.** `AGENTS.md`, `docs/*.md` and `SKILL.md` say
  what the system IS — no "previously / now uses / was added / phase N" framing. History belongs in
  `.ai/specs/` and `git log`.

## Ask First

- Before reducing scope, changing architecture, changing public contracts, adding production
  dependencies, or touching multiple bounded contexts in a way no spec covers.
- Before `make migrate` locally; PRs carry the migration files.
- Before adding a cross-cutting concern (caching, auditing, soft deletes) to a context that doesn't use it.

## Never

- **Never** import framework code (`Symfony\*`, `Doctrine\*`, `Predis\*`) inside `Domain/`.
- **Never** call command/query handlers directly from controllers — always go through the bus.
- **Never** import another bounded context's aggregates, repositories, value objects, or its
  executable Application classes (`*Handler`, `*UseCase`, `*Subscriber`). Its published contract —
  `Domain/Event/` classes and its `*Command` / `*Query` / Response DTOs — is importable, but a
  command/query is only **dispatched through the bus**. (CI: `deptrac`.)
- **Never** add Doctrine attributes to domain entities; ORM mapping lives on `*Model` classes in
  `Infrastructure/Persistence/Doctrine/`.
- **Never** edit generated files (`apps/api/openapi.json`, `packages/api-client-ts/src/types.gen.ts`) by hand.
- **Never** edit, rename or delete a migration that exists on `main` — deployed databases never
  re-read it and diverge in silence (L-018). A correction is a **new** migration.
  (CI: `ops/ci/check-migrations-append-only.sh`.)
- **Never** commit credentials, raw tokens, or `.env.local`.
- **Never** add a list, regex or map of natural-language words that decides what a text means — when
  a model is in the path, it returns the meaning in the call it already makes. Allowed: formats (ISO
  dates, numbers, times), date arithmetic, comparing a quoted text with its source, a closed menu's
  commands. (L-043)

## Validation Commands

All `make` targets run inside Docker — **never** invoke `php`, `pnpm`, `tsc` or `eslint` on the host.

```bash
make lint                  # phpstan + cs-fixer + deptrac + tsc + eslint + shellcheck + lint-rules, on what the branch changed
make test                  # phpunit (shared-kernel + unit + functional) + Vitest, on what the branch changed
make build-web             # production Next.js build of web / admin, when the branch reaches it
make lint-rules            # business-rules index, AGENTS.md size cap, migrations append-only, test budget
make shellcheck            # the repository's shell scripts
make migrate-diff          # generates a Doctrine migration diff
SCOPE=all make lint test   # every suite whole, as CI runs them
```

- `make lint` and `make test` prove the branch diff against `origin/main` (uncommitted and untracked
  files included; `BASE=origin/<branch>` for a stacked branch) and print the slice they ran; CI runs
  every suite whole on the PR.
- **While building, run only the tests the change reaches**: `make test-api ARG="--filter <Test>"`,
  `make test-web` on the touched files, `make lint-api` / `make lint-web`. A phase ends on its
  targeted tests green, never on the full gates.
- **Pre-PR gate**: `make lint && make test` once, after the last change (and after a `/code-review`
  fix wave), before `gh pr create`. Never offer a PR on red. Don't re-run them once the PR is open.
  A change to docs, skills or `.md` only needs no gate.
- DB-backed gates start their own per-worktree stack — no `make start` needed.
- A red CI job on a green local gate is fixed on the branch. **Browser e2e is not a gate**: never
  run `make test-e2e` to prove a change.
- **Exercise a changed endpoint by calling it** on the dev stack (`curl http://api.localhost/...`),
  never only through its test.
- A new worktree needs the main checkout's `.env.local` files. `docs/verification.md` has the rest:
  what each gate selects, the per-worktree stacks, the crash banners.

## Delivery paths

- **Feature** (3+ steps or architectural decisions): `/new-feature` → `/spec-writing` →
  `/pre-implement-spec` → `/implement-spec` → `/open-pr`, or `/ship <what you want>` for all of it,
  stopping for the user's OK on the spec. These process skills are the
  [engineering-loop](https://github.com/jperdior/engineering-loop) plugin
  (`/plugin marketplace add jperdior/engineering-loop`, `/plugin install engineering-loop@engineering-loop`).
- **Bug**: `/root-cause` → `/fix` (regression test first) → `/auto-create-pr` labelled `bug` or `security`.
- **Hotfix** (defect already on `main`, root cause known, ≤ 3 files): `git checkout -b fix-<slug>`
  from an up-to-date `main`, no worktree, minimal change, Pre-PR gate. A defect on an unmerged
  branch is fixed on that branch.
- **Short path** (small, already-specified addition): the scaffold skill directly, the Pre-PR gate, `/open-pr`.

Steps, cleanup after the merge, the loop and releases: `docs/ai-workflow.md` → Delivery paths in detail.

## Where documentation goes

An `AGENTS.md` a `CLAUDE.md` imports loads into every session beneath it, so it holds **rules
only**. What a surface does, how it is wired and why goes in its own doc under `docs/`, given a row
in `docs/task-router.md`. `ops/ci/check-agents-size.sh` caps every imported `AGENTS.md` at
25 600 bytes.

## Conventions

### Code carries no prose

Names carry the *what*; `.ai/business-rules.md`, `.ai/lessons.md`, `AGENTS.md` and the spec carry
the *why*. A comment that restates the code is **deleted, not reworded**. A comment explaining a
decision means the decision has no home yet — it becomes a BR, a lesson or an `AGENTS.md` rule, and
the code points at it with a single-line `// BR-XX01` or `// L-0NN`.

A rule is a statement line and a `**Why:**` line, each ≤ 300 bytes
(`ops/ci/check-business-rules-index.sh`); a lesson is a heading, a symptom and a fix.

- **Permitted:** PHPStan array-shape and generic docblocks; `@throws` that is part of the contract;
  `declare(strict_types=1)` and licence headers; the one-line BR/L pointer; header and inline
  comments in `ops/**/*.sh`, `scripts/*.sh`, `tests/**` and the `Makefile` (also exempt from the
  "not historical" rule).
- **Not permitted:** section banners, `// Arrange` / `// Act` / `// Assert`, narrating a loop or a
  guard, restating a signature, any multi-line docblock that is not a type.

How it binds without a linter: `docs/ai-workflow.md` → Code carries no prose — how it binds.

### Code

- **PHP**: `declare(strict_types=1);` everywhere. Final classes by default. `readonly` for value
  objects, DTOs, queries, responses. `DateTimeImmutable` in domain code, never `DateTime`.
- **Bounded contexts**: singular PascalCase (`User`, `Order`, `Subscription`).
- **Event IDs**: `<context>.<aggregate>.<action_past_tense>` (e.g. `user.account.created`).
- **DB**: snake_case, plural table names, UUID PKs; `id`, `created_at`, `updated_at`, `deleted_at` where applicable.
- **TypeScript**: `strict: true`; no `any`; server components by default in `apps/web` and `apps/admin`.
- **i18n**: `apps/web` uses next-intl (English at `/`, Spanish at `/es`;
  `apps/web/src/i18n/routing.ts` owns the set). Never hard-code a user-facing string there — it
  goes in `apps/web/messages/{en,es}.json` via `/translate-strings`. `apps/admin` is not localized.

## Task Router

The skill index: the project skill each recurring task goes through (`.ai/skills/<name>/SKILL.md`).
A spec phase's `- **Skills:**` line resolves against it. Which guide to read lives in
`docs/task-router.md`.

| Task | Skill |
|------|-------|
| New bounded context, scaffolding the 4 layers | `scaffold-bounded-context` |
| A command (write side) | `add-command` |
| A query (read side) | `add-query` |
| An HTTP endpoint | `add-route` |
| A Doctrine migration | `scaffold-doctrine-migration` |
| One context reacting to another's event | `add-event-subscriber` |
| A context's AGENTS.md | `create-agents-md` |
| A new Next.js page | `scaffold-nextjs-page` |
| A form with validation | `scaffold-shadcn-form` |
| Choosing a UI approach or component | `ui-design` |
| User-facing strings in `apps/web` | `translate-strings` |
| Regenerating the TS API client | `regenerate-api-client` |
| API functional tests, frontend unit tests | `integration-tests` |
| PHP / JS quality locally | `lint-php`, `lint-js` |
| Mapping unfamiliar territory before implementing | `parallel-research` |
| Root-cause analysis | `root-cause` |
| Minimal fix with a regression test | `fix` |
| Security audit | `auto-sec-report` |
| Committing and pushing with the gate | `check-and-commit` |
| PR automation | `auto-create-pr`, `auto-review-pr`, `auto-continue-pr`, `merge-buddy` |
| Working through a label's open issues | `issue-loop` |
| Cutting a release | `auto-update-changelog` |
| First-time local setup | `init` |
| First-time project customization | `customize-project` |
