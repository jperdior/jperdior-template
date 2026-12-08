#!/usr/bin/env bash
#
# The business-rule and lesson registries are an INDEX, and an index that silently loses an entry is
# worse than no index at all.
#
# Rules are written once and then cited by id — from PHP, from tests, from `docs/`, from every
# `AGENTS.md` and from the whole spec archive. Nothing ever re-reads the registry to confirm the id it
# cites still exists, so a rule dropped while a file is reorganised takes its reasoning with it and
# every citation quietly becomes a dangling pointer.
#
# Six assertions, and each holds at EVERY intermediate state of a migration that moves rules from the
# root file into per-context files, which is the point: the phase that drops a rule fails on its own
# gate rather than three phases later.
#
#   (a) a rule is a `- **BR-…** —` bullet on one line, optionally followed by exactly one `**Why:**`
#       line; neither over 300, and no third line. Legacy `### BR-…` headings are accepted while
#       they still exist.
#   (b) every id is declared exactly once across the root file and the per-context files.
#   (c) the declared set is exactly the inventory pinned below.
#   (d) every prefix-table row resolves to a real file, and every bullet lives in the file its
#       longest-matching prefix names.
#   (e) every `BR-` id cited in the scoped path set is declared, or is listed under `## Retired ids`.
#   (f) every lesson id occurs exactly once as a `## L-0NN` heading in `.ai/lessons.md`.
#
# WHAT IT DOES NOT CATCH, so nobody reads more into a green run than is there: the ID is what is
# pinned, never the prose. A rule whose text is gutted to a stub reads as present, and (c) is blind to
# a rule deleted together with its inventory line in the same commit — (e) catches that only where the
# id is cited outside its own rule file and this script. Both are the review's job.
#
# WHY (e) IS SCOPED. A merged migration may cite a rule id and can never be edited
# (check-migrations-append-only.sh), and a spec is a draft or frozen history. So
# `apps/api/migrations/**`, `.ai/specs/**`, `tests/ops/business-rules-index.test.sh` (its fixtures
# cite ids on purpose) and the literal `BR-XX` token (the placeholder in the root `AGENTS.md`) are
# excluded; an id that is cited but gone is listed under `## Retired ids` instead.
#
# WHY IT ENUMERATES WITH `git ls-files` AND NOT `find`/`grep -r`. `.claude/worktrees/` is gitignored
# but physically inside the repository and routinely holds other worktrees with their own copy of these
# files. A recursive walk counts every id several times and fails (b) on a developer's machine while
# passing in CI's fresh checkout — the worst shape a gate can have.
#
# WHY IT RUNS ON THE HOST, in plain bash, like `check-migrations-append-only.sh`. The api container
# mounts only `apps/api` and `packages/shared-kernel-php`, so `/app` holds no `.git` to enumerate, no
# `.ai/` to read and no `ops/ci` to run. It invokes none of php/pnpm/tsc/eslint.
#
# THE CONSTRAINT THAT FOLLOWS FROM RUNNING ON THE HOST: this runs on macOS with BSD grep and awk as
# often as on the Linux runner, so it is POSIX text tooling only — `grep -E` and `awk`. NO `grep -P`
# (BSD has no such option, and a GNU-ism would pass in CI and fail only on a developer's machine), no
# `sed -i`, no `mapfile`/`readarray`, no `${v,,}` and no interval expressions inside awk regexes
# (macOS ships bash 3.2 and the one-true-awk). `LC_ALL=C` is forced so that the 300 limit counts the
# same bytes under BSD awk and under gawk — an em dash costs 3 either way — rather than being a
# character count in CI and a byte count on a Mac.

set -euo pipefail
export LC_ALL=C

cd "$(dirname "$0")/../.."

ROOT_FILE='.ai/business-rules.md'
LESSONS_FILE='.ai/lessons.md'

# An id is `BR-`, one to three prefix letters and two or three digits.
# The awk patterns below spell the same digits as `[0-9][0-9][0-9]?`, because awk takes no interval.
ID_RE='BR-[A-Z]{1,3}[0-9]{2,3}'
LESSON_RE='L-[0-9]{3}'

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

fail=0
err() { printf '\nFAIL (%s) — %s\n' "$1" "$2" >&2; fail=1; }
note() { printf '  %-46s %s\n' "$1" "$2"; }

[ -f "$ROOT_FILE" ] || { printf 'FAIL: %s is missing.\n' "$ROOT_FILE" >&2; exit 1; }
[ -f "$LESSONS_FILE" ] || { printf 'FAIL: %s is missing.\n' "$LESSONS_FILE" >&2; exit 1; }

# --- the inventories ------------------------------------------------------------------------------
# Pinned here, not derived, because a set derived from the files it checks asserts nothing. `L-004`
# does not exist and must never be invented. A new rule or lesson adds its id here, in the same commit.

cat <<'IDS' | tr ' ' '\n' | grep -v '^$' | sort -u > "$TMP/inventory"
BR-U04 BR-U05
IDS

cat <<'LESSONS' | tr ' ' '\n' | grep -v '^$' | sort -u > "$TMP/lesson-inventory"
L-001 L-002 L-003 L-005 L-006 L-007 L-008 L-009 L-010 L-011 L-012 L-013 L-014 L-015 L-016 L-017 L-018 L-019 L-020 L-021 L-022 L-023 L-024 L-025 L-026 L-027 L-028 L-029 L-030 L-031 L-032 L-033 L-034 L-035 L-036 L-037 L-038 L-039 L-040 L-041 L-042 L-043 L-044 L-045
LESSONS

# --- (d) part one: the prefix table ---------------------------------------------------------------
# Rows are `| `BR-U`   |  3 | `apps/api/src/User/business-rules.md` |`, and the file column is either
# a backticked path or the literal `this file`, which means the root file itself.

awk -F'|' '
  $2 ~ /^[ ]*`BR-[A-Z][A-Z]?[A-Z]?`[ ]*$/ {
    p = $2; f = $4
    gsub(/[ `]/, "", p)
    gsub(/`/, "", f); gsub(/^[ ]+/, "", f); gsub(/[ ]+$/, "", f)
    print p "\t" f
  }
' "$ROOT_FILE" > "$TMP/prefixes"

if [ ! -s "$TMP/prefixes" ]; then
  err d "no prefix table in $ROOT_FILE — the table is what tells a session which file holds a rule"
fi

: > "$TMP/rulefiles"
while IFS=$'\t' read -r prefix file; do
  if [ "$file" = "this file" ]; then
    echo "$ROOT_FILE" >> "$TMP/rulefiles"
    continue
  fi
  if [ ! -f "$file" ]; then
    err d "prefix table row \`$prefix\` names a file that does not exist: $file"
    continue
  fi
  echo "$file" >> "$TMP/rulefiles"
done < "$TMP/prefixes"

{ echo "$ROOT_FILE"; cat "$TMP/rulefiles"; } | sort -u > "$TMP/declfiles"

# --- (a) the shape of a rule ----------------------------------------------------------------------

: > "$TMP/shape"
while read -r f; do
  awk -v F="$f" '
    { line[NR] = $0 }
    END {
      for (i = 1; i <= NR; i++) {
        l = line[i]
        if (l ~ /^- \*\*BR-/ && l !~ /^- \*\*BR-[A-Z][A-Z]?[A-Z]?[0-9][0-9][0-9]?\*\* —/) {
          printf "MALFORMED\t%s\t%d\t%s\n", F, i, l
          continue
        }
        if (l ~ /^### BR-/ && l !~ /^### BR-[A-Z][A-Z]?[A-Z]?[0-9][0-9][0-9]?( |$)/) {
          printf "MALFORMED\t%s\t%d\t%s\n", F, i, l
          continue
        }
        if (l !~ /^- \*\*BR-[A-Z][A-Z]?[A-Z]?[0-9][0-9][0-9]?\*\* —/) continue
        if (length(l) > 300) printf "LONG\t%s\t%d\t%d bytes\n", F, i, length(l)
        j = i + 1
        if (j <= NR && line[j] ~ /^[ ]*\*\*Why:\*\*/) {
          if (length(line[j]) > 300) printf "LONG\t%s\t%d\t%d bytes\n", F, j, length(line[j])
          j = j + 1
        }
        if (j <= NR && line[j] != "" && line[j] !~ /^- / && line[j] !~ /^#/) {
          printf "THIRD\t%s\t%d\t%s\n", F, j, line[j]
        }
      }
    }
  ' "$f" >> "$TMP/shape"
done < "$TMP/declfiles"

if [ -s "$TMP/shape" ]; then
  err a "a rule is one bullet line plus at most one **Why:** line, each at most 300 bytes"
  awk -F'\t' '{ printf "  %-10s %s:%s  %s\n", $1, $2, $3, $4 }' "$TMP/shape" >&2
fi

# --- (b) every id declared exactly once -----------------------------------------------------------
# Both forms count: the legacy `### BR-…` heading and the `- **BR-…**` bullet. That is what makes a
# half-migrated tree checkable — a rule is one or the other, never both.

: > "$TMP/decl"
while read -r f; do
  { grep -oE "^### ${ID_RE}" "$f" || true; } \
    | awk -v f="$f" '{ print $2 "\t" f "\theading" }' >> "$TMP/decl"
  { grep -oE "^- \*\*${ID_RE}\*\*" "$f" || true; } \
    | awk -v f="$f" '{ id = $2; gsub(/\*/, "", id); print id "\t" f "\tbullet" }' >> "$TMP/decl"
done < "$TMP/declfiles"

cut -f1 "$TMP/decl" | sort > "$TMP/declared.all"
sort -u "$TMP/declared.all" > "$TMP/declared"

if [ -s "$TMP/declared.all" ]; then
  uniq -d "$TMP/declared.all" > "$TMP/dups"
else
  : > "$TMP/dups"
fi

if [ -s "$TMP/dups" ]; then
  err b "an id is declared more than once — a rule lives in exactly one file, in exactly one form"
  while read -r id; do
    awk -F'\t' -v id="$id" '$1 == id { printf "  %-10s %s (%s)\n", $1, $2, $3 }' "$TMP/decl" >&2
  done < "$TMP/dups"
fi

# --- (c) the declared set is the inventory --------------------------------------------------------

comm -23 "$TMP/inventory" "$TMP/declared" > "$TMP/missing"
comm -13 "$TMP/inventory" "$TMP/declared" > "$TMP/extra"

if [ -s "$TMP/missing" ]; then
  err c "these rules are in the inventory but declared nowhere — they were dropped, not moved"
  awk '{ printf "  %s\n", $0 }' "$TMP/missing" >&2
fi
if [ -s "$TMP/extra" ]; then
  err c "these ids are declared but are not in the inventory — a new rule is added to the inventory in this script, in the same commit"
  awk '{ printf "  %s\n", $0 }' "$TMP/extra" >&2
fi

# --- (d) part two: a bullet lives in the file its prefix names ------------------------------------
# `BR-P` and `BR-PB` collide, so resolution is longest match. Headings are exempt: they are the
# legacy form and by definition still sit in the root file.

awk -F'\t' -v ROOT="$ROOT_FILE" '
  NR == FNR { pfile[$1] = $2; next }
  $3 != "bullet" { next }
  {
    best = ""; bestlen = 0
    for (p in pfile) {
      if (substr($1, 1, length(p)) == p && length(p) > bestlen) { best = p; bestlen = length(p) }
    }
    if (best == "") { printf "NOPREFIX\t%s\t%s\t\n", $1, $2; next }
    want = (pfile[best] == "this file") ? ROOT : pfile[best]
    if (want != $2) printf "WRONGFILE\t%s\t%s\t%s\n", $1, $2, want
  }
' "$TMP/prefixes" "$TMP/decl" > "$TMP/misfiled"

if [ -s "$TMP/misfiled" ]; then
  err d "a rule is written in a file its prefix does not name"
  awk -F'\t' '
    $1 == "NOPREFIX" { printf "  %-10s %s — no prefix table row matches\n", $2, $3; next }
    { printf "  %-10s %s — belongs in %s\n", $2, $3, $4 }
  ' "$TMP/misfiled" >&2
fi

# --- (e) every citation resolves ------------------------------------------------------------------

# `core.quotePath=false` because it defaults to TRUE: `git ls-files` would render `año.md` as
# the literal string `"a\303\261o.md"`, which grep then cannot open — and `-s` plus `|| true`
# below would swallow both the warning and the exit code, so the file's citations would simply not be
# counted. In any non-English codebase that is a hole, not a corner case. With it off the only paths
# still quoted are those holding a control character, a quote or a backslash — refused outright
# rather than skipped, because grep cannot open any of the three as emitted.
git -c core.quotePath=false ls-files > "$TMP/allfiles"
[ -s "$TMP/allfiles" ] || { printf 'FAIL: git ls-files returned nothing.\n' >&2; exit 1; }
if grep -q '^"' "$TMP/allfiles"; then
  printf 'FAIL: a tracked path needs C-quoting (control character, quote or backslash); check (e) cannot read it.\n' >&2
  exit 1
fi

{ grep -v -e '^apps/api/migrations/' -e '^\.ai/specs/' -e '^tests/ops/business-rules-index\.test\.sh$' "$TMP/allfiles" || true; } > "$TMP/scoped"
[ -s "$TMP/scoped" ] || { printf 'FAIL: every tracked file was excluded from check (e).\n' >&2; exit 1; }

# `-s` because `git ls-files` reports a symlinked directory (`.claude/skills/*`) as one entry and grep
# would otherwise warn on each; `-I` skips binaries. `|| true` because xargs exits non-zero when a
# batch contains no match at all, which is the normal case for most batches.
#
# `-e PATTERN --` rather than a bare pattern: xargs appends the filenames as trailing operands, so a
# path whose basename starts with `-` is otherwise parsed as options and grep aborts the ENTIRE batch
# — thousands of files contributing zero citations, with `|| true` discarding the exit code. That is a
# vacuous pass of the check, which is the one failure shape a gate must not have.
{ tr '\n' '\0' < "$TMP/scoped" | xargs -0 grep -Isoh -E -e "$ID_RE" -- || true; } \
  | { grep -v '^BR-XX' || true; } | sort -u > "$TMP/cited"

awk -F'|' '
  /^## Retired ids/ { inblk = 1; next }
  inblk && /^## / { inblk = 0 }
  inblk && $2 ~ /`BR-[A-Z][A-Z]?[A-Z]?[0-9][0-9][0-9]?`/ {
    id = $2; gsub(/[ `]/, "", id); print id
  }
' "$ROOT_FILE" | sort -u > "$TMP/retired"

sort -u "$TMP/declared" "$TMP/retired" > "$TMP/known"
comm -23 "$TMP/cited" "$TMP/known" > "$TMP/dangling"

if [ -s "$TMP/dangling" ]; then
  err e "these ids are cited in the tree but resolve to no rule — declare them, or list them under \`## Retired ids\` in $ROOT_FILE"
  while read -r id; do
    printf '  %s\n' "$id" >&2
    { tr '\n' '\0' < "$TMP/scoped" | xargs -0 grep -Isln -e "$id" -- || true; } \
      | awk '{ printf "      %s\n", $0 }' >&2
  done < "$TMP/dangling"
fi

# --- (f) the lessons ------------------------------------------------------------------------------

{ grep -oE "^## ${LESSON_RE}" "$LESSONS_FILE" || true; } | awk '{ print $2 }' | sort > "$TMP/lessons.all"
sort -u "$TMP/lessons.all" > "$TMP/lessons"
uniq -d "$TMP/lessons.all" > "$TMP/lessons.dups"

if [ -s "$TMP/lessons.dups" ]; then
  err f "a lesson id heads more than one section in $LESSONS_FILE"
  awk '{ printf "  %s\n", $0 }' "$TMP/lessons.dups" >&2
fi

comm -23 "$TMP/lesson-inventory" "$TMP/lessons" > "$TMP/lessons.missing"
comm -13 "$TMP/lesson-inventory" "$TMP/lessons" > "$TMP/lessons.extra"

if [ -s "$TMP/lessons.missing" ]; then
  err f "these lessons are in the inventory but head no section in $LESSONS_FILE — they were dropped"
  awk '{ printf "  %s\n", $0 }' "$TMP/lessons.missing" >&2
fi
if [ -s "$TMP/lessons.extra" ]; then
  err f "these lesson headings are not in the inventory (L-004 has never existed and must not be invented)"
  awk '{ printf "  %s\n", $0 }' "$TMP/lessons.extra" >&2
fi

# --- report ---------------------------------------------------------------------------------------

echo "Business-rule and lesson index:"
note "rule files (root + per-context)"  "$(wc -l < "$TMP/declfiles" | tr -d ' ')"
note "rules declared"                   "$(wc -l < "$TMP/declared" | tr -d ' ') of $(wc -l < "$TMP/inventory" | tr -d ' ')"
note "  still as legacy \`### BR-\` headings" "$(awk -F'\t' '$3 == "heading"' "$TMP/decl" | wc -l | tr -d ' ')"
note "  as \`- **BR-**\` bullets"          "$(awk -F'\t' '$3 == "bullet"' "$TMP/decl" | wc -l | tr -d ' ')"
note "retired ids"                      "$(wc -l < "$TMP/retired" | tr -d ' ')"
note "distinct ids cited in the tree"   "$(wc -l < "$TMP/cited" | tr -d ' ')"
note "lessons"                          "$(wc -l < "$TMP/lessons" | tr -d ' ') of $(wc -l < "$TMP/lesson-inventory" | tr -d ' ')"

if [ "$fail" -ne 0 ]; then
  echo >&2
  echo "The rule index has drifted. A rule id is a permanent address: it is cited from PHP, from tests," >&2
  echo "from docs/ and from every archived spec, and none of those are ever re-read. Restore the rule" >&2
  echo "rather than relaxing this gate." >&2
  exit 1
fi

echo
echo "OK — every rule and lesson id is declared once, filed with its context, and every citation resolves."
