import assert from "node:assert/strict";
import { mkdtemp, mkdir, writeFile, readFile, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import plugin from "../config/opencode/plugins/agent-home/index.js";

const dir = await mkdtemp(join(tmpdir(), "agent-home-opencode-"));
const oldHome = process.env.HOME;
const oldPath = process.env.PATH;
try {
  process.env.HOME = dir;
  process.env.PATH = `${dir}:${oldPath}`;
  const otherskill = join(dir, ".local/share/otherskill/bin");
  await mkdir(otherskill, { recursive: true });
  await writeFile(join(otherskill, "otherskill"), `#!/bin/sh
[ "$1 $2 $3 $4 $5" = "find --agent opencode --prompt fixture" ] || exit 1
printf '{"context":"selected skills"}'
`, { mode: 0o755 });
  const log = join(dir, "evidence");
  await writeFile(join(dir, "tkm-hook"), `#!/bin/sh
cat >> "${log}"
case "$4" in prompt) printf '{"context":"tokenimum evidence"}';; *) printf '{}';; esac
`, { mode: 0o755 });
  const hooks = new Map();
  const hook = async (name, handler) => hooks.set(name, handler);
  const stop = await plugin.setup({
    location: { directory: dir },
    session: { hook },
    tool: { hook },
    event: { async *subscribe() {} },
  });
  const user = { role: "user", sessionID: "ses_fixture", messageID: "msg_fixture",
    prompt: { text: "fixture" } };
  await hooks.get("prompt")(user);
  const context = { messages: [user], system: [] };
  hooks.get("context")(context);
  assert.equal(context.system[0].text, "selected skills\n\ntokenimum evidence");
  await hooks.get("execute.after")({
    sessionID: "ses_fixture", tool: "read", input: { filePath: "README.md" },
    result: { content: "text" }, status: "completed",
  });
  assert.match(await readFile(log, "utf8"), /"hook":"tool.execute.after"/);
  await rm(join(otherskill, "otherskill"));
  await rm(join(dir, "tkm-hook"));
  const unavailable = { prompt: { text: "backend missing" } };
  await hooks.get("prompt")(unavailable);
  assert.equal(unavailable.metadata, undefined);
  stop();
  console.log("PASS: OpenCode 2 routing context, tokenimum evidence and fail-open hooks");
} finally {
  process.env.HOME = oldHome;
  process.env.PATH = oldPath;
  await rm(dir, { recursive: true, force: true });
}
