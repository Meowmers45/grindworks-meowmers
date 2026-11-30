#!/usr/bin/env python3
"""Bundle the Furby Connect mod into mods/ so this project's ModLoader loads it.

ModLoader in this project only reads zips from res://mods/. The source of truth
is mods-unpacked/Meowmers45-FurbyConnectToontown/.
"""
from __future__ import annotations

import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MOD_ID = "Meowmers45-FurbyConnectToontown"
SOURCE = ROOT / "mods-unpacked" / MOD_ID
DESTINATION = ROOT / "mods" / f"{MOD_ID}.zip"


def main() -> int:
    if not SOURCE.is_dir():
        print(f"Mod source not found: {SOURCE}", file=sys.stderr)
        return 1
    DESTINATION.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(DESTINATION, "w", zipfile.ZIP_DEFLATED) as archive:
        for path in sorted(SOURCE.rglob("*")):
            if path.is_dir() or path.name == ".DS_Store" or path.suffix == ".import":
                continue
            archive.write(path, Path("mods-unpacked") / MOD_ID / path.relative_to(SOURCE))
    print(f"Built {DESTINATION.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
