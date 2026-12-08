---
name: translate-strings
description: Extract new/changed user-facing strings in apps/web into every next-intl message catalog (en source + one translation per configured locale) and keep key-parity green. Triggers on "translate strings", "update translations", "i18n strings", "add translations", after adding any web UI text.
---

# Translate Strings (apps/web i18n)

`apps/web` is internationalized with **next-intl** using an as-needed locale prefix: English is the
default and served at `/` (no prefix), Spanish is served under `/es`. Every user-facing string MUST
come from the message catalogs — never a hard-coded literal. Run this skill whenever a feature or fix
adds or changes visible text in `apps/web`.

> Scope: **`apps/web` only**. `apps/admin` is not internationalized. Skip files under `apps/admin/`.

## When to run

- During `/implement-spec` (per phase) when the phase touches `apps/web` UI.
- During `/fix` when the fix adds or changes web-facing text.
- Before `/check-and-commit` / `/open-pr` when `apps/web/src/**` UI files are staged.

## The catalogs

- `apps/web/messages/en.json` — **source of truth** (English).
- One sibling catalog per non-default locale (`es.json`), each mirroring `en.json` key-for-key.
  **`apps/web/src/i18n/routing.ts` is the authority on which locales exist** — read
  `routing.locales` rather than assuming this list, and translate into every one of them.
- Keys are namespaced by feature area (`common`, `nav`, `home`, `auth`, …). Reuse an existing
  namespace before inventing one. Shared words (Save, Cancel, Loading…) live in `common`.

## Access patterns (how strings are consumed)

- **Server Components (async)**: `const t = await getTranslations('namespace')` from `next-intl/server`.
- **Server Components (sync)** and **Client Components**: `const t = useTranslations('namespace')` from `next-intl`.
- **Metadata** (`generateMetadata`): `getTranslations({ locale, namespace })`.
- **Links that stay in-app**: import `Link`, `useRouter`, `usePathname`, `redirect` from
  `@/i18n/navigation` (locale-aware) — NOT from `next/link` / `next/navigation`.
- **Links to non-localized routes** (e.g. an OAuth start URL): keep a plain `<a>` and add
  `{/* eslint-disable-next-line @next/next/no-html-link-for-pages -- … */}`.
- **Plurals / interpolation**: use ICU syntax, e.g.
  `"itemsAria": "{count, plural, one {# item} other {# items}}"` consumed as
  `t('itemsAria', { count })`.

## The base

`$BASE` below is the commit this work started from — `origin/main` unless the branch is stacked on
another: `BASE="${1:-origin/main}"`. A base that reaches back past this branch re-extracts every
string an earlier commit already translated, as though it were new.

## Workflow

1. **Find new/changed strings.** Diff the branch against its base for `apps/web/src/**`:
   ```bash
   git diff --merge-base "$BASE" -- apps/web/src | grep -nE '>[^<>{]*[A-Za-z]{2,}[^<>{]*<|(aria-label|placeholder|title|alt)='
   ```
   Also eyeball added JSX text nodes and string props (`aria-label`, `placeholder`, `title`).
2. **Flag hard-coded literals.** Any user-facing literal not routed through `t(...)` is a
   finding — wire it through `useTranslations`/`getTranslations` (add the `t` call + a key).
   Ignore non-user-facing strings (test ids, `className`, `href`, data keys, `console`/logger).
3. **Add keys to `en.json`** under the right namespace. Use a descriptive camelCase leaf key.
4. **Add the translation to every other catalog** (`es.json`, …) at the identical key path.
5. **Verify parity + lint:**
   ```bash
   make test-web    # runs apps/web/src/lib/message-parity.test.ts — fails if a key is missing in any catalog
   make lint-web    # tsc + eslint (catches missing namespace / bad t() usage)
   ```
   During a spec phase, run `apps/web/src/lib/message-parity.test.ts` as a one-off file, the way
   `.ai/skills/integration-tests/SKILL.md` documents: a catalog change pulls most of the web suite
   into `make test-web`'s related-files run. The full `make test-web` runs once, at the pre-PR gate.
6. **Report**: list the keys added (per namespace) and any literals that still need extraction
   in files you did not migrate this pass.

## Rules

- **Never** leave a user-facing literal inline in `apps/web/src/**`, in any language.
- **Never** add a key to `en.json` without adding the same key to **every** other catalog — the
  parity test (`apps/web/src/lib/message-parity.test.ts`) is the CI gate of record.
- **Never** translate user-generated content (entity names, user-authored text, data values) —
  only application chrome.
- Keep the key **structure identical** across locales; only the values differ.
- Prefer reusing an existing key over adding a near-duplicate.

## Definition of done

- Every new/changed web string is consumed via `t(...)`.
- Every catalog has an identical key set to `en.json` (parity test green).
- `make lint-web` passes, and the parity test passes as a one-off file during a phase and
  through the full `make test-web` at the pre-PR gate.
