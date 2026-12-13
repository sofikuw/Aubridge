#!/usr/bin/env python3
"""Fetch Termux's PulseAudio (and dependencies) without installing the Termux app.

Advanced/optional: most people should just install Termux from F-Droid and run
`pkg install pulseaudio`. This exists for setups where the Termux app cannot be
installed or its prefix is not wanted.

The debs are unpacked into the Termux prefix itself, e.g.
    /data/data/com.termux/files/usr/bin/pulseaudio
which is where the module looks by default.

Run it with root, from Android userspace (e.g. inside Termux or `su`), or from a
chroot with /data visible:

    python3 fetch-termux-pulseaudio.py
    python3 fetch-termux-pulseaudio.py --dest /proc/1/root/data/data/com.termux/files/usr

Requires python3, network access and dpkg-deb is NOT needed (pure python).
"""
import argparse
import gzip
import io
import os
import re
import sys
import tarfile
import urllib.request

BASE = "https://packages.termux.dev/apt/termux-main"
PREFIX_IN_DEB = "data/data/com.termux/files/usr"


def fetch(url, timeout=60):
    with urllib.request.urlopen(url, timeout=timeout) as r:
        return r.read()


def load_index(arch):
    raw = fetch(f"{BASE}/dists/stable/main/binary-{arch}/Packages.gz")
    text = gzip.decompress(raw).decode("utf-8", "replace")
    pkgs = {}
    for block in text.split("\n\n"):
        d, key = {}, None
        for line in block.splitlines():
            if line[:1] in (" ", "\t") and key:
                continue
            if ":" in line:
                key, _, val = line.partition(":")
                d[key.strip()] = val.strip()
        if "Package" in d:
            pkgs[d["Package"]] = d
    return pkgs


def deps_of(pkg):
    out = []
    for field in ("Depends", "Pre-Depends"):
        for part in (pkg.get(field) or "").split(","):
            name = re.split(r"[\s(:|<>=]", part.strip())[0]
            if name:
                out.append(name)
    return out


def resolve(idx, roots):
    seen, order, missing, stack = set(), [], [], list(roots)
    while stack:
        name = stack.pop()
        if name in seen:
            continue
        seen.add(name)
        pkg = idx.get(name)
        if not pkg:
            missing.append(name)
            continue
        order.append(name)
        for dep in deps_of(pkg):
            if dep not in seen:
                stack.append(dep)
    order.reverse()
    return order, missing


def deb_data_tar(data):
    """Return the payload of a .deb (an ar archive) as an uncompressed tar blob."""
    if not data.startswith(b"!<arch>\n"):
        raise ValueError("not a deb (missing ar magic)")
    off = 8
    while off + 60 <= len(data):
        hdr = data[off:off + 60]
        name = hdr[:16].decode("ascii", "replace").strip().rstrip("/")
        size = int(hdr[48:58].decode("ascii", "replace").strip() or 0)
        start = off + 60
        if name.startswith("data.tar"):
            return data[start:start + size]
        off = start + size + (size & 1)
    raise ValueError("deb has no data.tar member")


def install_deb(data, dest):
    payload = deb_data_tar(data)
    with tarfile.open(fileobj=io.BytesIO(payload), mode="r:*") as tar:
        for member in tar.getmembers():
            name = member.name.lstrip("./")
            if not name.startswith(PREFIX_IN_DEB + "/"):
                continue
            rel = name[len(PREFIX_IN_DEB) + 1:]
            if not rel:
                continue
            target = os.path.join(dest, rel)
            if member.isdir():
                os.makedirs(target, exist_ok=True)
                continue
            parent = os.path.dirname(target)
            os.makedirs(parent, exist_ok=True)
            if member.issym():
                if os.path.lexists(target):
                    os.unlink(target)
                os.symlink(member.linkname, target)
                continue
            if member.islnk():
                if os.path.lexists(target):
                    os.unlink(target)
                os.link(os.path.join(dest, member.linkname.replace(PREFIX_IN_DEB + "/", "")),
                        target)
                continue
            src = tar.extractfile(member)
            if src is None:
                continue
            with open(target, "wb") as out:
                out.write(src.read())
            os.chmod(target, 0o755 if member.mode & 0o111 else 0o644)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--arch", default="aarch64")
    ap.add_argument("--dest", default="/data/data/com.termux/files/usr")
    ap.add_argument("--keep-debs", default="/data/local/tmp/aubridge-debs")
    ap.add_argument("--manifest", help="write 'package version' lines to this file")
    ap.add_argument("pkgs", nargs="*", default=["pulseaudio"])
    args = ap.parse_args()

    idx = load_index(args.arch)
    order, missing = resolve(idx, args.pkgs)
    if missing:
        print(f"warning: unresolved packages: {missing}", file=sys.stderr)

    os.makedirs(args.dest, exist_ok=True)
    os.makedirs(args.keep_debs, exist_ok=True)
    print(f"installing {len(order)} packages into {args.dest}")

    for name in order:
        pkg = idx[name]
        fn = os.path.join(args.keep_debs, os.path.basename(pkg["Filename"]))
        if not os.path.exists(fn):
            print(f"  get {name} {pkg['Version']}")
            data = fetch(BASE + "/" + pkg["Filename"])
            with open(fn, "wb") as f:
                f.write(data)
        with open(fn, "rb") as f:
            install_deb(f.read(), args.dest)

    if args.manifest:
        with open(args.manifest, "w") as f:
            f.write(f"# Termux packages, {args.arch}, {BASE}\n")
            for name in order:
                f.write(f"{name} {idx[name]['Version']}\n")

    print("done. start with: sh /data/adb/modules/aubridge/bin/bridge.sh start")


if __name__ == "__main__":
    main()
