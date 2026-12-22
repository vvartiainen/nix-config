// Run the project's Pi extension against a stub of Pi's extension API.
import assert from "node:assert/strict";
import extension from "../../.pi/extensions/agent-start.ts";

async function start(result) {
  const messages = [];
  let handler;
  extension({
    on: (event, callback) => {
      assert.equal(event, "session_start");
      handler = callback;
    },
    exec: async (command, args, options) => {
      assert.deepEqual([command, ...args, options.cwd], ["just", "agent-start", "pi", "/work"]);
      return { stdout: "", stderr: "", code: 0, ...result };
    },
    sendMessage: (message) => messages.push(message.content),
  });
  await handler({ reason: "startup" }, { cwd: "/work" });
  return messages;
}

const hook = (message) => ({ stdout: JSON.stringify({ tools: "/tools/a:/tools/b", message }) });
process.env.PATH = "/usr/bin";

assert.deepEqual(await start({ code: 1, stderr: "no nix" }), ["The start hook failed:\nno nix"]);
assert.equal(process.env.PATH, "/usr/bin");

// A second session in the same process does not add the tools again.
assert.deepEqual(await start(hook("")), []);
assert.deepEqual(await start(hook("setup failed")), ["setup failed"]);
assert.equal(process.env.PATH, "/tools/a:/tools/b:/usr/bin");
