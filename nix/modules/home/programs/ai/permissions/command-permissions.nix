{ lib, config }:
let
  home = config.home.homeDirectory;
  profileBins = [
    "${config.home.profileDirectory}/bin"
    "${home}/.nix-profile/bin"
    "/etc/profiles/per-user/${config.home.username}/bin"
    "/run/current-system/sw/bin"
  ];
  # Prefix rules may match the executable as spelled, without resolving PATH.
  executables = bin: [ bin ] ++ map (dir: "${dir}/${bin}") profileBins;
  rexExecutables = lib.unique (
    executables "rex"
    ++ lib.optional (
      (config.programs.rex.enable or false) && (config.programs.rex.package or null) != null
    ) (lib.getExe config.programs.rex.package)
    ++ map (app: "${app}/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex") [
      "/Applications/Rex.app"
      "/Applications/Rex Beta.app"
      "/Applications/Nix Apps/Rex.app"
      "/Applications/Nix Apps/Rex Beta.app"
      "${home}/Applications/Rex.app"
      "${home}/Applications/Rex Beta.app"
    ]
  );
  hostExecutables = lib.unique (
    rexExecutables
    ++ lib.concatMap (bin: executables bin ++ [ "/opt/homebrew/bin/${bin}" ]) [
      "kitty"
      "kitten"
      "incus"
    ]
    ++ [
      "/Applications/kitty.app/Contents/MacOS/kitty"
      "/Applications/kitty.app/Contents/MacOS/kitten"
    ]
  );

  argv = map (lib.splitString " ");
in
{
  # Forge reads need authentication. Adapters decide whether to allow a host run.
  hostReads = argv [
    # Forgejo
    "fj issue search"
    "fj issue view"
    "fj pr search"
    "fj pr status"
    "fj pr view"
    "fj repo view"

    # GitHub
    "gh run list"
    "gh pr view"
    "gh pr diff"
    "gh pr checks"
    "gh pr list"
    "gh pr status"
    "gh issue view"
    "gh issue list"
    "gh issue status"
    "gh repo view"
    "gh release list"
    "gh release view"
    "gh workflow list"
    "gh workflow view"
    "gh run view"
    "gh run watch"
    "gh search"
  ];

  # Read-only GitHub API calls. With an explicit GET, gh sends `-f`/`-F`
  # fields as query parameters, so the call cannot write. Only Claude and Pi
  # can match mid-command, so only they allow these, and they ask again when a
  # later flag changes the method. Codex and Copilot keep asking for `gh api`.
  # Claude runs gh in its sandbox and asks only for the write flags below.
  apiReads = argv [
    "gh api -X GET"
    "gh api --method GET"
    "gh api --method=GET"
  ];
  apiMethodFlags = [
    "-X*"
    "--method*"
  ];
  apiWriteMethods = [
    "POST"
    "PUT"
    "PATCH"
    "DELETE"
  ];
  # Without an explicit method, these make `gh api` send a POST.
  apiBodyFlags = [
    "-f"
    "-F"
    "--field"
    "--raw-field"
    "--input"
  ];

  # These invocations are allowed only where an adapter can match every argument.
  exact = argv [
    "git branch --show-current"
    "git remote -v"
    "gh auth status"
  ];

  # Listing host metadata is permitted where the adapter supports it.
  hostInspection = argv [
    "rex ls"
    "rex whoami"
    "rex window ls"
    "rex block ls"
    "rex client ls"
    "incus list"
    "incus project list"
    "incus remote list"
  ];
  hostExact =
    lib.concatMap
      (exe: [
        [
          exe
          "--help"
        ]
        [
          exe
          "--version"
        ]
      ])
      [
        "rex"
        "kitty"
        "kitten"
        "incus"
      ]
    ++ [
      [
        "rex"
        "__internal"
        "skill"
        "--feature-session-naming=false"
      ]
    ];

  # Executable spellings used by adapters when reviewing host commands.
  inherit rexExecutables hostExecutables;

  review = argv [
    # Publishing Git changes and Nix store or profile changes.
    "git push"
    "git lfs push"
    "git subtree push"
    "nix copy"
    "nix profile"
    "nix store"

    # Host package manager, tool trust and shell configuration.
    "brew"
    "mise trust"
    "pip config"
    "pip3 config"
    "pipx ensurepath"
    "python -m pip config"
    "python3 -m pip config"
    "uv tool update-shell"

    # Forge writes. The agent tokens can publish, so these prompts are what
    # stops an unreviewed write.
    "fj issue create"
    "fj issue edit"
    "fj issue comment"
    "fj issue close"
    "fj issue assign"
    "fj issue unassign"
    "fj issue depend add"
    "fj issue depend remove"
    "fj issue block add"
    "fj issue block remove"
    "fj pr create"
    "fj pr edit"
    "fj pr comment"
    "fj pr close"
    "fj pr review request"
    "fj pr assign"
    "fj pr unassign"
    "fj pr depend add"
    "fj pr depend remove"
    "fj pr block add"
    "fj pr block remove"
    "fj auth add-token"
    "fj auth login"
    "fj auth logout"
    "fj auth use-ssh"
    "fj pr merge"
    "fj release create"
    "fj release edit"
    "fj release delete"
    "fj release asset create"
    "fj release asset delete"
    "fj tag create"
    "fj tag delete"
    "fj milestone create"
    "fj milestone edit"
    "fj milestone delete"
    "fj actions dispatch"
    "fj actions variables create"
    "fj actions variables delete"
    "fj actions secrets create"
    "fj actions secrets delete"
    "fj repo create"
    "fj repo delete"
    "fj repo edit"
    "fj repo fork"
    "fj repo migrate"
    "fj repo labels create"
    "fj repo labels delete"
    "fj repo labels edit"
    "fj repo units"
    "gh api"
    "gh auth login"
    "gh auth logout"
    "gh auth refresh"
    "gh auth setup-git"
    "gh auth switch"
    "gh issue create"
    "gh issue edit"
    "gh issue comment"
    "gh issue close"
    "gh issue reopen"
    "gh issue delete"
    "gh issue develop"
    "gh issue lock"
    "gh issue pin"
    "gh issue transfer"
    "gh issue unlock"
    "gh issue unpin"
    "gh pr create"
    "gh pr edit"
    "gh pr comment"
    "gh pr review"
    "gh pr close"
    "gh pr reopen"
    "gh pr ready"
    "gh pr merge"
    "gh pr lock"
    "gh pr revert"
    "gh pr unlock"
    "gh pr update-branch"
    "gh label clone"
    "gh label create"
    "gh label delete"
    "gh label edit"
    "gh repo archive"
    "gh repo create"
    "gh repo delete"
    "gh repo edit"
    "gh repo fork"
    "gh repo rename"
    "gh repo sync"
    "gh repo unarchive"
    # Only the release writes: the reads above run without a prompt in
    # every client.
    "gh release create"
    "gh release delete"
    "gh release delete-asset"
    "gh release edit"
    "gh release upload"
    "gh workflow disable"
    "gh workflow enable"
    "gh workflow run"
    "gh run cancel"
    "gh run delete"
    "gh run rerun"
    "gh cache delete"
    "gh gist create"
    "gh gist delete"
    "gh gist edit"
    "gh secret delete"
    "gh secret set"
    "gh variable delete"
    "gh variable set"
    "cargo publish"
    "npm publish"
    "pnpm publish"
    "yarn publish"
    "yarn npm publish"
    "uv publish"
    "twine upload"
    "python -m twine upload"
    "python3 -m twine upload"
    "docker push"
    "docker image push"
    "docker compose push"
    "docker-compose push"
    "docker stack deploy"
    "podman push"
    "podman image push"
    "podman manifest push"

    # Credentials, host control, system changes and deployment. The 1Password
    # CLI's secret reads are denied below; its other commands ask.
    "darwin-rebuild"
    "doas"
    "just bootstrap"
    "just rollback"
    "just rollback-to"
    "just switch"
    "op"
    "open"
    "osascript"
    "rsync"
    "scp"
    "ssh"
    "sudo"
    "terraform apply"
    "terraform destroy"
    "tofu apply"
    "tofu destroy"
  ];
  # Pushes with a global Git option first. Only adapters that match
  # mid-command take these; Codex cannot, so there such a push runs unasked.
  reviewPatterns = [
    "git -C * push"
    "git -C * push *"
    "git -c * push"
    "git -c * push *"
  ];

  # Command rules guard against common mistakes. The filesystem and socket
  # policy provide the boundary for sandboxed programs.
  denied = argv [
    # Credential disclosure.
    "op read"
    "op item get"
    "op document get"
    "op run"
    "op inject"
    "op plugin run"
    "security find-generic-password"
    "security find-internet-password"
    "security dump-keychain"
    "agent-hub-gateway-headers"
    "security export"
    "gh auth token"
    "gh auth status --show-token"
    "gh auth status -t"

    # Destructive Git operations.
    "git reset --hard"
    "git clean -f"
    "git clean -fd"
    "git clean -df"
    "git clean -fdx"
    "git clean -xdf"

    # Disk and root filesystem deletion.
    "diskutil eraseDisk"
    "diskutil eraseVolume"
    "diskutil partitionDisk"
    "diskutil zeroDisk"
    "diskutil secureErase"
    "diskutil apfs deleteContainer"
    "diskutil apfs deleteVolume"
    "newfs_apfs"
    "newfs_hfs"
    "mkfs"
  ];
  # Exact invocations that must not prefix-match longer absolute paths such as
  # `rm -rf /tmp/agent.XXXXXX`.
  deniedExact = argv [
    "rm -rf /"
    "rm -fr /"
  ];
  deniedPatterns = [
    "gh auth status *--show-token*"
    "gh auth status * -t"
    "gh auth status * -t *"
    "git reset * --hard"
    "git reset * --hard *"
    "git clean *-f*"
    "git clean *-df*"
    "git clean *-xdf*"
    "rm -rf ~"
    "rm -fr ~"
    "dd *of=/dev/*"
  ];
}
