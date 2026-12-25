{
  lib,
  config,
  repoRoot,
}:
let
  # Listed from the flake tree to skip gitignored files; targets use repoRoot.
  dotfilesSrc = ../../dotfiles;

  skipNames = [
    "node_modules"
    ".git"
    ".DS_Store"
  ];

  root = "${repoRoot}/dotfiles";

  link = rel: config.lib.file.mkOutOfStoreSymlink "${root}/${rel}";

  # Links each file, so ~/.config/<app> stays a writable directory.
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
