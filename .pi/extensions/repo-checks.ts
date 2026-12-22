// Repository hooks for Pi: the same `just agent-start`, `just agent-edit` and
// `just agent-stop` recipes that .claude/settings.json runs as hooks.
//
// Pi has no hook commands, so this extension calls the recipes from Pi's
// events and passes them the Claude Code hook JSON they read on stdin. The
// start recipe prints a message only if the setup failed. Exit code 2 from the
// others means the agent must fix something: an edit's failures are appended
// to the tool result, and a failed stop check starts one corrective turn.
//
// It also puts the directories that `just agent-tools` prints on PATH, so Pi's
// shell commands have the pinned tools.
//
// Keep this file identical in every repository that uses it.

import { spawn } from "node:child_process";
import { resolve } from "node:path";

const START_TIMEOUT_MS = 300_000;
const EDIT_TIMEOUT_MS = 120_000;
const STOP_TIMEOUT_MS = 900_000;

type Result = { code: number | null; stdout: string; stderr: string };

/** Runs `just <recipe>` in the repository root with one JSON object on stdin. */
function runRecipe(
  root: string,
  recipe: string,
  payload: object,
  timeoutMs: number,
  signal?: AbortSignal,
): Promise<Result> {
  return new Promise((done) => {
    let stdout = "";
    let stderr = "";
    const child = spawn("just", [recipe], {
      cwd: root,
      stdio: ["pipe", "pipe", "pipe"],
      env: { ...process.env, NO_COLOR: "1" },
      signal,
    });
    const timer = setTimeout(() => child.kill("SIGKILL"), timeoutMs);
    child.stdout.on("data", (chunk) => (stdout += chunk));
    child.stderr.on("data", (chunk) => (stderr += chunk));
    child.stdin.on("error", () => {});
    child.on("error", (error) => {
      clearTimeout(timer);
      done({ code: null, stdout, stderr: `${stderr}${error}` });
    });
    child.on("close", (code) => {
      clearTimeout(timer);
      done({ code, stdout, stderr });
    });
    child.stdin.end(JSON.stringify(payload));
  });
}

async function repoRoot(pi: any, cwd: string): Promise<string | undefined> {
  const result = await pi.exec("git", ["rev-parse", "--show-toplevel"], { cwd, timeout: 5000 });
  return result.code === 0 ? result.stdout.trim() : undefined;
}

/** The hook's message for a result other than success or exit 2. */
function failure(recipe: string, result: Result): string {
  return `just ${recipe} failed (exit ${result.code ?? "none"}): ${result.stderr.trim() || result.stdout.trim()}`;
}

export default function (pi: any) {
  // Whether the current prompt already had its corrective turn, like Claude
  // Code's stop_hook_active.
  let stopHookActive = false;

  pi.on("session_start", async (_event: any, ctx: any) => {
    const root = await repoRoot(pi, ctx.cwd);
    if (!root) return;
    const payload = { hook_event_name: "SessionStart", cwd: ctx.cwd };
    const start = await runRecipe(root, "agent-start", payload, START_TIMEOUT_MS, ctx.signal);
    const messages = [start.code === 0 ? start.stdout.trim() : failure("agent-start", start)];
    const tools = await runRecipe(root, "agent-tools", {}, START_TIMEOUT_MS, ctx.signal);
    if (tools.code === 0) {
      // Pi's process outlives a session, so the tools may be there already.
      const directories = tools.stdout.trim();
      const path = process.env.PATH ?? "";
      if (!path.startsWith(directories)) process.env.PATH = `${directories}:${path}`;
    } else {
      messages.push(failure("agent-tools", tools));
    }
    const content = messages.filter(Boolean).join("\n\n");
    if (content) pi.sendMessage({ customType: "repo-checks", content, display: true });
  });

  pi.on("before_agent_start", async (event: any) => {
    if (event?.messageType === "user") stopHookActive = false;
  });

  pi.on("tool_result", async (event: any, ctx: any) => {
    if (event.toolName !== "edit" && event.toolName !== "write") return;
    if (event.isError || typeof event.input?.path !== "string") return;
    const root = await repoRoot(pi, ctx.cwd);
    if (!root) return;
    const path = resolve(ctx.cwd, event.input.path);
    const payload = {
      hook_event_name: "PostToolUse",
      cwd: ctx.cwd,
      tool_name: event.toolName,
      tool_input: { file_path: path },
    };
    const result = await runRecipe(root, "agent-edit", payload, EDIT_TIMEOUT_MS, ctx.signal);
    if (result.code === 0) return;
    const text = result.code === 2 ? result.stderr.trim() : failure("agent-edit", result);
    return { content: [...event.content, { type: "text", text }] };
  });

  pi.on("agent_before_settle", async (event: any, ctx: any) => {
    const root = await repoRoot(pi, ctx.cwd);
    if (!root) return;
    const payload = { hook_event_name: "Stop", cwd: ctx.cwd, stop_hook_active: stopHookActive };
    const result = await runRecipe(root, "agent-stop", payload, STOP_TIMEOUT_MS, ctx.signal);
    if (result.code === 2 && !stopHookActive) {
      stopHookActive = true;
      return {
        entries: [
          ...event.entries,
          {
            type: "custom_message",
            customType: "repo-checks",
            content: result.stderr.trim(),
            display: true,
          },
        ],
        continue: true,
      };
    }
    let message: string | undefined;
    if (result.code === 0) {
      try {
        message = JSON.parse(result.stdout || "{}").systemMessage;
      } catch {
        message = undefined;
      }
    } else {
      message = failure("agent-stop", result);
    }
    if (message) ctx.ui?.notify?.(message, "warning");
  });
}
