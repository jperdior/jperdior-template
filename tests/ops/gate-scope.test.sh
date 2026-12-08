#!/usr/bin/env bash
#
# The committed test for ops/scripts/gate-scope.sh — the script that decides what `make lint` and
# `make test` prove.
#
# A scope that is too narrow fails silently: the gate goes green on code it never ran. So each case
# builds a branch in a throwaway repository that mirrors the paths the script reads, makes exactly one
# kind of change, and asserts the selector's whole output — the slice, ALL, or nothing.
#
# Run it directly; it needs nothing but bash, git and the repository.
#
#     bash tests/ops/gate-scope.test.sh

set -uo pipefail

cd "$(dirname "$0")/../.." || exit 1

pass=0
fail=0

ok() { printf '  ok    %s\n' "$1"; pass=$((pass + 1)); }
no() { printf '  FAIL  %s\n     -> %s\n' "$1" "$2"; fail=$((fail + 1)); }

repo=$(mktemp -d)
trap 'rm -rf "$repo"' EXIT

put() {
  mkdir -p "$repo/$(dirname "$1")"
  printf '%s\n' "${2:-x}" >"$repo/$1"
}

put apps/api/composer.lock
put apps/api/phpunit.xml.dist
put apps/api/phpstan.dist.neon
put apps/api/deptrac.yaml
put apps/api/config/services.yaml
put apps/api/migrations/Version1.php
put apps/api/src/Kernel.php
put apps/api/src/Note/Domain/Note.php
put apps/api/src/Note/Domain/NoteTitle.php
put apps/api/src/Note/AGENTS.md
put apps/api/src/User/Domain/User.php
put apps/api/tests/Doubles/FakeMailer.php
put apps/api/tests/Unit/Note/Domain/NoteTest.php
put apps/api/tests/Unit/Note/Domain/LabelsTest.php "file_get_contents('/apps/web/messages/es.json')"
put apps/api/tests/Unit/User/UserTest.php 'new FakeMailer()'
put apps/api/tests/Unit/Shared/ChartTest.php "'ops/k8s/values.yaml'"
put apps/api/tests/Functional/Note/ItCreatesANoteTest.php
put apps/api/tests/Functional/Migrations/ItMigratesTest.php
put apps/web/package.json
put apps/web/messages/es.json '{}'
put apps/web/src/lib/brand.ts
put 'apps/web/src/app/[locale]/(app)/page.tsx'
put apps/web/src/lib/__tests__/mirror.test.ts "readFileSync('Note/Domain/NoteTitle.php')"
put apps/admin/src/users.ts
put packages/ui-react/src/button.tsx
put packages/api-client-ts/src/client.ts
put packages/shared-kernel-php/src/AggregateRoot.php
put ops/k8s/values.yaml
put ops/ci/check.sh
put scripts/install.sh
put tests/ops/stubs/tool
chmod +x "$repo/tests/ops/stubs/tool"
put pnpm-lock.yaml
put AGENTS.md
# The script measures the repository it sits in, so the fixture carries its own copy.
mkdir -p "$repo/ops/scripts"
cp ops/scripts/gate-scope.sh "$repo/ops/scripts/gate-scope.sh"
SCRIPT=$repo/ops/scripts/gate-scope.sh

g() { git -C "$repo" "$@" >/dev/null 2>&1; }

g init -q -b main
g config user.email test@example.com
g config user.name test
g add -A
g commit -qm base
g checkout -qb feature

# Each case starts from a clean `feature` at `main`.
reset() {
  g reset -q --hard main
  g clean -qfd
}

commit() {
  g add -A
  g commit -qm change
}

# scope <selector> [VAR=value ...] — the selector's output on one line, in the fixture.
scope() {
  local selector=$1
  shift
  (cd "$repo" && env BASE=main "$@" sh "$SCRIPT" "$selector" 2>/dev/null | tr '\n' ' ' | sed 's/ $//')
}

expect() {
  local label=$1 selector=$2 want=$3
  shift 3
  local got
  got=$(scope "$selector" "$@")
  if [ "$got" = "$want" ]; then ok "$label"; else no "$label" "$selector printed [$got], want [$want]"; fi
}

echo "a context's own source"
reset
put apps/api/src/Note/Domain/Note.php changed
commit
expect 'selects its tests'                 phpunit 'Note'
expect 'lints the file'                    php     'src/Note/Domain/Note.php'
expect 'runs deptrac'                      deptrac 'ALL'
expect 'reaches no JS workspace'           typecheck ''
expect 'reaches no web test'               vitest:apps/web ''

echo "work not yet committed"
reset
put apps/api/src/Note/Domain/Note.php unstaged
expect 'an unstaged edit selects its context' phpunit 'Note'
put apps/api/tests/Unit/User/NewTest.php
expect 'an untracked test selects its context' phpunit 'Note User'
expect 'an untracked test is linted'          php     'src/Note/Domain/Note.php tests/Unit/User/NewTest.php'

echo "a deleted file"
reset
rm "$repo/apps/api/src/Note/Domain/Note.php"
commit
expect 'still selects its context'         phpunit 'Note'
expect 'is never handed to a linter'       php     ''
expect 'still runs deptrac'                deptrac 'ALL'

echo "shared test code and app-wide config"
reset
put apps/api/tests/Doubles/FakeMailer.php changed
commit
expect 'a double selects the tests that name it' phpunit 'User'
reset
put apps/api/config/services.yaml changed
commit
expect 'config selects Shared'             phpunit 'Shared'
reset
put apps/api/migrations/Version2.php
commit
expect 'a migration selects Migrations'    phpunit 'Migrations'

echo "files outside apps/api a PHP test reads"
reset
put ops/k8s/values.yaml changed
commit
expect 'the chart selects the test naming it' phpunit 'Shared'
reset
put apps/web/messages/es.json '{"a":1}'
commit
expect 'a catalogue selects the test reading the directory' phpunit 'Note'
expect 'a catalogue reaches the web tests'                  vitest:apps/web '/repo/apps/web/messages/es.json'

echo "the toolchain itself"
reset
put apps/api/phpunit.xml.dist changed
commit
expect 'phpunit config runs every test'    phpunit 'ALL'
reset
put apps/api/phpstan.dist.neon changed
commit
expect 'phpstan config lints every file'   php     'ALL'
reset
put apps/api/composer.lock changed
commit
expect 'composer.lock runs every test'     phpunit 'ALL'
expect 'composer.lock lints every file'    php     'ALL'
expect 'composer.lock runs deptrac'        deptrac 'ALL'
reset
put pnpm-lock.yaml changed
commit
expect 'the lockfile typechecks everything' typecheck 'ALL'
expect 'the lockfile runs every web test'   vitest:apps/web 'ALL'
expect 'the lockfile lints all of web'      eslint:web 'ALL'
expect 'the lockfile builds web'            build:web 'ALL'

echo "JavaScript workspaces"
reset
put packages/ui-react/src/button.tsx changed
commit
expect 'a package typechecks itself and its importers' typecheck 'packages/ui-react apps/web apps/admin'
expect 'a package reaches its importers tests'         vitest:apps/admin '/repo/packages/ui-react/src/button.tsx'
expect 'a package reaches no package that does not import it' vitest:packages/api-client-ts ''
reset
put 'apps/web/src/app/[locale]/(app)/page.tsx' changed
commit
expect 'a route path is data, never a glob' eslint:web 'src/app/[locale]/(app)/page.tsx'
expect 'web reaches no admin build'         build:admin ''
expect 'web builds web'                     build:web 'ALL'
reset
put apps/api/src/Note/Domain/NoteTitle.php changed
commit
expect 'an API file selects the web test that mirrors it' vitest:apps/web '/repo/apps/web/src/lib/__tests__/mirror.test.ts'

echo "everything else"
reset
put AGENTS.md changed
put apps/api/src/Note/AGENTS.md changed
commit
expect 'prose selects no test'             phpunit ''
expect 'prose lints nothing'               php     ''
reset
put ops/ci/check.sh changed
put scripts/install.sh changed
put tests/ops/stubs/tool changed
commit
expect 'a script and a stub are shellchecked' shell 'ops/ci/check.sh scripts/install.sh tests/ops/stubs/tool'
reset
put packages/shared-kernel-php/src/AggregateRoot.php changed
commit
expect 'the shared kernel runs whole'      shared-kernel 'ALL'

echo "the switches"
reset
expect 'an unchanged branch selects nothing'  phpunit ''
expect 'SCOPE=all runs everything'            phpunit 'ALL' SCOPE=all
expect 'no merge-base runs everything'        phpunit 'ALL' BASE=no-such-ref
(cd "$repo" && sh "$SCRIPT" no-such-selector >/dev/null 2>&1)
if [ $? -eq 2 ]; then ok 'an unknown selector exits 2'; else no 'an unknown selector exits 2' 'it did not'; fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
