---
name: init
description: Bootstrap a fresh clone of the project for local development. Checks prerequisites, copies .env.local, personalizes the project. Triggers on "init", "bootstrap", "set up locally", "first time setup", "getting started", "how do I run this".
---

# Init

Onboarding wizard for a fresh clone. Checks the environment, sets up config, and personalizes the template so every future AI session knows what you're building.

> **Note:** This skill is the AI-guided alternative to `make init`. It cannot patch `/etc/hosts` because that requires `sudo`. If you are on Linux and need `.localhost` routing, run `sudo make init` from the terminal first — it patches hosts and installs skills.

## Workflow

1. **Check prerequisites** — report what's missing, don't abort:
   - `docker info` — Docker running?
   - `docker compose version` — Compose v2.24+?
   - `make --version` — GNU Make available?
   - `git --version` — always present if we got here.
   - `gh --version` — GitHub CLI; required for PR workflows ([install](https://cli.github.com/)).

2. **Copy `.env.local`** if it doesn't exist. Do this in the **main checkout** (`.env.local` is untracked, per-checkout local config — it is not a personalization edit and does not belong on a branch):
   ```sh
   [ -f .env.local ] || cp .env.dist .env.local
   echo "Review .env.local and adjust APP_SECRET / JWT_PASSPHRASE / DB credentials before production use."
   ```

3. **Install the process skills.** `/new-feature`, `/spec-writing`, `/implement-spec`, `/open-pr`,
   `/ship` and the rest of the delivery loop are the
   [engineering-loop](https://github.com/jperdior/engineering-loop) Claude Code plugin, installed per
   user — not files in this repository. If `/plugin` does not list `engineering-loop`, tell the
   developer to run, in Claude Code:

   ```
   /plugin marketplace add jperdior/engineering-loop
   /plugin install engineering-loop@engineering-loop
   ```

   plus `superpowers@claude-plugins-official`, which its skills invoke.

4. **Personalize the project**: run `/customize-project` to rename placeholder package names and add your project description to `AGENTS.md`. This is the right time — before the first image build. `/customize-project` makes its edits in its **own isolated worktree** branched from `main` and opens a PR — it never mutates the main checkout, consistent with `/fix` and `/new-feature`. Init does **not** branch itself; it delegates all tracked-file changes to `/customize-project`.

5. **Explain the three stack modes**:
   - **Headless test stack** (default for development) — the DB-backed gates (`make test` / `make test-api`) auto-start it per-worktree on first use; the standalone gates (`make lint`, `make lint-web`, `make build-web`) need no DB and run in ephemeral containers. Port-free, parallel-safe. No `make start` needed for development.
   - **Isolated e2e stack** (for `make test-e2e`) — a disposable, **port-free** per-worktree stack (postgres + redis + api + web) that `make test-e2e` brings up, resets from scratch, runs the Playwright journey against, then `make stop-e2e` tears down. No `make start` needed; it coexists with the dev stack and other worktrees.
   - **Full dev stack** (for browser testing) — `make start` brings up Traefik + Postgres + Redis + Mailpit with host ports. Needed only when you want to see the app in a browser.

6. **Offer the delivery loop's credentials.** The loop builds a spec unattended, and inside a
   container (`LOOP_SANDBOX=1`) it inherits none of the developer's logins — on macOS the Claude
   credential is in the Keychain, so there is nothing to mount. Two tokens are needed, both minted in
   a browser, both lasting about a year.

   Do **not** ask for them in chat — a pasted token lands in the transcript. Tell the developer to run:

   ```sh
   ~/.claude/plugins/cache/engineering-loop/engineering-loop/*/loop/setup-loop.sh
   ```

   It explains each token at the point it asks for it, reads them without echoing, and writes
   `~/.config/engineering-loop/loop.env` at 0600. `--show` reports which are set without printing
   any value. Skip this if `setup-loop.sh --show` already reports both as set.

   That file holds only what is personal. The host contract the loop and `/run-gates` read —
   the gates, the worktree cleanup, the generated paths, the denied commands — is derived from the
   root `AGENTS.md` into each spec's `## Gates` section; nothing to set. Mention that
   `LOOP_SANDBOX=1` also needs the plugin's `sandbox/build.sh` once.

7. **Report next steps**.

## Output

```
✅ Project initialized.

Config:
  .env.local: created (review APP_SECRET, JWT_PASSPHRASE, DB credentials)
  Project personalized: yes / no
  engineering-loop plugin: installed / missing

Ready to work:
  make test               — run the tests your branch reaches (auto-starts headless stack)
  make lint               — run quality checks on what your branch changed
  /new-feature feat-<slug>  — create a worktree + branch for your first feature
  /spec-writing             — design your first feature spec-first (recommended)

Need a browser preview?
  make start              — full dev stack with host ports (single instance)
```

## Rules

- Never overwrite an existing `.env.local` — only copy if missing.
- Never edit tracked files in the main checkout from this skill — all personalization edits go through `/customize-project`, which runs in its own worktree and opens a PR.
- Never run `make start` from this skill — that's a separate user decision.
- Do not attempt to patch `/etc/hosts` — that requires sudo and must be done via `make init`.
