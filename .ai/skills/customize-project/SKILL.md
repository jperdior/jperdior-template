---
name: customize-project
description: Personalizes the template for a new project — renames placeholders in package files, Makefile, and README, and adds project context to AGENTS.md. Triggers on "customize my project", "rename the template", "set up my project", "personalize this template", "change the project name".
---

# Customize Project

One-time interactive setup that replaces all `jperdior-template` placeholders with your project's identity and records what you're building in `AGENTS.md` so every future AI session starts with context.

## Workflow

Ask the following questions **one at a time** (do not ask all at once):

1. **Project short name** — kebab-case, e.g. `my-blog`. Used in `Makefile`, root `package.json`, and the README title.
2. **Author or org handle** — kebab-case, e.g. `johndoe`. Replaces `jperdior` in all npm package scopes (`@jperdior/`) and Composer vendor names (`jperdior/`).
3. **One-sentence description** — appears in the README intro and `AGENTS.md`.
4. **What are you building?** — 2–3 sentences about the domain, users, and main goal. Goes into `AGENTS.md` so AI agents understand the project without reading the code.

After collecting the four answers, **show a summary** of every file that will change and what will be replaced. Ask for confirmation before applying.

Before applying any edits, **create an isolated worktree** — consistent with `/fix` and `/new-feature`, never mutate the main checkout:

1. Refresh `main` so the worktree branches from a current base:
   ```sh
   git fetch origin
   ```
2. Create + enter the worktree via `/new-feature` (or the `EnterWorktree` tool), naming it `chore-customize-project`:
   ```sh
   /new-feature chore-customize-project   # creates .claude/worktrees/chore-customize-project on a new branch and enters it
   ```
   Apply every edit below **inside** the worktree. Never `git checkout -b` in the main checkout.

Verify you are inside the worktree before writing any file — `pwd` MUST contain `.claude/worktrees/chore-customize-project`.

## Changes applied on confirmation

| File | What changes |
|------|-------------|
| `README.md` | Title (`# jperdior-template` → `# <name>`) + intro paragraph |
| `Makefile` | `PROJECT_NAME := jperdior` → `PROJECT_NAME := <name>` |
| `package.json` (root) | `"name": "jperdior-template"` → `"name": "<name>"` |
| `packages/api-client-ts/package.json` | `"name": "@jperdior/api-client-ts"` → `"@<handle>/api-client-ts"` |
| `packages/ui-react/package.json` | `"name": "@jperdior/ui-react"` → `"@<handle>/ui-react"` |
| `packages/shared-kernel-php/composer.json` | `"name": "jperdior/shared-kernel-php"` → `"<handle>/shared-kernel-php"` |
| `apps/api/composer.json` | `"name": "jperdior/api"` + `"jperdior/shared-kernel-php"` dependency ref |
| `apps/web/package.json` | `"name": "@jperdior/web"` + workspace refs `@jperdior/api-client-ts`, `@jperdior/ui-react` |
| `apps/admin/package.json` | Same as web |
| `AGENTS.md` | The identity paragraph under `# Agents Guidelines` names the project |

After applying all edits, **rewrite the identity paragraph** of `AGENTS.md` — the one paragraph
between `# Agents Guidelines` and `## Session start` — so it names the project before the stack. The
root `AGENTS.md` holds rules only and loads into every session, so the paragraph stays a paragraph
(`ops/ci/check-agents-size.sh` caps the file at 25 600 bytes):

```markdown
**<name>** (<repo-name>): <one-sentence description — what the user does and what the app gives
back>. A spec-driven monorepo: a PHP 8.4 + Symfony 7.4 API (DDD + Hexagonal + CQRS, one bounded
context per `apps/api/src/<Context>/`, `User` is the reference context), Next.js 15 frontends, the AI
harness under `.ai/`. Layout and architecture: `docs/ARCHITECTURE.md`.
```

Anything longer about the product — who it serves, the domain vocabulary — goes in a doc under
`docs/` with a row in `docs/task-router.md`.

Finally, from **inside the worktree**, **commit and push** the worktree's branch, then **open a PR**:
```sh
git add -A
git commit -m "chore: customize project for <name>"
git push -u origin "$(git branch --show-current)"
gh pr create --title "chore: customize project for <name>" \
  --body "Renames template placeholders and adds project context to AGENTS.md."
```

After the PR merges, clean up the worktree — `make clean-worktree` inside it, then `git worktree remove --force <path>`, `git worktree prune` and `git branch -D <branch>` — same as any `/new-feature` or `/fix` worktree.

## Output

```
Done. Renamed jperdior-template → <name> across all package files.

Named the project in AGENTS.md — every AI session will now know what you're building.

PR opened: <PR URL>

Next steps:
  make start                      — start the stack if not already running
  /new-feature                    — create a worktree + branch for your first feature
  /spec-writing                   — design the first feature spec-first (recommended)
```

## Rules

- Apply all edits in a dedicated worktree branched from an up-to-date `main` — never mutate the main checkout. Consistent with `/fix` and `/new-feature`.
- Ask questions one at a time — do not dump all four at once.
- Always show the summary and ask for confirmation before applying any edits.
- Never change the PHP namespace (`App\`) — it is Symfony's standard and renaming it would touch every PHP source file. The `composer.json` name field is sufficient.
- Never overwrite the user's answers — if they want to re-run, they can edit the files directly.
- If any file is missing (e.g., `packages/shared-kernel-php/composer.json`), skip it silently and note it in the summary.
- Commit as a single clean commit — don't split across multiple commits.
