{ userName, ... }:
{
  # Wispr Flow keeps its shortcuts in a per-device store managed by the app.
  homebrew.casks = [
    "handy"
    "spokenly"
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
      vocabulary = builtins.readFile ../../../../docs/programs/dictation/development-vocabulary.csv;
    in
    {
      # Handy rejects a binding with any of these fields missing and then
      # resets every binding to its default.
      home.activation.handySettings = lib.hm.dag.entryAfter [ "linkGeneration" ] (mergeConfig {
        name = "handy-settings";
        path = "${config.home.homeDirectory}/Library/Application Support/com.pais.handy/settings_store.json";
        mergeStringLists = [
          [
            "settings"
            "custom_words"
          ]
        ];
        settings.settings = {
          bindings.transcribe = {
            id = "transcribe";
            name = "Transcribe";
            description = "Converts your speech into text.";
            default_binding = "option+space";
            current_binding = "§";
          };
          custom_words = builtins.filter (word: word != "") (lib.splitString "\n" vocabulary);
        };
      });
    };
}
