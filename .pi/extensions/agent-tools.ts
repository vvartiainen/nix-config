// Give Pi's shell commands the pinned tools. The hooks are in rulesync-hooks.ts.
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

export default function (pi: ExtensionAPI) {
  pi.on("session_start", async (_event, ctx) => {
    const result = await pi.exec("just", ["agent-tools"], { cwd: ctx.cwd });
    if (result.code !== 0) throw new Error(result.stderr);
    const tools = result.stdout.trim();
    // Pi's process outlives a session, so the tools may be there already.
    const path = process.env.PATH ?? "";
    if (!path.startsWith(tools)) process.env.PATH = `${tools}:${path}`;
  });
}
