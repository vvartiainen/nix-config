{
  lib,
  runCommand,
  makeBinaryWrapper,
  delta,
}:

# Git can start this pager directly, without a shell to supply the flags.
runCommand "lazygit-delta"
  {
    nativeBuildInputs = [ makeBinaryWrapper ];
    meta.mainProgram = "lazygit-delta";
  }
  ''
    mkdir -p "$out/bin"
    makeWrapper ${lib.getExe delta} "$out/bin/lazygit-delta" \
      --add-flags "--dark --paging=never"
  ''
