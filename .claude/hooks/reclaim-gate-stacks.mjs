#!/usr/bin/env node
// PostToolUse hook (matcher: Bash). Once a `gh pr create` has succeeded, drop the gate stacks of
// the tree it ran in: `make reclaim-gate-stacks` there. See README.md beside this file.
//
// Fails open: any unreadable payload, unknown shape or missing repository does nothing. A hook
// must never be the reason a PR cannot be opened, and a failed teardown is reported, not raised.

import { existsSync, readFileSync } from 'node:fs';
import { execFileSync, spawnSync } from 'node:child_process';
import { join } from 'node:path';

const PR_COMMAND = /(^|[\s;&|(`])gh\s+pr\s+create(\s|$)/;
const PR_URL = /https:\/\/github\.com\/[\w.-]+\/[\w.-]+\/pull\/\d+/;

function done(message) {
  if (message) {
    process.stdout.write(
      JSON.stringify({
        hookSpecificOutput: { hookEventName: 'PostToolUse', additionalContext: message },
      }),
    );
  }
  process.exit(0);
}

let input;
try {
  input = JSON.parse(readFileSync(0, 'utf8'));
} catch {
  done();
}

if (input?.tool_name !== 'Bash') done();
if (!PR_COMMAND.test(String(input.tool_input?.command ?? ''))) done();

const url = JSON.stringify(input.tool_response ?? '').match(PR_URL);
if (!url) done();

let root;
try {
  root = execFileSync('git', ['rev-parse', '--show-toplevel'], {
    cwd: input.cwd || process.cwd(),
    encoding: 'utf8',
    stdio: ['ignore', 'pipe', 'ignore'],
  }).trim();
} catch {
  done();
}
if (!existsSync(join(root, 'Makefile'))) done();

const result = spawnSync('make', ['--no-print-directory', 'reclaim-gate-stacks'], {
  cwd: root,
  encoding: 'utf8',
});
const tail = `${result.stdout ?? ''}${result.stderr ?? ''}`.trim().split('\n').slice(-3).join('\n');

if (result.status === 0) {
  done(
    `${url[0]} is open. The gate stacks of ${root} were dropped with their volumes ` +
      `(make reclaim-gate-stacks); the dev stack is untouched. Do not re-run the gates now: ` +
      `they were green when the PR opened, and a re-run only rebuilds the stacks.`,
  );
}
done(
  `${url[0]} is open, but 'make reclaim-gate-stacks' exited ${result.status} in ${root}. ` +
    `Run it by hand. Last output:\n${tail}`,
);
