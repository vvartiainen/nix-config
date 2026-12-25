{
  lib,
  pkgs,
  userName,
  ...
}:
let
  editor = "net.kovidgoyal.kitty";
  editorExtensions = [
    "md"
    "markdown"
    "txt"
    "log"
    "json"
    "jsonc"
    "yaml"
    "yml"
    "toml"
    "ini"
    "conf"
    "cfg"
    "nix"
    "lua"
    "sh"
    "bash"
    "zsh"
    "fish"
    "py"
    "rb"
    "rs"
    "go"
    "js"
    "jsx"
    "ts"
    "tsx"
    "css"
    "scss"
    "xml"
    "sql"
    "c"
    "h"
    "cpp"
    "hpp"
    "swift"
  ];
  editorTypes = [
    "public.plain-text"
    "public.source-code"
    "public.script"
    "public.swift-source"
    "public.c-header"
    "public.c-plus-plus-header"
    "public.c-source"
    "public.c-plus-plus-source"
    "public.objective-c-source"
    "public.objective-c-plus-plus-source"
    "public.opencl-source"
    "public.module-map"
    "public.assembly-source"
    "public.nasm-assembly-source"
    "public.mig-source"
    "public.make-source"
    "public.ruby-script"
    "public.python-script"
    "public.perl-script"
    "public.php-script"
    "public.shell-script"
    "public.bash-script"
    "public.csh-script"
    "public.ksh-script"
    "public.tcsh-script"
    "public.zsh-script"
    "public.xml"
    "public.json"
    "public.yaml"
  ]
  ++ map (extension: ".${extension}") editorExtensions;
  defaultApplications = lib.genAttrs editorTypes (_: editor) // {
    "public.folder" = "com.apple.finder";
  };
  setDefaultApplication = pkgs.writeShellScript "set-default-application" (
    builtins.readFile ./default-apps/set-default-application.sh
  );
in
{
  home-manager.users.${userName} = { lib, ... }: {
    home = {
      packages = [ pkgs.duti ];
      activation.defaultApplications = lib.hm.dag.entryAfter [ "writeBoundary" ] (
        lib.concatStringsSep "\n" (
          lib.mapAttrsToList (
            type: app:
            "run ${setDefaultApplication} ${lib.getExe pkgs.duti} ${
              lib.escapeShellArgs [
                app
                type
              ]
            }"
          ) defaultApplications
        )
      );
    };
  };
}
