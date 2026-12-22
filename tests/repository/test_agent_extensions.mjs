// Run the Pi and OpenCode extensions with a stub `just` and stubs of their
// plugin APIs.
import assert from "node:assert/strict";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import opencode from "../../.opencode/plugins/agent-tools.js";
import pi from "../../.pi/extensions/repo-checks.ts";

const scratch = mkdtempSync(join(tmpdir(), "agent-extensions-test-"));
const just = (recipes) =>
  writeFileSync(
    join(scratch, "just"),
    `#!/bin/sh\n[ "$1" = agent-tools ] || payload=$(cat)\ncase $1 in\n${recipes}\nesac\n`,
    {
      mode: 0o755,
    },
  );
try {
  process.env.PATH = `${scratch}:/usr/bin:/bin`;
  const before = process.env.PATH;
  just("agent-tools) echo /a:/b ;;");

  // OpenCode's server can hold several projects, so only the command's own
  // environment changes.
  let createShell;
  await opencode.setup({
    location: { directory: scratch },
    shell: {
      hook: async (event, callback) => {
        assert.equal(event, "create.before");
        createShell = callback;
      },
    },
  });
  const shell = { env: { PATH: "/usr/bin" } };
  createShell(shell);
  assert.equal(shell.env.PATH, "/a:/b:/usr/bin");
  assert.equal(process.env.PATH, before);

  const handlers = {};
  const messages = [];
  pi({
    on: (event, callback) => (handlers[event] = callback),
    exec: async () => ({ code: 0, stdout: `${scratch}\n`, stderr: "" }),
    sendMessage: ({ content }) => messages.push(content),
  });
  const notices = [];
  const ctx = { cwd: scratch, ui: { notify: (message) => notices.push(message) } };

  // A second session in the same process does not add the tools again.
  await handlers.session_start({}, ctx);
  await handlers.session_start({}, ctx);
  assert.equal(process.env.PATH, `/a:/b:${before}`);
  assert.deepEqual(messages, []);
  just("agent-start) echo setup failed ;;\nagent-tools) echo /a:/b ;;");
  await handlers.session_start({}, ctx);
  assert.deepEqual(messages, ["setup failed"]);

  // Feedback on an edit joins the tool's own result.
  just(
    'agent-edit) case $payload in *"/bad.sh"*) echo lint error >&2; exit 2 ;; esac ;;\n' +
      'agent-stop) case $payload in *\'"stop_hook_active":true\'*) echo \'{"systemMessage":"still failing"}\' ;; *) echo checks failed >&2; exit 2 ;; esac ;;',
  );
  const edit = (path) =>
    handlers.tool_result({ toolName: "edit", input: { path }, content: ["edited"] }, ctx);
  assert.equal(await edit("good.sh"), undefined);
  assert.deepEqual(await edit("bad.sh"), {
    content: ["edited", { type: "text", text: "lint error" }],
  });

  // One corrective turn, then only the user hears of it.
  const settle = () => handlers.agent_before_settle({ entries: [] }, ctx);
  const continued = await settle();
  assert.equal(continued.continue, true);
  assert.equal(continued.entries[0].content, "checks failed");
  assert.equal(await settle(), undefined);
  assert.deepEqual(notices, ["still failing"]);
} finally {
  rmSync(scratch, { recursive: true });
}
