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

  # Allow-list, not `!` exclusions: a new marketplace skill stays out of Pi
  # until it is reviewed here, because the missing ones are the orchestration
  # and host-control skills that fail or mislead inside a Pi sandbox.
  #
  # Excluded on purpose:
  # - orchestrated-development, integration, issue-triage, refactor,
  #   test-refactor, ui-refactor, user-journey-simplification, pick-issues:
  #   tell the agent to act as orchestrator and delegate all code, which
  #   Pi implementation subagents must not do (they start no subagents).
  # - rex-command-log, rex-user-step, rex-workspace: need the Rex socket,
  #   which Pi's sandbox deliberately blocks.
  # - mac-disk-cleanup: needs commands run outside the sandbox.
  # - personal-skills: not in the marketplace manifest.
  included = {
    dev-workflow = [
      "cleanup-merged"
      "dependency-updates"
      "documentation-trim"
      "epic-planning"
      "git-workflow"
      "init-agent-repo"
      "plan-feature"
      "plan-tasks"
      "resume-work"
      "review-agent-configs"
      "structure-refactor"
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
