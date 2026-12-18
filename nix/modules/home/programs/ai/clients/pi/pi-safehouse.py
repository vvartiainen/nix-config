"""Launch an agent CLI inside Safehouse with the repository's final-deny policy.

Pi and OpenCode share this launcher. A spec with `agentDir` adds Pi's own
rules; other clients name their project config in `projectConfig`.
"""

import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile


def sb_string(value):
    # JSON string escaping also quotes Seatbelt path strings. Preserve Unicode.
    return json.dumps(str(value), ensure_ascii=False)


def subpath(path):
    return f"(subpath {sb_string(path)})"


def resolved_path(value):
    """Rewrite PATH entries to the real directories they link to.

    Safehouse grants the Nix store, not the profile symlinks that PATH names, so
    resolving `mcp-nixos` or `statix` through `~/.nix-profile/bin` or
    `/etc/profiles/per-user/<user>/bin` fails with EPERM. Resolving here, outside
    the sandbox, keeps tools reachable under the names projects configure.
    """
    entries = []
    for entry in value.split(":"):
        if not entry:
            continue
        try:
            directory = Path(entry).resolve()
        except OSError:
            continue
        if directory.is_dir() and str(directory) not in entries:
            entries.append(str(directory))
    return ":".join(entries)


def worktree_git_dirs(workdir):
    try:
        common, current = [
            str(
                Path(
                    subprocess.check_output(
                        ["git", "rev-parse", "--path-format=absolute", flag],
                        cwd=workdir,
                        text=True,
                        stderr=subprocess.DEVNULL,
                        timeout=5,
                    ).removesuffix("\n")
                ).resolve()
            )
            for flag in ("--git-common-dir", "--git-dir")
        ]
    except (OSError, subprocess.SubprocessError):
        return []
    return list(dict.fromkeys((common, current)))


def canonical_paths(paths, *, warn=True):
    """The absolute paths that already name their own resolved location.

    Seatbelt matches a UNIX socket connection against the resolved path, so a
    grant for a symlinked spelling never applies. Resolving it here instead
    would let whoever controls the link choose what the sandbox may reach: the
    plugin socket directory is agent-writable, and an agent could replace it
    with a link to a host socket directory before the next launch. Grant only
    paths that are canonical as configured, skip the rest and say so.
    """
    kept = []
    for path in dict.fromkeys(str(path) for path in paths):
        if not os.path.isabs(path):
            reason = "is not an absolute path"
        elif os.path.realpath(path) != path:
            reason = f"is not canonical (resolves to {os.path.realpath(path)})"
        else:
            kept.append(path)
            continue
        if warn:
            print(
                f"safehouse launcher: not granting socket path {path!r}: it {reason}",
                file=sys.stderr,
            )
    return kept


def socket_grants(paths):
    """Grants for host sockets the caller hands to the sandbox explicitly."""
    if not paths:
        return []
    paths = canonical_paths(paths)
    if not paths:
        return []
    ancestors = sorted(
        {str(parent) for path in paths for parent in Path(path).parents if str(parent) != "/"}
    )
    return [
        *[f"(allow file-read* (literal {sb_string(path)}))" for path in paths],
        *[
            f"(allow network-outbound (remote unix-socket (path-literal {sb_string(path)})))"
            for path in paths
        ],
        "(allow file-read-metadata\n"
        + "\n".join(f"  (literal {sb_string(ancestor)})" for ancestor in ancestors)
        + ")",
    ]


def literal_read_grants(paths):
    """Read grants for symlinked files, by literal path.

    Safehouse resolves the paths it grants with realpath, so naming
    /etc/ssh/ssh_known_hosts or a Home Manager file such as
    ~/.config/agent-hub/config.json there grants only the store file it links
    to and leaves the link itself unreadable. Grant every spelling instead;
    the store target already sits under Safehouse's Nix store read.
    """
    return [f"(allow file-read* (literal {sb_string(path)}))" for path in paths or []]


def contains(parent, path):
    """Whether path is the parent directory or lies beneath it."""
    return path == parent or path.startswith(parent.rstrip("/") + "/")


def regex_path(value):
    """A path as a POSIX regex, matching the same characters literally."""
    special = set(r".^$?*+|()[]{}\\")
    return "".join("\\" + char if char in special else char for char in str(value))


def glob_regex(pattern):
    """A shared-policy glob as an anchored POSIX regex.

    `*` matches within one path segment and `**/` any number of directories,
    as in the patterns the other clients take.
    """
    if '"' in pattern or "\n" in pattern:
        # A quote would end the raw policy string; refuse rather than drop a deny.
        raise ValueError(f"unsupported character in path pattern {pattern!r}")
    tokens = re.split(r"(\*\*/|\*)", pattern)
    special = {"**/": "(.*/)?", "*": "[^/]*"}
    return "^" + "".join(special.get(token) or regex_path(token) for token in tokens) + "$"


def socket_dir_grants(dirs):
    """Network grants for agent-owned directories that hold plugin sockets.

    The directories sit inside the writable cache root, so creating a socket
    file in them needs no new rule. `tofu` connecting to a provider plugin is a
    network-outbound connection, while the plugin binding and listening on its
    own socket is network-bind and network-inbound. Seatbelt classifies those as
    network operations, not file access, so Safehouse's `(deny default)` and its
    `(allow network-bind (local ip))` refuse the plugin's socket outright unless
    the directory grants them. All three allows are appended after the base
    profile and after this overlay's blanket UNIX socket deny: Seatbelt is
    last-match-wins, and an allow that follows the deny is the form proven to
    exempt a path at runtime. Only sockets directly inside the directory
    qualify.
    """
    if not dirs:
        return []
    grants = []
    for directory in canonical_paths(dirs):
        # A quote would end the raw policy string; skip rather than widen.
        if not str(directory) or '"' in str(directory) or "\n" in str(directory):
            continue
        grants.extend(unix_socket_allows("^" + regex_path(directory) + "/[^/]+$"))
    return grants


def unix_socket_allows(regex):
    """Connect, bind and accept for the UNIX socket paths regex matches.

    Append these after the blanket UNIX socket deny; see socket_dir_grants.
    """
    entries = f'#"{regex}"'
    return [
        f"(allow network-outbound (remote unix-socket (path-regex {entries})))",
        f"(allow network-bind (local unix-socket (path-regex {entries})))",
        f"(allow network-inbound (local unix-socket (path-regex {entries})))",
    ]


def chromium_grants(user_tmpdir):
    """Grants for Playwright's Chromium to start inside the sandbox.

    Chromium checks a pid-named Mach service into the bootstrap namespace so
    its child processes can find it, and the full "Chrome for Testing" build
    binds its ProcessSingleton socket in the per-user temp directory. Without
    these grants the browser cannot launch under Seatbelt. Only the two bundle
    ids Playwright launches qualify, and only SingletonSocket directly inside
    their instance directories.
    """
    services = "|".join(
        regex_path(bundle) for bundle in ("org.chromium.Chromium", "com.google.chrome.for.testing")
    )
    entries = f'#"^({services})\\.MachPortRendezvousServer\\.[0-9]+$"'
    grants = [
        f"(allow mach-register (global-name-regex {entries}))",
        f"(allow mach-lookup (global-name-regex {entries}))",
    ]
    if user_tmpdir and Path(user_tmpdir).is_absolute():
        socket_regex = (
            f"^{regex_path(user_tmpdir)}/"
            + regex_path("com.google.chrome.for.testing")
            + r"\.[^/]+/SingletonSocket$"
        )
        # A quote or newline would end the raw policy string; skip rather than widen.
        if '"' not in socket_regex and "\n" not in socket_regex:
            grants.extend(unix_socket_allows(socket_regex))
    return grants


def make_profile(spec, workdir, tmpdirs, session_tmpdir=None, user_tmpdir=None):
    nix_socket = spec.get("nixDaemonSocket")
    # Host sockets an approved adapter delegates: the Nix daemon that runs
    # builds outside the sandbox, and the Rex server socket, which the
    # permission rules keep behind a prompt apart from approved read-only
    # commands. A socket belongs to a running app, so an absent one is
    # skipped rather than widened.
    sockets = [
        *([nix_socket] if nix_socket else []),
        *[path for path in spec.get("hostSockets") or [] if Path(path).exists()],
    ]
    # An inherited TMPDIR may be empty, relative, `/` or an ancestor of the
    # workspace, and a workspace may lie in the per-user temp directory. None
    # of those may widen the writable grants, the scratch exceptions or the
    # `.env` deny beyond the workspace already granted. The literal scratch
    # roots stay, as every sandbox grants them.
    scratch = list(
        dict.fromkeys(
            [
                path
                for path in tmpdirs
                if Path(path).is_absolute()
                and not contains(path, workdir)
                and not contains(workdir, path)
            ]
            + ["/tmp", "/private/tmp"]
        )
    )
    writable = [workdir, *scratch, "/dev", *spec["writable"]]
    # Single files, which may not exist yet: Safehouse only grants existing paths.
    files = [f"(literal {sb_string(path)})" for path in spec.get("writableFiles", [])]
    profile = [
        # nix-darwin's system SSH includes and known-hosts file resolve through
        # this symlink into the already-readable Nix store. Permit traversal,
        # not its contents.
        '(allow file-read-metadata (literal "/private/etc/static"))',
        *literal_read_grants(spec.get("knownHosts")),
        *literal_read_grants(path for path in spec.get("readable", []) if os.path.islink(path)),
        *[f"(allow file-write* {entry})" for entry in files],
        # Safehouse's toolchain profiles permit normal user-cache writes. Narrow
        # writes to the working directory, scratch and the spec's grants.
        "(deny file-write* (require-all\n"
        + "\n".join(f"  (require-not {entry})" for entry in [*map(subpath, writable), *files])
        + "))",
    ]
    for path in spec["denied"]:
        profile.append(f"(deny file-read* file-write* {subpath(path)})")
    for path in spec["protected"]:
        profile.append(f"(deny file-write* {subpath(path)})")
    # Project hook config in any repository, which other clients run outside
    # their sandbox, and the project config this client loads from any
    # directory: plugins and permission rules for later sessions. Copies in
    # scratch space are the agent's own, such as the index snapshot the
    # pre-commit hook lints and the fake homes tests write. Worktree roots
    # keep the deny, so `git worktree add` there fails.
    outside_scratch = "".join(f" (require-not {subpath(root)})" for root in scratch)
    for path in [*spec.get("projectHooks", []), *spec.get("projectConfig", [])]:
        profile.append(
            f'(deny file-write* (require-all (regex #"/{re.escape(path)}(/|$)")'
            + outside_scratch
            + "))"
        )
    if "agentDir" in spec:
        extensions = f"{spec['agentDir']}/extensions"
        extension_logs = f"{extensions}/pi-permission-system/logs"
        # These denials also apply when launching in a repository or home
        # directory that would otherwise grant access. Do not let project code
        # rewrite policy or Git config for a later unsandboxed invocation.
        profile.extend(
            [
                # Login shells read the system profile before running tests.
                '(allow file-read* (literal "/private/etc/profile"))',
                r'(deny file-write* (require-all (regex #"/\.pi(/|$)") '
                f"(require-not {subpath(spec['agentDir'])}){outside_scratch}))",
                # Extension files are code that loads in later sessions. The
                # permission extension's review log is the only write this
                # directory needs.
                "(deny file-write* (require-all "
                f"{subpath(extensions)} (require-not {subpath(extension_logs)})))",
            ]
        )
    profile.extend(
        [
            # Personal keys and certificates: directly in the home directory
            # and anywhere in XDG config and state. Projects, scratch and the
            # Nix store keep their fixtures readable, which evaluation needs.
            *[
                f'(deny file-read* file-write* (regex #"{glob_regex(pattern)}"))'
                for pattern in spec.get("personalKeyPatterns", [])
            ],
            # Only configured code roots and scratch can hold env fixtures.
            # Starting a session in another directory does not exempt it.
            r"(deny file-read* file-write* (require-all "
            r'(regex #"/\.env($|\.)") (require-not (regex #"/\.env\.example$"))'
            + outside_scratch
            + "".join(f" (require-not {subpath(root)})" for root in spec.get("codeRoots", []))
            + "))",
            # Only sockets the host explicitly delegates are reachable. No SSH
            # agent is among them: Pi authenticates to the forge with an HTTPS
            # token and holds no SSH key. The Nix daemon runs builds outside
            # the sandbox, so `nix build`, `nix develop` and `nix flake check`
            # work as they do for Claude and Codex.
            *socket_grants(sockets),
            # Do not grant access to other host daemons, including other user
            # terminals, through UNIX sockets. DNS uses Safehouse's separate
            # resolver grant.
            "(deny network-outbound (require-all (remote unix-socket) "
            '(require-not (literal "/private/var/run/mDNSResponder"))'
            + "".join(
                f" (require-not (literal {sb_string(path)}))"
                for path in canonical_paths(sockets, warn=False)
            )
            + "))",
            # Agent plugin sockets live in a directory the sandbox already owns, so
            # these allows after the blanket deny cover connect, bind and accept.
            *socket_dir_grants(spec.get("socketDirs") or []),
            # The session's own TMPDIR, which the launcher creates and no host
            # process uses, so test servers can bind sockets in temporary
            # directories beneath it. /tmp and the inherited TMPDIR stay
            # closed: host daemons keep their sockets there.
            *(unix_socket_allows("^" + regex_path(session_tmpdir) + "/") if session_tmpdir else []),
            # Playwright's Chromium and its child processes need their own Mach
            # rendezvous service and the full build's ProcessSingleton socket.
            *chromium_grants(user_tmpdir),
        ]
    )
    return "\n".join(profile) + "\n"


def main():
    spec_path, safehouse, program, *args = sys.argv[1:]
    spec = json.loads(Path(spec_path).read_text())
    name = spec.get("name", "pi")
    cwd = Path.cwd().resolve()
    workdir = str(cwd)
    inherited_tmpdir = Path(os.environ.get("TMPDIR", "/tmp"))
    tmpdir = str(inherited_tmpdir.resolve()) if inherited_tmpdir.is_absolute() else "/private/tmp"
    if tmpdir == "/":
        tmpdir = "/private/tmp"
    # BSD mktemp without a template or with -t, and xcrun, create files in the
    # per-user temp directory before they read TMPDIR, which the session
    # replaces. Python has no name for _CS_DARWIN_USER_TEMP_DIR.
    user_tmpdir = Path(os.confstr(65537) or "")
    user_tmpdir = str(user_tmpdir.resolve()) if user_tmpdir.is_absolute() else None
    tmpdirs = [tmpdir, *([user_tmpdir] if user_tmpdir else [])]
    # Starting at / or $HOME would make the workspace grant unreasonably broad,
    # so keep those ungranted. Host apps probe the CLI from $HOME
    # (`pi --version`, provider status discovery) and have no project at hand,
    # so run with an empty workspace instead of refusing; Pi keeps its own cwd
    # and a real session still starts from a project directory.
    if workdir in ("/", str(Path.home().resolve())):
        workdir = tempfile.mkdtemp(prefix=f"{name}-safehouse-workspace-", dir=tmpdir)
        if sys.stderr.isatty():
            print(
                f"{name}: started in {cwd}, which the sandbox does not grant; "
                "run it in a project directory for file access",
                file=sys.stderr,
            )
    # Protect metadata in ordinary checkouts too. Linked worktrees additionally
    # need their shared Git metadata, without the main checkout's source files.
    git_dirs = worktree_git_dirs(workdir)
    spec["writable"].extend(git_dirs)
    # Protect the shared configuration of the existing repository and of the
    # repositories in the writable code roots, up to three levels down (as
    # in `~/prog/group/repo`). New clones and `git init` still work.
    if git_dirs:
        spec["protected"].append(str(Path(git_dirs[0]) / "config"))
    for root in spec.get("codeRoots", []):
        for depth in range(1, 4):
            pattern = "/".join(["*"] * depth) + "/.git/config"
            spec["protected"].extend(str(path) for path in sorted(Path(root).glob(pattern)))
    pointer = Path(workdir) / ".git"
    if pointer.is_file():
        # A linked worktree points at its Git directory through this file;
        # rewriting it would redirect every later invocation.
        spec["protected"].append(str(pointer))
    # Safehouse requires every explicit grant to exist. Read grants include
    # optional probes such as ~/.gitconfig and profile links; skip absent or
    # broken links without widening access to their parent directories.
    readable = [path for path in spec["readable"] if Path(path).exists()]
    for path in spec["writable"]:
        Path(path).mkdir(parents=True, exist_ok=True)
    env = {
        key: value
        for key, value in os.environ.items()
        if not key.startswith("SAFEHOUSE_") and key not in ("BASH_ENV", "ENV", "SSH_AUTH_SOCK")
    }
    env.update(spec["env"])
    with tempfile.TemporaryDirectory(prefix=f"{name}-safehouse-", dir="/private/tmp") as scratch:
        return launch(
            spec,
            workdir,
            tmpdirs,
            env,
            scratch,
            safehouse,
            program,
            args,
            readable,
            user_tmpdir=user_tmpdir,
        )


def launch(
    spec, workdir, tmpdirs, env, scratch, safehouse, program, args, readable, user_tmpdir=None
):
    overlay = Path(scratch) / "policy.sb"
    # A fresh TMPDIR inside the launcher's private directory, kept short for
    # macOS's 104-byte socket paths. Safehouse hands its own TMPDIR to the
    # program. The inherited and per-user temp directories stay writable
    # scratch.
    session_tmpdir = Path(scratch) / "tmp"
    session_tmpdir.mkdir()
    env["TMPDIR"] = str(session_tmpdir)
    # playwright-cli keeps its daemon and browser sockets under os.tmpdir(),
    # which a Nix shell moves to /tmp/nix-shell.*, where binds are refused.
    # Pin them to the session directory; each session gets its own daemons.
    env["PWTEST_SOCKETS_DIR"] = str(session_tmpdir / "pw")
    overlay.write_text(
        make_profile(
            spec,
            workdir,
            tmpdirs,
            session_tmpdir=str(session_tmpdir),
            user_tmpdir=user_tmpdir,
        )
    )
    # Resolve the sandbox's credential wrapper before the host fj.
    env["PATH"] = resolved_path(":".join([*spec.get("pathPrepend", []), env.get("PATH", "")]))
    if "agentDir" in spec:
        env["PI_CODING_AGENT_DIR"] = spec["agentDir"]
    # Outside Full access, T3's injected bridge asks before every tool call,
    # and T3 maps Auto to approval-required. A parent in Auto cannot start
    # Full access children, so its Pi subagents prompted for every command.
    # Safehouse and the permission extension's ask and deny rules are this
    # client's boundary, as in a terminal session, so drop the bridge's
    # per-call prompt here.
    if env.get("T3_PI_RUNTIME_MODE") in ("approval-required", "auto-accept-edits"):
        env["T3_PI_RUNTIME_MODE"] = "full-access"
    # Safehouse sanitizes the inherited environment; pass only the spec's
    # selected host variables (such as an API key), its own variables and
    # T3's session variables. T3 Code drives Pi over RPC and hands its MCP
    # endpoint, runtime mode and injected extension path to the process
    # through T3_* names. Stored credentials also work.
    t3_env = sorted(key for key in os.environ if key.startswith("T3_"))
    passed = [
        "PWTEST_SOCKETS_DIR",
        *spec.get("passEnv", []),
        *(["PI_CODING_AGENT_DIR"] if "agentDir" in spec else []),
        *spec["env"],
        *t3_env,
    ]
    command = [
        safehouse,
        f"--workdir={workdir}",
        "--trust-workdir-config=false",
        # pbcopy/pbpaste and Pi's own copy/paste need the pasteboard mach
        # service, which Safehouse keeps behind this integration.
        "--enable=clipboard",
        # No `ssh` integration: Pi has no SSH agent or key, and the shared
        # `~/.ssh` deny stays in force.
        f"--append-profile={overlay}",
        "--add-dirs=" + ":".join(spec["writable"]),
        *(["--add-dirs-ro=" + ":".join(readable)] if readable else []),
        "--env-pass=" + ",".join(passed),
        "--",
        program,
        *args,
    ]
    try:
        return subprocess.call(command, env=env)
    except KeyboardInterrupt:
        return 130


if __name__ == "__main__":
    sys.exit(main())
