#!/usr/bin/env python3
"""Writes website/themes/index.json, which xpenc.in/themes lists themes from
(GitHub #258).

    python3 tool/themes/build.py

A theme is one file, website/themes/packs/xpenc-theme-<id>.json; its format is
described on ThemePack in lib/core/theme/theme_pack.dart. To release one, add
its file, run this, then `flutter test test/theme_packs_test.dart`, which reads
every theme with the app's own code and refuses unreadable colours. Never
change a published theme's id: installing a file with the same id is how it
is updated.
"""

import json
from pathlib import Path

SITE = Path(__file__).resolve().parents[2] / "website" / "themes"

# The oldest XPENC that imports themes.
MIN_APP_VERSION = "1.6.8"


def main():
    themes = []
    for path in SITE.glob("packs/xpenc-theme-*.json"):
        raw = path.read_bytes()
        theme = json.loads(raw)
        if path.name != f"xpenc-theme-{theme['id']}.json":
            raise SystemExit(f"{path.name}: its id is {theme['id']}")
        themes.append({
            "id": theme["id"],
            "name": theme["name"],
            "description": theme["description"],
            "file": f"packs/{path.name}",
            "bytes": len(raw),
            "updated": theme["updated"],
        })
    # Newest first.
    themes.sort(key=lambda t: t["id"])
    themes.sort(key=lambda t: t["updated"], reverse=True)
    index = {
        "format": "xpenc-theme-index",
        "version": 1,
        "minAppVersion": MIN_APP_VERSION,
        "themes": themes,
    }
    (SITE / "index.json").write_text(
        json.dumps(index, ensure_ascii=False, indent=1) + "\n", encoding="utf-8"
    )
    print(f"{len(themes)} themes")


if __name__ == "__main__":
    main()
