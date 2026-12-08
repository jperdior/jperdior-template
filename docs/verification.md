# Verification: the local gates and the per-worktree stacks

The rules — which gate to run when, and the Pre-PR gate — are in the root `AGENTS.md` → Validation
Commands. This is how the gates select what they run, what `make lint-rules` checks, and how the
per-worktree stacks behave.

## The local gate proves the diff; CI proves the tree

`make lint` and `make test` run the slice of each suite the branch reaches. CI
(`.github/workflows/ci.yml`) runs every suite whole on its own path filters. A local gate costs what
the change costs, and everything it prints is about code the branch touched.

`ops/scripts/gate-scope.sh` measures the diff on the host, from `git merge-base $BASE HEAD` to the
working tree plus untracked files, so uncommitted work counts and the gate proves what is about to be
committed. `BASE` defaults to `origin/main`; a branch stacked on another passes `BASE=origin/<branch>`.
`.md` files select nothing — `lint-rules` reads every one on every run. Each gate prints the slice it
ran, or `skipped` and exits 0 when it has nothing to prove. `SCOPE=all` runs every gate whole.

| Gate | Runs on |
|---|---|
| PHPStan, php-cs-fixer (`lint-api`, `lint-fix`) | the changed `apps/api/{src,tests}` PHP files |
| deptrac | the whole graph, when `apps/api/src` PHP changed |
| PHPUnit (`test-api`) | the Unit + Functional tests of every bounded context the diff reaches — see below |
| shared kernel (`lint-shared-kernel`, `test-shared-kernel`) | the whole package, when it changed |
| tsc (`lint-web`) | each JS workspace whose files changed, or that imports a changed package |
| ESLint (`lint-web`) | the changed files of `apps/web` and `apps/admin` |
| Vitest (`test-web`) | `vitest related` per workspace: the tests whose import graph reaches a changed file, plus the web mirror tests that name a changed API file |
| ShellCheck (`shellcheck`) | the changed scripts under `ops/`, `scripts/` and `tests/` |
| `lint-rules` | the whole tree |
| `build-web` | the whole app, when the app or a package it imports changed |

A bounded context is reached by a change to its `src/<Context>/` or `tests/{Unit,Functional}/<Context>/`
files. `config/` and `src/Kernel.php` reach `Shared`; `migrations/` reaches `Migrations`. A changed
test double, fixture, support class or template reaches every context whose code names it, and a
changed file outside `apps/api` — the chart, a compose overlay, the web catalogues — reaches the tests
that name it.

A change to a tool's own inputs runs that tool whole: `composer.lock`, `phpstan.dist.neon`,
`.php-cs-fixer.dist.php`, `deptrac.yaml`, `phpunit.xml.dist`, `.env.test`, `tests/bootstrap.php`,
`FunctionalTestCase.php`, `pnpm-lock.yaml`, and a workspace's `package.json`, `vitest.config.*`,
`eslint.config.*` or `tsconfig*.json`. No merge-base with `BASE` runs everything.

`make test-api ARG="--filter …"` runs exactly `ARG`, whatever the diff.

What a green local gate leaves to CI:

- a caller in an untouched file broken by a changed signature — PHPStan and ESLint read only the
  changed files;
- the consumers of a `Shared` change — `Shared`'s own tests run locally, the contexts that use it in CI;
- a mirror test that builds the path it reads at runtime, and so names no file.

A red CI job on a green local gate is one of those three: fix it on the branch.

`tests/ops/gate-scope.test.sh` pins what each selector prints for each kind of change; CI runs it in
the `static-checks` job, since CI never calls `gate-scope.sh` itself.

## `make lint-rules` and the static checks

`lint-rules` runs on the host, in plain bash — the api container mounts no `.git` and no `.ai/` — so
its scripts are POSIX text tooling only (`ops/AGENTS.md`). CI's `static-checks` job runs the same
scripts on every PR, gated on no path filter.

| Script | Asserts |
|---|---|
| `ops/ci/check-business-rules-index.sh` | every `BR-` id is declared once, in the file its prefix names (`.ai/business-rules.md` → Where a rule lives), matches the inventory pinned in the script, and every citation outside migrations and specs resolves; every lesson id heads exactly one `## L-0NN` section of `.ai/lessons.md` |
| `ops/ci/check-agents-size.sh` | the root `AGENTS.md` and every `AGENTS.md` a sibling `CLAUDE.md` imports stay within 25 600 bytes |
| `ops/ci/check-test-budget.sh` | each suite's test-file count equals its pin in `ops/ci/test-budget.env` |
| `ops/ci/check-migrations-append-only.sh` | (CI only) no migration that exists on `main` is modified, renamed or deleted |

A new rule or lesson adds its id to the inventory in `check-business-rules-index.sh`; a new or removed
test file moves its suite's pin. Both land in the same commit as the change.

## Worktree container workflow

**A new worktree gets the main checkout's `.env.local` files.** They are gitignored, so
`git worktree add` leaves them behind. `.worktreeinclude` lists them, and Claude Code copies them into
the worktrees it creates. Every other path into a worktree copies them right after creating it, from
the worktree root, never overwriting one that exists:

```sh
MAIN="$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")"
for f in .env.local apps/api/.env.local apps/web/.env.local apps/admin/.env.local; do
  [ -f "$MAIN/$f" ] && [ ! -f "$f" ] && cp "$MAIN/$f" "$f"
done
```

The gates split by whether they need a live database:

- **Standalone gates** — `make lint`, `make lint-api`, `make lint-web`, `make test-web`,
  `make build-web`, `make gen-api` — run in ephemeral containers (`docker compose run --rm --no-deps`)
  over the cached per-worktree volumes, so a lint-only or JS-only change never pays for the PHP stack.
- **DB-backed gates** — `make test-api`, `make test`, `make migrate-diff`, `make migrate` — auto-start
  a headless, per-worktree test stack (postgres + api, no host ports) on first use; no `make start`
  needed, and any number of worktrees run it in parallel. `make test-api` boots it only when the diff
  reaches a bounded context.
- **Browser e2e is not a gate.** `make test-e2e` runs by hand against its own disposable stack.

```bash
# From anywhere inside the worktree:
make lint && make test          # the gate, on what the branch changed — parallel-safe, no `make start` needed
SCOPE=all make lint test        # every suite whole, as CI runs them
make test-web                   # JS unit tests only — standalone, no db/api
make lint-web                   # JS typecheck + ESLint only — standalone, no db/api
make up-test                    # (optional) start/refresh the PHP stack explicitly
make stop-test                  # tear down just this worktree's PHP stack (keeps its volumes)
make stop-e2e                   # tear down this worktree's e2e stack (drops its disposable DB)
make reclaim-gate-stacks        # drop THIS checkout's test + e2e stacks + volumes — runs itself when a PR opens
make clean-worktree             # the same, guarded to a linked worktree — run before deleting the worktree
make prune-orphan-stacks        # list per-worktree stacks whose worktree is gone (CONFIRM=1 drops them)
```

`stop-test` and `stop-e2e` keep the cached volumes (`api_vendor`, `composer_cache`, `node_modules`)
that make a repeat gate fast. Both per-worktree Compose project names derive from the worktree's
directory name, so once a worktree is deleted its volumes can no longer be addressed by `make`: run
`make clean-worktree` from inside it first. `.claude/hooks/reclaim-gate-stacks.mjs` runs
`make reclaim-gate-stacks` once a `gh pr create` succeeds, and `make prune-orphan-stacks` finds the
stacks a deleted worktree left behind by their Compose labels.

**Read a crash banner before touching limits.** A `PHP CODE ERROR — NOT OOM` banner in gate output
means the PHP error printed above it is the fix. Raise memory only on `TRUE OOM`; exit code 137 alone
is not OOM (`ops/AGENTS.md` → Test stack crash self-diagnosis). A standalone gate failing on a missing
PHP extension means a stale image: run `make up-test` once.
