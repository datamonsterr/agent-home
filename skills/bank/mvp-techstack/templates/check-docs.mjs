import { execFileSync } from "node:child_process";
import { existsSync, lstatSync, readFileSync } from "node:fs";
import { join, posix } from "node:path";

const root = execFileSync("git", ["rev-parse", "--show-toplevel"], {
  encoding: "utf8",
}).trim();
const files = execFileSync(
  "git",
  [
    "ls-files",
    "--cached",
    "--others",
    "--exclude-standard",
    "-z",
    "--",
    "*.md",
    "*.mdx",
  ],
  { cwd: root, encoding: "utf8" },
)
  .split("\0")
  .filter((file) => file && existsSync(join(root, file)));

const rootDocs =
  /^(README|AGENTS|LICENSE|CONTRIBUTING|SECURITY|CODE_OF_CONDUCT)\.md$/;
const specOrRunbook = /^docs\/(specs|runbooks)\/.+\.md$/;
const docs = new Map();
const problems = [];

if (!files.includes("README.md"))
  problems.push("README.md: add the project and docs index");

for (const file of new Set(files)) {
  if (!rootDocs.test(file) && !specOrRunbook.test(file)) {
    problems.push(
      `${file}: replace prose with a check or move a verifiable spec/runbook under docs/`,
    );
    continue;
  }

  const path = join(root, file);
  if (!lstatSync(path).isFile()) {
    problems.push(`${file}: expected a regular Markdown file`);
    continue;
  }
  const links = new Set();
  docs.set(file, links);
  let fence = "";
  let shellExample = false;
  let verificationSection = false;
  let hasVerification = false;

  for (const [index, line] of readFileSync(path, "utf8")
    .split(/\r?\n/)
    .entries()) {
    const marker = line.match(/^\s*(`{3,}|~{3,})\s*(\w*)/);
    if (fence) {
      if (marker?.[1].startsWith(fence) && line.trim() === marker[1]) {
        fence = "";
      } else if (shellExample && /^\s*[^\s#]/.test(line)) {
        hasVerification = true;
      }
      continue;
    }
    if (marker) {
      fence = marker[1];
      shellExample = verificationSection && /^(sh|bash|shell)$/.test(marker[2]);
      continue;
    }

    if (/^#{1,6}\s+/.test(line))
      verificationSection = /^##\s+Verification\s*$/.test(line);
    for (const [, href] of line.matchAll(
      /\]\(<?([^\s)>]+)>?(?:\s+"[^"]*")?\)/g,
    )) {
      if (/^(?:[a-z][a-z0-9+.-]*:|\/\/|#)/i.test(href)) continue;
      const target = posix.normalize(
        posix.join(posix.dirname(file), href.split(/[?#]/, 1)[0]),
      );
      if (
        target === ".." ||
        target.startsWith("../") ||
        !existsSync(join(root, target))
      ) {
        problems.push(`${file}:${index + 1}: broken relative link ${href}`);
        continue;
      }
      links.add(target);
      if (
        verificationSection &&
        /(?:^|\/)(?:tests?|__tests__)\/|\.(?:test|spec)\.[^/]+$|^scripts\/ci\//.test(
          target,
        ) &&
        lstatSync(join(root, target)).isFile()
      )
        hasVerification = true;
    }
  }

  if (fence) problems.push(`${file}: close the fenced code block`);
  if (specOrRunbook.test(file) && !hasVerification) {
    problems.push(
      `${file}: add a ## Verification section with a shell command or link to a test/CI script`,
    );
  }
}

const reachable = new Set(["README.md"]);
for (const file of reachable) {
  for (const link of docs.get(file) ?? []) reachable.add(link);
}
for (const file of docs.keys()) {
  if (specOrRunbook.test(file) && !reachable.has(file)) {
    problems.push(
      `${file}: orphan doc, link it from README.md or a doc reachable from it`,
    );
  }
}

for (const problem of problems) console.error(`FAIL ${problem}`);
if (problems.length) process.exitCode = 1;
else console.log(`Docs check passed (${docs.size} Markdown files)`);
