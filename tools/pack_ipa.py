#!/usr/bin/env python3
"""Pack a built .app bundle into a .ipa, or verify an existing one.

An .ipa is a zip archive with exactly one Payload/<Name>.app directory. Xcode,
AltStore, Sideloadly and TrollStore all expect that layout, so the packer does
nothing else: no extra directory entries, no absolute paths, POSIX modes kept.

    pack_ipa.py pack   build/.../JailbreakLab.app  JailbreakLab.ipa
    pack_ipa.py verify JailbreakLab.ipa
"""

from __future__ import annotations

import argparse
import os
import plistlib
import sys
import zipfile
from pathlib import Path


def die(message: str) -> "None":
    print(f"error: {message}", file=sys.stderr)
    raise SystemExit(1)


def read_meta(app: Path) -> dict:
    info = app / "Info.plist"
    if not info.is_file():
        die(f"{app} has no Info.plist")
    try:
        with info.open("rb") as handle:
            return plistlib.load(handle)
    except Exception as exc:  # malformed plist never reaches a device
        die(f"{info} is not a valid plist: {exc}")


def check_executable(app: Path, meta: dict) -> Path:
    name = meta.get("CFBundleExecutable")
    if not name:
        die(f"{app.name}/Info.plist has no CFBundleExecutable")
    binary = app / name
    if not binary.is_file():
        die(f"CFBundleExecutable {name!r} is missing inside {app.name}")
    return binary


def pack(app: Path, out: Path) -> Path:
    if not app.is_dir():
        die(f"{app} is not a directory")
    meta = read_meta(app)
    check_executable(app, meta)

    entries = []
    for root, dirs, files in os.walk(app):
        dirs.sort()
        for name in sorted(files):
            full = Path(root) / name
            # An .ipa always stores the bundle under Payload/, whatever the
            # directory the .app was built into is called.
            rel = Path("Payload") / app.name / full.relative_to(app)
            entries.append((full, rel))
    if not entries:
        die(f"{app} is empty")

    out.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
        for full, rel in entries:
            mode = 0o755 if os.access(full, os.X_OK) else 0o644
            item = zipfile.ZipInfo(str(rel).replace(os.sep, "/"))
            item.external_attr = (0o100000 | mode) << 16
            item.compress_type = zipfile.ZIP_DEFLATED
            with full.open("rb") as source, archive.open(item, "w") as target:
                target.write(source.read())

    print(f"packed {len(entries)} files -> {out} ({out.stat().st_size} bytes)")
    return out


def verify(ipa: Path) -> Path:
    if not ipa.is_file():
        die(f"{ipa} does not exist")
    with zipfile.ZipFile(ipa) as archive:
        names = archive.namelist()
        broken = archive.testzip()
    if broken:
        die(f"corrupt entry in archive: {broken}")

    bad = [name for name in names if not name.startswith("Payload/")]
    if bad:
        die(f"entries outside Payload/: {bad[:3]}")
    apps = {name.split("/")[1] for name in names if name.count("/") >= 2}
    if len(apps) != 1:
        die(f"expected exactly one .app in Payload/, found {sorted(apps)}")
    app_name = apps.pop()
    if not app_name.endswith(".app"):
        die(f"{app_name} is not an .app bundle")

    infos = [name for name in names if name == f"Payload/{app_name}/Info.plist"]
    if not infos:
        die("Payload/<App>.app/Info.plist missing")
    with zipfile.ZipFile(ipa) as archive:
        meta = plistlib.loads(archive.read(infos[0]))

    exe = meta.get("CFBundleExecutable")
    if f"Payload/{app_name}/{exe}" not in names:
        die(f"CFBundleExecutable {exe!r} not present in archive")

    print(f"verified {ipa.name}: Payload/{app_name} ({len(names)} entries), "
          f"bundle {meta.get('CFBundleIdentifier')}, exec {exe}")
    return ipa


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    packer = sub.add_parser("pack")
    packer.add_argument("app", type=Path)
    packer.add_argument("out", type=Path)
    checker = sub.add_parser("verify")
    checker.add_argument("ipa", type=Path)

    args = parser.parse_args(argv)
    if args.command == "pack":
        pack(args.app, args.out)
    else:
        verify(args.ipa)
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
