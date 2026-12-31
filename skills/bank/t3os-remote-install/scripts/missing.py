"""Says what a backup holds that the PC does not have, by folder: tar -tv | missing.py <list of the paths of the PC>."""

import collections
import re
import sys

# Data of people and services. What packages bring, and logs, are not worth a look.
ROOTS = ("/home/", "/root/", "/etc/", "/srv/", "/opt/", "/usr/local/", "/var/lib/", "/var/spool/", "/var/www/")
PACKAGES = ("/etc/alternatives/", "/etc/apparmor.d/", "/etc/rc", "/etc/ssl/certs/", "/var/lib/apt/", "/var/lib/dpkg/")

ESCAPES = {b"n": b"\n", b"t": b"\t", b"b": b"\b", b"r": b"\r", b"f": b"\f", b"a": b"\a", b"v": b"\v"}


def plain(name):
    """tar writes special characters in its list as \\303\\240 or \\n; this gives the real name."""
    raw = re.sub(
        rb"\\([0-7]{3}|.)",
        lambda m: bytes([int(m[1], 8)]) if len(m[1]) == 3 else ESCAPES.get(m[1], m[1]),
        name.encode(errors="surrogateescape"),
    )
    return raw.decode(errors="surrogateescape")


sys.stdin.reconfigure(errors="surrogateescape")
sys.stdout.reconfigure(errors="surrogateescape")
with open(sys.argv[1], errors="surrogateescape") as paths:
    here = {line.rstrip("\n") for line in paths}
found = collections.defaultdict(lambda: [0, 0, ""])
for line in sys.stdin:
    # mode owner/group size date time ./path[ -> target][ link to other]
    fields = line.rstrip("\n").split(None, 5)
    if len(fields) < 6 or fields[0][0] not in "-lh":
        continue
    path = fields[5]
    if fields[0][0] != "-":
        path = path.split(" -> ")[0].split(" link to ")[0]
    path = "/" + plain(path).removeprefix("./")
    if path in here or not path.startswith(ROOTS) or path.startswith(PACKAGES):
        continue
    folder = "/".join(path.split("/")[: 5 if path.startswith("/home/") else 4])
    entry = found[folder]
    entry[0] += 1
    entry[1] += int(fields[2]) if fields[2].isdigit() else 0
    entry[2] = entry[2] or path
for folder, (count, size, example) in sorted(found.items()):
    print(f"{count:7} {size / 1e6:9.2f} MB  {folder}" + ("" if example == folder else f"   e.g. {example}"))
