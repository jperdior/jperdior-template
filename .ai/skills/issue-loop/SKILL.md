---
name: issue-loop
description: Work through open GitHub issues one at a time — the main session picks the oldest issue with a label (skipping need-human), a worktree agent implements it and opens the PR, the main session re-runs the gate itself, sends failures back to the same agent, then merges and takes the next. Triggers on "issue loop", "work through the issues", "take the issues labelled", "loop over the issues".
---

# Issue loop

The main session is the **orchestrator**: it never edits code. Each issue gets a fresh agent in its
own worktree that implements it and opens a PR. The orchestrator does the parts that must not depend
on the worker's word: picking the issue, re-running the gate on the PR branch, and merging.

**One issue at a time, never in parallel.** Issues in one batch usually touch the same files (the
message catalogs, a shared layout, one context's use cases), and each worker starts from the `main`
the previous merge left behind. Two workers at once means rebasing one on the other.

## Inputs

- **Label** (required): e.g. `bug`. Optional: a starting issue number, a cap on how many issues.
- **Merge mode**: `review` (default: stop after the gate and wait for the user's OK on each PR) or
  `auto` (merge as soon as the gate and CI are green). Use `auto` only if the user said so in this
  session. A green gate on a visual or copy change does not mean it reads right.

## Workflow

0. **Account.** `gh repo view` must succeed. If it says "Could not resolve to a Repository", the
   active `gh` account is the wrong one: ask the user to switch. A worker never switches accounts.
1. **Labels.** Make sure `in-progress`, `blocked` and `need-human` exist
   (`gh label create <name> 2>/dev/null || true`).
2. **Pick.** The lowest-numbered open issue with the label, minus `in-progress`, `blocked` and
   `need-human`:
   ```sh
   gh issue list --label "<label>" --state open \
     --search "-label:in-progress -label:blocked -label:need-human" \
     --json number,title --jq 'sort_by(.number)'
   ```
   None left → **Output**. Add `in-progress` to the one picked.
3. **Brief and spawn.** Read the issue yourself (`gh issue view N`), grep `docs/task-router.md` for
   what it touches, then spawn ONE background agent with `isolation: "worktree"`, using
   `references/worker-brief.md` filled in for this issue. Add what you already know (files, the
   pattern to copy, sibling issues that must NOT be fixed here). Wait for the notification; do not
   poll and do not touch the same files.
4. **Read the report.** A PR URL, the gate tail and, for UI work, screenshot paths? No PR → step 7.
5. **Independent gate.** On a worktree of the PR branch, not the worker's word:
   ```sh
   git fetch origin <branch>
   git worktree add <scratch>/verify-N origin/<branch>
   cd <scratch>/verify-N
   # copy the main checkout's .env.local files: the snippet in docs/verification.md
   make lint && make test
   ```
   A branch that only touches docs, skills or `.md` needs no gate (`docs/verification.md`). Then
   `gh pr diff <pr>`: does it stay inside the issue, respect `AGENTS.md` (boundaries, no prose
   comments, strings through the catalogs, `make gen-api` output committed when the API changed)?
   For UI work, Read at least one screenshot the worker reported.
6. **Red → back to the same worker.** `SendMessage` the exact failing output or the review point. It
   keeps its context, which is the point. At most **2 rounds**; a third red → step 7.
7. **Blocked.** Comment on the issue with why (the failing output, or what the worker said), add
   `blocked`, remove `in-progress`, leave any PR open as a draft (`gh pr ready --undo <pr>`), next
   issue. If the blocker is a fact, an account or a decision only a person has, add `need-human`
   instead of `blocked` and say in the comment exactly what is needed.
8. **Green.**
   - `review` mode: tell the user the PR, what it changes and the screenshot paths, and **wait** for
     an OK. Don't start the next issue on a stale `main`.
   - `auto` mode, or after the OK: `gh pr checks <pr>` green, then
     `gh pr merge <pr> --squash --delete-branch`. `Closes #N` in the body closes the issue; check it
     did (`gh issue view N --json state`).
9. **Clean up.** Remove `in-progress`; in the verify worktree `make stop && make clean-worktree`, then
   `git worktree remove --force <scratch>/verify-N` and `git worktree prune`. Back to step 2.

## Output

A one-line update per issue as it finishes (merged / blocked + why). When the loop ends: a short
table of issue → PR → result, plus the `need-human` issues still open and what each one waits for.

## Rules

- The orchestrator never edits repo files: every change goes through a worker.
- Never merge on the worker's claim alone: the gate is re-run on the PR branch.
- Never `--admin`, never force-push, never merge a PR whose checks are red on GitHub.
- Never pick a `need-human` issue. A person removes the label once they have supplied what it asks.
- A worker fixes **its** issue. A bug found in passing becomes a comment or a new issue, not scope
  creep in the PR.
- A worker never runs `make migrate` or `make test-e2e`, and never calls a route that spends paid
  credit or sends mail to prove a change (`AGENTS.md` → Validation Commands).

## Validation

```sh
gh issue list --label "<label>" --state all --json number,state,labels
gh pr list --state merged --search "Closes in:body" --limit 20
git worktree list   # no leftover verify-* worktrees
```
