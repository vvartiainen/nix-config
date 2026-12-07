{
  lib,
  config,
  repoRoot,
}:
let
  # List files from the flake tree so gitignored runtime dirs (node_modules,
  # etc.) are not linked. Symlink targets still use repoRoot so edits apply
  # without a rebuild.
  dotfilesSrc = ../../../dotfiles;

  skipNames = [
    "node_modules"
    ".git"
    ".DS_Store"
  ];

  # Every out-of-store link points in here, so agent sandboxes keep it read-only.
  root = "${repoRoot}/dotfiles";

  link = rel: config.lib.file.mkOutOfStoreSymlink "${root}/${rel}";

  # Per-file links so ~/.config/<app> stays a real directory that programs
  # can write into at runtime.
  linkTree =
    rel:
    let
      walk =
        prefix: dir:
        lib.concatMapAttrs (
          name: type:
          if builtins.elem name skipNames then
            { }
          else
            let
              childRel = "${prefix}/${name}";
            in
            if type == "directory" then
              walk childRel (dir + "/${name}")
            else
              {
                ${childRel} = {
                  source = link childRel;
                };
              }
        ) (builtins.readDir dir);
    in
    walk rel (dotfilesSrc + "/${rel}");
in
{
  inherit root link linkTree;
}
