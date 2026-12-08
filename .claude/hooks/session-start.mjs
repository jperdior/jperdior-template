#!/usr/bin/env node
// SessionStart hook. Fetches origin, brings the local `main` ref level with `origin/main` where that
// is a fast-forward, and tells the session where its tree stands. See README.md beside this file.
//
// Fails open: no repository, no network or any git error ends in a short note or in nothing. A hook
// must never be the reason a session cannot start.

import { execFileSync } from 'node:child_process';
import { readFileSync, realpathSync } from 'node:fs';
import { resolve } from 'node:path';

function done(message) {
  if (message) {
    process.stdout.write(
      JSON.stringify({
        hookSpecificOutput: { hookEventName: 'SessionStart', additionalContext: message },
      }),
    );
  }
  process.exit(0);
}

let input = {};
try {
  input = JSON.parse(readFileSync(0, 'utf8') || '{}');
} catch {
  input = {};
}
const cwd = input.cwd || process.env.CLAUDE_PROJECT_DIR || process.cwd();

function git(args, timeout = 10000) {
  return execFileSync('git', args, {
    cwd,
    encoding: 'utf8',
    timeout,
    stdio: ['ignore', 'pipe', 'ignore'],
  }).trim();
}

function tryGit(args, timeout) {
  try {
    return git(args, timeout);
  } catch {
    return null;
  }
}

if (tryGit(['rev-parse', '--is-inside-work-tree']) !== 'true') done();

const top = git(['rev-parse', '--show-toplevel']);
const gitDir = realpathSync(resolve(cwd, git(['rev-parse', '--git-dir'])));
const commonDir = realpathSync(resolve(cwd, git(['rev-parse', '--git-common-dir'])));
const linked = gitDir !== commonDir;
const branch = tryGit(['branch', '--show-current']) || '(detached HEAD)';

const fetched = tryGit(['fetch', 'origin', '--prune', '--quiet'], 30000) !== null;
if (!fetched) {
  done(
    `git fetch origin failed (offline?), so origin/main may be stale. Tree: ${top}, branch ${branch}. ` +
      'Run `git fetch origin` before trusting what origin/main contains.',
  );
}

const count = (range) => Number(tryGit(['rev-list', '--count', range]) ?? 'NaN');
const notes = [];

if (branch === 'main') {
  const behind = count('main..origin/main');
  if (behind > 0) {
    const ff = tryGit(['merge', '--ff-only', '--quiet', 'origin/main']);
    notes.push(
      ff === null
        ? `main is ${behind} commit(s) behind origin/main and could not fast-forward (local changes or divergence). Resolve that before reading code.`
        : `main was ${behind} commit(s) behind and is now fast-forwarded to origin/main.`,
    );
  } else {
    notes.push('main is level with origin/main.');
  }
} else {
  const mainBehind = count('main..origin/main');
  if (mainBehind > 0 && tryGit(['fetch', '.', 'origin/main:main']) !== null) {
    notes.push(`The local main ref was fast-forwarded ${mainBehind} commit(s) to origin/main.`);
  }
  const ahead = count('origin/main..HEAD');
  const behind = count('HEAD..origin/main');
  const [upstream = '', track = ''] = (
    tryGit(['for-each-ref', '--format=%(upstream)|%(upstream:track)', `refs/heads/${branch}`]) ?? ''
  ).split('|');
  const merged = track === '[gone]' || (upstream === `refs/remotes/origin/${branch}` && ahead === 0);
  if (linked) {
    if (merged) {
      notes.push(
        `This session is in worktree ${top} on branch ${branch}, whose remote branch is gone or contained in origin/main: it is merged. ` +
          'Before any other work, tell the user and ask whether to switch back to main and clean up the worktree ' +
          '(AGENTS.md → Session start).',
      );
    } else {
      notes.push(
        `This session is in worktree ${top} on branch ${branch}: ${ahead} commit(s) ahead of origin/main, ${behind} behind. ` +
          'The branch is the work; never check out main here.',
      );
    }
  } else {
    notes.push(
      `The main checkout is on branch ${branch} (${ahead} ahead of origin/main, ${behind} behind), not main. ` +
        'Before reading code for a new task, `git checkout main` so answers come from origin/main (AGENTS.md → Session start); ' +
        'stay only if the task is this branch.',
    );
  }
}

done(notes.join(' '));
