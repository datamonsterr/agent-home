import { appendFile, mkdir, readFile, writeFile } from 'node:fs/promises';
import { dirname, join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { parseArgs } from 'node:util';
import { chromium, errors } from 'playwright';

const defaultViewports = '360x800,768x1024,1280x800,1920x1080';
const checks = ['overflow', 'text-clip', 'tap-target', 'console', 'network', 'blurry-image'];
const eventChecks = ['console', 'network'];
const usage = 'node quality/screens/sweep.mjs --base-url URL --routes FILE [--viewports WxH,WxH@DPR] [--out DIR]';
class ConfigError extends Error {}

function parseIgnores(entries = []) {
  if (!Array.isArray(entries)) throw new ConfigError('ignore must be an array');
  return entries.map((entry) => {
    const [, check, match] = (typeof entry === 'string' && entry.match(/^([^:]+)(?::([\s\S]+))?$/)) || [];
    if (!checks.includes(check) || match?.trim() === '') throw new ConfigError(`Invalid ignore rule: ${entry}`);
    return { check, match };
  });
}

function slug(value) {
  return value.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '') || 'root';
}

function config({ baseUrl, routes, viewports }) {
  let base;
  try {
    base = new URL(baseUrl);
    if (!['http:', 'https:'].includes(base.protocol)) throw new Error();
  } catch {
    throw new ConfigError('base URL must be an absolute HTTP(S) URL');
  }

  const routeConfig = Array.isArray(routes) ? { routes } : routes;
  if (!Array.isArray(routeConfig?.routes) || !routeConfig.routes.length) {
    throw new ConfigError('routes must be a non-empty array');
  }
  const globalIgnores = parseIgnores(routeConfig.ignore);
  for (const key of ['storageState', 'initScript']) {
    if (routeConfig[key] !== undefined && (typeof routeConfig[key] !== 'string' || !routeConfig[key].trim())) {
      throw new ConfigError(`${key} must be a file path`);
    }
  }
  const names = new Set();
  const parsedRoutes = routeConfig.routes.map((entry) => {
    const { path, name, waitFor, ignore } = (typeof entry === 'string' ? { path: entry } : entry) ?? {};
    if (typeof path !== 'string' || !/^\/(?![\\/])/.test(path) || /[\x00-\x20\\]/.test(path)) {
      throw new ConfigError('each route must have an absolute path starting with /');
    }
    if (new URL(path, base).origin !== base.origin) throw new ConfigError(`Invalid route: ${path}`);
    for (const [key, value] of Object.entries({ name, waitFor })) {
      if (value !== undefined && (typeof value !== 'string' || !value.trim())) {
        throw new ConfigError(`${key} must be a non-empty string for ${path}`);
      }
    }
    const stem = slug(name ?? new URL(path, base).pathname);
    let fileName = stem;
    for (let suffix = 2; names.has(fileName); suffix++) fileName = `${stem}-${suffix}`;
    names.add(fileName);
    return { path, fileName, waitFor, ignores: [...globalIgnores, ...parseIgnores(ignore)] };
  });

  const entries = typeof viewports === 'string' ? viewports.split(',') : viewports;
  if (!Array.isArray(entries) || !entries.length) throw new ConfigError('viewports must be a non-empty list');
  const sizes = new Set();
  const labels = new Set();
  const parsedViewports = entries.map((entry) => {
    const match = typeof entry === 'string' && /^(\d+)x(\d+)(?:@(\d+(?:\.\d+)?))?$/.exec(entry.trim());
    const [, widthText, heightText, dprText] = match || [];
    const width = Number(widthText);
    const height = Number(heightText);
    const dpr = Number(dprText ?? 1);
    if (!Number.isSafeInteger(width) || !Number.isSafeInteger(height) || width < 1 || height < 1 || !Number.isFinite(dpr) || dpr <= 0) {
      throw new ConfigError(`Invalid viewport: ${entry}`);
    }
    const size = `${width}x${height}`;
    const label = dpr === 1 ? size : `${size}@${dpr}`;
    if (labels.has(label)) throw new ConfigError(`Duplicate viewport: ${label}`);
    labels.add(label);
    const fileSize = sizes.has(size) ? `${size}@${dpr}` : size;
    sizes.add(size);
    return { width, height, dpr, label, fileSize };
  });
  return {
    base, routes: parsedRoutes, viewports: parsedViewports,
    storageState: routeConfig.storageState, initScript: routeConfig.initScript,
  };
}

function scanPage({ ignores, svgUrls }) {
  const interactive = 'a[href], button, input:not([type="hidden"]), select, textarea, summary, [role="button"], [role="link"], [tabindex]:not([tabindex="-1"])';
  const scrollable = ['auto', 'scroll'];
  const findings = [];
  const ignored = [];

  function selector(element) {
    const parts = [];
    for (let node = element; node && parts.length < 4; node = node.parentElement) {
      const tag = node.localName;
      if (node.id) {
        parts.unshift(`${tag}#${CSS.escape(node.id)}`);
        break;
      }
      let index = 1;
      for (let peer = node.previousElementSibling; peer; peer = peer.previousElementSibling) {
        if (peer.localName === tag) index++;
      }
      const classes = [...node.classList].slice(0, 2).map((name) => `.${CSS.escape(name)}`).join('');
      parts.unshift(`${tag}${classes}:nth-of-type(${index})`);
    }
    return parts.join(' > ');
  }

  function add(check, detail, element) {
    const finding = { check, detail };
    if (element) finding.selector = selector(element);
    const exempt = ignores.some((rule) => rule.check === check && (!rule.match || element?.closest(rule.match)));
    (exempt ? ignored : findings).push(finding);
  }

  function visible(element, bounds) {
    return bounds.width > 0 && bounds.height > 0
      && element.checkVisibility({ checkOpacity: true, checkVisibilityCSS: true });
  }

  function inlineLink(element, style) {
    if (element.localName !== 'a' || style.display !== 'inline') return false;
    let block = element.parentElement;
    while (block && ['inline', 'contents'].includes(getComputedStyle(block).display)) block = block.parentElement;
    return block && block.textContent.trim().length > element.textContent.trim().length;
  }

  const { clientWidth, scrollWidth } = document.documentElement;
  const overflow = scrollWidth > clientWidth;
  let rightmost = clientWidth;
  let offender;
  for (const element of document.querySelectorAll('*')) {
    const image = element.localName === 'img' && element.naturalWidth > 0;
    const target = element.matches(interactive);
    const text = element !== document.documentElement && element !== document.body
      && [...element.childNodes].some((child) => child.nodeType === Node.TEXT_NODE && child.textContent.trim());
    if (!overflow && !image && !target && !text) continue;
    const bounds = element.getBoundingClientRect();
    if (!visible(element, bounds)) continue;
    const right = bounds.right + window.scrollX;
    if (overflow && right > rightmost && right <= scrollWidth + 1) {
      rightmost = right;
      offender = element;
    }
    const smallTarget = target && (bounds.width < 24 || bounds.height < 24);
    const style = text || smallTarget ? getComputedStyle(element) : null;
    if (text && !scrollable.includes(style.overflowX) && !scrollable.includes(style.overflowY)
      && (element.scrollWidth > element.clientWidth + 1 || element.scrollHeight > element.clientHeight + 1)) {
      add('text-clip', `Content ${element.scrollWidth}×${element.scrollHeight} px in ${element.clientWidth}×${element.clientHeight} px`, element);
    }
    if (smallTarget && !inlineLink(element, style)) {
      add('tap-target', `${+bounds.width.toFixed(2)}×${+bounds.height.toFixed(2)} CSS px (minimum 24×24)`, element);
    }
    if (image) {
      const src = element.currentSrc || element.src;
      const svg = /^data:image\/svg\+xml[;,]/i.test(src) || /\.svgz?$/i.test(new URL(src).pathname) || svgUrls.includes(src);
      const width = Math.round(bounds.width * window.devicePixelRatio);
      const height = Math.round(bounds.height * window.devicePixelRatio);
      if (!svg && (element.naturalWidth < width || element.naturalHeight < height)) {
        add('blurry-image', `Intrinsic ${element.naturalWidth}×${element.naturalHeight} px, rendered ${width}×${height} device px`, element);
      }
    }
  }
  if (overflow) add('overflow', `scrollWidth ${scrollWidth} px exceeds clientWidth ${clientWidth} px`, offender);
  return { findings, ignored };
}

async function navigate(page, url) {
  try {
    await page.goto(url, { waitUntil: 'networkidle', timeout: 10_000 });
  } catch (error) {
    if (!(error instanceof errors.TimeoutError)) throw error;
    if (page.url() === 'about:blank') await page.goto(url, { waitUntil: 'load', timeout: 10_000 });
    else await page.waitForLoadState('load', { timeout: 10_000 });
  }
}

async function sweepCell(context, base, route, viewport, outDir, selectors) {
  const page = await context.newPage();
  if (selectors.length) {
    const invalid = await page.evaluate((values) => values.find((value) => {
      try {
        document.querySelector(value);
        return false;
      } catch {
        return true;
      }
    }), selectors);
    if (invalid !== undefined) throw new ConfigError(`Invalid CSS selector: ${invalid}`);
  }
  const findings = [];
  const ignored = [];
  const svgUrls = new Set();
  let navigationFailed = false;
  function record(check, detail, matchText = detail) {
    const exempt = route.ignores.some((rule) => rule.check === check && (!rule.match || matchText.includes(rule.match)));
    (exempt ? ignored : findings).push({ check, detail });
  }

  page.on('console', (message) => {
    if (message.type() === 'error') record('console', message.text());
  });
  page.on('pageerror', (error) => record('console', error.message));
  page.on('requestfailed', (request) => {
    if (request.isNavigationRequest()) navigationFailed = true;
    record('network', `${request.url()} ${request.failure().errorText}`, request.url());
  });
  page.on('response', (response) => {
    const url = response.url();
    if (response.status() >= 400) record('network', `${url} HTTP ${response.status()}`, url);
    if (/^image\/svg\+xml\b/i.test(response.headers()['content-type'] ?? '')) svgUrls.add(url);
  });

  let loaded = true;
  try {
    await navigate(page, new URL(route.path, base).href);
  } catch (error) {
    if (!navigationFailed) throw error;
    loaded = false;
  }
  if (loaded && route.waitFor) await page.waitForSelector(`css=${route.waitFor}`, { timeout: 10_000 });
  const dom = loaded ? await page.evaluate(scanPage, {
    ignores: route.ignores.filter(({ check }) => !eventChecks.includes(check)),
    svgUrls: [...svgUrls],
  }) : { findings: [], ignored: [] };
  const screenshot = `shots/${route.fileName}__${viewport.fileSize}.png`;
  // Chromium can still be navigating to its internal error page after goto rejects.
  const screenshotPage = loaded ? page : await context.newPage();
  await screenshotPage.screenshot({ path: join(outDir, screenshot), fullPage: true });
  return {
    route: route.path,
    viewport: viewport.label,
    screenshot,
    findings: [...findings, ...dom.findings],
    ignored: [...ignored, ...dom.ignored],
  };
}

function summary(results, routes, viewports) {
  const failing = results.filter((cell) => cell.findings.length).length;
  const findings = results.reduce((count, cell) => count + cell.findings.length, 0);
  const ignored = results.reduce((count, cell) => count + cell.ignored.length, 0);
  return `screens: ${routes} routes x ${viewports} viewports, ${failing} failing cells, ${findings} findings (${ignored} ignored)`;
}

function escapeHtml(value) {
  return String(value).replace(/[&<>"']/g, (character) => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
  })[character]);
}

function contactSheet(results, routes, viewports) {
  const headers = viewports.map(({ label }) => `<th scope="col">${label}</th>`).join('');
  const rows = routes.map(({ path }, index) => {
    const cells = results.slice(index * viewports.length, (index + 1) * viewports.length).map((cell) => {
      const findings = cell.findings.map(({ check, detail, selector }) => (
        `<li><strong>${check}</strong> ${escapeHtml(detail)}${selector ? ` <code>${escapeHtml(selector)}</code>` : ''}</li>`
      )).join('');
      return `<td${findings ? ' class="fail"' : ''}>
        <a href="${cell.screenshot}"><img src="${cell.screenshot}" alt="Full screenshot of ${escapeHtml(path)} at ${cell.viewport}" loading="lazy"></a>
        ${findings ? `<ul>${findings}</ul>` : ''}<p>${cell.ignored.length} ignored</p></td>`;
    }).join('');
    return `<tr><th scope="row">${escapeHtml(path)}</th>${cells}</tr>`;
  }).join('\n');
  return `<!doctype html>
<html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Screens sweep</title>
<style>
  body { margin: 1.5rem; font: 1rem/1.5 system-ui; color: #172031; }
  table { width: 100%; border-spacing: .5rem; text-align: left; }
  th, td { padding: .5rem; vertical-align: top; overflow-wrap: anywhere; }
  td { border: 1px solid #a7afbc; min-width: 9rem; }
  td.fail { border: 2px solid #b91c1c; }
  img { display: block; width: 100%; height: 12rem; object-fit: contain; object-position: top left; }
  ul { padding-inline-start: 1.25rem; }
  td p { margin: .5rem 0 0; }
</style>
<h1>Screens sweep</h1>
<p>${summary(results, routes.length, viewports.length)}</p>
<table><thead><tr><th scope="col">Route</th>${headers}</tr></thead><tbody>${rows}</tbody></table>
</html>\n`;
}

// storageState / initScript paths in routes.json resolve against routesDir (the routes file's directory in the CLI).
export async function runSweep({ baseUrl, routes, viewports = defaultViewports, outDir = 'screens-report', routesDir = '.' }) {
  const parsed = config({ baseUrl, routes, viewports });
  const storageState = parsed.storageState && resolve(routesDir, parsed.storageState);
  const initScript = parsed.initScript && resolve(routesDir, parsed.initScript);
  if (typeof outDir !== 'string' || !outDir.trim()) throw new ConfigError('out directory must be a path');
  await mkdir(join(outDir, 'shots'), { recursive: true });
  const selectors = [...new Set(parsed.routes.flatMap(({ waitFor, ignores }) => (
    [waitFor, ...ignores.filter(({ check }) => !eventChecks.includes(check)).map(({ match }) => match)].filter(Boolean)
  )))];
  const browser = await chromium.launch();
  const results = [];
  try {
    for (const route of parsed.routes) {
      for (const viewport of parsed.viewports) {
        const { width, height, dpr } = viewport;
        const context = await browser.newContext({ viewport: { width, height }, deviceScaleFactor: dpr, storageState });
        try {
          if (initScript) await context.addInitScript({ path: initScript });
          results.push(await sweepCell(context, parsed.base, route, viewport, outDir, selectors));
          selectors.length = 0;
        } finally {
          await context.close();
        }
      }
    }
  } finally {
    await browser.close();
  }
  const report = { results, failed: results.some(({ findings }) => findings.length > 0) };
  await Promise.all([
    writeFile(join(outDir, 'report.json'), `${JSON.stringify(report, null, 2)}\n`),
    writeFile(join(outDir, 'index.html'), contactSheet(results, parsed.routes, parsed.viewports)),
  ]);
  return report;
}

async function cli() {
  let values;
  let routes;
  try {
    ({ values } = parseArgs({ options: {
      'base-url': { type: 'string' },
      routes: { type: 'string' },
      viewports: { type: 'string' },
      out: { type: 'string' },
    } }));
    if (!values['base-url'] || !values.routes) throw new Error('--base-url and --routes are required');
    routes = JSON.parse(await readFile(values.routes, 'utf8'));
  } catch (error) {
    throw new ConfigError(error.message);
  }
  const { results, failed } = await runSweep({
    baseUrl: values['base-url'], routes, viewports: values.viewports, outDir: values.out, routesDir: dirname(values.routes),
  });
  const routeCount = Array.isArray(routes) ? routes.length : routes.routes.length;
  const totals = summary(results, routeCount, results.length / routeCount);
  console.log(totals);
  if (process.env.GITHUB_STEP_SUMMARY) {
    const markdown = (value) => escapeHtml(value).replace(/[\r\n]+/g, ' ').replace(/[|\\`*_\[\]~]/g, '\\$&');
    const rows = results.flatMap(({ route, viewport, findings }) => findings.map(({ check, detail, selector }) => (
      `| ${markdown(route)} | ${viewport} | ${check} | ${markdown(selector ? `${detail} (${selector})` : detail)} |`
    )));
    if (!rows.length) rows.push('| | | | No findings |');
    await appendFile(process.env.GITHUB_STEP_SUMMARY, `\n${totals}\n\n| Route | Viewport | Check | Detail |\n| --- | --- | --- | --- |\n${rows.join('\n')}\n`);
  }
  process.exitCode = failed ? 1 : 0;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try {
    await cli();
  } catch (error) {
    console.error(`screens: ${error.message}`);
    if (error instanceof ConfigError) console.error(usage);
    process.exitCode = error instanceof ConfigError ? 2 : 1;
  }
}
