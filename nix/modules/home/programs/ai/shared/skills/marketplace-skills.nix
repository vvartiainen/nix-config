let
  # Only reviewed skills are exposed to Pi.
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
  inherit plugins;
  macPaths = paths included;
}
