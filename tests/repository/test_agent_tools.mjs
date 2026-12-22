// Run the Pi and OpenCode extensions that put the pinned tools on PATH, with a
// stub `just` and stubs of their plugin APIs.
import assert from "node:assert/strict";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import opencode from "../../.opencode/plugins/agent-tools.js";
import pi from "../../.pi/extensions/agent-tools.ts";

const scratch = mkdtempSync(join(tmpdir(), "agent-tools-test-"));
try {
  writeFileSync(join(scratch, "just"), '#!/bin/sh\n[ "$1" = agent-tools ] && echo /a:/b\n', {
    mode: 0o755,
  });
  process.env.PATH = `${scratch}:/usr/bin:/bin`;

  // OpenCode's server can hold several projects, so only the command's own
  // environment changes.
  const before = process.env.PATH;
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

  let start;
  pi({
    on: (event, callback) => {
      assert.equal(event, "session_start");
      start = callback;
    },
    exec: async (command, args, { cwd }) => {
      assert.deepEqual([command, ...args, cwd], ["just", "agent-tools", "/work"]);
      return { stdout: "/a:/b\n", stderr: "", code: 0 };
    },
  });
  // A second session in the same process does not add the tools again.
  await start({}, { cwd: "/work" });
  await start({}, { cwd: "/work" });
  assert.equal(process.env.PATH, `/a:/b:${before}`);
} finally {
  rmSync(scratch, { recursive: true });
}
