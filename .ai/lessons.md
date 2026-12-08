# Lessons

Institutional memory of mistakes worth not repeating. A lesson is three lines: the trap as its
heading, one line of symptom — how it is recognised in the wild — and one line of fix. An id is a
permanent address cited from code, tests and specs; `L-004` has never existed and is not to be
invented. Whatever narrative a lesson once carried lives in the spec that introduced it, under
`.ai/specs/implemented/`, and in `git log -S`.

## L-001 — Doctrine attributes on domain entities
**Symptom:** an `#[ORM\Entity]` or `#[ORM\Column]` on a class under `Domain/`, coupling the domain to the ORM so that replacing the ORM, or moving to read models, becomes a rewrite.
**Fix:** map primitives on a `*Model` class in `Infrastructure/Persistence/Doctrine/` that Doctrine owns, and convert in the repository's `toDomain()` / `toOrm()`.

## L-002 — Controllers must dispatch through the bus
**Symptom:** a handler injected straight into a controller, so Presentation knows Symfony Messenger exists and the bus can no longer be wrapped with logging, validation or an async transport.
**Fix:** inject `CommandBus` / `QueryBus` only; the bus implementations are the single place that talks to Messenger, which also keeps controllers trivially testable.

## L-003 — Cross-context imports
**Symptom:** a `use App\<Other>\…` for an aggregate, repository, value object or an executable Application class (`*Handler` / `*UseCase` / `*Subscriber`) inside another context; deptrac fails the build.
**Fix:** cross a boundary only through the published contract — react to the other context's `Domain/Event/`, or **dispatch** its `*Command`/`*Query` through the bus, importing the message and never the handler; messages carry primitives and shared identifier VOs only.

## L-005 — Refresh-token rotation
**Symptom:** `/auth/refresh` returning the same refresh token, or `single_use: false` in `config/packages/gesdinet_jwt_refresh_token.yaml` — a leaked token is then a permanent, undetectable backdoor.
**Fix:** every successful refresh issues a new token and revokes the previous one in the same transaction; keep `single_use: true`, and treat reuse of a revoked token as a security event that logs the user out everywhere.

## L-006 — Persistence Model pattern, not custom DBAL types for value objects
**Symptom:** a `TypeError` when Doctrine hydrates a domain entity whose properties are value objects — PHP 8.4 lazy ghosts enforce typed property assignment strictly, and a custom `Type` per VO does not save it.
**Fix:** give every aggregate a `<Aggregate>Model` holding only primitives and build the value objects in `toDomain()`; no `dbal.types` registration is needed for a value object (platform types are a separate, permitted case — L-013).

## L-007 — Repository alias in the context's own services.yaml
**Symptom:** a context's repository alias declared in the global `config/services.yaml`, which then defines context internals instead of only importing them.
**Fix:** wire it in `src/<Context>/Infrastructure/Symfony/Resources/config/services.yaml` and add an `imports:` entry for that file, so each context's DI stays encapsulated.

## L-008 — HTTP security guards do not apply to console commands
**Symptom:** a use case protected only by a controller's `#[IsGranted]` and therefore unguarded from `bin/console` — the Security component fires for HTTP requests alone, and `kubectl exec` is that path in production.
**Fix:** enforce the role inside the use case itself (look up the acting user, throw a typed domain exception); guard a dangerous command with an injected `#[Autowire('%kernel.environment%')]` checked against an **allowlist** (`in_array($env, ['dev','test'], true)`), never `'prod' === $env`.

## L-009 — Cross-context `*Model` imports are allowed at the persistence boundary
**Symptom:** a read model needing another context's rows with no legal import, or `Cannot generate lazy ghost … is final` from a `*Model` someone made `final`.
**Fix:** import the other context's `*Model` only in a `Doctrine*Repository` or in a `*Model` mapping a cross-context `#[ORM\ManyToOne]`; keep `*Model` non-final, add a `deptrac.yaml` `skip_violations` entry per coupled class, and filter reads with `IDENTITY(x.assoc)` so read repositories stay import-free.

## L-010 — A merge event cannot tell you a spec is finished
**Symptom:** a spec archived when its first PR merged, leaving the work still owed looking for its spec in an empty `.ai/specs/`. The merging diff says which spec was *added*; completeness is a fact the implementing run has and no signal at merge time holds.
**Fix:** the spec carries its own `## Delivery` ledger naming its branch; `/archive-spec` ticks it and archives only when nothing is left unticked — a reviewed commit on the PR, never a side effect of merging.

## L-011 — An oversized branch degrades quality without ever failing
**Symptom:** a big branch that lints and passes while returning worse work. The final `/code-review` and the implementer's own context scope to what they must read, so growing it degrades both at once and every gate stays green while it happens.
**Fix:** bound each session by the phase it is given — one fresh implementer per spec phase, each phase cut to what one session can read and build; a second spec exists only for a deployment seam (`references/delivery-units.md` in the engineering-loop plugin's `spec-writing` skill).

## L-012 — Re-declaring a service id REPLACES its definition, arguments and all
**Symptom:** "cannot autowire an `array`" across scores of unrelated functional tests, or a Redis client dialling localhost — after a service id was re-declared elsewhere to add `public: true` or one argument. Dev compiles fine, because an unreferenced private service is inlined away.
**Fix:** expose a service to tests under a *new* id (`test.my_thing: { alias: Real\Service, public: true }`), and put explicit arguments for an `App\`-scanned class in `config/services.yaml` **after** the `App\` block, never in an imported context file.

## L-013 — Platform DBAL types are allowed; register `types` AND `mapping_types`
**Symptom:** `Unknown database type <type> requested` from `migrate-diff`, or a phantom `ALTER … TYPE <type>` re-proposed on every diff forever because the rendered declarations of the two sides disagree.
**Fix:** register both `dbal.types` (binding, hydration) and `dbal.mapping_types` (introspection); never render a length modifier in `getSQLDeclaration()` — it belongs in the hand-written migration; assert on `createSchemaManager()->introspectTable()`, which a round-trip test cannot do.

## L-014 — `migrate-diff` proposes dropping every partial index and hand-named constraint
**Symptom:** a generated migration proposing `DROP INDEX` / `DROP CONSTRAINT` on tables your change never touched — Doctrine cannot introspect a partial index, and those indexes are business-rule enforcement (BR-U04) that no test misses, because they fire only under concurrency.
**Fix:** read every diff line by line and delete what you did not ask for; silence a *nameable* index by declaring it as `#[ORM\Index]` / `#[ORM\UniqueConstraint]` with the same name and columns; add a `NOT NULL` column to a populated table nullable → backfill → `SET NOT NULL`, unless it carries a `DEFAULT`, which is O(1) on PG ≥ 11.

## L-015 — A table with no ORM metadata needs a `schema_filter` entry, in the same commit
**Symptom:** every `migrate-diff` from then on proposing `DROP TABLE` for an unmapped table (a Messenger queue, a scratch table) — on unrelated branches, weeks later, to someone who has no idea why it is there.
**Fix:** add it to `doctrine.dbal.schema_filter`'s negative lookahead in the same commit; the gate is "the diff mentions no `<table>`", never "the diff is empty" (L-014), and pin the filtered table's shape with an introspection test, because `schema:validate` no longer sees it.

## L-016 — `MapQueryString` fails validation with 404; `MapRequestPayload` uses 422
**Symptom:** an invalid query parameter answered `404`, indistinguishable from "no such endpoint", with the wrong status shipped into the committed `openapi.json` and the generated TS client.
**Fix:** pass it explicitly on every attribute — `#[MapQueryString(validationFailedStatusCode: Response::HTTP_UNPROCESSABLE_ENTITY)]`.

## L-017 — A deptrac whose parser predates PHP 8.4 skips a file it cannot parse and still reports `Violations 0`
**Symptom:** `Syntax Error on File …` lines in the deptrac step, each at `new X()->y()` or a property hook, while the step exits 0 — the file contributes no edges, so a boundary violation inside it passes CI unseen.
**Fix:** keep `deptrac/deptrac` at `^4.7` or later, whose parser reads PHP 8.4; one `Syntax Error on File` line in that step is a toolchain regression to fix, never a file to rewrite around.

## L-018 — A merged migration is immutable; editing one diverges deployed databases in silence
**Symptom:** `migrations:status` reporting "New 0, already at latest version" while production serves `column … does not exist` — Doctrine records a version by class name and never re-reads it, so an edit reaches fresh databases and no deployed one.
**Fix:** never edit, rename or delete a migration that exists on `main`; a correction gets a **new** migration transforming the old state into the new one, which `ops/ci/check-migrations-append-only.sh` enforces per PR. Where it already happened, apply the missing statements by hand in one transaction — never `schema:update --force` (L-014).

## L-019 — DBAL matches a foreign key structurally, never by name
**Symptom:** an FK re-proposed for dropping on every diff. The cause is a model mapping the column as a plain scalar, so metadata declares no association and DBAL builds no constraint for the desired schema — not the constraint's hand-written name, which the comparator never looks at.
**Fix:** map the column as an `#[ORM\ManyToOne]` with the same `onDelete`; a hand-named FK backed by a mapped association on the same column is stable, and only an FK with no association belongs on a delete-it-from-every-diff list.

## L-020 — `#[ORM\Index]` cannot express `DESC`, and does not need to
**Symptom:** a migration creating `(owner_id, created_at DESC, id DESC)` beside a model declaring the same columns without qualifiers, read as a mismatch and then "fixed".
**Fix:** leave it — `Schema\Index` holds no per-column direction, so declaring name and columns is exactly what stops the comparator re-proposing the index (L-014), and the direction lives only where Postgres reads it.

## L-021 — An index can make an ordering accidental, so a mutation survives *deterministically*
**Symptom:** deleting the `id DESC` tiebreaker from an `ORDER BY` and the test still passing on every run, because a backward index scan supplies that order for free. The assertion is measuring the plan, which is not a property of the code under test; more rows do not help.
**Fix:** when the *clause* is what must be guaranteed, build the read as a `QueryBuilder`-returning method and assert its `getDQL()` — no database, no planner — keeping the semantic result-order test beside it for the claim it can make.

## L-022 — `SlidingWindowLimiter::consume(0)` always reports `accepted: true`
**Symptom:** a shared-budget pre-check that never refuses, and no test tells it from a working one — `reserve()`'s `if (0 === $tokens)` branch returns early with `$accepted` hard-coded `true`, never reaching the comparison. The remaining count in the same object is truthful.
**Fix:** a non-consuming pre-check reads `getRemainingTokens() < 1`, never `!isAccepted()`.

## L-023 — `UPDATE … WHERE id IN (SELECT … LIMIT n FOR UPDATE SKIP LOCKED)` can claim more than `n`
**Symptom:** a batch claim taking 3 rows in the dev container and 4, 6 or 8 on CI. A plan that re-executes the sublink per candidate row slides the `LIMIT` window forward over rows this command already updated; every symptom points at the runner and none of them is the cause.
**Fix:** put the locking SELECT in a **CTE** and join it — `WITH claimed AS (SELECT … LIMIT :n FOR UPDATE SKIP LOCKED) UPDATE t … FROM claimed c WHERE t.id = c.id`. Postgres never inlines a CTE carrying `FOR UPDATE`, so it is materialised and evaluated once under every plan.

## L-024 — Doctrine cannot see a CHECK constraint, so nothing but a test notices when one disappears
**Symptom:** rows a CHECK used to refuse silently being accepted, with `migrate-diff` quiet, `schema:validate` green and every test passing — the comparator never generates a CHECK, never reports one as drift, and the first sign is data no code path can explain.
**Fix:** hand-write it, `NOT VALID` then `VALIDATE CONSTRAINT`; give a discriminated table a value constraint plus one arm **per value**, so adding a value means re-adding every arm; pin it with a raw-SQL test asserting the constraint *name*, each probe inside a `SAVEPOINT`.

## L-025 — A rule nothing measures cannot bind, however clearly it is written
**Symptom:** a bound written as prose ("keep a unit to 1-3 phases", "no *and* in its name") broken by the very next run that had read it — every test in it is qualitative, and none of them can return false.
**Fix:** give the bound an exit code, keep the number in one variable rather than in prose, and have the caller that must not exceed it run the check itself, at the moment the number is real and the work can still change.

## L-026 — Moving a stack across a squash merge: the parent pointer advances, and ancestry cannot test arrival
**Symptom:** `could not apply <squash: A>` on the second branch of a cascade, or a guard that refuses the first branch it ever sees; a squash replaces the branch's commits, so `merge-base --is-ancestor` is false by construction. Disjoint-file stacks hide both — patch-id de-duplication rescues the broken form by luck.
**Fix:** rebase the next branch with `git rebase --onto origin/main <old-parent-sha>`, persist the new parent pointer immediately, lease `--force-with-lease` against the sha last **published**, test arrival by tree equality (`git diff --quiet <sha> origin/main`), and test supersession *before* the rebase.

## L-027 — A mitigation that targets the wrong store is indistinguishable from a working one
**Symptom:** a cache flush before a test run, with a careful comment and a plausible mechanism, that cannot work because that store was created seconds earlier and holds nothing — the failure it prevents happens anyway, and the store actually holding the state was never located.
**Fix:** a mitigation whose failure mode is "the thing it prevents happens anyway" needs a test reproducing the original failure with the mitigation in place; failing that, remove the collision instead of chasing the mechanism (e.g. make the limit an env var the test stack sets out of reach).

## L-028 — A session cannot observe its own context, so a token budget in its prompt bounds nothing
**Symptom:** sessions told "your context budget is 150,000 tokens; hand over as you approach it" recording peaks far above it, and not one handing over — Claude Code exposes no token count to the model, so the instruction was unobservable rather than disobeyed.
**Fix:** bound a session by what it is **given** — one spec phase, whose tick is read back when the session exits — not by what it is told; treat a context reading as post-hoc evidence that the phase was cut too large, and put a machine check beside every self-report.

## L-029 — `local a="$1" b="$a"` reads `$a` from the caller, and under `set -u` it aborts the script
**Symptom:** `a: unbound variable` pointing at the very line where `a` is plainly being set. Bash expands every argument to `local` before the builtin runs, so the second assignment reads whatever `a` the *caller's* scope holds, and nothing in the failure names the line.
**Fix:** one `local` per variable whenever a later assignment reads an earlier one — `local a="$1"` then `local b="$LOCK/$a"`, always. The same applies to `declare`, `export` and `readonly`.

## L-030 — A regression case that two absent values satisfy passes green against the code it was written to catch
**Symptom:** an assertion that a file's contents changed, or that two recorded ids differ, reporting green on the pre-change code — because neither value exists, which is exactly the state that code leaves. The suite's output cannot tell this from a real pass.
**Fix:** put a non-emptiness assertion beside every assertion of a *change* (`[ -n "$before" ]`, `assertNotNull`), and run each new regression case against the pre-change code before believing it. A case that has never been red has never been tested.

## L-031 — `git worktree add` writes `.git/config`, and git takes that lock optimistically
**Symptom:** exit **255** with `could not lock config file` when two adds race in the same second, and a naive retry then failing on `a branch named 'x' already exists` — the loser's branch survives the failure, and the error names nothing about concurrency.
**Fix:** serialise anything that writes `.git/config` from more than one process — `git worktree add`, `git branch --set-upstream-to`, `git remote set-url`, any `git config` write — behind an external lock. **Ref** writes need none; git locks those per ref.

## L-032 — Behind a proxy, the standalone Next server's `request.nextUrl.origin` is its listen address
**Symptom:** a Route Handler's 302 sends the browser to `http://0.0.0.0:3000/…` (`ERR_CONNECTION_REFUSED`) in the pod, while every test passes — tests build `new NextRequest('http://app.local/…')`, but the server rebuilds `nextUrl` from `HOSTNAME`/`PORT` rather than `Host`, on the plain HTTP the proxy terminates to.
**Fix:** redirect with a relative `Location` (`new NextResponse(null, { status: 302, headers: { Location: path } })`), which the browser resolves against the URL it actually requested; never `NextResponse.redirect(new URL(path, request.nextUrl.origin))` from a handler.

## L-033 — `json_encode([])` is `[]`, and an API that validates the envelope's type refuses it
**Symptom:** a third-party API answers `400 … Expected: object, given: array` for a request whose body is an optional-and-empty map; `json_decode('{}', true) === json_decode('[]', true)`, so a test asserting the decoded body cannot see it.
**Fix:** cast an outgoing JSON body to an object at the boundary (`'json' => (object) $body`), and assert the raw bytes, never the decoded form.

## L-034 — php-cs-fixer prints `Syntax Error on File`, SKIPS the file, and still exits 0
**Symptom:** `make lint` prints `Syntax error, unexpected T_OBJECT_OPERATOR` / `unexpected '{', expecting ';'` lines naming files the branch never touched, each at PHP 8.4-only syntax — property hooks, `new Foo()->method()` — while `php -l` passes every one and **the target exits 0**. It is intermittent; the same tree reports a dozen one run and none the next.
**Fix:** read the exit code, never the error text — those files were **skipped**, so a green run can hide unchecked files (L-017 is the same failure in deptrac). Check a tree properly with `php vendor/bin/php-cs-fixer fix --dry-run --sequential --using-cache=no` in the api container; never edit the named files.

## L-035 — Two files whose names differ only by case are one file on macOS, and Vitest resolves the wrong one
**Symptom:** a test that imports `./StageRail` gets the helper `stageRail.ts` instead of the component `StageRail.tsx` beside it, because the host's APFS volume — bind-mounted into every gate container — is case-insensitive. Git and CI's Linux runner keep both, so the same tree is green in CI and red locally.
**Fix:** never put two files in one directory whose names differ only by case; name a pure helper for what it returns (`stageSteps.ts` beside `StageRail.tsx`). `git ls-files | tr A-Z a-z | sort | uniq -d` lists any collision already in the tree.

## L-036 — A test that leaves an async transition pending keeps `isPending` true in every later test of the file
**Symptom:** a Vitest + RTL test whose button stays disabled by a `useTransition` flag although its own action already settled — red only after another test in the same file mocked an action with `new Promise(() => undefined)`. React 19 entangles every pending async transition in one module-global scope, so a promise that never settles outlives its unmount.
**Fix:** never mock an awaited action with a promise that cannot settle; hand the test a deferred (`new Promise((resolve) => (land = resolve))`) and settle it inside `act()` before the test ends.

## L-037 — A regex over binary input can exhaust PCRE's JIT stack, and `preg_match_all()` then reads as "no match"
**Symptom:** a scan of a binary buffer (an inflated PDF stream, an archive) returns nothing for input whose text is plainly there: a long run of one byte makes a backtracking repeated group exhaust the JIT stack, `preg_match_all()` returns `false`, and a truthiness check reads that as zero matches. An unrelated change to the input turns it red.
**Fix:** make a repeated group possessive (`*+`) wherever giving bytes back cannot produce a match, and check `preg_last_error_msg()` when a scan of binary input finds nothing.

## L-038 — Kubernetes injects `<SERVICE>_PORT=tcp://…` into every pod, and an image that reads env overrides crashes on it
**Symptom:** a third-party image crash-loops in the cluster only, e.g. `invalid overriding value 'tcp://10.43.x.x:80' from API_PORT` — a Service named `api` makes kubelet set `API_PORT` in every pod of the namespace, and the image reads it as its own flag. Compose sets no such variables, so every local and CI stack stays green.
**Fix:** set `enableServiceLinks: false` on the pod spec of any third-party image that maps env vars onto its flags, and assert it in the chart's test.

## L-039 — Under `buffer: false`, an HTTP error body is gone before the error handler reads it
**Symptom:** a third-party 400 escapes the adapter as Symfony's `TransportException` ("Cannot get the content of the response twice") instead of the adapter's own typed error, so a refusal is never classified. `HttpExceptionTrait`'s constructor streams a JSON error body to build its message, and an unbuffered response cannot be read again.
**Fix:** an HTTP adapter that must read error bodies never sends `buffer: false`; it enforces its size ceiling while streaming the buffered response, and reads the body once, through a helper that returns `''` rather than throw.

## L-040 — The local gate stack loads `.env.local`, so a live key there reaches the test kernel
**Symptom:** a functional test calls a real paid or mail-sending service while CI stays silent. The local gate's api container runs with `APP_ENV=dev`, so dotenv loads `.env.local` and its live key although the kernel boots as `test`; CI has an empty key.
**Fix:** switch the real adapter off for the whole suite with a parameter override in `config/services_test.yaml`, which is keyed off the kernel environment both stacks agree on. Never rely on an env var being empty under test.

## L-041 — An in-place rewrite of a single-file bind mount leaves the test container reading nothing
**Symptom:** after `sed -i` (or an editor's save-by-rename) on a file the test stack mounts as a single FILE, a test reading it in the running api container fails with "… is unreadable". The rename gives the path a new inode, and the container's mount still points at the old, now-unlinked one.
**Fix:** edit such files in place (the Edit tool, `>` redirection, never `sed -i`); when a container already shows one as unreadable, `docker rm -f` the worktree's api test container and re-run the gate.

## L-042 — A fixture written with a bare `tempnam()` outlives the run and starves later ones
**Symptom:** a large-fixture test fails with a count that changes every run (`Failed asserting that 116177 is identical to 200000`), or the CI runner stalls — tens of thousands of `tempnam(sys_get_temp_dir(), …)` files filled a RAM-backed `/tmp`, so big fixtures were written truncated.
**Fix:** a test writes temporary files only through one helper whose per-process directory is removed at exit, and a test fails any bare `tempnam()` under `tests/`.

## L-043 — A word list in code decides meaning only for the phrasings it holds
**Symptom:** a date, a category or an intent said in a form the code's weekday, month, keyword or stem lists lacked is lost silently, or two different things sharing a first word fold into one; each miss is "fixed" by adding more words, in one language.
**Fix:** the model returns the meaning as a structured or closed-list field in the call it already makes; code checks formats and does arithmetic. No natural-language list, regex or map, and no test words that simulate one.

## L-044 — A jsonb column read back with its keys reordered makes every save rewrite every row
**Symptom:** a save that changed one field issues an UPDATE per child row, and a large test runs out of memory, because Postgres `jsonb` returns an object with its keys reordered, `!==` sees a change, and the test kernel's Doctrine debug logger keeps every query.
**Fix:** compare a row's JSON with its keys sorted (lists keep their order) and write the row only when its content changed.

## L-045 — A test that waits out a production deadline pays it in full on every run
**Symptom:** a handful of lock or timeout tests taking 10 s each — a large share of a suite's time — because they hold a resource until the code under test gives up, and the deadline is a constant.
**Fix:** a deadline a test waits out is a container parameter; `services_test.yaml` shortens it (`app.<context>.<thing>_deadline_seconds: 2`). Never `sleep()` in a test to cross a deadline.
