# Task Router — topic index

Where to read before research or coding. The area index below maps a kind of task to its guide; the
topic table after it has one row per feature surface, naming every guide, section and rule that
surface touches. Search it for the symbol, route or screen in front of you
(`grep -n '<term>' docs/task-router.md`); a task often matches several rows, and every matching
guide is read before starting.

A new topic row goes in the topic table, under its area. The root `AGENTS.md` Task Router is the
skill index: a new skill gets its row there.

## Area index

| Task | Guide |
|------|-------|
| **Bounded contexts** | |
| Work inside one context | `apps/api/src/<Context>/AGENTS.md` + the context's rules in `.ai/business-rules.md` (its prefix table names the file holding each prefix) |
| Which context owns what | `User` (accounts, auth, roles, password recovery) · `Shared` (the buses, the exception listener, cross-context infrastructure) |
| Creating a new bounded context | `apps/api/AGENTS.md` → Adding a New Context — Checklist + `docs/adding-a-bounded-context.md` |
| One context reacting to another's event | `docs/domain-events.md` + `apps/api/AGENTS.md` → Events & Subscribers |
| Auth: JWT, refresh tokens, `security.yaml`, ROLE_* checks | `apps/api/src/User/AGENTS.md` + `docs/auth.md` |
| **Persistence** | |
| Schema, naming, `*Model` pattern, repositories, migrations | `docs/persistence.md` |
| **Frontend** | |
| Anything in `apps/web` / `apps/admin` | `apps/web/AGENTS.md` / `apps/admin/AGENTS.md` |
| Choosing a UI approach or component | `.ai/ds-rules.md` |
| Form with validation, shared component in `ui-react` | `packages/ui-react/AGENTS.md` |
| Calling the API from the frontend | `packages/api-client-ts/AGENTS.md` |
| The Next.js session module, sign-in, sign-out | `packages/auth-server-ts/AGENTS.md` + `docs/auth.md` |
| **Workflow** | |
| Delivery paths: feature, bug, hotfix, short path, release | `docs/ai-workflow.md` → Delivery paths in detail |
| Writing a spec, a second spec for a deployment seam | `.ai/specs/AGENTS.md` (→ The Delivery ledger) + `references/delivery-units.md` in the engineering-loop plugin's `spec-writing` skill |
| Driving a spec unattended, or changing the loop | `docs/ai-workflow.md` → The engineering-loop plugin |
| **Testing** | |
| API functional / integration tests (PHPUnit), frontend unit tests (Vitest), what earns a test | `.ai/qa/AGENTS.md` |
| What each local gate selects, per-worktree stacks, crash banners | `docs/verification.md` |
| **Ops** | |
| Docker, Compose, Kubernetes, environment variables | `ops/AGENTS.md` + `docs/ops.md` |
| CI | `.github/workflows/ci.yml` (lint + test + build on every push), `release.yml`, `pages.yml`, `skills-tiers-lint.yml` (`docs/ops.md` → CI) |
| The `lint-rules` gates: business-rules index, AGENTS.md size cap, migrations append-only, test budget | `ops/AGENTS.md` + the script under `ops/ci/` |

## Topics

| Task | Guide |
|------|-------|
| **Bounded context development** | |
| Creating a new bounded context, scaffolding the 4 layers | `apps/api/AGENTS.md` → Adding a New Context — Checklist + `.ai/skills/scaffold-bounded-context/SKILL.md` |
| Adding a Command (write side) | `apps/api/AGENTS.md` → CQRS Wiring + `.ai/skills/add-command/SKILL.md` |
| Adding a Query (read side) | `apps/api/AGENTS.md` → CQRS Wiring + `.ai/skills/add-query/SKILL.md` |
| Adding an HTTP endpoint | `apps/api/AGENTS.md` → Structure + `.ai/skills/add-route/SKILL.md` |
| Dispatching another context's command or query | `apps/api/AGENTS.md` → Cross-Context Communication + `docs/adding-a-bounded-context.md` → Cross-context communication |
| Adding a Doctrine migration, a CHECK constraint | `docs/persistence.md` + `.ai/skills/scaffold-doctrine-migration/SKILL.md` + `.ai/lessons.md` L-014/L-018/L-024 |
| Adding a domain event subscriber / cross-context communication | `docs/domain-events.md` + `apps/api/AGENTS.md` → Events & Subscribers + `.ai/skills/add-event-subscriber/SKILL.md` |
| A context-specific HTTP status for a domain exception | `apps/api/AGENTS.md` → Never (the `ExceptionStatusMapProvider`) |
| Adding a context's AGENTS.md | `.ai/skills/create-agents-md/SKILL.md` |
| **Auth (User)** | |
| User aggregate, JWT, refresh tokens, `security.yaml` | `apps/api/src/User/AGENTS.md` + `docs/auth.md` + `.ai/lessons.md` L-005 |
| Password recovery — the token, its single use, the enumeration guard | `apps/api/src/User/AGENTS.md` → Password recovery + `.ai/business-rules.md` BR-U04/BR-U05 |
| Rate limiting a public endpoint | `apps/api/src/User/AGENTS.md` → Rate limiting + `.ai/lessons.md` L-022 |
| A role check that must also hold from the console | `apps/api/src/User/AGENTS.md` + `.ai/lessons.md` L-008 |
| **Persistence** | |
| New aggregate + `*Model` + repository | `docs/persistence.md` + `apps/api/AGENTS.md` → Repository Wiring Pattern + Doctrine Mapping Registration |
| Encrypted columns, soft deletes, JSON fields | `docs/persistence.md` + `apps/api/AGENTS.md` + `.ai/lessons.md` L-044 |
| A cross-context foreign key | `docs/persistence.md` + `.ai/lessons.md` L-009/L-019 |
| **Frontend** | |
| New page in `apps/web` or `apps/admin` | `apps/web/AGENTS.md` (or `apps/admin/AGENTS.md`) + `.ai/skills/scaffold-nextjs-page/SKILL.md` |
| Form with validation | `.ai/skills/scaffold-shadcn-form/SKILL.md` + `packages/ui-react/AGENTS.md` |
| User-facing strings, locales | `apps/web/AGENTS.md` → Internationalization + `.ai/skills/translate-strings/SKILL.md` |
| Regenerating the TS API client | `packages/api-client-ts/AGENTS.md` + `.ai/skills/regenerate-api-client/SKILL.md` |
| Auth cookies, the session middleware | `apps/web/AGENTS.md` → Cookie Strategy + `packages/auth-server-ts/AGENTS.md` |
| **Workflow** | |
| First-time project customization (rename placeholders, add project context) | `.ai/skills/customize-project/SKILL.md` |
| First-time local setup (hosts, `.env.local`, the engineering-loop plugin) | `.ai/skills/init/SKILL.md` |
| Working through a label's open issues, one PR each | `.ai/skills/issue-loop/SKILL.md` |
| Cutting a release (CHANGELOG entry + GitHub release) | `docs/ai-workflow.md` → Cutting a release + `.ai/skills/auto-update-changelog/SKILL.md` |
| Writing or retiring a business rule or a lesson | `.ai/business-rules.md` + `.ai/lessons.md` + `ops/ci/check-business-rules-index.sh` |
| **Bug fixing** | |
| Root-cause analysis (failing test, production error, bisect) | `.ai/skills/root-cause/SKILL.md` |
| Implementing the minimal fix with a regression test | `.ai/skills/fix/SKILL.md` + `.ai/lessons.md` L-030 |
| Security audit (OWASP, attack vectors) | `.ai/skills/auto-sec-report/SKILL.md` |
| **Testing** | |
| API functional tests | `.ai/qa/AGENTS.md` + `.ai/skills/integration-tests/SKILL.md` |
| Frontend unit tests (Vitest + RTL, apps/web + apps/admin) | `.ai/qa/AGENTS.md` + `.ai/skills/integration-tests/SKILL.md` + `.ai/lessons.md` L-035/L-036 |
| A test that waits on a timeout, a lock or a deadline | `.ai/lessons.md` L-045 |
| Run PHP quality locally (PHPStan / cs-fixer / deptrac) | `.ai/skills/lint-php/SKILL.md` + `.ai/lessons.md` L-017/L-034 |
| Run JS quality locally (tsc / ESLint) | `.ai/skills/lint-js/SKILL.md` |
| **Ops** | |
| Shell scripts under `ops/` and `scripts/` | `ops/AGENTS.md` + `.ai/lessons.md` L-029/L-041 |
| Kubernetes chart | `ops/AGENTS.md` + `docs/ops.md` → When to move to Kubernetes + `.ai/lessons.md` L-038 |
