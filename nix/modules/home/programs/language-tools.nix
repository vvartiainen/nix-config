{ pkgs, ... }:
{
  home.packages = with pkgs; [
    bash-language-server
    biome
    clang-tools
    docker-compose-language-service
    dockerfile-language-server
    lua-language-server
    marksman
    nil
    oxlint
    pyright
    ruff
    svelte-language-server
    tailwindcss-language-server
    terraform-ls
    tombi
    typescript
    typescript-language-server
    vscode-langservers-extracted
    yaml-language-server
    zls
  ];
}
