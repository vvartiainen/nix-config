let
  # Only reviewed skills are exposed to Pi and the VM.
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
  inherit plugins withoutMacOnly;
  macPaths = paths included;

  # The Mac installs Agent Hub separately.
  vmPlugins = plugins ++ [ "agent-hub" ];
}
