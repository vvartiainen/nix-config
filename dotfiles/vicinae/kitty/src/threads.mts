import { execFile } from "node:child_process";
import { readdir, stat } from "node:fs/promises";
import { homedir } from "node:os";
import { join } from "node:path";
import { promisify } from "node:util";

const run = promisify(execFile);

type Summary = {
  threadId: string;
  title: string;
  status: string;
  updatedAt: string;
  settled: boolean;
  relationshipToParent: string | null;
  waitingForInput?: boolean;
};

type Detail = {
  archived: boolean;
  settled: boolean;
  worktreePath: string | null;
  branch: string | null;
};

export type Worktree = Summary & { project: string; path: string; branch: string | null };

async function directories(root: string) {
  try {
    return (await readdir(root, { withFileTypes: true })).filter((entry) => entry.isDirectory());
  } catch (error) {
    if ((error as NodeJS.ErrnoException).code === "ENOENT") return [];
    throw error;
  }
}

async function t3(args: string[], signal: AbortSignal) {
  const { stdout } = await run(join(homedir(), ".local/bin/t3"), ["thread", ...args, "--json"], {
    signal,
    timeout: 15000,
    maxBuffer: 8 * 1024 * 1024,
  });
  return JSON.parse(stdout);
}

export async function loadThreads(
  signal: AbortSignal,
  onThread: (thread: Worktree) => void,
  onError: (project: string, error: unknown) => void,
) {
  const root = join(homedir(), ".t3/worktrees");
  const projects = (await directories(root)).values();

  // Each CLI invocation starts a separate process. Keep a few projects in flight
  // and display matches as they arrive, even if another project is unavailable.
  async function worker() {
    for (const { name: project } of projects) {
      if (signal.aborted) return;
      try {
        const base = join(root, project);
        const paths = (await directories(base)).map((entry) => join(base, entry.name));
        if (!paths.length) continue;
        // T3 resolves a linked checkout to its project. The list omits paths.
        const threads: Summary[] = await t3(["list", "--project", paths[0]], signal);
        for (const thread of threads) {
          if (signal.aborted) return;
          if (thread.settled !== false || thread.relationshipToParent === "subagent") continue;
          try {
            const { thread: detail }: { thread: Detail } = await t3(
              ["show", thread.threadId, "--messages", "0"],
              signal,
            );
            const path = detail.worktreePath;
            if (detail.archived || detail.settled || !path || !paths.includes(path)) continue;
            onThread({ ...thread, project, path, branch: detail.branch });
          } catch (error) {
            if (!signal.aborted) onError(project, error);
          }
        }
      } catch (error) {
        if (!signal.aborted) onError(project, error);
      }
    }
  }
  await Promise.all([worker(), worker(), worker()]);
}

export async function openKitty(path: string) {
  if (!(await stat(path)).isDirectory()) throw new Error("Worktree is no longer a directory.");
  await run("/usr/bin/open", ["-na", "kitty", "--args", "--session=none", "--directory", path]);
}
