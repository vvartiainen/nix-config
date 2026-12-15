import assert from "node:assert/strict";
import { mkdir, mkdtemp, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { loadThreads, openKitty } from "../../dotfiles/vicinae/kitty/src/threads.mts";

const home = await mkdtemp(join(tmpdir(), "t3-picker-"));
process.env.HOME = home;
const root = join(home, ".t3/worktrees");
const path = join(root, "beta project/t3-2");
const threads = [];
const failures = [];
const load = (signal) =>
  loadThreads(
    signal,
    (thread) => threads.push(thread),
    (project, error) => failures.push({ project, error }),
  );

// The fixture only accepts metadata requests, never conversation history.
function fakeT3() {
  const assert = require("node:assert/strict");
  const [command, method, ...args] = process.argv.slice(2);
  assert.equal(command, "thread");
  if (method === "list") {
    const project = require("node:path").basename(require("node:path").dirname(args[1]));
    assert.deepEqual(args, ["--project", args[1], "--json"]);
    if (project === "offline") process.exit(1);
    const ids =
      project === "alpha"
        ? ["running"]
        : ["completed", "settled", "agent", "gone", "archived", "local", "changed"];
    console.log(
      JSON.stringify(
        ids.map((threadId) => ({
          threadId,
          settled: threadId === "settled",
          status: threadId,
          relationshipToParent: threadId === "agent" ? "subagent" : null,
        })),
      ),
    );
    return;
  }
  assert.equal(method, "show");
  const id = args[0];
  assert.deepEqual(args, [id, "--messages", "0", "--json"]);
  assert(!["settled", "agent"].includes(id));
  const folder = { running: "alpha/t3-1", gone: "beta project/deleted" }[id] ?? "beta project/t3-2";
  console.log(
    JSON.stringify({
      thread: {
        archived: id === "archived",
        settled: id === "changed",
        branch: "feature/test",
        worktreePath:
          id === "local"
            ? null
            : require("node:path").join(process.env.HOME, ".t3/worktrees", folder),
      },
    }),
  );
}

try {
  const controller = new AbortController();
  await load(controller.signal);
  assert.deepEqual(threads, []);
  for (const dir of ["alpha/t3-1", "beta project/t3-2", "beta project/old", "offline/t3-3"]) {
    await mkdir(join(root, dir), { recursive: true });
  }
  await mkdir(join(home, ".local/bin"), { recursive: true });
  await writeFile(join(home, ".local/bin/t3"), "#!" + process.execPath + "\n(" + fakeT3 + ")()", {
    mode: 0o755,
  });
  await load(controller.signal);
  assert.deepEqual(threads.map((t) => t.threadId).sort(), ["completed", "running"]);
  assert.equal(threads.find((t) => t.status === "completed").path, path);
  assert.deepEqual(
    failures.map((f) => f.project),
    ["offline"],
  );
  controller.abort();
  await load(controller.signal);
  assert.equal(threads.length, 2);
  await assert.rejects(openKitty(join(root, "deleted")), { code: "ENOENT" });
} finally {
  await rm(home, { recursive: true, force: true });
}
