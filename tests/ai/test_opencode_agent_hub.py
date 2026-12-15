"""Drive OpenCode's Agent Hub plugin through its plugin interface.

The plugin is loaded with Node the way OpenCode imports it. A Unix socket
stands in for the host's `agentctl hook opencode`: the test records each
payload and answers SessionStart as agentctl does.
"""

import json
import os
from pathlib import Path
import shutil
import socket
import subprocess
import tempfile
import threading
import unittest

ROOT = Path(__file__).resolve().parents[2]
PLUGIN = ROOT / "nix/modules/home/programs/ai/clients/opencode/agent-hub.js"

DRIVER = r"""
const plugin = (await import(process.argv[2])).default;

function channel() {
  const queue = [];
  let wake;
  let closed = false;
  const close = () => {
    closed = true;
    if (wake) wake();
  };
  return {
    push(event) {
      queue.push(event);
      if (wake) {
        wake();
        wake = undefined;
      }
    },
    close,
    iterable: {
      [Symbol.asyncIterator]() {
        return {
          async next() {
            while (queue.length === 0 && !closed) await new Promise((resolve) => (wake = resolve));
            if (queue.length > 0) return { value: queue.shift(), done: false };
            return { value: undefined, done: true };
          },
          async return() {
            close();
            return { value: undefined, done: true };
          },
        };
      },
    },
  };
}

const tick = (ms = 80) => new Promise((resolve) => setTimeout(resolve, ms));
const events = channel();
const hooks = { session: {}, tool: {} };
const context = {
  location: { directory: "/workspace/project" },
  session: { hook: async (name, callback) => { hooks.session[name] = callback; } },
  tool: { hook: async (name, callback) => { hooks.tool[name] = callback; } },
  event: {
    subscribe: (options) => {
      options?.signal?.addEventListener("abort", () => events.close());
      return events.iterable;
    },
  },
};
const cleanup = await plugin.setup(context);

const root = "ses_OneAbCdEf12";
const child = "ses_ChildGhIjKl34";
const second = "ses_TwoMnOpQr56";
const texts = [];

async function inject(sessionID) {
  const event = { sessionID, system: [{ type: "text", text: "base" }] };
  await hooks.session.context(event);
  texts.push(event.system.map((part) => part.text));
}

events.push({
  type: "session.created",
  data: { sessionID: root, location: { directory: "/workspace/alpha" } },
});
await tick();
const agentAfterFirst = process.env.AGENT_HUB_AGENT;

await hooks.session.prompt({ sessionID: root });
await tick();
await inject(root);

await hooks.tool["execute.before"]({
  tool: "shell",
  sessionID: root,
  id: "call_1",
  input: { command: "ls", workdir: "/workspace/alpha" },
});
await hooks.tool["execute.after"]({
  tool: "shell",
  sessionID: root,
  id: "call_1",
  input: { command: "ls" },
  status: "completed",
  result: { output: { exitCode: 0, output: "ok" }, content: [], metadata: {} },
});
await tick();

// A command that moved to the background has no result yet.
await hooks.tool["execute.before"]({
  tool: "shell",
  sessionID: root,
  id: "call_2",
  input: { command: "sleep 5" },
});
await hooks.tool["execute.after"]({
  tool: "shell",
  sessionID: root,
  id: "call_2",
  input: { command: "sleep 5" },
  status: "completed",
  result: {
    output: { exitCode: null, shellID: "sh_1", output: "running" },
    content: [],
    metadata: { shellID: "sh_1" },
  },
});
await tick();

await hooks.tool["execute.before"]({
  tool: "shell",
  sessionID: root,
  id: "call_3",
  input: { command: "false" },
});
await hooks.tool["execute.after"]({
  tool: "shell",
  sessionID: root,
  id: "call_3",
  input: { command: "false" },
  status: "error",
  error: { message: "boom" },
});
await tick();

// A subagent's command is reported on its root session; its prompt and idle
// are not the session's.
events.push({
  type: "session.created",
  data: { sessionID: child, parentID: root, location: { directory: "/workspace/alpha" } },
});
await tick();
await hooks.session.prompt({ sessionID: child });
await tick();
await hooks.tool["execute.before"]({
  tool: "shell",
  sessionID: child,
  id: "call_4",
  input: { command: "make" },
});
await hooks.tool["execute.after"]({
  tool: "shell",
  sessionID: child,
  id: "call_4",
  input: { command: "make" },
  status: "completed",
  result: { output: { exitCode: 2, output: "" }, content: [], metadata: {} },
});
await tick();
await hooks.session["experimental.idle"]({ sessionID: child });
await tick();
// A subagent's compaction and deletion are not the root session's.
events.push({ type: "session.compaction.ended", data: { sessionID: child } });
await tick();
events.push({ type: "session.deleted", data: { sessionID: child } });
await tick();

await hooks.session["experimental.idle"]({ sessionID: root });
await tick();

events.push({ type: "session.compaction.ended", data: { sessionID: root } });
await tick(150);
await inject(root);

events.push({ type: "session.deleted", data: { sessionID: root } });
await tick();

events.push({
  type: "session.created",
  data: { sessionID: second, location: { directory: "/workspace/beta" } },
});
await tick(150);
const agentAfterSecond = process.env.AGENT_HUB_AGENT;

// A second session ends when the plugin unloads.
await cleanup();
await tick();
console.log(
  JSON.stringify({
    id: plugin.id,
    sessionHooks: Object.keys(hooks.session).sort(),
    toolHooks: Object.keys(hooks.tool).sort(),
    texts,
    agentAfterFirst,
    agentAfterSecond,
  }),
);
"""


def agent_id(session_id):
    return "opencode-" + "".join(c for c in session_id if c.isalnum())[-8:]


class HookServer:
    """The host's hook socket: records payloads and answers SessionStart."""

    def __init__(self, path):
        self.payloads = []
        self.socket = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.socket.bind(str(path))
        self.socket.listen()
        self.socket.settimeout(0.1)
        self.stop = threading.Event()
        self.thread = threading.Thread(target=self.serve, daemon=True)
        self.thread.start()

    def serve(self):
        while not self.stop.is_set():
            try:
                connection, _ = self.socket.accept()
            except socket.timeout:
                continue
            except OSError:
                return
            with connection:
                data = b""
                while True:
                    chunk = connection.recv(4096)
                    if not chunk:
                        break
                    data += chunk
                try:
                    payload = json.loads(data)
                except ValueError:
                    continue
                self.payloads.append(payload)
                if payload.get("hook_event_name") == "SessionStart":
                    context = (
                        "hub context after compaction"
                        if payload.get("source") == "compact"
                        else "hub context before compaction"
                    )
                    reply = json.dumps(
                        {"agent_id": agent_id(payload["session_id"]), "context": context}
                    )
                    connection.sendall(reply.encode())

    def close(self):
        self.stop.set()
        self.socket.close()
        self.thread.join(timeout=5)


@unittest.skipUnless(shutil.which("node"), "requires Node to load the plugin module")
class AgentHubPluginTests(unittest.TestCase):
    def test_reports_sessions_prompts_commands_and_lifecycle(self):
        with tempfile.TemporaryDirectory() as scratch:
            scratch = Path(scratch)
            plugin = scratch / "plugin.mjs"
            plugin.write_text(PLUGIN.read_text())
            driver = scratch / "driver.mjs"
            driver.write_text(DRIVER)
            # A Safehouse session grants socket binds only in its socket
            # directory; elsewhere the scratch directory holds the socket.
            socket_dir = Path(os.environ.get("PLUGIN_UNIX_SOCKET_DIR", scratch))
            socket_path = socket_dir / f"opencode-agent-hub-{os.getpid()}.sock"
            server = HookServer(socket_path)
            self.addCleanup(lambda: socket_path.unlink(missing_ok=True))
            self.addCleanup(server.close)
            env = {k: v for k, v in os.environ.items() if not k.startswith("AGENT_HUB_")}
            env["AGENT_HUB_HOOK_SOCKET"] = str(socket_path)
            result = subprocess.run(
                ["node", str(driver), str(plugin)],
                capture_output=True,
                text=True,
                timeout=30,
                env=env,
                check=True,
            )
        output = json.loads(result.stdout)

        root = "ses_OneAbCdEf12"
        second = "ses_TwoMnOpQr56"
        alpha = "/workspace/alpha"
        beta = "/workspace/beta"
        tool = {
            "tool_name": "Bash",
            "tool_input": {"command": "ls"},
            "tool_use_id": "call_1",
        }
        expected = [
            {
                "session_id": root,
                "cwd": alpha,
                "hook_event_name": "SessionStart",
                "source": "startup",
            },
            {"session_id": root, "cwd": alpha, "hook_event_name": "UserPromptSubmit"},
            {
                "hook_event_name": "PreToolUse",
                "session_id": root,
                "cwd": alpha,
                **tool,
            },
            {
                "hook_event_name": "PostToolUse",
                "session_id": root,
                "cwd": alpha,
                **tool,
                "exit_code": 0,
            },
            {
                "hook_event_name": "PreToolUse",
                "session_id": root,
                "cwd": alpha,
                "tool_name": "Bash",
                "tool_input": {"command": "sleep 5"},
                "tool_use_id": "call_2",
            },
            {
                "hook_event_name": "PreToolUse",
                "session_id": root,
                "cwd": alpha,
                "tool_name": "Bash",
                "tool_input": {"command": "false"},
                "tool_use_id": "call_3",
            },
            {
                "hook_event_name": "PostToolUseFailure",
                "session_id": root,
                "cwd": alpha,
                "tool_name": "Bash",
                "tool_input": {"command": "false"},
                "tool_use_id": "call_3",
                "error": "boom",
            },
            {
                "hook_event_name": "PreToolUse",
                "session_id": root,
                "cwd": alpha,
                "tool_name": "Bash",
                "tool_input": {"command": "make"},
                "tool_use_id": "call_4",
            },
            {
                "hook_event_name": "PostToolUse",
                "session_id": root,
                "cwd": alpha,
                "tool_name": "Bash",
                "tool_input": {"command": "make"},
                "tool_use_id": "call_4",
                "exit_code": 2,
            },
            {"session_id": root, "hook_event_name": "Stop"},
            {
                "session_id": root,
                "cwd": alpha,
                "hook_event_name": "SessionStart",
                "source": "compact",
            },
            {"session_id": root, "hook_event_name": "SessionEnd"},
            {
                "session_id": second,
                "cwd": beta,
                "hook_event_name": "SessionStart",
                "source": "startup",
            },
            {"session_id": second, "hook_event_name": "SessionEnd"},
        ]
        self.assertEqual(server.payloads, expected)

        self.assertEqual(output["id"], "nix-config-agent-hub")
        self.assertEqual(output["sessionHooks"], ["context", "experimental.idle", "prompt"])
        self.assertEqual(output["toolHooks"], ["execute.after", "execute.before"])
        self.assertEqual(
            output["texts"],
            [
                ["base", "hub context before compaction"],
                ["base", "hub context after compaction"],
            ],
        )
        self.assertEqual(output["agentAfterFirst"], agent_id(root))
        self.assertEqual(output["agentAfterSecond"], agent_id(second))


if __name__ == "__main__":
    unittest.main()
