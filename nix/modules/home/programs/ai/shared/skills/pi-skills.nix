{ config }:
let
  # Source: Claude Code's git checkout of the ville-skills marketplace.
  # Activation (agent-skills.nix) already refreshes it, so Pi follows without
  # a second copy, flake input or manual step, and the path is stable (Claude
  # and Codex cache plugins under versioned directories). Claude's sandbox
  # denies writes to its plugin directory and Pi's grant below is read-only,
  # so a session cannot plant skills for later ones. Pi lists the checkout
  # only through the explicit skill paths below.
  root = "${config.programs.claude-code.configDir}/plugins/marketplaces/ville-skills/plugins";

  # Allow-list, not `!` exclusions, kept explicit per plugin: a new
  # marketplace skill stays out of Pi until it is reviewed here.
  #
  # The coordinating skills (orchestrated-development, integration, ...) tell
  # the session to delegate. A Pi session whose assignment marks it as a
  # worker (`Role: worker` or a harness sub-agent instruction) follows
  # dev-workflow/worker.md under `root`, as the global instructions say, and
  # does its assigned part itself. Without a marker it is an orchestrator.
  #
  # Host control needs more than these paths:
  # - rex-command-log, rex-workspace: reach the Rex socket only through
  #   `pi-rex` or an app-hosted session; plain `pi` asks for it.
  # - mac-disk-cleanup: needs commands outside Safehouse, so it works only in
  #   an app-hosted (unsandboxed) Pi session.
  included = {
    dev-workflow = [
      "architect"
      "cleanup-merged"
      "dependency-updates"
      "documentation-trim"
      "epic-planning"
      "git-workflow"
      "init-agent-repo"
      "integration"
      "investigate-code"
      "issue-triage"
      "orchestrated-development"
      "prototype"
      "refactor"
      "resume-work"
      "review-agent-configs"
      "review-code"
      "structure-refactor"
      "test-refactor"
      "ui-refactor"
      "user-journey-simplification"
      "verify-behavior"
    ];
    workstation = [
      "mac-disk-cleanup"
      "rex-command-log"
      "rex-workspace"
    ];
  };
in
{
  # Read grant for Pi's sandbox.
  inherit root;
  paths = builtins.concatLists (
    builtins.attrValues (
      builtins.mapAttrs (plugin: skills: map (skill: "${root}/${plugin}/skills/${skill}") skills) included
    )
  );
}
