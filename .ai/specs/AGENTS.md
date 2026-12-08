# Specs Folder — Agent Rules

Check `.ai/specs/` before modifying an established bounded context. Create or update specs when the change is non-trivial.

## Always

- Check `.ai/specs/` (including `.ai/specs/implemented/`) before modifying a context.
- Create a new spec for a new bounded context, a significant feature, or any architecture change touching multiple files.
- Update an existing spec when changing APIs, data models, workflows, permissions, or cross-context behaviour.
- Keep specs implementation-accurate. Update the **Changelog** section after implementation.
- Give every spec a `## Delivery` ledger — one checklist line naming its branch in backticks — a
  `## Progress` section that opens with one checklist line per phase, and a `## Gates` section
  naming this repository's validation commands. See **Spec Lifecycle** below.
- Use the root **Task Router** in `AGENTS.md`, and its topic index `docs/task-router.md`, to identify all related guides for review.

## Ask First

- Ask before moving a spec to `implemented/` if deployment/completion evidence is incomplete.
- Ask before renaming existing spec files.
- Ask before ticking a `## Delivery` unit whose branch is not the current one.

## Never

- Never introduce `SPEC-*` filename prefixes — new specs use `{YYYY-MM-DD}-{kebab-case-title}.md`.
- Never leave stale endpoints, entities, or assumptions in an updated spec.
- Never archive a spec while its `## Delivery` ledger has an unticked unit — the remaining PRs need to
  find it in `.ai/specs/`.
- Never archive a spec by hand-editing paths or `mv` — run `/archive-spec`, which uses `git mv` and
  repoints every in-repo reference to the old path.

## Validation Commands

```bash
find .ai/specs -maxdepth 2 -name '*.md' -print
# The parser is the engineering-loop plugin's; the skills know its path, and in a terminal:
LOOP=~/.claude/plugins/cache/engineering-loop/engineering-loop/*/loop
$LOOP/parse-ledger.sh .ai/specs/{file}.md            # done|unit|branch
$LOOP/parse-ledger.sh .ai/specs/{file}.md --phases   # done|phase|title
$LOOP/parse-ledger.sh .ai/specs/{file}.md --gates    # one gate command per line
```

## Spec Lifecycle

- **Root** (`.ai/specs/`): pending, draft, in-progress, or partially implemented specs.
- **Implemented** (`.ai/specs/implemented/`): fully implemented specs. Use `git mv` to preserve history when moving.

A spec lives on the same branch as its implementation, in every flow, and is committed as that
branch's first commit. Under `/ship` the same holds: the spec is written in the unit's worktree, the
user's OK on it is the gate, and the delivery loop then builds in that same worktree — one branch,
one PR, the spec and the code together.

### The Delivery ledger

A spec is delivered as **one unit** — one branch, one PR, one full cycle (own worktree, own phases,
own gates, own `/code-review`) — declared as a checklist in the spec's `## Delivery` section:

```markdown
## Delivery

- [ ] **PR 1** — `feat-add-notes` — the whole feature — est ~600
```

`- [x]` means the unit is **built and its PR is open or merged**; `- [ ]` means it is still owed. The
tick is committed on the unit's own branch and reaches `main` when the PR merges.

The unit's backticked name — directly after its `**PR N**` label — is its branch, and that is what
binds the unit to a branch. Read it, never guess it. The plugin's `parse-ledger.sh` emits
`done|unit|branch`, which is what every consumer reads rather than matching backticks by hand: the
delivery loop builds the branch it names, `/implement-spec` scopes to it, `/archive-spec` ticks it.

A second unit exists only for a deployment seam — a security mitigation that must merge before the
feature it protects, or a migration that must settle before its reader deploys. Say why in the ledger
line. The seams, and how a multi-unit spec is built by hand, are in
`references/delivery-units.md` in the plugin's `spec-writing` skill. A spec with several units and no seam is a
High finding in `/pre-implement-spec`.

### The Progress checklist

`## Progress` opens with one checklist line per phase, in the order of `## Phasing`, followed by the
notes sessions leave for each other:

```markdown
## Progress

- [x] **Phase 1** — the Note aggregate and its value objects
- [ ] **Phase 2** — the Doctrine adapter and the migration
- [ ] **Phase 3** — the endpoint and the page

_Notes:_ what the last session learned that the spec does not say, and what the next one must know.
```

This is what bounds a build session. The delivery loop hands each fresh session the first unticked
phase, and reads the tick on origin when the session exits: a session that hands over without its
phase ticked is an escalation, and a closing session that runs with a phase still unticked is one
too. A phase is therefore cut to what one session can read and build. The plugin's `parse-ledger.sh
--phases` emits `done|phase|title`; a `## Progress` with no phase lines is refused by the loop.

Each phase also has its own `### Phase N — title` section under `## Phasing`, and that section names
the **project skills** the phase builds through, resolved from the root `AGENTS.md` Task Router:

```markdown
### Phase 2 — the endpoint and its client

- **Build:** …
- **Skills:** `add-route`, `integration-tests`, `regenerate-api-client`
- **Done when:** …
```

The plugin's `parse-ledger.sh <spec> --skills "Phase N"` reads the line; the loop puts the names in the
session's prompt and `/implement-spec` invokes them before writing code. A phase nothing applies to
has no `Skills:` line — never an empty one, which the parser refuses.

Every spec also carries a `## Gates` section: the host contract for this repository, derived from
the root `AGENTS.md` when the spec is written and read by the loop from the branch. For this
repository it is always:

```markdown
## Gates

- `make lint`
- `make test`

_Cleanup:_ `make clean-worktree`
_Excludes:_ `apps/api/openapi.json`, `packages/api-client-ts/src/types.gen.ts`, `apps/web/messages/*.json`
_Denials:_ `Bash(make migrate)`, `Bash(* doctrine:migrations:migrate*)`
```

The plugin's `parse-ledger.sh <spec> --gates` reads the list; it runs once, after the last change and before
the PR, and the loop runs it once more on the host before opening the PR; a phase runs only the
targeted tests its change reaches (root `AGENTS.md` → Validation Commands: targeted tests while building,
the Pre-PR gate once). A spec without it is refused. Both gates prove the branch
diff, not the tree (`docs/verification.md` → The local gate proves the diff; CI proves the tree), and CI runs
every suite whole on the PR. A change to what this
repository gates on is a change to the root `AGENTS.md`; the next spec picks it up.

The notes beneath the checklist are the ONLY thing that survives between sessions. A session rewrites
them before it hands over; the next session reads them before the phases.

### Archival

Archival is a commit on the spec's delivery PR, made by `/archive-spec` and reviewed like any other
change. Nothing archives specs on merge: a merge event only knows which files the merging PR touched
(see `.ai/lessons.md` L-010).

`/implement-spec` calls `/archive-spec` after its final code review, and the delivery loop's closing
session does the same. That skill ticks the current branch's unit, then archives only if no unit is
left unticked — otherwise it commits the tick and leaves the spec in `.ai/specs/` for the next branch.

## File Naming

```
{YYYY-MM-DD}-{kebab-case-title}.md
```

Examples:
- `2026-06-04-add-billing-bounded-context.md`
- `2026-06-07-add-user-profile-endpoint.md`
- `2026-06-12-replace-doctrine-transport-with-amqp.md`

## Workflow

### Before coding

- Find related spec(s), read current intent, identify deltas.
- If no spec exists and triggers apply, create one before implementation (use the `spec-writing` skill).
- Driven by hand, the spec is authored on the `feat-<slug>` branch (created by `/new-feature`) and
  committed locally; the implementation follows on the same branch after the audit passes.

### During coding

- Keep spec sections in sync with architecture and API/model decisions.
- Record scope changes and trade-offs as they happen.
- Tick each phase under `## Progress` as it lands, and rewrite the notes beneath the checklist.

### After coding

- Update **Changelog** with date and one-line summary.
- Re-run the **Final Compliance Report** section in the spec.
- Run `/archive-spec` — it ticks this branch's `## Delivery` unit and archives the spec if it was the last.

## Spec Content Checklist

Every non-trivial spec includes:

- **TLDR** — 2-3 sentence summary.
- **Overview** — context and motivation.
- **Problem Statement** — what we're solving.
- **Proposed Solution** — high-level approach.
- **Architecture** — bounded-context layout, layer responsibilities, bus interactions.
- **Data Models** — entities, value objects, `*Model` persistence class fields.
- **API Contracts** — HTTP routes (path + method + DTO + response), CLI commands.
- **Phasing** — broken into testable phases; each phase ends with a working app.
- **Delivery** — the ledger: one checklist line naming the branch in backticks.
- **Progress** — the phase checklist, one line per phase, and the notes sessions leave for each other.
- **Risks & Impact Review** — concrete failure scenarios, severity, mitigation, residual risk.
- **Integration Coverage** — which PHPUnit Functional tests (API) and Vitest + RTL tests (frontend) must exist for the new behaviour.
- **Final Compliance Report** — checklist of architectural rules cleared.
- **Changelog** — date + summary appended after implementation.

## Triggers

| Create / Update | Skip |
|---|---|
| New bounded context | Typo / docstring edits |
| New endpoint that crosses contexts | Isolated one-file refactor |
| Schema change touching > 1 entity | Test-only changes |
| New domain event | Dependency bump |
| Changing auth/permissions | CI-only changes |

## Detailed Guidance

Use the engineering-loop plugin's `spec-writing` skill (`/spec-writing`).
