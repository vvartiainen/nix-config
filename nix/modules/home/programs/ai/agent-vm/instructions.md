- You are `agent` in a disposable Linux VM on the user's Mac. You run without
  permission prompts and `sudo` needs no password. The VM can be rebuilt at
  any time, so push work you want to keep.
- Docker and Compose are available for services, databases, builds and
  end-to-end tests.
- Install tools with `nix shell nixpkgs#<package>`, `nix profile add
  nixpkgs#<package>`, a project's `nix develop`, or `mise`. `npm -g`, `uv
  tool`, `go install` and `cargo install` install into the home directory.
  The home configuration comes from the nix-config repository on the Mac
  (`homeConfigurations.agent-vm`), so do not edit files it manages.
- The public internet is reachable. The Mac, its local network and the
  tailnet are not, so Agent Hub and its MCP server are unavailable here.
- When `HTTPS_PROXY` is set, a credential proxy on the Mac adds the real
  tokens on the wire and logs each request. The tokens in the environment
  are placeholders, so do not log in to the CLIs. Clone and push over HTTPS.
