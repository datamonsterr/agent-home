import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { createRequire } from 'node:module';
import { existsSync, mkdtempSync, readFileSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { check, select } from '../../quality/mutation/gate.mjs';

const gate = fileURLToPath(new URL('../../quality/mutation/gate.mjs', import.meta.url));
const fixture = fileURLToPath(new URL('../fixtures/mutation-app/', import.meta.url));
const skipStryker = process.env.QUALITY_E2E !== '1' && !existsSync(join(fixture, 'node_modules'))
  ? 'Run npm ci in tests/fixtures/mutation-app or set QUALITY_E2E=1 to require the fixture' : false;

function tempDir(t) {
  const dir = mkdtempSync(join(tmpdir(), 'mutation-gate-'));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  return dir;
}

function runGate(cwd, args, env = process.env) {
  return spawnSync(process.execPath, [gate, ...args], { cwd, encoding: 'utf8', env });
}

function generateConfig(cwd, base, out, reportDir, incrementalFile, mutate, options = []) {
  return runGate(cwd, [
    'config', '--base', base, '--out', out, '--mutate-json', JSON.stringify(mutate),
    '--report-dir', reportDir, '--incremental-file', incrementalFile, ...options,
  ]);
}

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

test('select --json preserves NUL-delimited Git filenames containing commas and newlines', (t) => {
  const dir = tempDir(t);
  writeFileSync(join(dir, 'changed'), 'app/src/[id]/price,net.ts\0app/src/line\nbreak.ts\0');
  const result = runGate(dir, [
    'select', '--changed', 'changed', '--mutate', 'src/**', '--working-directory', 'app', '--json',
  ]);
  assert.equal(result.status, 0, result.stderr);
  assert.deepEqual(JSON.parse(result.stdout), ['src/[id]/price,net.ts', 'src/line\nbreak.ts']);
});

test('config discovers defaults in Stryker order and merges explicit JSON, ESM and CommonJS configs', async (t) => {
  const dir = tempDir(t);
  const reportDir = join(dir, 'report space');
  const base = {
    testRunner: 'vitest', reporters: ['dots', 'json'], mutate: ['old/**'],
    thresholds: { high: 85, low: 65, break: 60 },
    jsonReporter: { fileName: 'old.json' }, htmlReporter: { fileName: 'old.html' },
  };
  writeFileSync(join(dir, 'stryker.conf.cjs'), `module.exports = ${JSON.stringify(base)}`);
  writeFileSync(join(dir, 'stryker.config.json'), '{}');
  writeFileSync(join(dir, 'base.json'), JSON.stringify(base));
  writeFileSync(join(dir, 'base.mjs'), `export default ${JSON.stringify(base)}`);
  const mutate = ['src/{a,b}/**/*.ts', '!src/a/skip.ts'];
  for (const [index, name] of ['', 'base.json', 'base.mjs', 'stryker.conf.cjs'].entries()) {
    const out = `wrapper-${index}.mjs`;
    const result = generateConfig(dir, name, out, reportDir, 'cache.json', mutate);
    assert.equal(result.status, 0, result.stderr);
    const { default: config } = await import(pathToFileURL(join(dir, out)));
    assert.deepEqual(config, {
      ...base, mutate, reporters: ['dots', 'json', 'html', 'clear-text', 'progress'],
      thresholds: { ...base.thresholds, break: null },
      jsonReporter: { fileName: join(reportDir, 'mutation.json') },
      htmlReporter: { fileName: join(reportDir, 'html/index.html') },
      incremental: true, incrementalFile: 'cache.json',
    });
  }
});

test('config --literal matches only each PR path with the Stryker mutation matcher', { skip: skipStryker }, async (t) => {
  const dir = tempDir(t);
  const require = createRequire(join(fixture, 'package.json'));
  const core = dirname(require.resolve('@stryker-mutator/core'));
  const { FileMatcher } = await import(pathToFileURL(join(core, 'config/file-matcher.js')));
  const paths = [
    'src/[id]/price.ts', 'src/(group)/price.ts', 'src/{a}/price.ts', 'src/{a,b}/price.ts',
    'src/@(group)/price,net.ts', '!src/file?.ts', 'src/price.ts:1-2',
  ];
  const result = generateConfig(dir, '', 'wrapper.mjs', dir, 'cache.json', paths, ['--literal']);
  assert.equal(result.status, 0, result.stderr);
  const { default: config } = await import(pathToFileURL(join(dir, 'wrapper.mjs')));
  const similar = [
    'src/i/price.ts', 'src/id/price.ts', 'src/group/price.ts', 'src/a/price.ts',
    'src/b/price.ts', 'src/(group)/price,net.ts', '!src/file1.ts', 'src/price.ts', 'src/\uFFFFa,b}/price.ts',
  ];
  for (const [index, pattern] of config.mutate.entries()) {
    assert.ok(!pattern.startsWith('!') && !/:\d+-\d+$/.test(pattern));
    const matcher = new FileMatcher(pattern, false);
    assert.deepEqual([...paths, ...similar].filter((path) => matcher.matches(path)), [paths[index]]);
  }
  assert.equal(config.mutate.length, paths.length);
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

test('check --only fails with a summary when a selected critical file is missing', (t) => {
  const dir = tempDir(t);
  writeFileSync(join(dir, 'mutation.json'), JSON.stringify(report));
  const output = runGate(dir, [
    'check', '--report', 'mutation.json', '--critical', 'src/critical/**',
    '--only', JSON.stringify(['src/critical/price.ts', 'src/critical/[id]/new,price.ts', 'src/helper-missing.ts']),
  ]);
  assert.equal(output.status, 1, output.stderr);
  assert.match(output.stdout, /FAIL.*missing from (?:the )?report.*src\/critical\/\[id\]\/new,price\.ts/i);
  assert.doesNotMatch(output.stdout, /helper-missing/);
  assert.equal(readFileSync(join(dir, 'summary.txt'), 'utf8'), output.stdout);
});

test('CLI prints one line, records the report summary, and lists at most 20 survivors', (t) => {
  const dir = tempDir(t);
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
    skip: skipStryker,
  }, (t) => {
    const dir = tempDir(t);
    const wrapper = `.agent-home-stryker.${variant}-${process.pid}.mjs`;
    t.after(() => rmSync(join(fixture, wrapper), { force: true }));
    const incrementalFile = join(dir, 'incremental.json');
    writeFileSync(incrementalFile, JSON.stringify({ files: {} }));
    const config = generateConfig(fixture, `stryker.${variant}.config.json`, wrapper, dir, incrementalFile, ['src/price.ts']);
    assert.equal(config.status, 0, config.stderr);
    const stryker = spawnSync('npx', ['--no-install', 'stryker', 'run', wrapper, '--force'], {
      cwd: fixture, encoding: 'utf8', timeout: 120_000,
    });
    assert.equal(stryker.status, 0, [stryker.error, stryker.stdout, stryker.stderr].join('\n'));
    assert.match(stryker.stdout, /Force mode is activated, all mutants will be retested/);
    assert.ok(existsSync(join(dir, 'html/index.html')));
    assert.deepEqual(Object.keys(JSON.parse(readFileSync(incrementalFile, 'utf8')).files), ['src/price.ts']);

    const { GITHUB_STEP_SUMMARY: _summary, ...env } = process.env;
    const output = runGate(fixture, [
      'check', '--report', join(dir, 'mutation.json'), '--critical', 'src/**',
    ], env);
    assert.equal(output.status, status, output.stderr);
    assert.match(output.stdout, status ? /FAIL.*; [1-9]\d* survivors/ : /PASS/);
    t.diagnostic(output.stdout.trim());
  });
}
