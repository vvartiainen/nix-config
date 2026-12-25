{
  lib,
  runCommand,
  makeBinaryWrapper,
  delta,
}:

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
