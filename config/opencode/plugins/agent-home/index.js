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

    await session.hook("prompt", async (event) => {
      const text = event.prompt.text ?? "";
      if (!text.trim()) return;
      const skills = await call(join(homedir(), ".local/share/otherskill/bin/otherskill"),
        ["find", "--agent", "opencode", "--prompt", text], 12_000);
      const context = typeof skills?.context === "string" ? skills.context : "";
      if (context) event.metadata = { ...event.metadata, "agent-home.context": context };
    });

    await session.hook("context", (event) => {
      const user = event.messages.findLast((message) => message.role === "user");
      const text = user?.metadata?.["agent-home.context"];
      if (typeof text === "string" && text) event.system.push({ type: "text", text });
    });

    return () => {};
  },
};
