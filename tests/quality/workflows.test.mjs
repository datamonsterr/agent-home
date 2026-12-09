import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';

for (const [job, timeout] of [['mutation', 60], ['screens', 30]]) {
  test(`${job} exposes a caller-configurable job timeout defaulting to ${timeout} minutes`, () => {
    const workflow = readFileSync(new URL(`../../.github/workflows/${job}.yml`, import.meta.url), 'utf8');
    const input = /^ {6}timeout-minutes:\n((?: {8}.*\n)+)/m.exec(workflow)?.[1] ?? '';
    assert.match(input, /^ {8}type: number$/m);
    assert.match(input, new RegExp(`^ {8}default: ${timeout}$`, 'm'));
    const jobConfig = new RegExp(`^ {2}${job}:\\n((?: {4}.*\\n|\\n)+)`, 'm').exec(workflow)?.[1] ?? '';
    assert.match(jobConfig, /^ {4}timeout-minutes: \$\{\{ inputs\.timeout-minutes \}\}$/m);
  });
}
