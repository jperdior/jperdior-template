PWD := $(shell pwd)
UNAME := $(shell uname)
PROJECT_NAME := jperdior
API_CONTAINER   := api
WORKER_CONTAINER := worker
WEB_CONTAINER   := web
ADMIN_CONTAINER := admin
ENV_FILE := $(if $(wildcard .env.local),.env.local,.env.dist)
DOCKER_COMPOSE := docker compose --env-file $(ENV_FILE) -p ${PROJECT_NAME} -f ${PWD}/ops/docker/docker-compose.base.yml -f ${PWD}/ops/docker/docker-compose.dev.yml
DOCKER_COMPOSE_ASYNC := $(DOCKER_COMPOSE) --profile async
# Headless CI-gate stack: per-worktree project name + no host ports, so lint/test/build
# run in any number of worktrees in parallel without `make start`. See docker-compose.test.yml.
# `tr '+' '-'` guards against worktree dirnames containing `+` (e.g. a stray legacy
# `feat/<slug>` branch, which some tooling renders as `feat+<slug>` on disk) — `+` is not
# a valid Docker Compose project-name character.
TEST_PROJECT_NAME := $(PROJECT_NAME)-test-$(shell echo $(notdir $(PWD)) | tr '+' '-')
DOCKER_COMPOSE_TEST := docker compose --env-file $(ENV_FILE) -p $(TEST_PROJECT_NAME) -f ${PWD}/ops/docker/docker-compose.base.yml -f ${PWD}/ops/docker/docker-compose.test.yml

# Isolated web-e2e stack: dev-shaped (live source mounts + `next dev`) but under its own
# per-worktree project name with no host ports and a disposable DB, so `make test-e2e`
# needs no `make start` and never touches the dev database. See docker-compose.e2e.yml.
E2E_PROJECT_NAME := $(PROJECT_NAME)-e2e-$(shell echo $(notdir $(PWD)) | tr '+' '-')
DOCKER_COMPOSE_E2E_STACK := docker compose --env-file $(ENV_FILE) -p $(E2E_PROJECT_NAME) -f ${PWD}/ops/docker/docker-compose.base.yml -f ${PWD}/ops/docker/docker-compose.dev.yml -f ${PWD}/ops/docker/docker-compose.e2e.yml
EXEC := exec -T

# JS workspace gates run standalone in an ephemeral node container — they need no
# postgres/api, only the cached per-worktree node_modules volumes. `run --rm --no-deps`
# reuses those volumes. js-workspace-install.sh skips `pnpm install` (and its slow
# lockfile supply-chain verification) when the lockfile is unchanged, and the persisted
# corepack_cache volume avoids re-downloading pnpm — so an unchanged tree pays only
# container startup, not a full reinstall, on every lint/test/build.
JS_RUN        := ${DOCKER_COMPOSE_TEST} run --rm --no-deps -T
WEB_INSTALL   := sh /repo/ops/ci/scripts/js-workspace-install.sh web
ADMIN_INSTALL := sh /repo/ops/ci/scripts/js-workspace-install.sh admin

# PHP static-analysis gates (phpstan / php-cs-fixer / deptrac) likewise run standalone in
# an ephemeral api container — they need no postgres, only the cached per-worktree
# api_vendor + api_var volumes. `run --rm --no-deps` overrides the long-running startup
# command (which would create/migrate the DB) with the gate command. PHP_INSTALL is a fast
# no-op once api_vendor is populated; cache:warmup recompiles the dev container XML that
# phpstan's symfony extension reads (kernel compilation needs no DB connection). Only the
# PHP *test* gates (phpunit) need a live DB, hence `up-test`.
PHP_RUN       := ${DOCKER_COMPOSE_TEST} run --rm --no-deps -T ${API_CONTAINER}
PHP_INSTALL   := composer install --no-interaction --no-progress && php bin/console cache:warmup

# The gates prove what the branch changed and leave the whole suites to CI, which runs every one of them
# on its own path filters. ops/scripts/gate-scope.sh measures the diff from `git merge-base $(BASE) HEAD`
# to the working tree and names, per tool, the slice it reaches; each gate target skips, runs that slice,
# or runs whole. `SCOPE=all` makes every gate run whole. docs/verification.md has the rules.
BASE       ?= origin/main
SCOPE      ?= changed
GATE_SCOPE := sh ops/scripts/gate-scope.sh

# One command inside a JS workspace of the ephemeral web/admin container: `${JS_IN} <web|admin> <dir> cmd...`.
# The command arrives as argv and no shell re-parses it, so a path like `app/[locale]/(app)/page.tsx`
# reaches the tool intact. `=`, not `:=`: the `$$` must survive to the recipe.
JS_IN = sh -c 'sh /repo/ops/ci/scripts/js-workspace-install.sh "$$1" && cd "/repo/$$2" && shift 2 && exec "$$@"' sh

# ShellCheck runs in its own image: one read-only bind mount, no volumes, no network. Both locale
# variables are set because the scripts carry em-dashes and shellcheck aborts on a non-ASCII source line
# without a UTF-8 locale; `--format=gcc` (on the target) never prints the source line at all.
SHELLCHECK := docker run --rm -e LC_ALL=C.UTF-8 -e LANG=C.UTF-8 -v "$(PWD):/repo:ro" -w /repo koalaman/shellcheck-alpine:stable shellcheck

.EXPORT_ALL_VARIABLES:

.PHONY: help test lint lint-rules shellcheck reclaim-gate-stacks clean-worktree prune-orphan-stacks _assert-linked-worktree
help: ## Show this help
ifeq ($(UNAME), Linux)
	@grep -P '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | sort | \
		awk 'BEGIN {FS = ":.*?## "}; {printf "\033[36m%-22s\033[0m %s\n", $$1, $$2}'
else
	@awk -F ':.*##' '$$0 ~ FS {printf "%22s%s\n", $$1 ":", $$2}' \
		$(MAKEFILE_LIST) | grep -v '@awk' | sort
endif

# ----- Init (first-time setup) -----

init: ## Bootstrap a fresh clone: copy .env.local, patch /etc/hosts, install skills
	@[ -f .env.local ] || cp .env.dist .env.local
	@sh ops/scripts/init-hosts.sh
	@sh scripts/install-skills.sh --target claude
	@echo ""
	@echo "Setup complete. Run 'make start' to build and start the stack."

# ----- Lifecycle -----

start: _ensure-volume-mountpoints build up wait ## Build, start, and wait until web/api/admin serve HTTP

start-logs: start logs ## Same as `make start`, then tail logs

_ensure-volume-mountpoints: ## Pre-create Docker named-volume mount points as the host user
	@mkdir -p node_modules apps/web/.next apps/admin/.next apps/api/config/jwt \
	          .pnpm-store \
	          apps/web/node_modules apps/admin/node_modules \
	          packages/api-client-ts/node_modules packages/ui-react/node_modules \
	          packages/auth-server-ts/node_modules \
	          apps/api/vendor apps/api/var apps/api/public/bundles

build: ## Build all container images
	@${DOCKER_COMPOSE} build

up: ## Start containers in the background
	@${DOCKER_COMPOSE} up -d

wait: ## Block until web, api and admin respond over HTTP
	@TRAEFIK_PORT=$$(grep -s '^TRAEFIK_PORT=' $(ENV_FILE) | cut -d= -f2-) \
	 sh ops/scripts/wait-for-stack.sh

stop: ## Stop and remove containers
	@${DOCKER_COMPOSE} down --remove-orphans

restart: stop start ## Restart the stack

# ----- Headless CI-gate stack (parallel-safe, no host ports, per-worktree) -----

up-test: _ensure-volume-mountpoints ## Start the headless PHP test stack (postgres + api); installs deps; no host ports
	@${DOCKER_COMPOSE_TEST} up -d --build postgres api
	@sh ops/scripts/wait-for-test-stack.sh

stop-test: ## Stop and remove this worktree's headless test stack
	@${DOCKER_COMPOSE_TEST} down --remove-orphans

start-async: ## Start full stack + RabbitMQ + worker (set MESSENGER_TRANSPORT_DSN in .env.local first)
	@${DOCKER_COMPOSE_ASYNC} up -d
	@${DOCKER_COMPOSE_ASYNC} logs -f --tail=100

logs: ## Tail container logs
	@${DOCKER_COMPOSE} logs -f --tail=100

logs-ci: ## Dump container logs without following (for CI failure output)
	@${DOCKER_COMPOSE} logs --tail=300

ps: ## Show container status
	@${DOCKER_COMPOSE} ps

traefik: ## Open Traefik dashboard in the browser
	@open http://localhost:8080 2>/dev/null || xdg-open http://localhost:8080

# ----- Shells -----

api-shell: up-test ## Open a shell inside the API container (headless test stack)
	@${DOCKER_COMPOSE_TEST} exec ${API_CONTAINER} sh

worker-shell: ## Open a shell inside the worker container (requires make start-async)
	@${DOCKER_COMPOSE_ASYNC} exec ${WORKER_CONTAINER} sh

db-shell: up-test ## Open a psql shell (headless test stack)
	@${DOCKER_COMPOSE_TEST} exec postgres psql -U $${POSTGRES_USER:-app} $${POSTGRES_DB:-app}

# ----- Composer -----

composer-install: up-test ## composer install inside the API container
	@${DOCKER_COMPOSE_TEST} ${EXEC} ${API_CONTAINER} composer install

composer-require: up-test ## make composer-require PACKAGE=vendor/pkg
	@${DOCKER_COMPOSE_TEST} ${EXEC} ${API_CONTAINER} composer require ${PACKAGE}

# ----- Database / Doctrine -----

migrate: up-test ## Run pending migrations
	@${DOCKER_COMPOSE_TEST} ${EXEC} ${API_CONTAINER} php bin/console doctrine:migrations:migrate --no-interaction

migrate-diff: up-test ## Generate a migration diff against current entities
	@${DOCKER_COMPOSE_TEST} ${EXEC} ${API_CONTAINER} php bin/console doctrine:migrations:diff

db-create: up-test ## Create the database
	@${DOCKER_COMPOSE_TEST} ${EXEC} ${API_CONTAINER} php bin/console doctrine:database:create --if-not-exists

db-reset: up-test ## Drop and recreate the database (DANGEROUS)
	@${DOCKER_COMPOSE_TEST} ${EXEC} ${API_CONTAINER} php bin/console doctrine:database:drop --force --if-exists
	@${DOCKER_COMPOSE_TEST} ${EXEC} ${API_CONTAINER} php bin/console doctrine:database:create
	@${MAKE} migrate

# ----- Tests -----

test: test-shared-kernel test-api test-web ## Test what the branch changed (SCOPE=all: every suite)

test-shared-kernel: _ensure-volume-mountpoints ## PHPUnit for packages/shared-kernel-php when the branch touches it — standalone, no postgres
	@scope=$$(${GATE_SCOPE} shared-kernel) || exit 1; \
	if [ -z "$$scope" ]; then echo "test-shared-kernel: skipped — package unchanged vs $(BASE)"; exit 0; fi; \
	${PHP_RUN} sh -c 'cd /app/packages/shared-kernel-php && composer install --no-interaction --no-progress && php vendor/bin/phpunit'

# ARG is an explicit selection and wins over the diff: `make test-api ARG="--filter SignUp"` runs exactly
# that. Without it the gate runs the Unit and Functional tests of every bounded context the diff reaches,
# and boots the stack only when there is one to run. Decided at parse time because ARG can carry quotes.
# Unit runs as one PHPUnit process and Functional as one process per bounded context, so a run over many
# contexts never outgrows PHP's memory_limit in one process.
ifneq ($(strip $(ARG)),)
test-api: up-test
	@${DOCKER_COMPOSE_TEST} ${EXEC} ${API_CONTAINER} php vendor/bin/phpunit ${ARG}
else
test-api: _ensure-volume-mountpoints ## PHP unit + functional tests of the contexts the branch touches (ARG="..." runs exactly ARG)
	@scope=$$(${GATE_SCOPE} phpunit) || exit 1; \
	case "$$scope" in \
	  '') echo "test-api: skipped — no bounded context changed vs $(BASE)"; exit 0 ;; \
	  ALL) echo "test-api: every test"; set --; \
	       scope=$$(cd apps/api/tests/Functional && ls -d */ | tr -d '/') ;; \
	  *) contexts=$$(echo $$scope | tr ' ' '|'); echo "test-api: $$contexts"; \
	     set -- --filter "/^App.Tests.Unit.($$contexts)[^A-Za-z0-9_]/" ;; \
	esac; \
	$(MAKE) --no-print-directory up-test \
	  && ${DOCKER_COMPOSE_TEST} ${EXEC} ${API_CONTAINER} php vendor/bin/phpunit --testsuite Unit "$$@" \
	  && for ctx in $$scope; do \
	       [ -d "apps/api/tests/Functional/$$ctx" ] || continue; \
	       echo "test-api: Functional $$ctx"; \
	       ${DOCKER_COMPOSE_TEST} ${EXEC} ${API_CONTAINER} php vendor/bin/phpunit --testsuite Functional \
	         --filter "/^App.Tests.Functional.$$ctx[^A-Za-z0-9_]/" || exit 1; \
	     done
endif

test-unit: up-test ## Run PHP unit tests only
	@${DOCKER_COMPOSE_TEST} ${EXEC} ${API_CONTAINER} php vendor/bin/phpunit --testsuite Unit ${ARG}

test-functional: up-test ## Run PHP functional tests only
	@${DOCKER_COMPOSE_TEST} ${EXEC} ${API_CONTAINER} php vendor/bin/phpunit --testsuite Functional ${ARG}

# `vitest related` runs the tests whose import graph reaches a changed file; gate-scope adds the mirror
# tests that read an API file by path, which no import graph reaches.
test-web: _ensure-volume-mountpoints ## JS unit tests related to what the branch changed (packages + web + admin) — standalone, no postgres/api
	@set -f; \
	for ws in packages/auth-server-ts packages/api-client-ts apps/web apps/admin; do \
	  scope=$$(${GATE_SCOPE} vitest:$$ws) || exit 1; \
	  case $$ws in apps/admin) svc=${ADMIN_CONTAINER} kind=admin ;; *) svc=${WEB_CONTAINER} kind=web ;; esac; \
	  case "$$scope" in \
	    '') echo "test-web: $$ws skipped — nothing it imports changed vs $(BASE)" ;; \
	    ALL) echo "test-web: $$ws — every test"; \
	         ${JS_RUN} $$svc ${JS_IN} $$kind $$ws pnpm exec vitest run || exit 1 ;; \
	    *) echo "test-web: $$ws — tests related to $$(echo "$$scope" | wc -l | tr -d ' ') changed files"; \
	       ${JS_RUN} $$svc ${JS_IN} $$kind $$ws pnpm exec vitest related --run --passWithNoTests $$scope || exit 1 ;; \
	  esac; \
	done

# ----- Lint / static analysis -----

lint: _ensure-volume-mountpoints ## Lint what the branch changed (SCOPE=all: everything) — standalone, no postgres/api stack
	@$(MAKE) lint-shared-kernel lint-api lint-web shellcheck lint-rules

# The one gate that does NOT run in a container: the api container mounts no `.git` to enumerate with
# `git ls-files`, no `.ai/` to read and no `ops/ci` to run. It invokes none of php/pnpm/tsc/eslint, which
# is what the "everything runs in a container" rule is about.
lint-rules: ## Rule + lesson ids are declared once, filed with their context, and every citation resolves; imported AGENTS.md files stay under their cap; test-file counts match their pins — host, no containers
	@bash ops/ci/check-business-rules-index.sh
	@bash ops/ci/check-agents-size.sh
	@bash ops/ci/check-test-budget.sh

# `--format=gcc` is load-bearing: the default format prints the offending source LINE with each finding,
# and a line carrying an em-dash aborts the whole run with `commitBuffer: invalid argument` and reports
# nothing. `gcc` never emits the source line.
shellcheck: ## ShellCheck the scripts in ops/, scripts/ and tests/ the branch changed — standalone, no postgres/api
	@set -f; files=$$(${GATE_SCOPE} shell) || exit 1; \
	case "$$files" in \
	  '') echo "shellcheck: skipped — no script changed vs $(BASE)"; exit 0 ;; \
	  ALL) files=$$(find ops scripts tests -name '*.sh' -type f 2>/dev/null | sort; find tests -type f -perm -u+x ! -name '*.sh' -path '*/stubs/*' 2>/dev/null | sort) ;; \
	esac; \
	echo "shellcheck:" $$files; \
	${SHELLCHECK} --format=gcc $$files

lint-shared-kernel: _ensure-volume-mountpoints ## PHPStan for packages/shared-kernel-php when the branch touches it — standalone, no postgres
	@scope=$$(${GATE_SCOPE} shared-kernel) || exit 1; \
	if [ -z "$$scope" ]; then echo "lint-shared-kernel: skipped — package unchanged vs $(BASE)"; exit 0; fi; \
	${PHP_RUN} sh -c '${PHP_INSTALL} && \
		php vendor/bin/phpstan analyse -c /app/packages/shared-kernel-php/phpstan.dist.neon --no-progress --memory-limit=512M'

# PHPStan and php-cs-fixer take the changed files as paths (none means their configured tree); deptrac
# always reads the whole graph, and runs when src/ changed.
lint-api: _ensure-volume-mountpoints ## PHPStan + php-cs-fixer on the PHP the branch changed, deptrac when src/ changed — standalone, no postgres
	@set -f; \
	files=$$(${GATE_SCOPE} php) && deptrac=$$(${GATE_SCOPE} deptrac) || exit 1; \
	if [ -z "$$files$$deptrac" ]; then echo "lint-api: skipped — no PHP changed vs $(BASE)"; exit 0; fi; \
	case "$$files" in \
	  '') run_php=no; set -- ;; \
	  ALL) run_php=yes; set --; echo "lint-api: phpstan + cs-fixer on every file" ;; \
	  *) run_php=yes; set -- $$files; echo "lint-api: phpstan + cs-fixer on $$# changed files" ;; \
	esac; \
	[ -n "$$deptrac" ] && echo "lint-api: deptrac on the whole graph"; \
	${PHP_RUN} sh -c '${PHP_INSTALL} && run_php=$$1 run_deptrac=$$2 && shift 2 && \
		if [ "$$run_php" = yes ]; then \
		  php vendor/bin/phpstan analyse -c phpstan.dist.neon --memory-limit=512M ${ARG} "$$@" && \
		  php vendor/bin/php-cs-fixer fix --config=.php-cs-fixer.dist.php --dry-run --diff --path-mode=intersection -- "$$@"; \
		fi && \
		if [ -n "$$run_deptrac" ]; then php vendor/bin/deptrac analyse --no-progress; fi' sh "$$run_php" "$$deptrac" "$$@"

lint-fix: _ensure-volume-mountpoints ## Fix PHP code style in the files the branch changed (SCOPE=all: every file) — standalone, no postgres
	@set -f; files=$$(${GATE_SCOPE} php) || exit 1; \
	case "$$files" in \
	  '') echo "lint-fix: skipped — no PHP changed vs $(BASE)"; exit 0 ;; \
	  ALL) set -- ;; \
	  *) set -- $$files ;; \
	esac; \
	${PHP_RUN} sh -c '${PHP_INSTALL} && php vendor/bin/php-cs-fixer fix --config=.php-cs-fixer.dist.php --path-mode=intersection -- "$$@"' sh "$$@"

# tsc has no per-file mode, so a workspace is typechecked whole when the branch reaches it — its own files
# or a package it imports. ESLint takes the changed files themselves.
lint-web: _ensure-volume-mountpoints ## Typecheck the JS workspaces the branch reaches + ESLint its changed files — standalone, no postgres/api
	@set -f; \
	ws=$$(${GATE_SCOPE} typecheck) || exit 1; \
	[ "$$ws" = ALL ] && ws=$$(printf '%s\n' packages/api-client-ts packages/auth-server-ts packages/ui-react apps/web apps/admin); \
	web_ws=$$(echo "$$ws" | grep -v '^apps/admin$$'); admin_ws=$$(echo "$$ws" | grep '^apps/admin$$'); \
	[ -n "$$ws" ] || echo "lint-web: typecheck skipped — no workspace changed vs $(BASE)"; \
	if [ -n "$$web_ws" ]; then \
	  echo "lint-web: typecheck" $$web_ws; \
	  ${JS_RUN} ${WEB_CONTAINER} ${JS_IN} web . sh -c 'for w; do pnpm -C "$$w" typecheck || exit 1; done' sh $$web_ws || exit 1; \
	fi; \
	if [ -n "$$admin_ws" ]; then \
	  echo "lint-web: typecheck apps/admin"; \
	  ${JS_RUN} ${ADMIN_CONTAINER} ${JS_IN} admin apps/admin pnpm typecheck || exit 1; \
	fi; \
	for app in web admin; do \
	  scope=$$(${GATE_SCOPE} eslint:$$app) || exit 1; \
	  case $$app in admin) svc=${ADMIN_CONTAINER} ;; *) svc=${WEB_CONTAINER} ;; esac; \
	  case "$$scope" in \
	    '') echo "lint-web: eslint apps/$$app skipped — no file changed vs $(BASE)" ;; \
	    ALL) echo "lint-web: eslint apps/$$app — every file"; \
	         ${JS_RUN} $$svc ${JS_IN} $$app apps/$$app pnpm exec eslint . || exit 1 ;; \
	    *) echo "lint-web: eslint apps/$$app — $$(echo "$$scope" | wc -l | tr -d ' ') changed files"; \
	       ${JS_RUN} $$svc ${JS_IN} $$app apps/$$app pnpm exec eslint --no-warn-ignored $$scope || exit 1 ;; \
	  esac; \
	done

# ----- Build -----

build-api: up-test ## Build the API for production
	@${DOCKER_COMPOSE_TEST} ${EXEC} ${API_CONTAINER} composer install --no-dev --optimize-autoloader

build-web: _ensure-volume-mountpoints ## Production build of web / admin when the branch reaches it — standalone, no postgres/api
	@for app in web admin; do \
	  scope=$$(${GATE_SCOPE} build:$$app) || exit 1; \
	  case $$app in admin) svc=${ADMIN_CONTAINER} ;; *) svc=${WEB_CONTAINER} ;; esac; \
	  if [ -z "$$scope" ]; then echo "build-web: apps/$$app skipped — nothing it builds from changed vs $(BASE)"; continue; fi; \
	  ${JS_RUN} $$svc ${JS_IN} $$app apps/$$app pnpm build || exit 1; \
	done

# ----- OpenAPI / TS client -----

# The dump boots the kernel to read routes/attributes — no DB connection. If a future
# bundle makes it require one, change the dependency back to `up-test` and use
# `${DOCKER_COMPOSE_TEST} ${EXEC}` — the CI openapi-drift job inherits either path.
# tmp+mv keeps the committed openapi.json intact if the dump fails midway.
gen-api: _ensure-volume-mountpoints ## Regenerate committed openapi.json + TS client types — standalone, no postgres/api
	@${PHP_RUN} sh -c '${PHP_INSTALL} && php bin/console nelmio:apidoc:dump --format=json > openapi.json.tmp && mv openapi.json.tmp openapi.json'
	@${JS_RUN} ${WEB_CONTAINER} sh -c '${WEB_INSTALL} && pnpm -C packages/api-client-ts gen'

# ----- JWT keys -----

jwt-keys: up-test ## Generate JWT key pair into apps/api/config/jwt/
	@${DOCKER_COMPOSE_TEST} ${EXEC} ${API_CONTAINER} php bin/console lexik:jwt:generate-keypair --skip-if-exists

# ----- Seeders -----

seed-admin: ## Promote a user to ROLE_ADMIN (EMAIL=foo@bar.com)
	@${DOCKER_COMPOSE} ${EXEC} ${API_CONTAINER} php bin/console app:user:promote-admin ${EMAIL}

# ----- Clean -----

clean: ## Remove containers, volumes, and generated artefacts (dev + test stacks)
	@${DOCKER_COMPOSE} down --remove-orphans --volumes
	@${DOCKER_COMPOSE_TEST} down --remove-orphans --volumes
	@rm -rf apps/*/node_modules apps/*/.next packages/*/node_modules .turbo .pnpm-store

# `stop-test` and `stop-e2e` deliberately KEEP their volumes: `api_vendor` and `composer_cache` are
# exactly what make a repeat gate run fast. That trade-off only holds while the worktree still exists:
# both per-worktree project names derive from `$(notdir $(PWD))`, so once the directory is deleted its
# volumes can never be addressed again and survive as orphaned disk.
#
# `reclaim-gate-stacks` drops both of THIS checkout's gate stacks with their volumes and never touches
# the shared dev stack: every volume in the compose files is declared plain (no `external:`, no `name:`),
# so Compose namespaces each one under the `-p` project name. `.claude/hooks/reclaim-gate-stacks.mjs`
# runs it once a `gh pr create` has succeeded. `clean-worktree` is the same teardown behind a guard, for
# the moment a worktree is deleted: run it from INSIDE the worktree, BEFORE removing it.
_assert-linked-worktree:
	@if [ "$$(cd "$$(git rev-parse --git-dir)" && pwd -P)" = "$$(cd "$$(git rev-parse --git-common-dir)" && pwd -P)" ]; then \
		echo "clean-worktree refused: $(PWD) is a main checkout, not a linked worktree." >&2; \
		echo "It would drop '$(TEST_PROJECT_NAME)' and '$(E2E_PROJECT_NAME)' -- this checkout's own caches." >&2; \
		echo "Run it from inside the worktree you are deleting. To drop this checkout's gate stacks on purpose, 'make reclaim-gate-stacks'." >&2; \
		exit 1; \
	fi

reclaim-gate-stacks: ## Drop this checkout's test + e2e stacks AND their volumes, never the dev stack (the PR hook runs it)
	@${DOCKER_COMPOSE_TEST} down --remove-orphans --volumes
	@$(DOCKER_COMPOSE_E2E_STACK) --profile e2e down --remove-orphans --volumes
	@echo "Dropped '$(TEST_PROJECT_NAME)' and '$(E2E_PROJECT_NAME)' with their volumes. The dev stack is untouched."

clean-worktree: _assert-linked-worktree ## Remove this worktree's test + e2e stacks AND their volumes (run before deleting the worktree)
	@$(MAKE) --no-print-directory reclaim-gate-stacks

# The mop for the stacks `clean-worktree` never got to run on. Compose labels every container, volume and
# network with `com.docker.compose.project`, so a stack stays addressable by label after its directory is
# gone. This reconciles those labels against the directory names `git worktree list` reports. Only the two
# per-worktree prefixes are considered, so the dev stack and every other repository are out of scope by
# construction. It lists by default and deletes only under CONFIRM=1.
prune-orphan-stacks: ## List per-worktree Docker stacks whose worktree is gone (CONFIRM=1 to drop them)
	@live=" $$(git worktree list --porcelain | sed -n 's/^worktree //p' | while read -r p; do basename "$$p" | tr '+' '-'; done | tr '\n' ' ')"; \
	orphans=""; \
	for proj in $$( { docker volume ls --format '{{.Label "com.docker.compose.project"}}'; \
	                  docker network ls --format '{{.Label "com.docker.compose.project"}}'; \
	                  docker ps -a --format '{{.Label "com.docker.compose.project"}}'; } \
	                | grep -E '^$(PROJECT_NAME)-(test|e2e)-' | sort -u ); do \
		dir=$${proj#$(PROJECT_NAME)-test-}; dir=$${dir#$(PROJECT_NAME)-e2e-}; \
		case "$$live" in *" $$dir "*) continue ;; esac; \
		orphans="$$orphans $$proj"; \
	done; \
	if [ -z "$$orphans" ]; then echo "No orphaned per-worktree stacks."; exit 0; fi; \
	for proj in $$orphans; do \
		vols=$$(docker volume ls -q --filter label=com.docker.compose.project=$$proj | wc -l | tr -d ' '); \
		cons=$$(docker ps -aq --filter label=com.docker.compose.project=$$proj | wc -l | tr -d ' '); \
		echo "orphan: $$proj ($$vols volume(s), $$cons container(s))"; \
	done; \
	if [ "$${CONFIRM:-0}" != "1" ]; then \
		echo; echo "Nothing dropped. Re-run with CONFIRM=1 to remove the stacks listed above."; \
		exit 0; \
	fi; \
	for proj in $$orphans; do \
		echo "dropping $$proj"; \
		ids=$$(docker ps -aq --filter label=com.docker.compose.project=$$proj); \
		if [ -n "$$ids" ]; then docker rm -f $$ids >/dev/null; fi; \
		vols=$$(docker volume ls -q --filter label=com.docker.compose.project=$$proj); \
		if [ -n "$$vols" ]; then docker volume rm $$vols >/dev/null; fi; \
		nets=$$(docker network ls -q --filter label=com.docker.compose.project=$$proj); \
		if [ -n "$$nets" ]; then docker network rm $$nets >/dev/null; fi; \
	done; \
	echo "Dropped:$$orphans"

# ----- Isolated web-e2e stack (Playwright; standalone, no `make start` needed) -----

test-e2e: _ensure-volume-mountpoints ## Run web Playwright e2e against an isolated, disposable stack (own DB reset from scratch each run; no `make start` needed)
	@$(DOCKER_COMPOSE_E2E_STACK) up -d postgres redis api web
	@sh ops/scripts/wait-for-e2e-stack.sh
	@echo "e2e stack: resetting database from scratch…"
	@$(DOCKER_COMPOSE_E2E_STACK) exec -T postgres psql -U $${POSTGRES_USER:-app} -d $${POSTGRES_DB:-app} -c 'DROP SCHEMA public CASCADE; CREATE SCHEMA public;' >/dev/null
	@$(DOCKER_COMPOSE_E2E_STACK) exec -T api php bin/console doctrine:migrations:migrate --no-interaction -q
	@$(DOCKER_COMPOSE_E2E_STACK) --profile e2e run --rm playwright

stop-e2e: ## Stop/remove this worktree's isolated web-e2e stack; drops its disposable DB volume (kept caches survive)
	@$(DOCKER_COMPOSE_E2E_STACK) --profile e2e down --remove-orphans
	@docker volume rm $(E2E_PROJECT_NAME)_postgres_data >/dev/null 2>&1 || true
