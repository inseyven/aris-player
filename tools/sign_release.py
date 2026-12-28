# Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
"""Signs a release with Seyven's Ed25519 key (kept outside the repository:
SEYVEN_KEY, by default keys/seyven-release.key).

  sign_release.py exe <file.exe>        appends the build's signature to it
  sign_release.py manifest <latest.json> writes latest.sig beside it
  sign_release.py check-exe <file.exe>   says whether its signature holds
  sign_release.py check <file> <file.sig>

The app carries only the public key (src/releasekey.h) and checks both: its
own file at start (an official build, or not) and latest.json before it
downloads an update.

The signature appended to an exe: 64 bytes of signature over everything
before them, then the 16-byte mark below. (Windows ignores what follows a
program's last section; an Authenticode signature, if one is added later,
goes after this, and the app looks for the mark before it.)
"""
import base64
import os
import sys

from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PublicKey

MARK = b"SEYVEN-SIGNED-01"


def key():
    path = os.environ.get("SEYVEN_KEY", "keys/seyven-release.key")
    with open(path, "rb") as f:
        return serialization.load_pem_private_key(f.read(), password=None)


def public():
    k = key().public_key()
    return k


def unsigned(data):
    if data.endswith(MARK):
        return data[: -(64 + len(MARK))]
    return data


def sign_exe(path):
    with open(path, "rb") as f:
        data = unsigned(f.read())
    sig = key().sign(data)
    with open(path, "wb") as f:
        f.write(data + sig + MARK)
    print(f"signed {path} ({len(data)} bytes)")


def check_exe(path):
    with open(path, "rb") as f:
        data = f.read()
    if not data.endswith(MARK):
        print("not signed")
        return 1
    body, sig = data[: -(64 + len(MARK))], data[-(64 + len(MARK)) : -len(MARK)]
    try:
        public().verify(sig, body)
    except InvalidSignature:
        print("signature does not hold")
        return 1
    print("signed by Seyven")
    return 0


def sign_manifest(path):
    with open(path, "rb") as f:
        data = f.read()
    sig = base64.b64encode(key().sign(data)).decode()
    out = os.path.join(os.path.dirname(path), "latest.sig")
    with open(out, "w") as f:
        f.write(sig + "\n")
    print(f"wrote {out}")


def check(path, sigpath):
    with open(path, "rb") as f:
        data = f.read()
    with open(sigpath) as f:
        sig = base64.b64decode(f.read().strip())
    try:
        public().verify(sig, data)
    except InvalidSignature:
        print("signature does not hold")
        return 1
    print("signed by Seyven")
    return 0


if __name__ == "__main__":
    if len(sys.argv) < 3:
        print(__doc__)
        sys.exit(2)
    cmd = sys.argv[1]
    if cmd == "exe":
        sign_exe(sys.argv[2])
    elif cmd == "manifest":
        sign_manifest(sys.argv[2])
    elif cmd == "check-exe":
        sys.exit(check_exe(sys.argv[2]))
    elif cmd == "check":
        sys.exit(check(sys.argv[2], sys.argv[3]))
    else:
        print(__doc__)
        sys.exit(2)
