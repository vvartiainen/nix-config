# Ville-skills marketplace plugins and the subset of their skills clients
# expose. The Mac's Pi module and the agent VM both read this list so they stay
# in step.
let
  # Allow-list, not `!` exclusions, kept explicit per plugin: a new
  # marketplace skill stays out until it is reviewed here.
  #
  # orchestrated-development is the router: it tells the session to delegate
  # and holds the task playbooks in its own directory. A Pi session whose
  # assignment marks it as a worker (`Role: worker` or a harness sub-agent
  # instruction) follows dev-workflow/worker.md under the checkout, as the
  # global instructions say, and does its assigned part itself. Without a
  # marker it is an orchestrator.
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

  # Skills that need macOS host tools. The Linux agent VM leaves these out.
  macOnly = {
    workstation = [ "mac-disk-cleanup" ];
  };

  withoutMacOnly = builtins.mapAttrs (
    plugin: skills: builtins.filter (skill: !builtins.elem skill (macOnly.${plugin} or [ ])) skills
  ) included;

  plugins = builtins.attrNames included;

  # `root` is the marketplace's plugins directory.
  paths =
    selection: root:
    builtins.concatLists (
      builtins.map (plugin: map (skill: "${root}/${plugin}/skills/${skill}") selection.${plugin}) (
        builtins.attrNames selection
      )
    );
in
{
  # Plugins the Mac installs from the marketplace. The Mac installs Agent
  # Hub's plugin by hand, and puts Codex's hooks in its system config.
  inherit plugins;

  # Plugins the VM installs. It has no hand-installed plugins, so it also
  # installs the agent-hub plugin that carries the Claude Code and Codex hooks.
  vmPlugins = plugins ++ [ "agent-hub" ];

  inherit included withoutMacOnly;

  macPaths = paths included;
}
