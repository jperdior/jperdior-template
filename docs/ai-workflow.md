# AI Workflow

The `.ai/` directory is the AI engineering harness, ported from [open-mercato](https://github.com/open-mercato/open-mercato). It defines a spec-first, skill-driven development workflow designed for use with Claude Code, Cursor or any other agent of preference.

The goal: an AI agent that behaves like a staff engineer who knows the codebase conventions, not a generic code generator that needs correcting on every PR.

---

## What's included

```
.ai/
├── specs/             Feature specifications (pending → implemented/)
├── skills/            The repository's own playbooks, invoked as slash commands
├── qa/                Integration test harness guidance
├── business-rules.md  The business rules, with a prefix table naming the file each context's rules live in
├── lessons.md         Institutional memory — mistakes not to repeat
└── ds-rules.md        Design system rules for frontend work
```

The process skills that drive a feature from a sentence to a PR — `ship`, `spec-writing`,
`pre-implement-spec`, `implement-spec`, `archive-spec`, `new-feature`, `open-pr`, `run-gates`,
`code-review`, `sync-context-docs` — are not in `.ai/skills/`. They are the
[engineering-loop](https://github.com/jperdior/engineering-loop) Claude Code plugin (see
[The engineering-loop plugin](#the-engineering-loop-plugin)).

### Specs (`.ai/specs/`)

A spec is a structured document written **before** implementation. It covers:
- The problem and user stories
- Proposed solution and architecture decisions
- Data model and API contract changes
- Phasing and acceptance criteria
- Open questions that must be resolved before coding starts
- Risks and rollback plan

Specs are flat files named `.ai/specs/{YYYY-MM-DD}-{slug}.md` (e.g. `2026-06-06-add-notes.md`). The AI reads the spec before writing a line of code, which means implementation stays aligned with the agreed design rather than drifting as the codebase evolves.

Every spec carries a `## Delivery` ledger — one checklist line naming the feature's branch, since a feature is one **delivery unit**: one branch, one PR, one full cycle — and a `## Progress` section that opens with one checklist line per phase:

```markdown
## Delivery

- [ ] **PR 1** — `feat-add-notes` — the whole feature — est ~600

## Progress

- [x] **Phase 1** — the Note aggregate and its value objects
- [ ] **Phase 2** — the Doctrine adapter and the migration
- [ ] **Phase 3** — the endpoint and the page

_Notes:_ what the last session learned that the spec does not say.
```

**The phases are the sessions.** A session cannot observe its own context (`.ai/lessons.md` L-028),
so the harness bounds it by scope: `/implement-spec` dispatches a fresh implementer per phase, and
the delivery loop runs a fresh process per phase. A phase is cut, in the spec, to what one fresh
session can read and build. A second spec exists only for a deployment seam — a security mitigation
that must merge before the feature it protects, a migration that must settle before its reader
deploys; `references/delivery-units.md` in the plugin's `spec-writing` skill names them.

The two checklists are how the harness knows where a spec stands: `/implement-spec` ticks each phase as it lands, `/archive-spec` ticks the unit and moves the spec to `implemented/` once nothing is left unticked. The spec file is its own ledger because it is the one artefact that travels to `main` with the PR — and archival is therefore a reviewed commit on that PR, not a side effect of merging (`.ai/lessons.md` L-010).

The spec format is enforced by `/spec-writing`. It's not optional ceremony — it's how you catch "we'll need a migration for that" before someone writes 300 lines of code against the wrong schema.

### Skills (`.ai/skills/`)

A skill is a playbook: a markdown file with step-by-step instructions the AI follows to complete a specific type of task. Skills are invoked as slash commands (`/scaffold-bounded-context`, `/add-command`, etc.). They reference the codebase conventions, point to relevant `AGENTS.md` sections, and include validation steps.

Skills exist because the same tasks come up repeatedly. Without a skill, the AI has to rediscover the conventions every session. With a skill, it reads the playbook, applies it, and the result is consistent with the rest of the codebase. The root `AGENTS.md` Task Router is the skill index: a spec phase's `- **Skills:**` line names the skills that phase builds through, resolved against it.

### QA harness (`.ai/qa/`)

Testing guidance at two layers:
- **PHPUnit functional tests**: how to write `WebTestCase` tests with transaction rollback isolation, how to use page objects and fixtures, how to test CQRS flows end-to-end through HTTP
- **Vitest + React Testing Library**: jsdom-based unit tests for `apps/web` and `apps/admin` — components, hooks, presentational logic, Server Action client wrappers. Colocated under `src/**/__tests__/`.

`.ai/qa/AGENTS.md` → *What earns a test* decides which tests get written at all, and
`ops/ci/test-budget.env` pins each suite's file count so every new test file is a visible, reviewed
decision (`make lint-rules`).

### Multi-agent patterns

Several skills spawn parallel subagents to do work faster and more thoroughly than a single sequential pass:

- **`/pre-implement-spec`** — after reading the spec, launches parallel auditors (gaps and compliance, backward compatibility, risk and security), each with a focused role prompt; the orchestrator synthesises them into the Readiness Report.
- **`/code-review`** — launches parallel reviewers over the branch diff, each with a narrow role prompt, then runs the gate once after the fix wave.
- **`/implement-spec`** — one spec phase = one task, dispatched to a **fresh implementer subagent with zero inherited session context**; that subagent writes the code and commits the phase. The controller session holds only the spec, the ledger, and gate results.
- **`/parallel-research`** — this repository's skill for ad-hoc multi-angle codebase exploration. Use it before implementing anything in unfamiliar territory.
- **`/issue-loop`** — the main session orchestrates and never edits; one worktree agent per issue implements it and opens the PR, and the main session re-runs the gate itself before merging.

The rule for **research and review** skills: spawn in parallel, write in the main agent — those subagents are readers and analysts, and never produce commits.

`/implement-spec` and `/issue-loop` are the deliberate exceptions: their workers *do* write and commit. A phase implemented by a context-free subagent cannot drift on half-remembered conversation, and the controller's context stays flat across the whole feature instead of growing with every phase.

### Lessons (`.ai/lessons.md`)

Institutional memory of mistakes worth not repeating. A lesson is three lines: the trap as its heading, one line of symptom, one line of fix. The AI reads `lessons.md` at the start of each session before proposing changes.

Write a new lesson whenever you correct a non-obvious mistake. The symptom line is what makes a
lesson usable: it is how the trap is recognised in the wild, so a session hits the lesson before
it repeats the mistake. An id is a permanent address cited from code, tests and specs, and
`ops/ci/check-business-rules-index.sh` asserts every id heads exactly one section and matches the
inventory it pins.

### Design system rules (`.ai/ds-rules.md`)

Tailwind + shadcn/ui token rules for frontend work. Semantic tokens only (`bg-background`, `text-foreground`, `border-border`). No hardcoded colors. No arbitrary values. The AI checks these before writing any UI code — catches `bg-white` and `text-gray-500` before they land.

---

## The spec-first workflow

```
1. Create worktree   →  /new-feature feat-<slug>
2. Write spec        →  /spec-writing (committed on this branch, auto-proceeds to audit)
3. Audit spec        →  /pre-implement-spec
4. Implement         →  /implement-spec (per phase: fresh implementer subagent →
                        targeted tests → tick the phase; then /sync-context-docs, a single
                        /code-review, the full gates once, /archive-spec)
5. PR                →  /open-pr
6. Clean up          →  after the merge: make clean-worktree inside the worktree, then
                        git worktree remove --force <path> && git worktree prune
```

`/ship <what you want>` is the same six steps as one command: it creates the worktree, interviews
you, writes and audits the spec, **stops for your OK**, then runs the delivery loop in that same
worktree and opens one PR. Two gates, both yours: the spec, and the PR. It merges nothing itself.

### When to write a spec

Specs are for non-trivial features: anything involving a new bounded context, a migration, a new API contract, or a multi-step implementation. Skip the spec for small fixes, typo corrections, and refactors that don't change behavior.

### When to skip the spec

One-liners, bug fixes, and isolated changes that don't affect public contracts or data models can go straight to implementation. If you're unsure, write a spec — it's 10 minutes of alignment that saves hours of rework.

---

## Skills reference

### Workflow (the engineering-loop plugin)

| Skill | What it does |
|-------|-------------|
| `/ship` | Worktree → interview → spec → audit → **your OK** → the delivery loop → one PR. |
| `/new-feature` | Creates an isolated git worktree + branch from `main`. That worktree covers spec + implementation — no separate spec branch, no spec PR. |
| `/spec-writing` | Produces a `.ai/specs/{YYYY-MM-DD}-{slug}.md` with the full spec format, including the one-line `## Delivery` ledger, the `## Progress` phase checklist and the `## Gates` section derived from the root `AGENTS.md`. Committed locally. Auto-proceeds to `/pre-implement-spec`. |
| `/pre-implement-spec` | Audits the local spec against the codebase using parallel specialized agents; flags gaps, BC risks, missing tests and references that do not resolve; produces a Readiness Report. |
| `/implement-spec` | Implements an approved spec on the same `feat-<slug>` branch, one phase per fresh implementer subagent, ticking each phase under `## Progress`. `/code-review` runs **once** over the whole branch at the end. Single PR. |
| `/sync-context-docs` | Updates the `AGENTS.md` and reference docs for every directory the branch touched. |
| `/code-review` | Reviews the current branch diff using parallel specialized reviewer agents, then runs the gate once after the fix wave. |
| `/run-gates` | Runs the spec's `## Gates` (or the root `AGENTS.md` Validation Commands) as parallel subagents and reports PASS/FAIL with evidence. |
| `/archive-spec` | Ticks the current branch's unit in the spec's `## Delivery` ledger, and moves the spec to `.ai/specs/implemented/` only when no unit is left unticked. |
| `/open-pr` | Opens the single GitHub PR for the feature branch (spec + implementation). |

### Workflow (this repository)

| Skill | What it does |
|-------|-------------|
| `/check-and-commit` | Lint + test + commit |
| `/fix-specs` | Normalises spec filenames under `.ai/specs/` to the `{YYYY-MM-DD}-{slug}.md` convention |
| `/issue-loop` | Works through the open issues of one label, one PR each; the main session re-runs the gate and merges |

### Research

| Skill | What it does |
|-------|-------------|
| `/parallel-research` | Spawns multiple Explore subagents simultaneously to map an unfamiliar area of the codebase from different angles before implementing |

### PHP / Symfony

| Skill | What it does |
|-------|-------------|
| `/scaffold-bounded-context` | Generates the full 4-layer skeleton: Domain, Application, Infrastructure, Presentation |
| `/add-command` | Adds a Command + Handler + UseCase; wires handler tag |
| `/add-query` | Adds a Query + Handler + UseCase + Response DTO |
| `/add-route` | Adds an HTTP endpoint with controller, request DTO, and Nelmio OpenAPI attributes |
| `/add-event-subscriber` | Adds a subscriber so one context reacts to another's domain event |
| `/scaffold-doctrine-migration` | Runs `migrate-diff`, reviews SQL, hand-writes what Doctrine cannot see (CHECK constraints) |
| `/lint-php` | Runs PHPStan + cs-fixer + deptrac locally inside Docker |

### Frontend

| Skill | What it does |
|-------|-------------|
| `/scaffold-nextjs-page` | App Router page with loading and error boundaries |
| `/scaffold-shadcn-form` | react-hook-form + zod + shadcn Form primitives; validates against ds-rules |
| `/ui-design` | Picks the UI layer for an element (`@jperdior/ui-react` → Tailwind → semantic HTML) |
| `/translate-strings` | Moves user-facing `apps/web` strings into every next-intl catalog |
| `/regenerate-api-client` | Runs openapi-typescript against the live API, commits the result |
| `/lint-js` | Runs tsc + ESLint locally inside Docker |
| `/integration-tests` | Run, create, or convert PHPUnit functional tests (API) and Vitest + RTL tests (apps/web, apps/admin) |

### PR automation

| Skill | What it does |
|-------|-------------|
| `/auto-create-pr` | Pushes the branch, opens a GitHub PR with the correct format and labels |
| `/auto-continue-pr` | Resumes an `auto-create-pr` run from its first unchecked step |
| `/auto-review-pr` | Reviews a PR by number; checks for convention violations |
| `/merge-buddy` | Surveys open PRs and reports merge readiness |

### Bug fixing

| Skill | What it does |
|-------|-------------|
| `/root-cause` | Drills from a failing test or production error to the offending change (file:line, commit, PR). Hands off to `/fix`. |
| `/fix` | Regression test first, then minimal fix, CI gate, code review. Hands off to `/auto-create-pr`. |
| `/auto-sec-report` | OWASP-oriented security audit of a PR, spec, or branch. Hands off to `/fix` with the report. |
| `/verify-in-repo` | Paranoia gate — confirms a claimed change is actually in the working tree |

### Harness maintenance

| Skill | What it does |
|-------|-------------|
| `/create-agents-md` | Generates a minimal `AGENTS.md` for a new package or bounded context |
| `/skill-creator` | Scaffolds a new skill from a description |

---

## AGENTS.md hierarchy

Every package and app has its own `AGENTS.md`:

```
AGENTS.md                      root — rules and the skill index
apps/api/AGENTS.md             Symfony conventions, CQRS wiring, Doctrine rules
apps/api/src/User/AGENTS.md    User context — auth, roles, security.yaml
apps/web/AGENTS.md             Next.js public app conventions
apps/admin/AGENTS.md           Admin panel conventions
packages/ui-react/AGENTS.md    Design system + shadcn rules
packages/api-client-ts/AGENTS.md  How to use the generated client
ops/AGENTS.md                  Docker, Compose, CI
```

`docs/task-router.md` is the entry point: its area index maps task types to the local guide to read first, and its topic rows name, per feature surface, every guide, section and rule that surface touches. The root `AGENTS.md` Task Router is the skill index — which project skill each recurring task goes through. Claude Code reads the nearest `AGENTS.md` to the files it's editing. Never contradict a local `AGENTS.md` without updating it — stale guidance is worse than no guidance.

An `AGENTS.md` with a `CLAUDE.md` beside it (`@AGENTS.md`) loads by itself, so it holds rules only and stays under the 25 600-byte cap `ops/ci/check-agents-size.sh` enforces. The reference for each surface — what it does, how it is wired and why — is a doc of its own under `docs/`, with a row in `docs/task-router.md`.

---

## How to extend the harness

### Adding a new skill

Create `.ai/skills/<skill-name>/SKILL.md` (or run `/skill-creator`). The format:
- **Goal**: one sentence on what the skill produces
- **Steps**: numbered, concrete, referencing the relevant `AGENTS.md` sections
- **Validation**: which `make` targets to run after
- **Examples**: input/output examples

Register it in `.ai/skills/tiers.json`, and in the root `AGENTS.md` Task Router (the skill index) if it applies to a recurring task type.

### Creating an AGENTS.md for a new package

```
/create-agents-md
```

The skill generates a minimal `AGENTS.md` from the package layout. Edit it to add the local conventions the AI should follow — imports, naming, testing patterns, validation commands.

### Updating lessons

After any correction or non-obvious discovery:

```bash
# Open .ai/lessons.md and add an entry:
## L-NNN — <short title>
**Symptom:** <how the trap is recognised in the wild>.
**Fix:** <what to do instead>.
```

Three lines, no blank line between them, and no `---` divider. Add the new id to the lesson
inventory in `ops/ci/check-business-rules-index.sh` in the same commit. Whatever narrative the lesson
needs beyond that stays in the spec that introduced it, under `.ai/specs/implemented/`.

---

## Typical sessions

### Feature development

```sh
# Step 1 — Setup: create worktree from main
/new-feature feat-add-notes

# Step 2 — Design: write the spec locally, auto-audit
# (spec-writing creates .ai/specs/{date}-add-notes.md, commits, runs pre-implement-spec)

# Step 3 — Implement: phase by phase on the same branch, each phase ticked under ## Progress
#   (ends with /archive-spec — ticks the unit and archives the spec)
/implement-spec .ai/specs/2026-06-06-add-notes.md

# Step 4 — Open the PR (spec and code together)
/open-pr

# Step 5 — Clean up after the PR merges, from inside the worktree first
#   make clean-worktree
#   then from the main checkout:
#   git worktree remove --force .claude/worktrees/<name> && git worktree prune
#   git branch -D feat-add-notes
```

### Bug fixing

```sh
# A test is failing or a user reports a bug

# Step 1 — Diagnose
/root-cause         # finds the offending commit and file:line

# Step 2 — Fix (creates regression test first, then minimal fix)
/fix                # applies the fix, runs CI gate, hands off to auto-create-pr

# Step 3 — Clean up after the PR merges
#   Same as feature cleanup above
```

### Security audit

```sh
# Step 1 — Audit a PR or branch before release
/auto-sec-report     # OWASP-oriented analysis, writes report to .ai/analysis/

# Step 2 — Fix any Critical/High findings
/root-cause          # (if needed) drill into a specific finding
/fix                 # applies the fix, hands off to auto-create-pr with `security` label
```

The skills handle the boilerplate. You handle the domain logic and the review.

---

## The engineering-loop plugin

The ten process skills (`ship`, `spec-writing`, `pre-implement-spec`, `implement-spec`,
`archive-spec`, `new-feature`, `open-pr`, `run-gates`, `code-review`, `sync-context-docs`) and the
unattended loop that drives them are the [engineering-loop](https://github.com/jperdior/engineering-loop)
Claude Code plugin, installed per user:

```
/plugin marketplace add jperdior/engineering-loop
/plugin install engineering-loop@engineering-loop
```

plus `superpowers@claude-plugins-official`, which its skills invoke. **Nothing of it lives in this
repository**, and a change to any of it is made upstream. `/init` covers the install.

The engine carries no opinion about this codebase. What it reads of ours is:

- the `AGENTS.md` nearest to what it touches;
- the root `AGENTS.md` Task Router, as the **skill index** each spec phase's `- **Skills:**` line is
  resolved from — `add-command`, `add-route`, `scaffold-bounded-context`, `integration-tests`,
  `scaffold-doctrine-migration`, `scaffold-nextjs-page`, `translate-strings`,
  `regenerate-api-client`, `lint-php`, `lint-js` and the rest stay ours, under `.ai/skills/`;
- each spec's **`## Gates` section**, which `/spec-writing` derives from the root `AGENTS.md` every
  time it writes a spec: the gates (`make lint`, `make test`, from Validation Commands), the
  per-worktree cleanup (`make clean-worktree`), the generated paths nobody reviews
  (`apps/api/openapi.json`, `packages/api-client-ts/src/types.gen.ts`), and the commands a session
  may never run (`make migrate`, `doctrine:migrations:migrate`).

Nothing about this repository is configured in a file for the loop's sake; a change to one of those
facts is a change to the root `AGENTS.md`, and the next spec picks it up.

**The unattended loop** (the plugin's `delivery-loop.sh <spec-file>`) builds the spec's one unticked
unit on the branch its ledger names: a fresh `claude -p` per phase, then closing sessions for the
context docs, the whole-branch review with its fix wave, and the ledger tick and archive. It re-runs
the spec's gates on the host, opens **one** PR and stops; it never merges. Run it with `--dry-run`
first. Run from a linked worktree already on the unit's branch — what `/ship` leaves behind — it
builds in **that** tree; while a run is in flight the worktree is the loop's, and an edit made in it
mid-run is swept into the unit. Its bounds, its state directory, resuming a paused unit and
sandboxed runs are documented upstream.

**The Docker stacks a branch used are dropped when its PR opens**: `.claude/hooks/reclaim-gate-stacks.mjs`
runs `make reclaim-gate-stacks` once `gh pr create` succeeds. The worktree itself stays until you
remove it after the merge — `make clean-worktree` inside it first, because its directory names the
Compose projects.

---

## Delivery paths in detail

The root `AGENTS.md` → Delivery paths names each path. This is the rest.

**Full spec-driven path (any non-trivial feature — 3+ steps or architectural decisions):**

```
Step 1 — /new-feature feat-<slug>               the worktree and branch, from an up-to-date main
Step 2 — /spec-writing                          the spec, committed as the branch's first commit
         /pre-implement-spec .ai/specs/{file}.md   readiness report; fix gaps before coding
Step 3 — /implement-spec .ai/specs/{file}.md    phase by phase, targeted tests after each, one code
                                                review, the full gates once, /archive-spec at the end
         /open-pr                               the PR to main, spec and code together
Step 4 — after the merge: (cd <worktree> && make clean-worktree),
         git worktree remove --force <worktree> && git worktree prune, git branch -D feat-<slug>
```

**Bug-fixing path (failing test, production error, security finding):** `/root-cause` → `/fix`
(regression test first) → `/auto-create-pr` with the `bug` or `security` label.

**Hotfix path (urgent fix — root cause already known, change is ≤ 3 files, no spec needed):** only
for a defect in code already on `main`; one found on an unmerged branch is fixed on that branch.
From an up-to-date `main`, `git checkout -b fix-<slug>` with no worktree, make the minimal change,
then the Pre-PR gate. Anything larger, cross-context or needing investigation takes the bug-fixing
path.

**Short path (small, already-specified addition):** `/scaffold-bounded-context`, `/add-command`,
`/add-route` directly, then the Pre-PR gate and `/open-pr`.

**Issue batches:** `/issue-loop <label>` works through a label's open issues oldest first, one
worktree agent and one PR per issue, re-running the gate itself before each merge.

A feature is **one delivery unit**: one branch, one PR, one full cycle, its phases as commits. A
second unit exists only for a deployment seam — a migration that must land and settle before the
code that reads it, or a security mitigation that must merge before the feature it protects. Then
each is its own spec, built in order, one Step 1 → Step 4 each.

### Cutting a release (`v<version>` from main)

`CHANGELOG.md` is the source of truth for release notes. `.github/workflows/release.yml` extracts the section matching the pushed tag and publishes it as the GitHub release body — there is no autogenerated changelog from commit messages.

```
# 1. Ensure main is current
git fetch origin && git checkout main && git pull origin main

# 2. Draft the release entry
/auto-update-changelog v<version>     ← inserts a `## [v<version>] — <date>` section in
                                        CHANGELOG.md from PRs merged since the previous
                                        tag, opens a docs PR (`documentation` + `skip-qa`).

# 3. Merge the docs PR

# 4. Tag and push
git pull origin main
git tag v<version>
git push origin v<version>            ← release.yml extracts the `[v<version>]` section
                                        from CHANGELOG.md and publishes the GitHub release.
                                        Mismatch between tag and section heading fails the job.
```

---

## Code carries no prose — how it binds

The rule itself is in the root `AGENTS.md` → Code carries no prose.

**No linter enforces this** — "prose that restates the code" is a semantic judgement, and the obvious
candidate is a no-op (`no_superfluous_phpdoc_tags` is already active via `@Symfony` and removes none
of it). It binds through `/code-review`'s finding category and `/implement-spec`'s build rule.

It binds **new and modified code only**. The existing tree is not swept.

**This rule moves lines rather than deleting them**, and that trade can turn negative: relocated
reasoning lands in `.ai/business-rules.md` or in `.ai/lessons.md`, which a reviewer subagent reads
whole. The 300-byte cap on a rule's two lines and the three-line lesson are what bound that, and
`ops/ci/check-business-rules-index.sh` enforces the rule's shape and every lesson id.
