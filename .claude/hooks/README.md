# Claude Code hooks

Three committed hooks, registered in `.claude/settings.json` so they apply to every session on
the project — interactive ones and the headless `claude -p` sessions the engineering-loop
plugin runs, which load project settings from the worktree they run in. Settings are read at
session start, so a new hook takes effect on the next session.

All three **fail open**: any unreadable payload, unknown shape, or parse error results in
*allow* / *do nothing*. A hook must never be the reason an edit can't happen or a PR can't open.

## `guard-rules.mjs` — edit-time guardrails

A **PreToolUse** hook (matcher `Edit|Write|MultiEdit`). It turns a few of AGENTS.md's hard
**"Never"** rules into live guardrails that block the edit *at the moment it happens*, instead
of only catching it later in CI (deptrac / the generated-file freshness check).

| # | Rule | Action |
|---|------|--------|
| 1 | No hand-editing generated files (`apps/api/openapi.json`, `packages/api-client-ts/src/types.gen.ts`). Use `make gen-api`. | **block** |
| 2 | No framework imports (`use Symfony\`, `use Doctrine\`, `use Predis\`) inside `apps/api/src/<Context>/Domain/`. | **block** |

Both correspond to existing AGENTS.md "Never" rules. They are deliberately
**high-confidence** (no false positives). Rule 2 only inspects *new* content, so
removing a forbidden import is never blocked.

To verify locally:

```bash
printf '%s' '{"tool_name":"Write","tool_input":{"file_path":"'"$PWD"'/apps/api/openapi.json","content":"{}"}}' \
  | node .claude/hooks/guard-rules.mjs        # → permissionDecision: deny
```

Add a rule by appending another `deny(...)` guard. Keep new rules high-confidence; prefer
`warn` (a non-blocking message) over `block` when a false positive is plausible. Candidate
next rules (currently left out to avoid false positives): `#[ORM\*]` attributes on domain
entities, controllers calling `em->find()` directly instead of going through a query bus.

## `reclaim-gate-stacks.mjs` — Docker teardown when a PR opens

A **PostToolUse** hook (matcher `Bash`, 300 s timeout). When the Bash command was a
`gh pr create` and its output carries a pull-request URL, the hook runs
`make reclaim-gate-stacks` in the git top level of the directory the command ran from. That
target drops the tree's per-worktree **test** and **e2e** Compose stacks with every volume,
caches included, and never the dev stack.

Why here and not in the plugin: the gates are this repository's, the stacks are this
repository's, and both `/open-pr` paths — interactive and the loop's closing session — end in
the same `gh pr create`. A committed hook on that command is the one place both paths pass
through without the plugin knowing anything about Docker.

Why at PR open and not at merge: nothing observes the merge. By the time the PR exists the
gates are green and nothing reads the stacks until the next gate run, which rebuilds them from
scratch. A review fix that re-runs gates recreates the stacks; `make clean-worktree`, run
inside the worktree before removing it, drops those.

It fires from the main checkout too (the hotfix path opens PRs there), and it stays out of
every other repository: a tree without a `Makefile` at its top level does nothing. Every other
Bash call is a no-op. The result reaches the session as `additionalContext`, success or
failure, so the session is told not to re-run the gates.

To verify locally (drops this tree's gate stacks, which is the point):

```bash
printf '%s' '{"tool_name":"Bash","cwd":"'"$PWD"'","tool_input":{"command":"gh pr create --base main"},"tool_response":{"stdout":"https://github.com/o/r/pull/1\n"}}' \
  | node .claude/hooks/reclaim-gate-stacks.mjs   # → additionalContext naming the dropped stacks
printf '%s' '{"tool_name":"Bash","cwd":"'"$PWD"'","tool_input":{"command":"gh pr view"},"tool_response":{"stdout":"x"}}' \
  | node .claude/hooks/reclaim-gate-stacks.mjs   # → no output, nothing happens
```

## `session-start.mjs` — where the tree stands, before the first question

A **SessionStart** hook (matcher `startup`, 45 s timeout). It runs `git fetch origin --prune` and
then, from the directory the session started in:

| Where the session is | What the hook does | What it tells the session |
|---|---|---|
| on `main` | fast-forwards it to `origin/main` | how far it moved, or that it could not |
| the main checkout, on another branch | fast-forwards the local `main` ref (no checkout) | to `git checkout main` before reading code for a new task |
| a linked worktree whose remote branch is gone, or whose own upstream holds nothing beyond `origin/main` | nothing | the branch is merged: ask the user before cleaning it up (`AGENTS.md` → Session start) |
| any other linked worktree | nothing | ahead/behind counts; the branch is the work, never check out `main` there |

A merged branch is recognised by its upstream being `[gone]` after the prune, because the
repository squash-merges and deletes the head branch on merge: a squash-merged branch is never
"0 ahead" of `origin/main`. A branch with no upstream of its own — a worktree fresh from
`/new-feature` — is never reported as merged.

It never switches branches and touches no working tree beyond a fast-forward of a checked-out
`main`, so uncommitted work is never at risk. No network, no repository, or any git error ends in
a one-line note or in nothing.

To verify locally:

```bash
printf '{"cwd":"%s"}' "$PWD" | node .claude/hooks/session-start.mjs   # → additionalContext for this tree
printf '{"cwd":"/tmp"}' | node .claude/hooks/session-start.mjs        # → no output, exit 0
```
