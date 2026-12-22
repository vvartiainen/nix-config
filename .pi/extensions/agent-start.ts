// Pi has no hook commands, so this runs the start hook that the other clients
// configure, and gives Pi's shell commands the pinned tools.
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

export default function (pi: ExtensionAPI) {
  pi.on("session_start", async (_event, ctx) => {
    const hook = await pi.exec("just", ["agent-start", "pi"], { cwd: ctx.cwd, timeout: 300_000 });
    let message = `The start hook failed:\n${hook.stderr}`;
    if (hook.code === 0) {
      const result = JSON.parse(hook.stdout);
      message = result.message;
      // Pi's process outlives a session, so the tools may be there already.
      const path = process.env.PATH ?? "";
      if (!path.startsWith(result.tools)) process.env.PATH = `${result.tools}:${path}`;
    }
    if (message) pi.sendMessage({ customType: "agent-start", content: message, display: true });
  });
}
