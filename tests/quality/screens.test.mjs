import assert from 'node:assert/strict';
import { execFile } from 'node:child_process';
import { mkdir, mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { after, before, test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { promisify } from 'node:util';
import { runSweep } from '../../quality/screens/sweep.mjs';

const fixture = new URL('../fixtures/screens-app/', import.meta.url);
const cli = fileURLToPath(new URL('../../quality/screens/sweep.mjs', import.meta.url));
const routes = JSON.parse(await readFile(new URL('routes.json', fixture), 'utf8'));
const viewports = ['360x800', '768x1024', '1280x800', '1920x1080'];
const exec = promisify(execFile);

let baseUrl;
let temp;
const server = createServer(async (request, response) => {
  const { pathname } = new URL(request.url, 'http://localhost');
  if (pathname === '/favicon.ico') return response.writeHead(204).end();
  if (pathname === '/offline') return request.socket.destroy();
  if (pathname === '/clean.html/') return response.writeHead(302, { Location: '/clean.html' }).end();
  if (pathname === '/network.html') {
    return response.writeHead(200, { 'Content-Type': 'text/html' }).end(
      '<img src="/missing-image"><img src="/offline"><script>throw Error("fixture exception")</script>',
    );
  }
  try {
    if (!/^\/[a-z-]+\.html$/.test(pathname)) return response.writeHead(404).end();
    const contents = await readFile(new URL(pathname.slice(1), fixture));
    response.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' }).end(contents);
  } catch (error) {
    response.writeHead(error.code === 'ENOENT' ? 404 : 500).end();
  }
});

before(async () => {
  temp = await mkdtemp(join(tmpdir(), 'screens-test-'));
  await new Promise((resolve, reject) => server.once('error', reject).listen(0, '127.0.0.1', resolve));
  baseUrl = `http://127.0.0.1:${server.address().port}`;
});

after(async () => {
  await new Promise((resolve) => server.close(resolve));
  if (temp) await rm(temp, { recursive: true, force: true });
});

test('sweeps the default viewports and reports every fixture regression', async () => {
  const { results, failed } = await runSweep({ baseUrl, routes, outDir: join(temp, 'sweep') });
  const cell = (route, viewport = viewports[0]) => results.find((item) => (
    item.route === `/${route}.html` && item.viewport === viewport
  ));
  assert.equal(results.length, routes.length * viewports.length);
  assert.equal(failed, true);
  assert.ok(cell('overflow').findings.some(({ check, detail }) => check === 'overflow' && /600.*360/.test(detail)));
  for (const viewport of viewports.slice(1)) {
    assert.ok(!cell('overflow', viewport).findings.some(({ check }) => check === 'overflow'));
  }
  assert.ok(cell('tiny-button').findings.some(({ check, selector }) => check === 'tap-target' && selector === 'button#tiny'));
  assert.ok(cell('console-error').findings.some(({ check, detail }) => check === 'console' && detail.includes('fixture console error')));
  assert.ok(cell('blurry').findings.some(({ check }) => check === 'blurry-image'));
  assert.ok(cell('clipped').findings.some(({ check }) => check === 'text-clip'));
  for (const viewport of viewports) assert.deepEqual(cell('clean', viewport).findings, []);
});

test('matches route ignores against the element or its ancestors and global ignores against messages', async () => {
  const { results, failed } = await runSweep({
    baseUrl,
    routes: {
      ignore: ['console:fixture console'],
      routes: [
        { path: '/tiny-button.html', waitFor: '#tiny', ignore: ['tap-target:.legal'] },
        '/console-error.html',
      ],
    },
    viewports: ['360x800'],
    outDir: join(temp, 'ignore'),
  });
  assert.equal(failed, false);
  assert.deepEqual(results.map(({ findings }) => findings), [[], []]);
  assert.deepEqual(results.map(({ ignored }) => ignored.map(({ check }) => check)), [['tap-target'], ['console']]);
});

test('collects page errors, HTTP errors and failed requests and matches network ignores by URL', async () => {
  const outDir = join(temp, 'network');
  const { results: [result, failedNavigation] } = await runSweep({
    baseUrl,
    routes: [{ path: '/network.html', ignore: ['network:/missing-image', 'network:ERR_EMPTY_RESPONSE'] }, '/offline'],
    viewports: '360x800',
    outDir,
  });
  assert.ok(result.ignored.some(({ check, detail }) => check === 'network' && /404.*\/missing-image|\/missing-image.*404/.test(detail)));
  assert.ok(result.findings.some(({ check, detail }) => check === 'network' && /\/offline/.test(detail) && /ERR_/.test(detail)));
  assert.ok(result.findings.some(({ check, detail }) => check === 'console' && detail.includes('fixture exception')));
  assert.ok(failedNavigation.findings.some(({ check, detail }) => check === 'network' && detail.includes('/offline')));
  assert.ok(failedNavigation.findings.some(({ check, detail }) => check === 'error' && /navigation/i.test(detail)));
  assert.ok((await readFile(join(outDir, failedNavigation.screenshot))).length > 0);
});

test('cell errors are ignorable and the sweep writes both reports after wait, scan and screenshot failures', async () => {
  const outDir = join(temp, 'cell-errors');
  await mkdir(join(outDir, 'shots', 'broken-shot__360x800.png'), { recursive: true });
  const report = await runSweep({
    baseUrl,
    routes: [
      { path: '/clean.html', name: 'missing-selector', waitFor: '#missing' },
      { path: '/scan-error.html', ignore: ['error:fixture scan error'] },
      { path: '/clean.html', name: 'broken-shot' },
      '/clean.html',
    ],
    viewports: '360x800',
    outDir,
  });
  const [wait, scan, shot, clean] = report.results;
  assert.ok(wait.findings.some(({ check, detail }) => check === 'error' && /waitFor.*#missing/i.test(detail)));
  assert.ok(scan.ignored.some(({ check, detail }) => check === 'error' && /scan.*fixture scan error/i.test(detail)));
  assert.deepEqual(scan.findings, []);
  assert.ok(shot.findings.some(({ check, detail }) => check === 'error' && /screenshot/i.test(detail)));
  assert.equal(shot.screenshot, null);
  assert.deepEqual(clean.findings, []);
  assert.ok((await readFile(join(outDir, clean.screenshot))).length > 0);
  assert.deepEqual(JSON.parse(await readFile(join(outDir, 'report.json'), 'utf8')), report);
  assert.match(await readFile(join(outDir, 'index.html'), 'utf8'), /Screenshot unavailable/);
});

test('reports client-side pathname redirects unless allowed or ignored', async () => {
  const { results: [redirected, allowed, ignored, unchanged] } = await runSweep({
    baseUrl,
    routes: [
      '/redirect.html',
      { path: '/redirect.html', allowRedirect: true },
      { path: '/redirect.html', ignore: ['redirect:/clean.html'] },
      '/clean.html/?fixture=1',
    ],
    viewports: '360x800',
    outDir: join(temp, 'redirect'),
  });
  const finding = { check: 'redirect', detail: '/redirect.html redirected to /clean.html' };
  assert.deepEqual(redirected.findings, [finding]);
  assert.deepEqual(allowed.findings, []);
  assert.deepEqual(ignored.findings, []);
  assert.deepEqual(ignored.ignored, [finding]);
  assert.deepEqual(unchanged.findings, []);
});

test('uses raw srcset raster pixels and scans below-the-fold lazy images at both DPRs', async () => {
  const { results } = await runSweep({
    baseUrl, routes: ['/raster.html'], viewports: '360x800,360x800@2', outDir: join(temp, 'raster'),
  });
  assert.deepEqual(
    results.map(({ findings }) => findings.filter(({ check }) => check === 'blurry-image').map(({ selector }) => selector)),
    [['img#lazy'], ['img#lazy']],
  );
});

test('detects clipped descendant text inside the button once', async () => {
  const { results: [{ findings }] } = await runSweep({
    baseUrl, routes: ['/nested-layout.html'], viewports: '360x800', outDir: join(temp, 'nested-layout'),
  });
  assert.deepEqual(findings.filter(({ check }) => check === 'text-clip').map(({ selector }) => selector), ['button#clipped']);
});

test('reports real vertical clipping while skipping font ink and screen-reader-only text', async () => {
  const { results: [{ findings }] } = await runSweep({
    baseUrl, routes: ['/vertical-text.html'], viewports: '360x800', outDir: join(temp, 'vertical-text'),
  });
  assert.deepEqual(findings.filter(({ check }) => check === 'text-clip').map(({ selector }) => selector), ['div#real-clip']);
});

test('flags tiny nav links while counting labels toward tap size and exempting prose links', async () => {
  const { results: [{ findings }] } = await runSweep({
    baseUrl, routes: ['/nested-layout.html'], viewports: '360x800', outDir: join(temp, 'tap-targets'),
  });
  assert.deepEqual(findings.filter(({ check }) => check === 'tap-target').map(({ selector }) => selector), ['a#first', 'a#second']);
});

test('an overflow selector must match every outermost contributor', async () => {
  const { results: [partial, all] } = await runSweep({
    baseUrl,
    routes: [
      { path: '/wide-pair.html', ignore: ['overflow:#first'] },
      { path: '/wide-pair.html', ignore: ['overflow:.wide'] },
    ],
    viewports: '360x800',
    outDir: join(temp, 'wide-pair'),
  });
  const finding = partial.findings.find(({ check }) => check === 'overflow');
  assert.equal(finding?.selector, 'div#first, div#second');
  assert.deepEqual(all.findings, []);
  assert.deepEqual(all.ignored, [finding]);
});

test('uses DPR for image checks and keeps screenshots for both DPRs', async () => {
  const { results } = await runSweep({
    baseUrl,
    routes: ['/clean.html'],
    viewports: '360x800,360x800@2',
    outDir: join(temp, 'dpr'),
  });
  assert.deepEqual(results[0].findings, []);
  assert.ok(results[1].findings.some(({ check }) => check === 'blurry-image'));
  assert.notEqual(results[0].screenshot, results[1].screenshot);
});

test('CLI exits 1 for findings, writes reports and PNGs, and exits 0 for a clean route', async () => {
  const routesFile = join(temp, 'routes.json');
  const summary = join(temp, 'step-summary.md');
  const outDir = join(temp, 'cli');
  const args = [cli, '--base-url', baseUrl, '--routes', routesFile, '--viewports', '360x800', '--out', outDir];
  await writeFile(routesFile, JSON.stringify([{ path: '/tiny-button.html', name: 'Tiny Button' }]));
  await assert.rejects(exec(process.execPath, args, { env: { ...process.env, GITHUB_STEP_SUMMARY: summary } }), (error) => {
    assert.equal(error.code, 1);
    assert.match(error.stdout, /screens: 1 routes x 1 viewports, 1 failing cells, 1 findings \(0 ignored\)/);
    return true;
  });
  const report = JSON.parse(await readFile(join(outDir, 'report.json'), 'utf8'));
  const sheet = await readFile(join(outDir, 'index.html'), 'utf8');
  const png = await readFile(join(outDir, 'shots', 'tiny-button__360x800.png'));
  assert.equal(report.failed, true);
  assert.match(sheet, /shots\/tiny-button__360x800\.png/);
  assert.match(sheet, /tap-target/);
  assert.equal(png.subarray(0, 8).toString('hex'), '89504e470d0a1a0a');
  assert.match(await readFile(summary, 'utf8'), /\|[^\n]*tap-target[^\n]*\|/);

  await writeFile(routesFile, JSON.stringify(['/clean.html']));
  await exec(process.execPath, [...args.slice(0, -1), join(temp, 'clean-cli')]);
});

test('CLI exits 2 for invalid usage or configuration', async () => {
  await assert.rejects(exec(process.execPath, [cli]), { code: 2 });
  await assert.rejects(exec(process.execPath, [cli, '--base-url', baseUrl, '--routes', fileURLToPath(new URL('routes.json', fixture)), '--viewports', '0x800']), { code: 2 });
});

test('storageState and initScript in routes.json seed a session before each page', async () => {
  const dir = await mkdtemp(join(temp, 'session-'));
  await writeFile(join(dir, 'init.js'), "localStorage.setItem('fixture-session', 'yes');\n");
  await writeFile(join(dir, 'state.json'), JSON.stringify({
    cookies: [{ name: 'fixture-cookie', value: '1', domain: '127.0.0.1', path: '/', expires: -1, httpOnly: false, secure: false, sameSite: 'Lax' }],
    origins: [],
  }));
  const signedOut = await runSweep({ baseUrl, routes: ['/needs-session.html'], viewports: '360x800', outDir: join(dir, 'out-a') });
  assert.ok(signedOut.results[0].findings.some(({ check }) => check === 'console'));
  const signedIn = await runSweep({
    baseUrl,
    routes: { storageState: 'state.json', initScript: 'init.js', routes: ['/needs-session.html'] },
    routesDir: dir,
    viewports: '360x800',
    outDir: join(dir, 'out-b'),
  });
  assert.deepEqual(signedIn.results[0].findings, []);
});
