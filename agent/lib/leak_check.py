#!/usr/bin/env python3
"""The leak check of the sandbox key: looks for the key's value, never for its shape (it is 24 letters and digits with no prefix,
a pattern would match ordinary identifiers). The value is read from OCTO_API_KEY, else from the file OCTO_API_KEY_FILE
(default ~/.config/octo/sandbox-key, outside every repository); it is never printed, and neither is any text around a hit.

Usage:
  leak_check.py --tree                every tracked file of this repository, and inside every work.tar.gz
  leak_check.py --history             every commit of this repository (text added or removed, messages, authors) and every archive blob
  leak_check.py --staged              the files of the next commit (agent/hooks/pre-commit)
  leak_check.py PATH...               files, folders (walked) and .tar.gz archives (members)
  leak_check.py --stdin-files         file paths, one per line, on standard input (CI: the changed files of a pull request, as fetched)

Prints where the value was found (path, archive member, commit) and how many places; exit 1 on any hit, 2 when there is no value
to look for (a check without the value must not pass silently).
"""
import io, os, subprocess, sys, tarfile

root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

def key():
    value = os.environ.get("OCTO_API_KEY", "").strip()
    if not value:
        path = os.path.expanduser(os.environ.get("OCTO_API_KEY_FILE", "~/.config/octo/sandbox-key"))
        if os.path.isfile(path):
            value = open(path).read().strip()
    return value

hits = []

def look(data: bytes, where: str, needle: bytes):
    if needle in data:
        hits.append(where)

def look_archive(data: bytes, where: str, needle: bytes):
    try:
        with tarfile.open(fileobj=io.BytesIO(data)) as t:
            for m in t:
                if m.isfile():
                    look(t.extractfile(m).read(), f"{where}: {m.name}", needle)
    except tarfile.TarError:
        hits.append(f"{where}: not readable as an archive (it is refused, not skipped)")

def look_path(path: str, needle: bytes):
    if os.path.isdir(path):
        for d, dirs, files in os.walk(path):
            dirs[:] = [x for x in dirs if x not in (".git", "node_modules")]
            for f in files:
                look_path(os.path.join(d, f), needle)
        return
    if not os.path.isfile(path):
        return
    data = open(path, "rb").read()
    look(data, path, needle)
    if path.endswith((".tar.gz", ".tgz")):
        look_archive(data, path, needle)

def git(*a, binary=False):
    out = subprocess.run(["git", "-C", root, *a], capture_output=True, check=True).stdout
    return out if binary else out.decode("utf-8", "replace")

def main(argv):
    value = key()
    if len(value) < 8:
        print("leak-check: no key to look for (set OCTO_API_KEY or OCTO_API_KEY_FILE)")
        return 2
    needle = value.encode()
    if "--tree" in argv:
        for p in git("ls-files").split("\n"):
            if p:
                look_path(os.path.join(root, p), needle)
    elif "--staged" in argv:
        for p in git("diff", "--cached", "--name-only", "--diff-filter=ACMR").split("\n"):
            if p:
                data = git("show", f":{p}", binary=True)
                look(data, p, needle)
                if p.endswith(".tar.gz"):
                    look_archive(data, p, needle)
    elif "--history" in argv:
        for line in git("log", "--all", "--format=%H%x00%an <%ae>%x00%cn <%ce>%x00%B%x01").split("\x01"):
            parts = line.strip("\n").split("\x00")
            if len(parts) == 4 and value in " ".join(parts[1:]):
                hits.append(f"commit {parts[0][:10]} (message or author)")
        for c in git("log", "--all", "-S" + value, "--format=%h").split():
            hits.append(f"commit {c} (text added or removed)")
        for l in git("rev-list", "--objects", "--all").split("\n"):
            if l.endswith(".tar.gz"):
                sha, path = l.split(" ", 1)
                look_archive(git("cat-file", "blob", sha, binary=True), f"{path} ({sha[:10]})", needle)
    elif "--stdin-files" in argv:
        for p in sys.stdin.read().split("\n"):
            if p.strip():
                look_path(p.strip(), needle)
    else:
        paths = [a for a in argv if not a.startswith("--")]
        if not paths:
            print(__doc__)
            return 2
        for p in paths:
            look_path(p, needle)
    for h in hits:
        print("leak-check: the key is in " + h)
    print(f"leak-check: {len(hits)} place(s)")
    return 1 if hits else 0

if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
