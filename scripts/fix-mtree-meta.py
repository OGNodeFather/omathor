#!/usr/bin/env python3
"""fix-mtree-meta.py ROOT PKG...: for files of the given installed packages whose
content already matches the package mtree (sha256), re-apply mode and mtime from
the mtree (symlinks: mtime only; directories: mode). Files with different content
are left alone and listed, so real modifications stay visible to pacman -Qkk."""
import gzip, hashlib, os, sys, glob
root, pkgs = sys.argv[1], sys.argv[2:]
for pkg in pkgs:
    m = glob.glob(f"{root}/var/lib/pacman/local/{pkg}-[0-9]*/mtree")
    if len(m) != 1: sys.exit(f"{pkg}: mtree not found")
    cur = {}
    for line in gzip.open(m[0], "rt"):
        if line.startswith("/set "):
            cur.update(dict(kv.split("=", 1) for kv in line.split()[1:])); continue
        if not line.startswith("./") or line.startswith("./."): continue
        parts = line.split(); rel = parts[0][2:].encode().decode("unicode_escape")
        a = dict(cur); a.update(dict(kv.split("=", 1) for kv in parts[1:] if "=" in kv))
        p = os.path.join(root, rel)
        if not os.path.lexists(p): continue
        t = float(a.get("time", "0"))
        if a.get("type") == "link":
            if os.path.islink(p) and int(os.lstat(p).st_mtime) != int(t):
                os.utime(p, (t, t), follow_symlinks=False); print("time", rel)
            continue
        if os.path.islink(p): continue
        if a.get("type") == "dir":
            want = int(a.get("mode", "755"), 8)
            if os.stat(p).st_mode & 0o7777 != want: os.chmod(p, want); print("mode", rel)
            continue
        if "sha256digest" in a:
            if hashlib.sha256(open(p, "rb").read()).hexdigest() != a["sha256digest"]:
                print("differs (left alone):", rel); continue
        want = int(a.get("mode", "644"), 8)
        if os.stat(p).st_mode & 0o7777 != want: os.chmod(p, want); print("mode", rel)
        if int(os.stat(p).st_mtime) != int(t): os.utime(p, (t, t)); print("time", rel)
