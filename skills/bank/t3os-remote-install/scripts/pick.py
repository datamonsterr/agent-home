"""Copies the chosen paths of a tar from stdin to stdout, with the folders above them. See restore.sh."""
import re
import sys
import tarfile


def pattern(path):
    parts = path.strip("/").split("/")
    return [re.compile("".join("[^/]*" if c == "*" else re.escape(c) for c in part) + r"\Z") for part in parts]


def matches(want, parts):
    return all(w.match(p) for w, p in zip(want, parts))


take = [pattern(a) for a in sys.argv[1:] if not a.startswith("!")]
leave = [pattern(a[1:]) for a in sys.argv[1:] if a.startswith("!")]
found = [0] * len(take)
folders = []  # Folders on the way to a chosen path. They go out only when something in them does.
written = set()
with tarfile.open(fileobj=sys.stdin.buffer, mode="r|", bufsize=1 << 20) as old, tarfile.open(
    fileobj=sys.stdout.buffer, mode="w|", bufsize=1 << 20, format=tarfile.PAX_FORMAT
) as new:
    for item in old:
        parts = [p for p in item.name.split("/") if p not in ("", ".")]
        if not parts or any(len(parts) >= len(w) and matches(w, parts) for w in leave):
            continue
        folders = [f for f in folders if parts[: len(f[0])] == f[0]]
        hits = [i for i, w in enumerate(take) if len(parts) >= len(w) and matches(w, parts)]
        if not hits:
            if item.isdir() and any(len(parts) < len(w) and matches(w, parts) for w in take):
                folders.append((parts, item))
            continue
        for i in hits:
            found[i] += 1
        for f, info in folders:
            if tuple(f) not in written:
                written.add(tuple(f))
                new.addfile(info)
        new.addfile(item, old.extractfile(item) if item.isreg() else None)
missing = [a for a, n in zip([a for a in sys.argv[1:] if not a.startswith("!")], found) if not n]
for a, n in zip([a for a in sys.argv[1:] if not a.startswith("!")], found):
    print(f"{n:8} {a}", file=sys.stderr)
if missing:
    sys.exit("not in the backup: " + " ".join(missing))
