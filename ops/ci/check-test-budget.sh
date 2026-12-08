#!/usr/bin/env bash
#
# Pin the number of test files in each suite.
#
# Left alone, suites grow one feature at a time until CI spends most of every PR on tests that re-check
# copy or repeat one validation case per field. The rule that decides what earns a test lives in
# .ai/qa/AGENTS.md → What earns a test.
# This check makes every change to a suite's size visible: the count each suite has is pinned in
# ops/ci/test-budget.env, and the PR that adds or removes a test file moves the pin in the same diff,
# where review can ask whether the new file earns its place.
#
# Counts with `git ls-files --cached --others --exclude-standard`, so a new, not-yet-staged test file
# counts locally too, and `.claude/worktrees/` (ignored) never does. Host-run, POSIX tooling only.

set -euo pipefail
export LC_ALL=C

cd "$(dirname "$0")/../.."

BUDGET_FILE="${BUDGET_FILE:-ops/ci/test-budget.env}"

count() {
  git ls-files --cached --others --exclude-standard -- "$@" | while IFS= read -r f; do
    [ -f "$f" ] && printf '%s\n' "$f"
  done | wc -l | tr -d ' '
}

api_functional=$(count ':(glob)apps/api/tests/Functional/**/It*Test.php')
api_unit=$(count ':(glob)apps/api/tests/Unit/**/*Test.php')
web_vitest=$(count ':(glob)apps/web/src/**/*.test.ts' ':(glob)apps/web/src/**/*.test.tsx')
admin_vitest=$(count ':(glob)apps/admin/src/**/*.test.ts' ':(glob)apps/admin/src/**/*.test.tsx')

fail=0
check() {
  local key="$1" actual="$2" pinned
  pinned=$(grep -E "^${key}=" "$BUDGET_FILE" | head -n1 | cut -d= -f2)
  if [ -z "$pinned" ]; then
    printf 'FAIL: %s has no pin in %s.\n' "$key" "$BUDGET_FILE" >&2
    fail=1
    return
  fi
  if [ "$actual" -gt "$pinned" ]; then
    printf 'FAIL: %s has %s test files, %s more than its pin (%s). Check each new file against .ai/qa/AGENTS.md → What earns a test, then set %s=%s in %s.\n' \
      "$key" "$actual" "$((actual - pinned))" "$pinned" "$key" "$actual" "$BUDGET_FILE" >&2
    fail=1
  elif [ "$actual" -lt "$pinned" ]; then
    printf 'FAIL: %s has %s test files, below its pin (%s). Lower the pin to %s in %s so the room is not spent silently later.\n' \
      "$key" "$actual" "$pinned" "$actual" "$BUDGET_FILE" >&2
    fail=1
  fi
}

check API_FUNCTIONAL "$api_functional"
check API_UNIT "$api_unit"
check WEB_VITEST "$web_vitest"
check ADMIN_VITEST "$admin_vitest"

if [ "$fail" -ne 0 ]; then
  exit 1
fi
printf 'OK: test files match their pins (functional %s, unit %s, web %s, admin %s).\n' \
  "$api_functional" "$api_unit" "$web_vitest" "$admin_vitest"
