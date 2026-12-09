import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { existsSync, mkdtempSync, readFileSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { check, select } from '../../quality/mutation/gate.mjs';

const gate = fileURLToPath(new URL('../../quality/mutation/gate.mjs', import.meta.url));
const fixture = fileURLToPath(new URL('../fixtures/mutation-app/', import.meta.url));

test('select applies globs and exclusions to changed paths relative to the working directory', () => {
  const changed = [
    'app/src/price.ts', 'app/src/price.test.ts', 'app/src/deep/price.spec.ts',
    'app/src/types.d.ts', 'app/src/skip.ts', 'app/src/deep/keep.ts',
    'app/other.ts', 'different/src/price.ts', 'app/src/price.ts',
  ].join('\r\n');
  assert.deepEqual(select(changed, './src/**/*.ts\n!src/skip.ts', 'app'), [
    'src/price.ts', 'src/deep/keep.ts',
  ]);
  assert.deepEqual(select('app/docs.md\n', 'src/**', 'app'), []);
});

const mutants = (...statuses) => ({ mutants: statuses.map((status) => ({ status })) });

const report = {
  files: {
    'src/critical/price.ts': mutants(
      'Killed', 'Killed', 'Killed', 'Timeout', 'NoCoverage',
      'CompileError', 'RuntimeError', 'Ignored', 'Pending',
    ),
    'src/critical/types.ts': mutants('CompileError'),
    'src/helper.ts': mutants('Survived', 'Survived'),
  },
};

test('check counts timeouts as detected, no coverage as undetected, and ignores invalid mutants', () => {
  const result = check(report, { critical: 'src/critical/**' });
  assert.equal(result.passed, true);
  assert.equal(result.summary, 'mutation: critical 80.0% (>= 80) PASS on 1 file; overall 57.1%; 2 survivors');
  assert.match(result.markdown, /\| src\/critical\/types\.ts \| n\/a \| 0 \| 0 \| 0 \| yes \|/);
  assert.match(result.markdown, /\| src\/helper\.ts \| 0\.0% \| 0 \| 2 \| 0 \| no \|/);
});

test('check compares the aggregate mutant counts against the threshold', () => {
  const below = {
    files: {
      'src/a.ts': mutants(...Array(799).fill('Killed')),
      'src/b.ts': mutants(...Array(201).fill('NoCoverage')),
    },
  };
  const result = check(below, { critical: 'src/**' });
  assert.equal(result.passed, false);
  assert.match(result.summary, /critical 79\.9% \(< 80\) FAIL on 2 files/);
});

test('check passes without valid critical mutants and only narrows the critical set', () => {
  assert.equal(check(report, { critical: '' }).passed, true);
  assert.equal(check(report, { critical: 'lib/**' }).passed, true);
  assert.match(check(report, { critical: 'src/critical/types.ts' }).summary, /critical n\/a PASS on 0 files/);
  assert.equal(check(report, { critical: 'src/**' }).passed, false);
  const result = check(report, { critical: 'src/**\n!src/critical/types.ts', only: 'src/critical/price.ts' });
  assert.equal(result.passed, true);
  assert.match(result.summary, /critical 80\.0% .*overall 57\.1%/);
  assert.equal(check(report, { critical: 'src/**', only: '' }).passed, true);
});

test('CLI prints one line, records the report summary, and lists at most 20 survivors', (t) => {
  const dir = mkdtempSync(join(tmpdir(), 'mutation-gate-'));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  const changedFile = join(dir, 'changed.txt');
  writeFileSync(changedFile, 'app/src/a.ts\napp/src/b.ts\n');
  const entry = join(dir, 'gate.mjs');
  symlinkSync(gate, entry, 'file');
  const selected = spawnSync(process.execPath, [
    entry, 'select', '--changed', changedFile, '--working-directory', 'app', '--mutate', 'src/**',
  ], { encoding: 'utf8' });
  assert.equal(selected.status, 0, selected.stderr);
  assert.equal(selected.stdout, 'src/a.ts,src/b.ts\n');

  const json = join(dir, 'mutation.json');
  const summary = join(dir, 'step-summary.md');
  const survivors = Array.from({ length: 21 }, (_, index) => ({
    status: 'Survived', location: { start: { line: index + 1 } },
    mutatorName: 'BooleanLiteral', replacement: 'false',
  }));
  writeFileSync(json, JSON.stringify({ files: { 'src/a.ts': { mutants: survivors } } }));
  const output = spawnSync(process.execPath, [
    gate, 'check', '--report', json, '--critical', 'src/**', '--threshold', '80', '--only', 'src/a.ts',
  ], { encoding: 'utf8', env: { ...process.env, GITHUB_STEP_SUMMARY: summary } });
  assert.equal(output.status, 1, output.stderr);
  assert.equal(output.stdout, 'mutation: critical 0.0% (< 80) FAIL on 1 file; overall 0.0%; 21 survivors\n');
  assert.equal(readFileSync(join(dir, 'summary.txt'), 'utf8'), output.stdout);
  const markdown = readFileSync(summary, 'utf8');
  assert.ok(markdown.startsWith(output.stdout));
  assert.match(markdown, /src\/a\.ts:1.*BooleanLiteral.*false/);
  assert.match(markdown, /src\/a\.ts:20/);
  assert.doesNotMatch(markdown, /src\/a\.ts:21/);
});

for (const [variant, status] of [['weak', 1], ['strong', 0]]) {
  test(`Stryker ${variant} suite ${status ? 'fails' : 'passes'} the gate`, {
    skip: process.env.QUALITY_E2E !== '1' && !existsSync(join(fixture, 'node_modules'))
      ? 'Run npm ci in tests/fixtures/mutation-app or set QUALITY_E2E=1 to require the fixture' : false,
  }, (t) => {
    const config = `stryker.${variant}.config.json`;
    const stryker = spawnSync('npx', ['--no-install', 'stryker', 'run', config], {
      cwd: fixture, encoding: 'utf8', timeout: 120_000,
    });
    assert.equal(stryker.status, 0, [stryker.error, stryker.stdout, stryker.stderr].join('\n'));

    const { GITHUB_STEP_SUMMARY: _summary, ...env } = process.env;
    const output = spawnSync(process.execPath, [
      gate, 'check', '--report', `reports/${variant}/mutation.json`, '--critical', 'src/**',
    ], { cwd: fixture, encoding: 'utf8', env });
    assert.equal(output.status, status, output.stderr);
    assert.match(output.stdout, status ? /FAIL.*; [1-9]\d* survivors/ : /PASS/);
    t.diagnostic(output.stdout.trim());
  });
}
