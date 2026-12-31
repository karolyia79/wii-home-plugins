#!/usr/bin/env python3
"""
Automatikusan frissiti a registry.json fajlt a plugins/*.lua fajlok fejlecebol
(-- @name:, -- @version:, -- @desc:).
Hasznalat: python3 tools/update_registry.py
"""
import json
import os
import re
from pathlib import Path

REPO_OWNER = os.environ.get("REPO_OWNER", "karolyia79")
REPO_NAME = os.environ.get("REPO_NAME", "wii-home-plugins")
BRANCH = os.environ.get("BRANCH", "main")

ROOT = Path(__file__).resolve().parent.parent
PLUGINS_DIR = ROOT / "plugins"
REGISTRY_PATH = ROOT / "registry.json"


def parse_header(lua_path: Path) -> dict:
    meta = {
        "id": lua_path.stem,
        "name": lua_path.name,
        "version": "1.0.0",
        "desc": "",
        "url": f"https://raw.githubusercontent.com/{REPO_OWNER}/{REPO_NAME}/{BRANCH}/plugins/{lua_path.name}",
    }
    with lua_path.open("r", encoding="utf-8") as f:
        for idx, line in enumerate(f):
            if idx >= 15:
                break
            line = line.strip()
            m = re.match(r"^--\s*@(\w+)\s*:\s*(.+)$", line)
            if not m:
                continue
            key, val = m.group(1), m.group(2).strip()
            if key in ("name", "version", "desc"):
                meta[key] = val
    return meta


def main():
    entries = []
    if PLUGINS_DIR.is_dir():
        for p in sorted(PLUGINS_DIR.glob("*.lua")):
            entries.append(parse_header(p))

    data = {"plugins": entries}
    REGISTRY_PATH.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"Frissitve: {REGISTRY_PATH} ({len(entries)} plugin)")
    for e in entries:
        print(f"  - {e['id']} v{e['version']}: {e['name']}")


if __name__ == "__main__":
    main()
