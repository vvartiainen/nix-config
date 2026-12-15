// Installed by nix-config. Blocks shell pipelines that hide a check's exit
// status, with the same rules as Claude's PreToolUse hook: pipeline-status.py
// decides, and a deny rejects the tool call before it runs.
import { spawnSync } from "node:child_process";

const python = "@python@";
const script = "@script@";

function denial(command) {
  const result = spawnSync(python, ["-I", script], {
    input: JSON.stringify({ tool_input: { command } }),
    encoding: "utf8",
    timeout: 10_000,
  });
  // A guard against a mistake, not a boundary: a failed check lets the
  // command through, as the hook does for commands it cannot parse.
  if (result.status !== 0 || !result.stdout.trim()) return undefined;
  const output = JSON.parse(result.stdout).hookSpecificOutput;
  return output?.permissionDecision === "deny" ? output.permissionDecisionReason : undefined;
}

export default {
  id: "nix-config-pipeline-status",
  async setup(context) {
    await context.tool.hook("execute.before", (event) => {
      if (event.tool !== "shell" || typeof event.input?.command !== "string") return;
      const reason = denial(event.input.command);
      if (reason) throw new Error(reason);
    });
  },
};
