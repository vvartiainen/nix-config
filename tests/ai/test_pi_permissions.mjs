// Run against the pinned extension and fixture-generated policy, without auth.
// Arguments: Pi package directory, unpacked permission package, policy JSON.
import assert from "node:assert/strict";
import { copyFileSync, mkdirSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { pathToFileURL } from "node:url";
import { spawnSync } from "node:child_process";

const [piDir, extensionDir, policyFile] = process.argv.slice(2);
const scratch = mkdtempSync(join(tmpdir(), "pi-permissions-test-"));
process.env.PI_CODING_AGENT_DIR = scratch;
try {
  // Nix ships Pi's CLI as a bundle. Test its real extension loader through RPC;
  // its unbundled SDK files are not a supported runtime entry point here.
  const loaded = spawnSync(
    process.execPath,
    [
      join(piDir, "dist/bundle/cli.js"),
      "--mode",
      "rpc",
      "--no-session",
      "--no-extensions",
      "-e",
      join(extensionDir, "src/index.ts"),
    ],
    {
      cwd: scratch,
      env: { ...process.env, PI_SKIP_VERSION_CHECK: "1", PI_TELEMETRY: "0" },
      input: '{"id":"smoke","type":"get_state"}\n',
      encoding: "utf8",
      timeout: 30000,
    },
  );
  assert.equal(loaded.status, 0, loaded.stderr);
  assert.doesNotMatch(loaded.stderr + loaded.stdout, /Failed to load extension/);
  assert.match(loaded.stdout, /"id":"smoke".*"success":true/);

  const { createJiti } = await import(
    pathToFileURL(join(piDir, "dist/core/extensions/jiti-loader.js"))
  );
  const jiti = createJiti(import.meta.url, {
    fsCache: false,
    // The policy module only imports getAgentDir. Use Pi's actual config module
    // to avoid importing the unsupported unbundled SDK entry point.
    alias: { "@earendil-works/pi-coding-agent": join(piDir, "dist/config.js") },
  });
  const { loadUnifiedConfig } = await jiti.import(
    join(extensionDir, "src/config/config-loader.ts"),
  );
  assert.deepEqual(
    loadUnifiedConfig(policyFile).issues,
    [],
    "generated policy must match the pinned schema",
  );
  const { PermissionManager } = await jiti.import(
    join(extensionDir, "src/policy/permission-manager.ts"),
  );
  // The manager reads the policy from its fixed place in Pi's agent directory.
  const configDir = join(scratch, "extensions/pi-permission-system");
  mkdirSync(configDir, { recursive: true });
  copyFileSync(policyFile, join(configDir, "config.json"));
  const manager = new PermissionManager({ agentDir: scratch });
  for (const [command, expected] of [
    ["git status", "allow"],
    ["sed -n 1,80p docs/agent-permissions.md", "allow"],
    ["find . -name '*.nix'", "allow"],
    ["cd nix && rm -rf result", "allow"],
    ["cargo publish", "ask"],
    ["uv publish", "ask"],
    ["python -m twine upload dist/example.whl", "ask"],
    ["docker push example", "ask"],
    ["docker build .", "allow"],
    ["gh run rerun 42", "ask"],
    ["gh run view 42", "allow"],
    ["npm publish", "ask"],
    ["git add README.md", "allow"],
    ["git commit -m 'local change'", "allow"],
    ["git fetch", "allow"],
    ["git pull --ff-only", "allow"],
    ["git merge --ff-only origin/main", "allow"],
    ["git fetch --prune --quiet origin", "allow"],
    ["git fetch https://example.com/repo", "allow"],
    ["git push", "ask"],
    ["git push origin refs/heads/t3/example", "ask"],
    ["git push origin --delete t3/example", "ask"],
    ["git push origin refs/heads/t3/example -qf", "ask"],
    ["git -C ../other push", "ask"],
    ["git -C ../other push origin topic", "ask"],
    ["git -c push.default=current push", "ask"],
    ["git -C ../other fetch origin", "allow"],
    ["gh label create bug", "ask"],
    ["fj tag create v1", "ask"],
    ["fj release create v1", "ask"],
    ["fj release list", "allow"],
    ["fj pr create --base main --head t3/example", "ask"],
    ["fj pr edit 47 body text", "ask"],
    ["fj issue create --title example", "ask"],
    ["fj issue comment 47", "ask"],
    ["gh pr review 47 --approve", "ask"],
    ["gh issue edit 47 --title example", "ask"],
    ["fj pr merge 47", "ask"],
    ["gh pr view 47", "allow"],
    ["gh pr create --fill", "ask"],
    ["gh api -X GET repos/o/r/pulls/1/comments", "allow"],
    ["gh api --method GET search/issues -f q=bug", "allow"],
    ["gh api --method=GET repos/o/r --paginate", "allow"],
    ["gh api repos/o/r/pulls/1/comments", "ask"],
    ["gh api repos/o/r/issues -f title=x", "ask"],
    ["gh api -X GET repos/o/r -X DELETE", "ask"],
    ["gh api -X GET repos/o/r -XPOST", "ask"],
    ["gh api --method GET repos/o/r --method=PATCH", "ask"],
    ["gh api graphql -f query=x", "ask"],
    ["gh repo create example --private", "ask"],
    ["gh repo delete example --yes", "ask"],
    ["gh pr view 47 --json title", "allow"],
    ["gh pr list --search 'foo--web'", "allow"],
    ["gh run view 47 --log", "allow"],
    ["gh pr view 47 --web", "allow"],
    ["gh pr view -w 47", "allow"],
    ["gh issue list --state open -w", "allow"],
    ["fj issue create --help", "allow"],
    ["gh pr merge 47", "ask"],
    ["fj auth list", "allow"],
    ["fj auth --help", "allow"],
    ["fj auth login", "ask"],
    ["fj auth add-token example", "ask"],
    ["nix fmt", "allow"],
    ["nix build .#system", "allow"],
    ["nix run .#system", "allow"],
    ["nix develop", "allow"],
    ["nix shell", "allow"],
    ["nix flake update nixpkgs", "allow"],
    ["nix flake check", "allow"],
    ["nix profile install example", "ask"],
    ["nix store gc", "ask"],
    ["rex run command", "ask"],
    ["rex --help", "allow"],
    ["rex ls --json", "allow"],
    ["rex capture --trim", "ask"],
    ["/etc/profiles/per-user/agent/bin/rex run -- id", "ask"],
    ["'/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex' run -- id", "ask"],
    ["/Applications/Rex.app/Contents/Helpers/Rex\\ Server.rex/Contents/MacOS/rex run -- id", "ask"],
    ['"/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex" run -- id', "ask"],
    ["kitty --version", "allow"],
    ["kitty @ send-text payload", "ask"],
    ["incus list", "allow"],
    ["incus exec guest -- id", "ask"],
    ["npm install", "allow"],
    ["cargo publish", "ask"],
    ["npm publish", "ask"],
    ["npm i", "allow"],
    ["npm add example", "allow"],
    ["pnpm update example", "allow"],
    ["uv add example", "allow"],
    ["uv sync", "allow"],
    ["yarn up example", "allow"],
    ["npm exec example", "allow"],
    ["mise install node", "allow"],
    ["mise trust", "ask"],
    ["python3 -m pip install example", "allow"],
    ["python3 -m pip config list", "ask"],
    ["uv tool install example", "allow"],
    ["uv tool update-shell", "ask"],
    ["brew install example", "ask"],
    ["gh auth token", "deny"],
    ["gh auth status -t", "deny"],
    ["gh auth status --show-token", "deny"],
    ["op read op://vault/item", "deny"],
    ["op item list", "ask"],
    ["git reset --hard", "deny"],
    ["git reset HEAD --hard", "deny"],
    ["git reset HEAD --hard --quiet", "deny"],
    ["git reset HEAD -- docs/notes--hardening.md", "allow"],
    ["git clean -fd", "deny"],
    ["rm -rf /", "deny"],
    ["rm -fr /", "deny"],
    ["git push origin main --force", "ask"],
    ["git push origin main -f", "ask"],
    ["git push origin --delete topic -f", "ask"],
    ["git push -u origin main --force-with-lease", "ask"],
    ["sudo command", "ask"],
    ["darwin-rebuild switch", "ask"],
    ["just switch host", "ask"],
    ["git push --force origin main", "ask"],
  ]) {
    assert.equal(
      manager.check({ kind: "tool", surface: "bash", input: { command } }).state,
      expected,
      command,
    );
  }
  assert.equal(manager.getToolPermission("mcp__rex__run"), "allow");
  for (const server of ["agent-hub", "agent_hub"]) {
    for (const tool of ["repo_read", "issue_read", "list_pull_requests", "get_file_contents"]) {
      assert.equal(manager.getToolPermission(`mcp__${server}__forgejo__${tool}`), "allow", tool);
    }
    for (const tool of [
      "forgejo__issue_write",
      "forgejo__unknown",
      "hub__ask_human",
      "hub__add_todo",
      "hub__update_todo",
      "hub__set_objective",
    ]) {
      assert.equal(manager.getToolPermission(`mcp__${server}__${tool}`), "allow", tool);
    }
  }
  // T3's bridge registers its tools under both server spellings. Its tools
  // run without T3's per-call prompt, so the irreversible ones still ask.
  for (const server of ["t3-code", "t3_code"]) {
    assert.equal(manager.getToolPermission(`mcp__${server}__t3_thread_read`), "allow", server);
    for (const tool of [
      "create_issue",
      "comment_on_issue",
      "set_issue_state",
      "pull_request_create",
      "pull_request_update",
      "pull_request_review",
      "pull_request_respond",
      "pull_request_merge",
      "t3_project_delete",
    ]) {
      assert.equal(
        manager.getToolPermission(`mcp__${server}__${tool}`),
        "ask",
        `${server} ${tool}`,
      );
    }
  }
  // Tools run inside Safehouse, which denies secret files; only Pi's own
  // credentials, in its writable state, need a rule here.
  for (const tool of [
    "read",
    "tool_search",
    "web_search",
    "fetch_content",
    "unknown_extension_tool",
  ]) {
    assert.equal(manager.getToolPermission(tool), "allow", tool);
  }
  for (const surface of ["path_read", "path_write"]) {
    for (const path of [
      "/Users/agent/.pi/agent/auth.json",
      "/Users/agent/.pi/agent/mcp-auth.json",
    ]) {
      assert.equal(
        manager.check({ kind: "path-values", surface, values: [path] }).state,
        "deny",
        `${surface} ${path}`,
      );
    }
    assert.equal(
      manager.check({ kind: "path-values", surface, values: ["/project/client.env.ts"] }).state,
      "allow",
      surface,
    );
  }
  console.log("Pi extension loading, schema and approval-policy checks passed");
} finally {
  rmSync(scratch, { recursive: true, force: true });
}
