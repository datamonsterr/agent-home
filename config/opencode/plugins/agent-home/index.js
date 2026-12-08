import { execFile } from "node:child_process";
import { homedir } from "node:os";
import { join } from "node:path";

export default {
  id: "agent-home",
  async setup({ location, session, tool, event }) {
    const cwd = location.directory;
    function call(command, args, timeout, payload) {
      return new Promise((resolve) => {
        const child = execFile(command, args, { cwd, timeout, maxBuffer: 128 * 1024 },
          (error, stdout) => {
            if (!error) {
              try {
                resolve(JSON.parse(stdout));
                return;
              } catch {
                // A missing backend must not block OpenCode.
              }
            }
            resolve({});
          });
        child.stdin.on("error", () => {});
        child.stdin.end(payload);
      });
    }

    const tkm = (kind, hostEvent, payload) => {
      const input = JSON.stringify(payload);
      if (Buffer.byteLength(input) > 100_000) return {};
      return call("tkm-hook", ["--host", "opencode", "--event", kind,
        "--host-event", hostEvent], kind === "prompt" ? 3000 : 1000, input);
    };

    await session.hook("prompt", async (event) => {
      const text = event.prompt.text ?? "";
      if (!text.trim()) return;
      const [skills, evidence] = await Promise.all([
        call(join(homedir(), ".local/share/otherskill/bin/otherskill"),
          ["find", "--agent", "opencode", "--prompt", text], 12_000),
        tkm("prompt", "chat.message", {
          hook: "chat.message",
          input: { sessionID: event.sessionID },
          output: { message: { id: event.messageID }, parts: [{ type: "text", text }] },
        }),
      ]);
      const context = [skills?.context, evidence?.context]
        .filter((value) => typeof value === "string" && value)
        .join("\n\n");
      if (context) event.metadata = { ...event.metadata, "agent-home.context": context };
    });

    await session.hook("context", (event) => {
      const user = event.messages.findLast((message) => message.role === "user");
      const text = user?.metadata?.["agent-home.context"];
      if (typeof text === "string" && text) event.system.push({ type: "text", text });
    });

    await tool.hook("execute.after", async (event) => {
      await tkm("tool_done", "tool.execute.after", {
        hook: "tool.execute.after",
        input: { sessionID: event.sessionID, tool: event.tool, args: event.input },
        output: { output: event.result?.content, metadata: event.result?.metadata ??
          { error: event.status === "error" } },
      });
    });

    const kinds = { "session.created": "session_start", "session.idle": "turn_end",
      "session.deleted": "session_end" };
    const controller = new AbortController();
    async function recordSessions() {
      for await (const entry of event.subscribe({ types: Object.keys(kinds), signal: controller.signal })) {
        const directory = entry.location?.directory ?? entry.data.location?.directory;
        if (directory && directory !== cwd) continue;
        const id = entry.data.sessionID;
        if (!id) continue;
        await tkm(kinds[entry.type], entry.type, {
          hook: "event",
          event: { type: entry.type, properties: {
            sessionID: id, info: { id, directory: cwd, time: { created: entry.created } },
          } },
        });
      }
    }
    recordSessions().catch(() => {});
    return () => controller.abort();
  },
};
