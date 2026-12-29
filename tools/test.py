#!/usr/bin/env python3
"""Run every test in Python, Blender and Godot, then compare the results.

    python3 tools/test.py

Set BLENDER_BIN or GODOT_BIN if the apps are not in the usual places.
"""

import os
import re
import shutil
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PYTHON_TESTS = str(ROOT / "blender" / "tests" / "run_tests.py")


def find(variable, names, mac_path):
    if variable in os.environ:
        return os.environ[variable]
    for name in names:
        if shutil.which(name):
            return shutil.which(name)
    return mac_path if Path(mac_path).exists() else None


def run(command):
    """Run one suite. Return (output, passed)."""
    if command[0] is None:
        return "program not found; set BLENDER_BIN or GODOT_BIN", False
    try:
        result = subprocess.run(command, cwd=ROOT, text=True, timeout=300,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    except (OSError, subprocess.TimeoutExpired) as exc:
        return str(exc), False
    # Exit codes alone are not enough: Blender and Godot can both exit with 0
    # after a script error, so also require the runner's final line.
    passed = (result.returncode == 0 and "TESTS_PASSED" in result.stdout.splitlines()
              and "SCRIPT ERROR" not in result.stdout)
    return f"{result.stdout.strip()}\n(exit code {result.returncode})", passed


def main():
    print("=== Shared files ===", flush=True)
    synced = subprocess.run([sys.executable, str(ROOT / "tools" / "sync_shared.py"), "--check"]).returncode == 0
    print("in sync" if synced else "FAILED: run python3 tools/sync_shared.py")

    blender = find("BLENDER_BIN", ["blender"], "/Applications/Blender.app/Contents/MacOS/Blender")
    godot = find("GODOT_BIN", ["godot", "godot4"], "/Applications/Godot.app/Contents/MacOS/Godot")
    if godot and not (ROOT / "godot" / ".godot" / "imported").exists():
        print("Importing the Godot project (first run only)...", flush=True)
        subprocess.run([godot, "--headless", "--path", str(ROOT / "godot"), "--import"],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=300)
    commands = {
        "Python": [sys.executable, PYTHON_TESTS],
        "Blender": [blender, "--background", "--factory-startup",
                    "--python-exit-code", "1", "--python", PYTHON_TESTS],
        "Godot": [godot, "--headless", "--path", str(ROOT / "godot"),
                  "--script", "res://tests/run_tests.gd"],
        # Uses the whole app through simulated mouse and keyboard events.
        "Interface": [godot, "--headless", "--path", str(ROOT / "godot"),
                      "--script", "res://tests/ui_walkthrough.gd"],
    }
    # The suites only read project files, so they can run at the same time.
    with ThreadPoolExecutor() as pool:
        results = dict(zip(commands, pool.map(run, commands.values())))
    walkthrough = results.pop("Interface")
    print(f"\n=== Interface ===\n{walkthrough[0]}")
    if not walkthrough[1]:
        print("FAILED: Interface")
    outputs = {}
    for name, (output, passed) in results.items():
        print(f"\n=== {name} ===\n{output}")
        if not passed:
            print(f"FAILED: {name}")
        outputs[name] = output if passed else None

    print("\n=== Agreement ===")
    agree = all(outputs.values())
    for marker in ("SPEC_FINGERPRINT", "CASES_CHECKED"):
        found = {name: re.findall(rf"{marker} (\w+)", out or "") for name, out in outputs.items()}
        same = all(found.values()) and len({tuple(v) for v in found.values()}) == 1
        agree = agree and same
        print(f"{marker}: {'same everywhere' if same else found}")

    passed = synced and agree and walkthrough[1]
    print("\nALL PASSED" if passed else "\nFAILED")
    return 0 if passed else 1


if __name__ == "__main__":
    sys.exit(main())
