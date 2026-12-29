#!/usr/bin/env python3
"""Copy shared/ into the Godot project, which cannot read outside res://.

    python3 tools/sync_shared.py           update the copy
    python3 tools/sync_shared.py --check   fail if the copy is out of date
"""

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "shared"
TARGET = ROOT / "godot" / "data" / "shared"


def json_files(folder):
    return {p.relative_to(folder): p.read_bytes() for p in folder.rglob("*.json")}


def main():
    source, target = json_files(SOURCE), json_files(TARGET)
    stale = sorted(p for p in source.keys() | target.keys() if source.get(p) != target.get(p))
    if "--check" in sys.argv[1:]:
        for path in stale:
            print(f"out of date: {path}")
        return 1 if stale else 0
    for path in stale:
        destination = TARGET / path
        if path in source:
            destination.parent.mkdir(parents=True, exist_ok=True)
            destination.write_bytes(source[path])
        else:
            destination.unlink()
        print(f"{'updated' if path in source else 'removed'}: {path}")
    print(f"{len(source)} shared files in sync")
    return 0


if __name__ == "__main__":
    sys.exit(main())
