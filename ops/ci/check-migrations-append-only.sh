#!/usr/bin/env bash
#
# Migrations are APPEND-ONLY once merged.
#
# A migration file is not source you may revise — it is a record of a statement that has already run
# somewhere. Doctrine keys `doctrine_migration_versions` on the class name alone and never re-reads a
# version it has recorded, so editing an already-merged migration changes what a FRESH database gets
# while every deployed database keeps whatever the file said when it ran there. The two then disagree
# permanently, and nothing reports it.
#
# The typical shape: a merged migration is rewritten for a later rename. Production already recorded the
# version, skips the file, and the renamed objects are never created — every read of them fails while
# `doctrine:migrations:status` reports "0 new". `migrations:status` compares class names, not content,
# and `doctrine:schema:validate` cannot tell a partial index it cannot introspect from real drift, so
# neither signal catches it.
#
# THE RULE: a merged migration is immutable. Renaming a table, fixing a wrong column, correcting a typo
# in DDL that has already run — each needs a NEW migration that transforms the old state into the new
# one. That is the only form that is correct for both a fresh database and a deployed one.
#
# Adding a file here is always fine; this only refuses modifications, renames and deletions.

set -euo pipefail

BASE_REF="${1:-origin/main}"

cd "$(dirname "$0")/../.."

MIGRATIONS_DIR="apps/api/migrations"

if ! git rev-parse --verify --quiet "$BASE_REF" >/dev/null; then
  echo "FAIL: cannot resolve base ref '$BASE_REF' — fetch it first (CI needs fetch-depth: 0)." >&2
  exit 1
fi

# `...` is the merge base, not the tip: a branch that is merely behind `main` must not be blamed for
# migrations someone else added in the meantime. --diff-filter=MRD accepts additions (A) and refuses
# everything else, because a rename or a delete breaks a recorded version exactly as an edit does.
touched=$(git diff --name-status --diff-filter=MRD "$BASE_REF...HEAD" -- "$MIGRATIONS_DIR" || true)

if [ -z "$touched" ]; then
  added=$(git diff --name-only --diff-filter=A "$BASE_REF...HEAD" -- "$MIGRATIONS_DIR" | wc -l | tr -d ' ')
  echo "OK — migrations are append-only (${added} added, 0 modified)."
  exit 0
fi

echo >&2
echo "FAIL: this branch modifies migrations that already exist on ${BASE_REF}." >&2
echo >&2
printf '%s\n' "$touched" | sed 's/^/  /' >&2
echo >&2
echo "A merged migration has already run on deployed databases. Doctrine records the version by class" >&2
echo "name and never re-reads it, so an edit here reaches a fresh database and NO deployed one — they" >&2
echo "diverge permanently and silently (migrations:status keeps reporting \"0 new\")." >&2
echo >&2
echo "Write a NEW migration that transforms the old state into the new one instead. If you are renaming," >&2
echo "the new migration carries the ALTER TABLE ... RENAME; if you are correcting DDL, it carries the" >&2
echo "correction. Both a fresh database and a deployed one then end up in the same place." >&2
echo >&2
echo "The one legitimate exception is a migration that has never left this branch — but then it is an" >&2
echo "addition relative to ${BASE_REF} and this check will not see it." >&2
exit 1
