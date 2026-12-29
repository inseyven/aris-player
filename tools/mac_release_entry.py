# Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
"""Adds the macOS update (Aris-Player-<version>-mac.zip, from installer/macos/package.sh)
to a latest.json, before it is signed (sign_release.py manifest):

  mac_release_entry.py <latest.json> <Aris-Player-x.y.z-mac.zip> [<Aris-Player-x.y.z-mac.dmg>]

The app on macOS downloads that zip, checks its SHA-256 against the signed
manifest, then the app inside against Seyven's code-signing certificate. The dmg, for
those who install it by hand, is there for check_release.py."""
import hashlib
import json
import os
import sys

manifest, zip_path = sys.argv[1], sys.argv[2]
with open(manifest, encoding="utf-8") as f:
    m = json.load(f)
def entry(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    name = os.path.basename(path)
    if m.get("version") and m["version"] not in name:
        sys.exit(f"{name} is not version {m['version']}")
    return {"file": name, "size": os.path.getsize(path), "sha256": h.hexdigest()}


m["mac"] = entry(zip_path)
if len(sys.argv) > 3:
    m["dmg"] = entry(sys.argv[3])
with open(manifest, "w", encoding="utf-8") as f:
    f.write(json.dumps(m, indent=1, ensure_ascii=False) + "\n")
for part in ("mac", "dmg"):
    if part in m:
        print(part + ":", m[part]["file"], m[part]["size"], m[part]["sha256"])
