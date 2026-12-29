# Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
"""Checks the files of a release before they are published
(.github/workflows/publish.yml runs it; needs only Python and OpenSSL 3):

  check_release.py <folder>

The folder holds latest.json, latest.sig, notes.md and the four files that
latest.json names. latest.json has to be signed by Seyven (with the public key
the app itself carries, src/releasesig.cpp), and each file has to be, byte by
byte, the one it says. Prints the version; stops at the first thing wrong."""
import base64
import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
folder = sys.argv[1]


def stop(why):
    sys.exit(f"::error::{why}")


def signed(body, sig):
    with open(os.path.join(HERE, "..", "src", "releasesig.cpp"), encoding="utf-8") as f:
        table = re.search(r"kPublicKey\[32\] = \{(.*?)\}", f.read(), re.S).group(1)
    raw = bytes(int(x, 16) for x in re.findall(r"0x([0-9a-fA-F]{2})", table))
    assert len(raw) == 32
    with tempfile.TemporaryDirectory() as t:
        for name, data in (("key", bytes.fromhex("302a300506032b6570032100") + raw), ("body", body), ("sig", sig)):
            with open(os.path.join(t, name), "wb") as f:
                f.write(data)
        return subprocess.run(
            ["openssl", "pkeyutl", "-verify", "-pubin", "-keyform", "DER", "-inkey", t + "/key",
             "-rawin", "-in", t + "/body", "-sigfile", t + "/sig"],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0


def read(name):
    try:
        with open(os.path.join(folder, name), "rb") as f:
            return f.read()
    except FileNotFoundError:
        stop(f"{name} is missing")


body = read("latest.json")
if not signed(body, base64.b64decode(read("latest.sig"))):
    stop("latest.json is not signed by Seyven")
m = json.loads(body)
version = m["version"]
if not re.fullmatch(r"\d+\.\d+\.\d+", version):
    stop(f"not a version: {version}")
expected = {"latest.json", "latest.sig", "notes.md"}
for part, shape in (("setup", "Aris-Player-Setup-%s.exe"), ("update", "Aris-Player-Update-%s.exe"),
                    ("mac", "Aris-Player-%s-mac.zip"), ("dmg", "Aris-Player-%s-mac.dmg")):
    entry = m.get(part) or stop(f"latest.json has no {part}")
    if entry["file"] != shape % version:
        stop(f"{entry['file']} is not the name of the {part} of {version}")
    data = read(entry["file"])
    if len(data) != entry["size"] or hashlib.sha256(data).hexdigest() != entry["sha256"]:
        stop(f"{entry['file']} is not the file that was signed")
    expected.add(entry["file"])
    print(f"{entry['file']}: right", file=sys.stderr)
extra = set(os.listdir(folder)) - expected - {".git"}
if extra:
    stop("these should not be here: " + ", ".join(sorted(extra)))
if version not in read("notes.md").decode():
    stop(f"notes.md does not speak of {version}")
print(version)
