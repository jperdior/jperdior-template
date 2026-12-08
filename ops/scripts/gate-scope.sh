#!/bin/sh
#
# What a local gate proves: the slice of each suite the branch diff reaches. CI runs every suite whole
# (.github/workflows/ci.yml calls the tools directly), so `make lint` and `make test` only have to prove
# what the branch changed, and pay for nothing else.
#
#     sh ops/scripts/gate-scope.sh <selector>
#
# Prints `ALL` (run the tool over everything), nothing (the tool has nothing to prove, so the gate skips
# it), or one item per line. The Makefile's gate targets are the callers.
#
#   BASE   the ref the branch is measured against, default origin/main. The diff runs from
#          `git merge-base $BASE HEAD` to the WORKING TREE, plus untracked files, so a gate run before a
#          commit proves the uncommitted work it is about to commit.
#   SCOPE  `all` prints ALL for every selector: the full local run.
#
# A selector prints ALL, not a list, when the change reaches the tool itself — its config, the lockfile,
# the test bootstrap — because then every result can move. No merge-base also prints ALL: a gate that
# cannot measure the diff runs everything rather than nothing.
#
# It runs on the host. The api container mounts no .git, and a linked worktree's .git is a file naming a
# host path no container resolves. POSIX sh and BSD/GNU-neutral tooling only (ops/AGENTS.md), and
# globbing is off: paths like `app/[locale]/(app)/` are data, never patterns.

set -uf

cd "$(dirname "$0")/../.." || exit 1

selector=${1:-}
case "$selector" in
  php | deptrac | phpunit | shared-kernel | typecheck | shell) ;;
  eslint:web | eslint:admin | build:web | build:admin) ;;
  vitest:apps/web | vitest:apps/admin | vitest:packages/auth-server-ts | vitest:packages/api-client-ts) ;;
  *)
    echo "gate-scope: unknown selector '$selector'" >&2
    exit 2
    ;;
esac

all() {
  echo ALL
  exit 0
}

[ "${SCOPE:-changed}" = all ] && all

base=${BASE:-origin/main}
if ! mb=$(git merge-base "$base" HEAD 2>/dev/null); then
  echo "gate-scope: no merge-base with '$base' — running everything" >&2
  all
fi

# Prose moves no result a gate reports; `make lint-rules` reads every .md whole on each run.
changed=$({
  git diff --name-only --no-renames "$mb"
  git ls-files --others --exclude-standard
} | grep -v '\.md$' | sort -u)

matching() { printf '%s\n' "$changed" | grep -E "$1"; }
touched() { matching "$1" >/dev/null; }

# A deleted path still selects the tests of its context, but no tool can open it.
present() {
  while IFS= read -r f; do
    [ -f "$f" ] && printf '%s\n' "$f"
  done
}

# The workspace packages each JS workspace imports: a change there reaches its types and its tests.
deps() {
  case "$1" in
    apps/web | apps/admin) echo 'packages/api-client-ts|packages/auth-server-ts|packages/ui-react' ;;
    packages/auth-server-ts) echo 'packages/api-client-ts' ;;
    *) echo '' ;;
  esac
}

# PHP source and test paths -> the bounded context directory they belong to.
context_of() {
  sed -n -E \
    -e 's#^apps/api/src/([^/]+)/.*#\1#p' \
    -e 's#^apps/api/tests/(Unit|Functional)/([^/]+)/.*#\2#p'
}

case "$selector" in
  php)
    touched '^apps/api/(composer\.lock|phpstan\.dist\.neon|\.php-cs-fixer\.dist\.php)$' && all
    matching '^apps/api/(src|tests)/.*\.php$' | present | sed 's#^apps/api/##'
    ;;

  deptrac)
    # Deptrac reads the whole dependency graph; a violation can only enter through a changed class.
    touched '^apps/api/(composer\.lock|deptrac\.yaml|src/.*\.php)$' && all
    ;;

  phpunit)
    touched '^apps/api/(composer\.lock|phpunit\.xml\.dist|\.env\.test|tests/bootstrap\.php|tests/Functional/FunctionalTestCase\.php)$' && all
    {
      matching '^apps/api/(src|tests/(Unit|Functional))/[^/]+/' | context_of
      touched '^apps/api/(config/|src/Kernel\.php$)' && echo Shared
      touched '^apps/api/migrations/' && echo Migrations
      # A double, fixture, support class or template belongs to every context whose code names it.
      for f in $(matching '^apps/api/(tests/(Doubles|Fixtures|Support)|templates)/'); do
        grep -rlF "$(basename "$f" .php)" apps/api/src apps/api/tests/Unit apps/api/tests/Functional
      done | context_of
      # A PHP test that reads a file outside apps/api — the chart, a compose overlay, php.ini — names it.
      for f in $(matching '^(ops|\.github/workflows)/'); do
        grep -rlF "$(basename "$f")" apps/api/tests/Unit apps/api/tests/Functional
      done | context_of
      # The web catalogues are read by locale, so a test names their directory rather than a file.
      touched '^apps/web/messages/' &&
        grep -rlF 'apps/web/messages/' apps/api/tests/Unit apps/api/tests/Functional | context_of
    } | sort -u | while IFS= read -r ctx; do
      [ -d "apps/api/tests/Unit/$ctx" ] || [ -d "apps/api/tests/Functional/$ctx" ] && echo "$ctx"
    done
    ;;

  shared-kernel)
    touched '^packages/shared-kernel-php/' && all
    ;;

  typecheck)
    touched '^(pnpm-lock\.yaml|pnpm-workspace\.yaml|package\.json|tsconfig[^/]*\.json)$' && all
    for ws in packages/api-client-ts packages/auth-server-ts packages/ui-react apps/web apps/admin; do
      d=$(deps "$ws")
      touched "^($ws${d:+|$d})/" && echo "$ws"
    done
    ;;

  eslint:*)
    app=apps/${selector#eslint:}
    touched "^(pnpm-lock\.yaml|$app/eslint\.config\.[cm]?js|$app/package\.json)$" && all
    matching "^$app/.*\.(ts|tsx|js|jsx|mjs|cjs)$" | present | sed "s#^$app/##"
    ;;

  vitest:*)
    ws=${selector#vitest:}
    touched "^(pnpm-lock\.yaml|$ws/package\.json|$ws/vitest\.(config|setup)\.[cm]?[jt]s|$ws/tsconfig[^/]*\.json)$" && all
    d=$(deps "$ws")
    {
      matching "^($ws${d:+|$d})/" | present
      # A mirror test reads the API file it mirrors by path rather than importing it, so no module graph
      # leads from that file to the test; the test names it instead.
      if [ "$ws" = apps/web ]; then
        needles=$(matching '^apps/api/(src|config)/' | sed 's#.*/##' | sort -u)
        [ -n "$needles" ] && printf '%s\n' "$needles" |
          grep -rlF -f - apps/web/src --include='*.test.ts' --include='*.test.tsx'
      fi
    } | grep -E '\.(ts|tsx|js|jsx|mjs|cjs|json)$' | sort -u | sed 's#^#/repo/#'
    ;;

  shell)
    {
      matching '^(ops|scripts|tests)/.*\.sh$' | present
      for f in $(matching '^tests/.*/stubs/[^/]+$' | present); do
        [ -x "$f" ] && echo "$f"
      done
    } | sort -u
    ;;

  build:*)
    app=apps/${selector#build:}
    d=$(deps "$app")
    touched "^(pnpm-lock\.yaml$|($app|$d)/)" && all
    ;;
esac

exit 0
