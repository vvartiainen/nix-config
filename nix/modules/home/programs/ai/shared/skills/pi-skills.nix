{ config }:
let
  # Source: Claude Code's git checkout of the ville-skills marketplace.
  # Activation (agent-skills.nix) already refreshes it, so Pi follows without
  # a second copy, flake input or manual step, and the path is stable (Claude
  # and Codex cache plugins under versioned directories). Claude's sandbox
  # denies writes to its plugin directory and the shared grant is read-only,
  # so a session cannot plant skills for later ones. Pi lists the checkout
  # only through the explicit skill paths below.
  root = "${config.programs.claude-code.configDir}/plugins/marketplaces/ville-skills/plugins";

  # Allow-list, not `!` exclusions, kept explicit per plugin: a new
  # marketplace skill stays out of Pi until it is reviewed here.
  #
  # orchestrated-development is the router: it tells the session to delegate
  # and holds the task playbooks in its own directory. A Pi session whose assignment marks it as a
  # worker (`Role: worker` or a harness sub-agent instruction) follows
  # dev-workflow/worker.md under `root`, as the global instructions say, and
  # does its assigned part itself. Without a marker it is an orchestrator.
  #
  # Host control needs more than these paths: mac-disk-cleanup needs commands
  # outside Safehouse, so it works only in an app-hosted (unsandboxed) Pi
  # session.
  included = {
    dev-workflow = [
      "architect"
      "cleanup-merged"
      "dependency-updates"
      "documentation-trim"
      "in-your-own-words"
      "init-agent-repo"
      "investigate-code"
      "orchestrated-development"
      "prototype"
      "review-agent-configs"
      "review-code"
      "structure-refactor"
      "ui-refactor"
      "verify-behavior"
    ];
    workstation = [
      "forgejo"
      "mac-disk-cleanup"
    ];
  };
in
{
  # Shared sandbox read grant for the checkout.
  inherit root;
  # Pi has no hook commands, so the agent-hub plugin ships an extension that
  # reports to Agent Hub. Like the skills, it is listed explicitly.
  extensions = [ "${root}/agent-hub/pi/agent-hub.ts" ];
  paths = builtins.concatLists (
    builtins.attrValues (
      builtins.mapAttrs (plugin: skills: map (skill: "${root}/${plugin}/skills/${skill}") skills) included
    )
  );
}
