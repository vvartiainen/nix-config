// Agent Hub plugin for OpenCode: registers each root session with Agent Hub,
// reports when the agent is working or idle, and records the shell commands it
// runs.
//
// OpenCode 2 has no hook commands, so this plugin translates OpenCode's events
// into the hook JSON that `agentctl hook opencode` reads on stdin. Like Pi's
// extension it runs inside Safehouse, where a hosted machine's agentctl cannot
// read the hub's credential: the launcher sets AGENT_HUB_HOOK_SOCKET to a Unix
// socket on which the host runs `agentctl hook opencode` for each connection.
// Without a socket it runs the profile's agentctl directly.
//
// Every call here is short, bounded by a timeout and never throws. Failures
// are logged to stderr only when AGENT_HUB_DEBUG is set.

import { spawn } from "node:child_process";
import { createConnection } from "node:net";
import { userInfo } from "node:os";

// Without the socket, use the profile's agentctl, which agents cannot write,
// and never PATH. AGENT_HUB_AGENTCTL overrides it for tests.
const AGENTCTL = `/etc/profiles/per-user/${process.env.USER ?? userInfo().username}/bin/agentctl`;

const SESSION_START_TIMEOUT_MS = 8000;
const HOOK_TIMEOUT_MS = 3000;
const CLEANUP_TIMEOUT_MS = 2000;

function agentctlPath() {
  return process.env.AGENT_HUB_AGENTCTL || AGENTCTL;
}

function debug(message) {
  if (process.env.AGENT_HUB_DEBUG) console.error(`agent-hub: ${message}`);
}

/** Runs `agentctl hook opencode` with one JSON object on stdin; returns stdout, or null on failure. */
function runHook(payload, timeoutMs = HOOK_TIMEOUT_MS) {
  const socket = process.env.AGENT_HUB_HOOK_SOCKET;
  return socket ? sendHook(socket, payload, timeoutMs) : spawnHook(payload, timeoutMs);
}

/** Sends one JSON object to the host's hook socket and returns its reply, or null on failure. */
function sendHook(path, payload, timeoutMs) {
  return new Promise((resolve) => {
    let settled = false;
    let reply = "";
    const finish = (value) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      connection.destroy();
      resolve(value);
    };
    const connection = createConnection(path);
    const timer = setTimeout(() => {
      debug(`hook socket timed out after ${timeoutMs} ms`);
      finish(null);
    }, timeoutMs);
    connection.setEncoding("utf8");
    connection.on("data", (chunk) => (reply += chunk));
    // The host's agentctl reads to end of input, so close the sending half.
    connection.on("connect", () => connection.end(JSON.stringify(payload)));
    connection.on("end", () => finish(reply));
    connection.on("error", (error) => {
      debug(`hook socket: ${error}`);
      finish(null);
    });
  });
}

function spawnHook(payload, timeoutMs) {
  return new Promise((resolve) => {
    let settled = false;
    const finish = (value) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      resolve(value);
    };
    let stdout = "";
    let stderr = "";
    let child;
    try {
      child = spawn(agentctlPath(), ["hook", "opencode"], { stdio: ["pipe", "pipe", "pipe"] });
    } catch (error) {
      debug(`cannot start agentctl: ${error}`);
      return resolve(null);
    }
    const timer = setTimeout(() => {
      debug(`agentctl timed out after ${timeoutMs} ms`);
      child.kill("SIGKILL");
      finish(null);
    }, timeoutMs);
    child.stdout.on("data", (chunk) => (stdout += chunk));
    child.stderr.on("data", (chunk) => (stderr += chunk));
    child.stdin.on("error", () => {});
    child.on("error", (error) => {
      debug(`cannot run agentctl: ${error}`);
      finish(null);
    });
    child.on("close", (code) => {
      if (code === 0) return finish(stdout);
      debug(`agentctl exited with ${code}: ${stderr.trim()}`);
      finish(null);
    });
    try {
      child.stdin.end(JSON.stringify(payload));
    } catch (error) {
      debug(`cannot write to agentctl: ${error}`);
      finish(null);
    }
  });
}

export default {
  id: "nix-config-agent-hub",
  async setup(context) {
    // Session ids of subagents by their parent, and each session's directory.
    // A plugin loaded into a running server learns of sessions as they are
    // created; an older session falls back to the process's location.
    const parents = new Map();
    const directories = new Map();
    // Per root session: its reports run in order, and its start context is
    // kept for the system prompt.
    const sessions = new Map();
    // Shell calls waiting for their result, by tool call id.
    const calls = new Map();

    function rootOf(sessionID) {
      let current = sessionID;
      const seen = new Set();
      while (parents.has(current) && !seen.has(current)) {
        seen.add(current);
        const parent = parents.get(current);
        if (typeof parent !== "string" || !parent || parent === current) break;
        current = parent;
      }
      return current;
    }

    function sessionDirectory(sessionID) {
      const root = rootOf(sessionID);
      return (
        directories.get(root) ??
        directories.get(sessionID) ??
        context.location?.directory ??
        process.cwd()
      );
    }

    function stateOf(root) {
      let state = sessions.get(root);
      if (!state) {
        state = { queue: Promise.resolve(), start: undefined, context: undefined, ended: false };
        sessions.set(root, state);
      }
      return state;
    }

    // Reports for one root session go through one chain, so SessionStart is
    // recorded before the prompt or command that follows it.
    function enqueue(root, payload, timeoutMs = HOOK_TIMEOUT_MS) {
      const state = stateOf(root);
      const next = state.queue.then(
        () => runHook(payload, timeoutMs),
        () => runHook(payload, timeoutMs),
      );
      state.queue = next.catch(() => {});
      return next;
    }

    /** Starts a root session, returning a promise of its context string. */
    function startSession(sessionID, { source = "startup", replace = false } = {}) {
      const root = rootOf(sessionID);
      const state = stateOf(root);
      if (state.start && !replace) return state.start;
      const start = enqueue(
        root,
        {
          session_id: root,
          cwd: sessionDirectory(sessionID),
          hook_event_name: "SessionStart",
          source,
        },
        SESSION_START_TIMEOUT_MS,
      ).then((output) => {
        let text;
        if (output) {
          try {
            const started = JSON.parse(output);
            if (typeof started.agent_id === "string" && started.agent_id) {
              // Shell commands inherit the server's environment, so the agent
              // can run agentctl without naming itself.
              process.env.AGENT_HUB_AGENT = started.agent_id;
            }
            if (typeof started.context === "string" && started.context) {
              text = started.context;
            }
          } catch (error) {
            debug(`session start output: ${error}`);
          }
        }
        state.context = text;
        return text;
      });
      state.start = start;
      return start;
    }

    function ensureStarted(sessionID) {
      const root = rootOf(sessionID);
      const state = sessions.get(root);
      if (state?.start) return state.start;
      return startSession(root, { source: "startup" });
    }

    function endSession(root) {
      const state = sessions.get(root);
      if (!state || !state.start || state.ended) return;
      state.ended = true;
      enqueue(root, { session_id: root, hook_event_name: "SessionEnd" }).catch((error) =>
        debug(`session end: ${error}`),
      );
    }

    function handleEvent(event) {
      if (!event || typeof event !== "object") return;
      const data = event.data ?? {};
      const sessionID = data.sessionID;
      if (event.type === "session.created") {
        if (typeof sessionID !== "string") return;
        if (typeof data.parentID === "string" && data.parentID) {
          parents.set(sessionID, data.parentID);
        } else {
          parents.delete(sessionID);
        }
        const directory = data.location?.directory;
        if (typeof directory === "string" && directory) directories.set(sessionID, directory);
        if (!data.parentID) {
          startSession(sessionID, { source: "startup" }).catch((error) =>
            debug(`session start: ${error}`),
          );
        }
        return;
      }
      if (event.type === "session.compaction.ended") {
        if (typeof sessionID !== "string") return;
        // A subagent's compaction is not the root session's.
        if (rootOf(sessionID) !== sessionID) return;
        const state = sessions.get(sessionID);
        // A compaction can start in the middle of a turn, so report it and
        // refresh the context the system prompt carries.
        if (state?.start && !state.ended) {
          startSession(sessionID, { source: "compact", replace: true }).catch((error) =>
            debug(`compaction start: ${error}`),
          );
        }
        return;
      }
      if (event.type === "session.deleted") {
        if (typeof sessionID !== "string") return;
        const root = rootOf(sessionID);
        // A deleted subagent does not end the root session.
        if (root !== sessionID) {
          parents.delete(sessionID);
          directories.delete(sessionID);
          return;
        }
        endSession(root);
      }
    }

    // Hook registrations are awaited, so they exist before setup returns.
    await context.session.hook("context", async (event) => {
      try {
        const sessionID = event?.sessionID;
        if (typeof sessionID !== "string") return;
        // Subagents do not report to Agent Hub, so they get no context.
        if (rootOf(sessionID) !== sessionID) return;
        const state = sessions.get(sessionID);
        if (state?.ended) return;
        const text = await (state?.start ?? startSession(sessionID, { source: "startup" }));
        if (!text || !Array.isArray(event.system)) return;
        // The system prompt is rebuilt for each request; one stable part
        // keeps the conversation's prompt cache valid until compaction.
        if (event.system.some((part) => part?.type === "text" && part.text === text)) return;
        event.system.push({ type: "text", text });
      } catch (error) {
        debug(`context: ${error}`);
      }
    });

    await context.session.hook("prompt", async (event) => {
      try {
        const sessionID = event?.sessionID;
        if (typeof sessionID !== "string") return;
        if (rootOf(sessionID) !== sessionID) return;
        const state = sessions.get(sessionID);
        if (state?.ended) return;
        ensureStarted(sessionID);
        enqueue(sessionID, {
          session_id: sessionID,
          cwd: sessionDirectory(sessionID),
          hook_event_name: "UserPromptSubmit",
        }).catch((error) => debug(`prompt: ${error}`));
      } catch (error) {
        debug(`prompt: ${error}`);
      }
    });

    await context.session.hook("experimental.idle", async (event) => {
      try {
        const sessionID = event?.sessionID;
        if (typeof sessionID !== "string") return;
        if (rootOf(sessionID) !== sessionID) return;
        const state = sessions.get(sessionID);
        if (state?.ended) return;
        ensureStarted(sessionID);
        enqueue(sessionID, {
          session_id: sessionID,
          hook_event_name: "Stop",
        }).catch((error) => debug(`idle: ${error}`));
      } catch (error) {
        debug(`idle: ${error}`);
      }
    });

    await context.tool.hook("execute.before", async (event) => {
      try {
        if (event?.tool !== "shell") return;
        const command = event.input?.command;
        if (typeof command !== "string" || !command.trim()) return;
        const sessionID = event.sessionID;
        if (typeof sessionID !== "string") return;
        const root = rootOf(sessionID);
        const state = sessions.get(root);
        if (state?.ended) return;
        const callID = event.id;
        if (callID === undefined || callID === null) return;
        const workdir = event.input?.workdir;
        const cwd =
          typeof workdir === "string" && workdir.startsWith("/")
            ? workdir
            : sessionDirectory(sessionID);
        // A subagent's command is recorded on its root session.
        calls.set(String(callID), { root, command, cwd });
        ensureStarted(sessionID);
        enqueue(root, {
          session_id: root,
          cwd,
          hook_event_name: "PreToolUse",
          tool_name: "Bash",
          tool_input: { command },
          tool_use_id: String(callID),
        }).catch((error) => debug(`tool start: ${error}`));
      } catch (error) {
        debug(`tool start: ${error}`);
      }
    });

    await context.tool.hook("execute.after", async (event) => {
      try {
        if (event?.tool !== "shell") return;
        const callID = event.id;
        if (callID === undefined || callID === null) return;
        const key = String(callID);
        const call = calls.get(key);
        calls.delete(key);
        if (!call) return;
        const { root, command, cwd } = call;
        const state = sessions.get(root);
        if (state?.ended) return;
        const base = {
          session_id: root,
          cwd,
          tool_name: "Bash",
          tool_input: { command },
          tool_use_id: key,
        };
        if (event.status === "error") {
          const message =
            typeof event.error?.message === "string" && event.error.message
              ? event.error.message
              : "The command failed";
          enqueue(root, {
            ...base,
            hook_event_name: "PostToolUseFailure",
            error: message,
          }).catch((error) => debug(`tool failure: ${error}`));
          return;
        }
        const output = event.result?.output;
        const exitCode =
          typeof output?.exitCode === "number" && Number.isInteger(output.exitCode)
            ? output.exitCode
            : null;
        // A command still running in the background has no result yet; the
        // hub must not mark it finished.
        if (output && typeof output === "object" && output.shellID !== undefined) return;
        const payload = { ...base, hook_event_name: "PostToolUse" };
        if (exitCode !== null) payload.exit_code = exitCode;
        enqueue(root, payload).catch((error) => debug(`tool end: ${error}`));
      } catch (error) {
        debug(`tool end: ${error}`);
      }
    });

    const stop = new AbortController();
    let events;
    try {
      events = context.event.subscribe({
        types: ["session.created", "session.deleted", "session.compaction.ended"],
        signal: stop.signal,
      });
    } catch (error) {
      debug(`event subscribe: ${error}`);
    }
    const pump = (async () => {
      if (!events) return;
      try {
        for await (const event of events) handleEvent(event);
      } catch (error) {
        if (!stop.signal.aborted) debug(`event stream: ${error}`);
      }
    })();

    // Unloading the plugin ends the sessions it started, as deleting them does.
    return async () => {
      stop.abort();
      try {
        await pump;
      } catch {}
      const endings = [];
      for (const root of sessions.keys()) {
        const state = sessions.get(root);
        if (!state || !state.start || state.ended) continue;
        state.ended = true;
        endings.push(
          enqueue(root, { session_id: root, hook_event_name: "SessionEnd" }).catch(() => null),
        );
      }
      if (!endings.length) return;
      await Promise.race([
        Promise.allSettled(endings),
        new Promise((resolve) => setTimeout(resolve, CLEANUP_TIMEOUT_MS)),
      ]);
    };
  },
};
