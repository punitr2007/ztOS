# SPDX-License-Identifier: GPL-2.0-or-later
"""put-tree.py TREE IMAGE: debugfs commands that write TREE into an ext4 IMAGE,
owned by root (what is under home/alarm: by uid 1000), without mounting it."""
import os
import subprocess
import sys

tree, image = sys.argv[1:]
PRIVATE = ("var/lib/rmtfs", "etc/NetworkManager")


def exists(path):
    out = subprocess.run(["debugfs", "-R", f'stat "{path}"', image], capture_output=True, text=True).stdout
    return "Inode:" in out


def owned(path, mode, uid):
    print(f'sif "{path}" mode 0{mode:o}\nsif "{path}" uid {uid}\nsif "{path}" gid {uid}')


for at, dirs, files in os.walk(tree):
    dirs.sort()
    rel = os.path.relpath(at, tree)
    rel = "" if rel == "." else rel
    uid = 1000 if rel.startswith("home/alarm") else 0
    private = rel.startswith(PRIVATE)
    there = exists("/" + rel)
    if not there:
        print(f'mkdir "/{rel}"')
        owned("/" + rel, 0o40700 if rel == "var/lib/rmtfs" else 0o40755, uid)
    # os.walk lists links to directories as directories
    for name in sorted(files) + [d for d in dirs if os.path.islink(os.path.join(at, d))]:
        src, dst = os.path.join(at, name), f"/{rel}/{name}" if rel else f"/{name}"
        if there:
            print(f'rm "{dst}"')
        if os.path.islink(src):
            print(f'symlink "{dst}" "{os.readlink(src)}"')
            continue
        print(f'write "{src}" "{dst}"')
        x = os.access(src, os.X_OK)
        owned(dst, 0o100000 | (0o600 if private else 0o755 if x else 0o644), uid)
