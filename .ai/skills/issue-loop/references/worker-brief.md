# Worker brief (template)

Fill the `<...>` slots and pass it as the agent's prompt. The worker sees nothing else, so anything
the orchestrator already knows goes in here.

---

You are implementing GitHub issue #<N> in <repository> (PHP 8.4 + Symfony 7.4 API, Next.js 15
frontends). Read it with `gh issue view <N>`.

## Setup (fresh worktree)
- `git fetch origin main && git checkout -b feat-issue-<N>-<slug> origin/main`. Never base it on the
  branch the worktree started on.
- The `.env.local` files must be there; if one is missing, run the copy snippet in
  `docs/verification.md`.
- Read `AGENTS.md`, grep `docs/task-router.md` for what you touch and read every guide it names;
  build through the skill its Task Router names.

## What I already know
<files involved, the existing pattern to copy, the guide the task-router row names, sibling issues
in the same batch that must NOT be fixed here>

## Constraints
<the ones that bite for this issue, e.g. for UI copy: every user-facing string in
apps/web/messages/*.json via /translate-strings>
- Code carries no prose (`AGENTS.md` → Conventions). Update the doc the surface's task-router row
  names so it describes the code as it now is.

## Verification
- While building: only the targeted tests (`make test-web` on the touched files, `make lint-web`,
  `make test-api ARG="--filter <Test>"`).
- Before the PR: `make lint && make test` once, green. A docs-only change skips it.
- An endpoint change: `make gen-api` and commit the generated files; exercise it with `curl`.
- UI work: screenshots at 390 px and 1440 px of the changed page on the dev stack, saved outside
  the repo. Open every one you report; never describe one you have not looked at.
- Never `make migrate`, `make test-e2e`, or a route that spends paid credit or sends mail.

## Deliver
- Commit in the repo's style, ending with the attribution line from the session.
- Push, `gh pr create` against main, body with `Closes #<N>`, what changed, how it was verified, and
  the PR attribution line.
- Do NOT merge. If you can't do it right — or it needs a fact, account or decision only a person has
  — open no PR and say exactly what is missing.

Report: PR URL, branch, files changed (one line each), the tail of `make lint && make test`, absolute
paths of the screenshots, and doubts.
