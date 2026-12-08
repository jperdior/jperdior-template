#!/usr/bin/env bash
#
# Cap every AGENTS.md that loads by itself.
#
# A `CLAUDE.md` holding `@AGENTS.md` makes Claude Code load that AGENTS.md into every session that
# reads a file beneath it, before any work starts. Left alone, these files grow one feature section at
# a time until touching two files loads hundreds of thousands of tokens of instructions before the
# first question. Splitting them is one PR, and without a gate they grow back the same way.
#
# The rule (root AGENTS.md → Where documentation goes): an imported AGENTS.md holds rules only, and a
# surface's reference lives in its own doc under docs/. This check pins the half of that rule a
# script can measure — the size — at MAX_BYTES for the root AGENTS.md and for every AGENTS.md whose
# sibling CLAUDE.md imports it. An AGENTS.md with no CLAUDE.md beside it loads only when something
# routes to it, and is left alone.
#
# Enumerates with `git ls-files`, not `find`: `.claude/worktrees/` sits inside the repository and
# holds other worktrees' copies of these files (see check-business-rules-index.sh). Host-run, POSIX
# tooling only, for the same macOS/Linux reason as that script.

set -euo pipefail
export LC_ALL=C

cd "$(dirname "$0")/../.."

MAX_BYTES="${MAX_BYTES:-25600}"
fail=0
checked=0

check() {
  local file="$1" bytes
  bytes=$(wc -c < "$file" | tr -d ' ')
  checked=$((checked + 1))
  if [ "$bytes" -gt "$MAX_BYTES" ]; then
    printf 'FAIL: %s is %s bytes, over the %s-byte cap. Move a surface'"'"'s reference into its own doc under docs/ (root AGENTS.md → Where documentation goes).\n' \
      "$file" "$bytes" "$MAX_BYTES" >&2
    fail=1
  fi
}

check AGENTS.md

while IFS= read -r claude; do
  dir=$(dirname "$claude")
  [ "$dir" = "." ] && continue
  grep -qE '^@AGENTS\.md[[:space:]]*$' "$claude" || continue
  [ -f "$dir/AGENTS.md" ] || { printf 'FAIL: %s imports %s/AGENTS.md, which does not exist.\n' "$claude" "$dir" >&2; fail=1; continue; }
  check "$dir/AGENTS.md"
done < <(git ls-files -- 'CLAUDE.md' '*/CLAUDE.md')

if [ "$fail" -ne 0 ]; then
  exit 1
fi
printf 'OK: %s imported AGENTS.md files, each within %s bytes.\n' "$checked" "$MAX_BYTES"
