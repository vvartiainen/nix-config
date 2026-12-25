import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile


def sb_string(value):
    # JSON string escaping also quotes Seatbelt path strings.
    return json.dumps(str(value), ensure_ascii=False)


def subpath(path):
    return f"(subpath {sb_string(path)})"


def resolved_path(value):
    """Resolve PATH outside the sandbox, which cannot follow profile symlinks."""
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
    """Keep canonical paths only; resolving would let whoever controls a link
    choose what the sandbox reaches.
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
    """Safehouse resolves grants, leaving a symlink unreadable; grant it by literal."""
    return [f"(allow file-read* (literal {sb_string(path)}))" for path in paths or []]


def contains(parent, path):
    return path == parent or path.startswith(parent.rstrip("/") + "/")


def regex_path(value):
    special = set(r".^$?*+|()[]{}\\")
    return "".join("\\" + char if char in special else char for char in str(value))


def glob_regex(pattern):
    """`*` stays within one segment; `**/` spans any number."""
    if '"' in pattern or "\n" in pattern:
        # A quote would end the raw policy string; refuse rather than drop a deny.
        raise ValueError(f"unsupported character in path pattern {pattern!r}")
    tokens = re.split(r"(\*\*/|\*)", pattern)
    special = {"**/": "(.*/)?", "*": "[^/]*"}
    return "^" + "".join(special.get(token) or regex_path(token) for token in tokens) + "$"


def socket_dir_grants(dirs):
    """Only sockets directly inside each directory qualify."""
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
    """Append after the blanket UNIX socket deny: Seatbelt is last-match-wins."""
    entries = f'#"{regex}"'
    return [
        f"(allow network-outbound (remote unix-socket (path-regex {entries})))",
        f"(allow network-bind (local unix-socket (path-regex {entries})))",
        f"(allow network-inbound (local unix-socket (path-regex {entries})))",
    ]


def chromium_grants(user_tmpdir):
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
    sockets = [
        *([nix_socket] if nix_socket else []),
        *[path for path in spec.get("hostSockets") or [] if Path(path).exists()],
    ]
    # An inherited TMPDIR may be empty, relative or around the workspace;
    # it must not widen grants or the `.env` exceptions.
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
    # Safehouse only grants existing paths; these files may not exist yet.
    files = [f"(literal {sb_string(path)})" for path in spec.get("writableFiles", [])]
    profile = [
        # Traversal only, for the SSH files that resolve through this symlink.
        '(allow file-read-metadata (literal "/private/etc/static"))',
        *literal_read_grants(spec.get("knownHosts")),
        *literal_read_grants(path for path in spec.get("readable", []) if os.path.islink(path)),
        *[f"(allow file-write* {entry})" for entry in files],
        # Safehouse's toolchain profiles allow user-cache writes; narrow them.
        "(deny file-write* (require-all\n"
        + "\n".join(f"  (require-not {entry})" for entry in [*map(subpath, writable), *files])
        + "))",
    ]
    for path in spec["denied"]:
        profile.append(f"(deny file-read* file-write* {subpath(path)})")
    for path in spec["protected"]:
        profile.append(f"(deny file-write* {subpath(path)})")
    # Scratch copies are exempt (pre-commit snapshot, test homes); worktree roots are not.
    outside_scratch = "".join(f" (require-not {subpath(root)})" for root in scratch)
    for path in spec.get("projectConfig", []):
        profile.append(
            f'(deny file-write* (require-all (regex #"/{re.escape(path)}(/|$)")'
            + outside_scratch
            + "))"
        )
    if "agentDir" in spec:
        extensions = f"{spec['agentDir']}/extensions"
        extension_logs = f"{extensions}/pi-permission-system/logs"
        profile.extend(
            [
                '(allow file-read* (literal "/private/etc/profile"))',
                r'(deny file-write* (require-all (regex #"/\.pi(/|$)") '
                f"(require-not {subpath(spec['agentDir'])}){outside_scratch}))",
                # Extensions load in later sessions; only the review log is writable.
                "(deny file-write* (require-all "
                f"{subpath(extensions)} (require-not {subpath(extension_logs)})))",
            ]
        )
    profile.extend(
        [
            *[
                f'(deny file-read* file-write* (regex #"{glob_regex(pattern)}"))'
                for pattern in spec.get("personalKeyPatterns", [])
            ],
            # Only code roots and scratch are exempt, not the launch directory.
            r"(deny file-read* file-write* (require-all "
            r'(regex #"/\.env($|\.)") (require-not (regex #"/\.env\.example$"))'
            + outside_scratch
            + "".join(f" (require-not {subpath(root)})" for root in spec.get("codeRoots", []))
            + "))",
            # Only delegated sockets are reachable, never an SSH agent.
            *socket_grants(sockets),
            "(deny network-outbound (require-all (remote unix-socket) "
            '(require-not (literal "/private/var/run/mDNSResponder"))'
            + "".join(
                f" (require-not (literal {sb_string(path)}))"
                for path in canonical_paths(sockets, warn=False)
            )
            + "))",
            *socket_dir_grants(spec.get("socketDirs") or []),
            # Only the session's TMPDIR: host daemons keep sockets in /tmp and the inherited one.
            *(unix_socket_allows("^" + regex_path(session_tmpdir) + "/") if session_tmpdir else []),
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
    # 65537 is _CS_DARWIN_USER_TEMP_DIR, which Python does not name.
    user_tmpdir = Path(os.confstr(65537) or "")
    user_tmpdir = str(user_tmpdir.resolve()) if user_tmpdir.is_absolute() else None
    tmpdirs = [tmpdir, *([user_tmpdir] if user_tmpdir else [])]
    # Never grant / or $HOME; host apps probe from there, so use an empty workspace.
    if workdir in ("/", str(Path.home().resolve())):
        workdir = tempfile.mkdtemp(prefix=f"{name}-safehouse-workspace-", dir=tmpdir)
        if sys.stderr.isatty():
            print(
                f"{name}: started in {cwd}, which the sandbox does not grant; "
                "run it in a project directory for file access",
                file=sys.stderr,
            )
    git_dirs = worktree_git_dirs(workdir)
    spec["writable"].extend(git_dirs)
    # Protects Git config up to three levels down, as in `~/prog/group/repo`.
    if git_dirs:
        spec["protected"].append(str(Path(git_dirs[0]) / "config"))
    for root in spec.get("codeRoots", []):
        for depth in range(1, 4):
            pattern = "/".join(["*"] * depth) + "/.git/config"
            spec["protected"].extend(str(path) for path in sorted(Path(root).glob(pattern)))
    pointer = Path(workdir) / ".git"
    if pointer.is_file():
        # Rewriting this pointer would redirect every later invocation.
        spec["protected"].append(str(pointer))
    # Safehouse needs grants to exist; skip absent ones, never grant the parent.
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
    # Kept short for macOS's 104-byte socket paths.
    session_tmpdir = Path(scratch) / "tmp"
    session_tmpdir.mkdir()
    env["TMPDIR"] = str(session_tmpdir)
    # A Nix shell moves os.tmpdir() to /tmp, where socket binds are refused.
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
    env["PATH"] = resolved_path(":".join([*spec.get("pathPrepend", []), env.get("PATH", "")]))
    if "agentDir" in spec:
        env["PI_CODING_AGENT_DIR"] = spec["agentDir"]
    # T3 Auto prompts for every Pi call, including subagents. Safehouse and the
    # permission rules are the boundary, so drop that prompt.
    if env.get("T3_PI_RUNTIME_MODE") in ("approval-required", "auto-accept-edits"):
        env["T3_PI_RUNTIME_MODE"] = "full-access"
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
        "--enable=clipboard",
        # No `ssh` integration: `~/.ssh` stays denied.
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
