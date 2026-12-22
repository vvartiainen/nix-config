// Give OpenCode's shell commands the pinned tools. The hooks are in
// rulesync-hooks.js.
import { execFile } from "node:child_process";
import { promisify } from "node:util";

export default {
  id: "nix-config-agent-tools",
  async setup(context) {
    const cwd = context.location?.directory ?? process.cwd();
    const { stdout } = await promisify(execFile)("just", ["agent-tools"], { cwd });
    await context.shell.hook("create.before", (event) => {
      event.env.PATH = `${stdout.trim()}:${event.env.PATH ?? process.env.PATH}`;
    });
  },
};
