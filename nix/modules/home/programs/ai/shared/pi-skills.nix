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
  # The two orchestration-facing skills tell the session to delegate all code
  # and start subagents. That holds at the top level, but a Pi child session
  # must do the work itself, as the global instructions say.
  #
  # Host control needs more than these paths:
  # - rex-command-log, rex-user-step, rex-workspace: reach the Rex socket only
  #   through `pi-rex` or an app-hosted session; plain `pi` asks for it.
  # - mac-disk-cleanup: needs commands outside Safehouse, so it works only in
  #   an app-hosted (unsandboxed) Pi session.
  included = {
    dev-workflow = [
      "cleanup-merged"
      "dependency-updates"
      "documentation-trim"
      "epic-planning"
      "git-workflow"
      "init-agent-repo"
      "integration"
      "issue-triage"
      "orchestrated-development"
      "plan-feature"
      "plan-tasks"
      "refactor"
      "resume-work"
      "review-agent-configs"
      "structure-refactor"
      "test-refactor"
      "ui-refactor"
      "user-journey-simplification"
    ];
    forgejo-t3 = [ "pick-issues" ];
    workstation = [
      "mac-disk-cleanup"
      "rex-command-log"
      "rex-user-step"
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
