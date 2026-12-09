import { appendFileSync, existsSync, readFileSync, realpathSync, writeFileSync } from 'node:fs';
import { basename, dirname, isAbsolute, join, relative, resolve, sep } from 'node:path';
import { pathToFileURL } from 'node:url';
import { parseArgs } from 'node:util';
import { Minimatch } from 'minimatch';

function globMatcher(globs) {
  const include = [];
  const exclude = [];
  for (const pattern of globs.split(/\r?\n/).map((line) => line.trim()).filter(Boolean)) {
    const negated = pattern.startsWith('!');
    const glob = (negated ? pattern.slice(1) : pattern).replace(/^\.\//, '');
    (negated ? exclude : include).push(new Minimatch(glob, { nonegate: true }));
  }
  return (file) => include.some((glob) => glob.match(file)) && !exclude.some((glob) => glob.match(file));
}

const reportPath = (file) => file.replaceAll('\\', '/').replace(/^\.\//, '');

export function select(changed, mutate, workingDirectory = '.') {
  const directory = resolve(workingDirectory);
  const matches = globMatcher(mutate);
  const files = new Set();

  for (const path of changed.split(/\r?\n/).filter(Boolean)) {
    const file = relative(directory, resolve(path));
    if (!file || file === '..' || file.startsWith(`..${sep}`) || isAbsolute(file)) continue;
    if (/\.(?:test|spec)\.|\.d\.ts$/.test(basename(file))) continue;
    const normalized = file.split(sep).join('/');
    if (matches(normalized)) files.add(normalized);
  }
  return [...files];
}

function score(detected, valid) {
  return valid ? `${(100 * detected / valid).toFixed(1)}%` : 'n/a';
}

function markdownText(value) {
  return String(value ?? '—').replace(/[\r\n]+/g, ' ')
    .replace(/[&<>"|]/g, (char) => `&#${char.charCodeAt(0)};`)
    .replace(/[\\`*_~[\]]/g, '\\$&');
}

export function check(report, { critical = '', threshold = 80, only } = {}) {
  if (!Number.isFinite(threshold) || threshold < 0 || threshold > 100) {
    throw new Error('Threshold must be a number from 0 to 100');
  }
  if (!report?.files || typeof report.files !== 'object' || Array.isArray(report.files)) {
    throw new Error('Expected a Stryker JSON report with a files object');
  }

  const matches = globMatcher(critical);
  const selected = only === undefined ? null : new Set(only.split(',').filter(Boolean).map(reportPath));
  const rows = [
    '| File | Score | Killed | Survived | No coverage | Critical |',
    '| --- | ---: | ---: | ---: | ---: | :---: |',
  ];
  const topSurvivors = [];
  let overallDetected = 0;
  let overallValid = 0;
  let criticalDetected = 0;
  let criticalValid = 0;
  let criticalFiles = 0;
  let survivors = 0;

  for (const [path, result] of Object.entries(report.files)) {
    if (!Array.isArray(result?.mutants)) throw new Error(`Expected mutants array for ${path}`);
    const file = reportPath(path);
    const isCritical = matches(file) && (!selected || selected.has(file));
    const counts = { Killed: 0, Timeout: 0, Survived: 0, NoCoverage: 0 };
    for (const mutant of result.mutants) {
      if (Object.hasOwn(counts, mutant.status)) counts[mutant.status]++;
      if (mutant.status === 'Survived' && topSurvivors.length < 20) {
        const location = markdownText(`${file}:${mutant.location?.start?.line ?? '?'}`);
        topSurvivors.push(`- ${location} ${markdownText(mutant.mutatorName)} ${markdownText(mutant.replacement)}`);
      }
    }

    const { Killed, Timeout, Survived, NoCoverage } = counts;
    const detected = Killed + Timeout;
    const valid = detected + Survived + NoCoverage;
    overallDetected += detected;
    overallValid += valid;
    survivors += Survived;
    if (isCritical && valid) {
      criticalDetected += detected;
      criticalValid += valid;
      criticalFiles++;
    }
    rows.push(`| ${markdownText(file)} | ${score(detected, valid)} | ${Killed} | ${Survived} | ${NoCoverage} | ${isCritical ? 'yes' : 'no'} |`);
  }

  const passed = !criticalValid || 100 * criticalDetected >= threshold * criticalValid;
  const comparison = criticalValid ? ` (${passed ? '>=' : '<'} ${threshold})` : '';
  const summary = `mutation: critical ${score(criticalDetected, criticalValid)}${comparison} ${passed ? 'PASS' : 'FAIL'} on ${criticalFiles} ${criticalFiles === 1 ? 'file' : 'files'}; overall ${score(overallDetected, overallValid)}; ${survivors} ${survivors === 1 ? 'survivor' : 'survivors'}`;
  const details = topSurvivors.length ? ['', '### Top survivors', '', ...topSurvivors] : [];
  return { passed, summary, markdown: [summary, '', ...rows, ...details, ''].join('\n') };
}

function main([command, ...args]) {
  const string = { type: 'string' };
  if (command === 'select') {
    const { values } = parseArgs({ args, options: { changed: string, mutate: string, 'working-directory': string } });
    if (!values.changed || values.mutate === undefined) throw new Error('select requires --changed and --mutate');
    const files = select(readFileSync(values.changed, 'utf8'), values.mutate, values['working-directory']);
    if (files.length) console.log(files.join(','));
    return 0;
  }
  if (command === 'check') {
    const { values } = parseArgs({ args, options: { report: string, critical: string, threshold: string, only: string } });
    if (!values.report || values.critical === undefined) throw new Error('check requires --report and --critical');
    const report = JSON.parse(readFileSync(values.report, 'utf8'));
    const result = check(report, {
      critical: values.critical,
      threshold: Number(values.threshold ?? 80),
      only: values.only,
    });
    writeFileSync(join(dirname(values.report), 'summary.txt'), `${result.summary}\n`);
    if (process.env.GITHUB_STEP_SUMMARY) appendFileSync(process.env.GITHUB_STEP_SUMMARY, result.markdown);
    console.log(result.summary);
    return result.passed ? 0 : 1;
  }
  throw new Error('Expected select or check');
}

const entry = process.argv[1];
if (entry && existsSync(entry) && import.meta.url === pathToFileURL(realpathSync(entry)).href) {
  try {
    process.exitCode = main(process.argv.slice(2));
  } catch (error) {
    console.error(`mutation: ${error.message}`);
    process.exitCode = 2;
  }
}
