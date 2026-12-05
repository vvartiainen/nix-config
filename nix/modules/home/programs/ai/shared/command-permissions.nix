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
  # Reviewed Rex wrappers from programs/rex.nix: rex-read only reads, and
  # rex-view only opens, saves and closes agent-* log views.
  rexWrappers = lib.unique (executables "rex-read" ++ executables "rex-view");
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
  # Routine work stays in the OS sandbox. Claude, Codex and Pi use
  # sandbox defaults. Copilot needs explicit prefixes for these commands.
  inspection = argv [
    # Repository and toolchain inspection.
    "git blame"
    "git check-ignore"
    "git describe"
    "git diff"
    "git log"
    "git ls-files"
    "git ls-tree"
    "git rev-list"
    "git rev-parse"
    "git show"
    "git status"
    "git worktree list"
    "mise current"
    "mise ls"
    "mise where"
    "mise which"
    "nix derivation show"
    "nix eval"
    "nix flake metadata"
    "nix flake show"
    "nix log"
    "nix path-info"
    "nix why-depends"

    # Local shell utilities.
    "base64"
    "basename"
    "cat"
    "cut"
    "date"
    "df"
    "diff"
    "dirname"
    "du"
    "echo"
    "file"
    "grep"
    "head"
    "jq"
    "ls"
    "printf"
    "pwd"
    "readlink"
    "realpath"
    "sort"
    "stat"
    "tail"
    "tr"
    "type"
    "uname"
    "uniq"
    "wc"
    "which"
  ];

  development = argv [
    # Workspace edits and local Git operations.
    "cp"
    "git add"
    "git clean"
    "git commit"
    "git fetch"
    "git merge"
    "git pull"
    "git rebase"
    "git reset"
    "git restore"
    "git switch"
    "git am"
    "git apply"
    "git bisect"
    "git branch"
    "git cat-file"
    "git checkout"
    "git cherry-pick"
    "git config --get"
    "git config --get-all"
    "git config get"
    "git for-each-ref"
    "git format-patch"
    "git grep"
    "git merge-base"
    "git mv"
    "git reflog"
    "git remote get-url"
    "git revert"
    "git rm"
    "git shortlog"
    "git show-ref"
    "git stash"
    "git tag"
    # In-session worktrees; removal stays reviewed.
    "git worktree add"
    "mkdir"
    "mv"
    "rm"
    "rmdir"
    "touch"

    # Local shell utilities.
    "chmod"
    "cmp"
    "column"
    "comm"
    "gunzip"
    "gzip"
    "ln"
    "patch"
    "paste"
    "seq"
    "sha256sum"
    "shasum"
    "sleep"
    "tar"
    "tee"
    "test"
    "tree"
    "unzip"
    "xxd"
    "yq"
    "zip"

    # Search and text processing can execute code through flags.
    "awk"
    "fd"
    "find"
    "rg"
    "sed"

    # Development tools and project runners.
    "betterleaks"
    "black"
    "cargo add"
    "cargo bench"
    "cargo build"
    "cargo check"
    "cargo clippy"
    "cargo doc"
    "cargo fmt"
    "cargo metadata"
    "cargo remove"
    "cargo run"
    "cargo test"
    "cargo tree"
    "cargo update"
    "deadnix"
    "eslint"
    "go"
    "just --list"
    "just build-fixture"
    "just check-fixture"
    "just lint"
    "just test"
    "just test-fast"
    "make"
    "mypy"
    "nixfmt"
    "pre-commit run"
    "prettier"
    "ruff"
    "shellcheck"
    "shfmt"
    "treefmt"
    "tsc"
    "uv lock"
    "uv remove"
    "uv run"
    "uv tree"
    "uv venv"

    # Nix builds, environments and flake maintenance.
    "nix build"
    "nix develop"
    "nix flake check"
    "nix flake lock"
    "nix flake update"
    "nix fmt"
    "nix run"
    "nix shell"

    # Language-specific runners and configuration checks.
    "node --test"
    "npm run"
    "npm test"
    "pnpm run"
    "pnpm test"
    "pytest"
    "python3 -m pytest"
    "python3 -m unittest"
    "statix check"
    "terraform fmt"
    "terraform validate"
    "tofu fmt"
    "tofu validate"
    "yarn run"
    "yarn test"

    # Package installs and tool runners use the sandbox's filesystem and
    # network policy.
    "cargo install"
    "go install"
    "mise install"
    "mise use"
    "npm add"
    "npm ci"
    "npm exec"
    "npm i"
    "npm install"
    "npm update"
    "npx"
    "pip install"
    "pip3 install"
    "pipx install"
    "pipx run"
    "pnpm add"
    "pnpm dlx"
    "pnpm i"
    "pnpm install"
    "pnpm update"
    "python -m pip install"
    "python3 -m pip install"
    "uv add"
    "uv pip install"
    "uv pip sync"
    "uv sync"
    "uv tool install"
    "uv tool run"
    "uvx"
    "yarn add"
    "yarn dlx"
    "yarn install"
    "yarn up"
  ];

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
  apiReads = argv [
    "gh api -X GET"
    "gh api --method GET"
    "gh api --method=GET"
  ];
  apiMethodFlags = [
    "-X*"
    "--method*"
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
  inherit rexExecutables rexWrappers hostExecutables;

  review = argv [
    # Publishing Git changes and Nix store or profile changes.
    "git push"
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

    # Publishing, merges and forge changes that alter access. Issues,
    # comments, reviews and pull requests are routine agent work; in Claude
    # and Codex the forge CLIs still need an approved host run. The
    # read-only `fj auth list` and `--help` stay out of the auth rules.
    "cargo publish"
    "fj auth add-token"
    "fj auth login"
    "fj auth logout"
    "fj auth use-ssh"
    "fj pr merge"
    "fj release"
    "fj repo create"
    "fj repo delete"
    "fj repo edit"
    "gh api"
    "gh auth login"
    "gh auth logout"
    "gh auth refresh"
    "gh auth setup-git"
    "gh auth switch"
    "gh pr merge"
    "gh repo archive"
    "gh repo create"
    "gh repo delete"
    "gh repo edit"
    "gh repo rename"
    # This prefix makes Codex prompt for the release reads above.
    # Copilot uses the explicit read allows.
    "gh release"
    "gh workflow run"
    "npm publish"
    "pnpm publish"
    "yarn publish"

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
    "rm -rf /"
    "rm -fr /"
    "newfs_apfs"
    "newfs_hfs"
    "mkfs"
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
