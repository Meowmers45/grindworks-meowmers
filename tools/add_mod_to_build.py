#!/usr/bin/env python3
"""Add the packaged Furby Connect mod to a Godot export archive.

ModLoader looks for mods outside the packed game:
  * Windows/Linux: <game dir>/mods
  * macOS:         <Game>.app/Contents/Resources/mods
"""
from __future__ import annotations

import sys
import zipfile
from pathlib import Path


def main() -> int:
    if len(sys.argv) != 4:
        print("usage: add_mod_to_build.py <game.zip> <mod.zip> <linux|windows|macos>", file=sys.stderr)
        return 2
    game = Path(sys.argv[1])
    mod = Path(sys.argv[2])
    platform = sys.argv[3].lower()
    if platform not in {"linux", "windows", "macos"}:
        print(f"unknown platform: {platform}", file=sys.stderr)
        return 2
    if not game.is_file():
        print(f"game archive not found: {game}", file=sys.stderr)
        return 1
    if not mod.is_file():
        print(f"mod archive not found: {mod}", file=sys.stderr)
        return 1

    with zipfile.ZipFile(game, "a", zipfile.ZIP_DEFLATED) as archive:
        names = set(archive.namelist())
        if platform == "macos":
            app_prefix = ""
            for name in names:
                if name.endswith(".app/Contents/Info.plist"):
                    app_prefix = name[: -len("Contents/Info.plist")]
                    break
            if not app_prefix:
                print("no .app bundle found in the macOS archive", file=sys.stderr)
                return 1
            target = f"{app_prefix}Contents/Resources/mods/{mod.name}"
        else:
            target = f"mods/{mod.name}"
        if target in names:
            print(f"already present: {target}")
            return 0
        archive.write(mod, target)
        print(f"added {target}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
