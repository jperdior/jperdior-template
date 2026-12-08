#!/usr/bin/env bash
#
# The committed test for ops/ci/check-business-rules-index.sh.
#
# The script reads ids with a digit count. Read too few digits and a three-digit citation such as
# `BR-U045` is read as `BR-U04`, which exists, so a dangling citation passes in silence. Each case
# copies the real rule files into a throwaway repository, makes one change, and asserts the verdict.
#
# Run it directly; it needs nothing but bash, git and the repository.
#
#     bash tests/ops/business-rules-index.test.sh

set -uo pipefail

cd "$(dirname "$0")/../.." || exit 1

pass=0
fail=0

ok() { printf '  ok    %s\n' "$1"; pass=$((pass + 1)); }
no() { printf '  FAIL  %s\n     -> %s\n' "$1" "$2"; fail=$((fail + 1)); }

repo=$(mktemp -d)
trap 'rm -rf "$repo"' EXIT

# The rule files, the lessons and the script: everything the script reads besides the citations.
copy() {
  mkdir -p "$repo/$(dirname "$1")"
  cp "$1" "$repo/$1"
}
copy .ai/business-rules.md
copy .ai/lessons.md
copy ops/ci/check-business-rules-index.sh
for f in apps/api/src/*/business-rules.md; do
  [ -f "$f" ] && copy "$f"
done

g() { git -C "$repo" "$@" >/dev/null 2>&1; }

g init -q -b main
g config user.email test@example.com
g config user.name test
g add -A
g commit -qm base

# expect <name> <0|1> [<text the report must hold>]
expect() {
  out=$(cd "$repo" && bash ops/ci/check-business-rules-index.sh 2>&1)
  code=$?
  [ "$code" -ne 0 ] && code=1
  if [ "$code" -ne "$2" ]; then
    no "$1" "exit $code, wanted $2: $(printf '%s' "$out" | tail -3 | tr '\n' ' ')"
  elif [ -n "${3:-}" ] && ! grep -qF -- "$3" <<<"$out"; then
    no "$1" "the report does not name $3"
  else
    ok "$1"
  fi
}

reset() {
  g reset -q --hard main
  g clean -qfd
}

cite() {
  mkdir -p "$repo/apps/api/src/User"
  printf '<?php\n// %s\n' "$1" >"$repo/apps/api/src/User/Cites.php"
  g add -A
}

echo "the real rule files"
reset
expect 'the copied tree is green' 0

echo "citations"
reset
cite 'BR-U04'
expect 'a citation of a declared id resolves' 0

reset
cite 'BR-U99'
expect 'an undeclared id is reported' 1 'BR-U99'

echo "three-digit ids"
reset
cite 'BR-U045'
expect 'an undeclared three-digit id is not read as its two-digit prefix' 1 'BR-U045'

reset
printf -- '- **BR-U199** — A rule.\n' >>"$repo/.ai/business-rules.md"
g add -A
expect 'a declared three-digit id must be in the inventory' 1 'are declared but are not in the inventory'

echo "the shape of a rule"
reset
printf -- '- **BR-U199** — A rule.\n**Why:** a reason.\nA third line.\n' >>"$repo/.ai/business-rules.md"
g add -A
expect 'a rule has no third line' 1 'THIRD'

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
