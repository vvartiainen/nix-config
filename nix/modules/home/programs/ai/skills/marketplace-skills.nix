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
in
{
  inherit plugins;

  # `root` is the marketplace's plugins directory.
  paths =
    root:
    builtins.concatMap (
      plugin: map (skill: "${root}/${plugin}/skills/${skill}") included.${plugin}
    ) plugins;
}
