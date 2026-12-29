#!/usr/bin/env python3
"""Build "Synthetic Mind.app", which runs without Godot or this project.

    python3 tools/build_app.py

Packs the project and puts it into a copy of the installed Godot app, because
an app started with a pack in its Resources folder runs that pack. This avoids
downloading Godot's export templates (about 1 GB), at the cost of a larger app.

The app is signed for local use only. Other Macs will warn about it, as Apple
only trusts apps signed and notarized with a paid developer account.

Set GODOT_BIN if Godot is not in /Applications.
"""

import os
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PROJECT = ROOT / "godot"
APP = ROOT / "build" / "Synthetic Mind.app"
NAME = "Synthetic Mind"
IDENTIFIER = "local.syntheticmind.app"


def run(*command):
    result = subprocess.run([str(c) for c in command], text=True,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    if result.returncode != 0 or "SCRIPT ERROR" in result.stdout:
        sys.exit(f"FAILED: {' '.join(map(str, command))}\n{result.stdout}")
    return result.stdout


def make_icon(folder):
    """Turn icon.svg into an .icns file with every size macOS asks for."""
    iconset = folder / "icon.iconset"
    iconset.mkdir()
    run("sips", "-s", "format", "png", PROJECT / "icon.svg", "--out", folder / "icon.png")
    for size in (16, 32, 128, 256, 512):
        for scale, suffix in ((1, ""), (2, "@2x")):
            pixels = size * scale
            run("sips", "-z", pixels, pixels, folder / "icon.png",
                "--out", iconset / f"icon_{size}x{size}{suffix}.png")
    run("iconutil", "-c", "icns", iconset, "-o", folder / "icon.icns")
    return folder / "icon.icns"


def main():
    if sys.platform != "darwin":
        sys.exit("This script builds a Mac app and needs a Mac.")
    godot = Path(os.environ.get("GODOT_BIN", "/Applications/Godot.app/Contents/MacOS/Godot")).resolve()
    source = godot.parents[2]
    if not godot.exists() or source.suffix != ".app":
        sys.exit("Godot.app not found; set GODOT_BIN to Godot.app/Contents/MacOS/Godot")
    version = re.search(r'config/version="(.+)"', (PROJECT / "project.godot").read_text()).group(1)

    with tempfile.TemporaryDirectory() as temporary:
        work = Path(temporary)
        print("Packing the project...", flush=True)
        run(godot, "--headless", "--path", PROJECT, "--import")
        pack = work / "app.pck"
        output = run(godot, "--headless", "--path", PROJECT, "--export-pack", "macOS", pack)
        if not pack.exists():
            sys.exit(f"FAILED: no pack was written\n{output}")

        print("Assembling the app...", flush=True)
        app = work / APP.name
        shutil.copytree(source, app, symlinks=True)
        contents = app / "Contents"
        (contents / "MacOS" / godot.name).rename(contents / "MacOS" / NAME)
        shutil.copy(pack, contents / "Resources" / f"{NAME}.pck")
        shutil.rmtree(contents / "_CodeSignature")
        (contents / "CodeResources").unlink(missing_ok=True)
        for unused in contents.glob("Resources/*.icns"):
            unused.unlink()
        shutil.copy(make_icon(work), contents / "Resources" / "icon.icns")
        # Keep Godot's own settings, except those that describe the editor.
        info = plistlib.loads((contents / "Info.plist").read_bytes())
        for key in ("CFBundleDocumentTypes", "UTExportedTypeDeclarations", "UTImportedTypeDeclarations",
                    "CFBundleIconName", "CFBundleSignature", "NSCameraUsageDescription",
                    "NSCameraUseContinuityCameraDeviceType", "NSMicrophoneUsageDescription"):
            info.pop(key, None)
        info.update({
            "CFBundleName": NAME, "CFBundleDisplayName": NAME, "CFBundleExecutable": NAME,
            "CFBundleIdentifier": IDENTIFIER, "CFBundleIconFile": "icon.icns",
            "CFBundleShortVersionString": version, "CFBundleVersion": version,
            "LSApplicationCategoryType": "public.app-category.education",
            "NSHumanReadableCopyright": "Runs on Godot Engine, © Juan Linietsky, Ariel Manzur & contributors (MIT license)",
        })
        (contents / "Info.plist").write_bytes(plistlib.dumps(info))
        run("codesign", "--force", "--deep", "--sign", "-", app)
        run("codesign", "--verify", "--deep", "--strict", app)

        APP.parent.mkdir(exist_ok=True)
        if APP.exists():
            shutil.rmtree(APP)
        shutil.move(app, APP)
    size = sum(f.stat().st_size for f in APP.rglob("*") if f.is_file()) / 1e6
    print(f"BUILT {APP} ({size:.0f} MB)")


if __name__ == "__main__":
    main()
