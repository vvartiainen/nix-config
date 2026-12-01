{ userName, ... }:
{
  # Wispr Flow keeps its shortcuts in its own per-device store; set F5 in the
  # app (see docs/programs/dictation.md).
  homebrew.casks = [
    "handy"
    "wispr-flow"
  ];

  home-manager.users.${userName} =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      mergeConfig = import ../../home/merge-config.nix { inherit lib pkgs config; };
    in
    {
      # Handy rejects a binding with any of these fields missing and then
      # resets every binding to its default.
      home.activation.handySettings = lib.hm.dag.entryAfter [ "linkGeneration" ] (mergeConfig {
        name = "handy-settings";
        path = "${config.home.homeDirectory}/Library/Application Support/com.pais.handy/settings_store.json";
        settings.settings.bindings.transcribe = {
          id = "transcribe";
          name = "Transcribe";
          description = "Converts your speech into text.";
          default_binding = "option+space";
          current_binding = "f6";
        };
      });
    };
}
