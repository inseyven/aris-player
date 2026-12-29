# Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
"""ARIS.app for an older macOS than this Mac's: Homebrew's libraries here are
built for the system they run on, so each one inside the app is changed for the
same version of it that Homebrew built for the older one.

  older-macos.py <ARIS.app> <macOS version, e.g. 15.0> <Homebrew's tag, e.g. arm64_sequoia>

Run by package.sh, before signing. Ends with an error if anything inside still
asks for a newer macOS. Downloads are checked (SHA-256) and kept in
~/.aris-bottles."""
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tarfile
import urllib.error
import urllib.request

APP, TARGET, TAG = os.path.abspath(sys.argv[1]), sys.argv[2], sys.argv[3]
BREW = "/opt/homebrew"
KEEP = os.path.expanduser("~/.aris-bottles")
FRAMEWORKS = APP + "/Contents/Frameworks"


def run(*args, check=True):
    r = subprocess.run(args, capture_output=True, text=True)
    if check and r.returncode:
        sys.exit(f"{' '.join(args)}\n{r.stderr}")
    return r.stdout


def number(v):
    return tuple(int(x) for x in v.split("."))


def macho(path):
    if os.path.islink(path) or not os.path.isfile(path):
        return False
    with open(path, "rb") as f:
        return f.read(4) in (b"\xcf\xfa\xed\xfe", b"\xca\xfe\xba\xbe")


def needs(path):
    m = re.search(r"LC_BUILD_VERSION[\s\S]*?minos ([\d.]+)", run("otool", "-l", path))
    return m.group(1) if m else "0"


def all_machos():
    for d, _, files in os.walk(APP + "/Contents"):
        for f in files:
            p = os.path.join(d, f)
            if macho(p):
                yield p


def original(path):
    """where Homebrew has it here: (formula, version, path inside its keg)"""
    rel = os.path.relpath(path, APP + "/Contents")
    name = os.path.basename(path)
    tries = []
    if rel.startswith("Frameworks/") and ".framework/" in rel:
        tries.append(f"{BREW}/lib/{rel[len('Frameworks/'):]}")
    elif rel.startswith("Frameworks/"):
        tries.append(f"{BREW}/lib/{name}")
        tries += [f"{BREW}/opt/{o}/lib/{name}" for o in sorted(os.listdir(BREW + "/opt"))]
    elif rel.startswith("PlugIns/quick/"):
        # (macdeployqt puts the QML modules' plugins here, flat)
        for d, _, files in os.walk(f"{BREW}/share/qt/qml", followlinks=True):
            if name in files:
                tries.append(os.path.join(d, name))
    elif rel.startswith("PlugIns/"):
        tries.append(f"{BREW}/share/qt/plugins/{rel[len('PlugIns/'):]}")
    elif rel.startswith("Resources/qml/"):
        tries.append(f"{BREW}/share/qt/qml/{rel[len('Resources/qml/'):]}")
    for t in tries:
        if os.path.exists(t):
            m = re.match(BREW + r"/Cellar/([^/]+)/([^/]+)/(.+)", os.path.realpath(t))
            if m:
                return m.groups()
    return None


def get(url, headers):
    return urllib.request.urlopen(urllib.request.Request(url, headers=headers), timeout=120)


def bottle(formula, version):
    """that formula, that very version, as built for the older macOS"""
    dest = f"{KEEP}/{TAG}/{formula}-{version}"
    if os.path.isdir(dest):
        return dest
    image = "homebrew/core/" + formula.replace("@", "/").replace("+", "x")
    auth = {"Authorization": "Bearer QQ=="}
    found = None
    for rebuild in ("", "-1", "-2", "-3"):
        try:
            with get(f"https://ghcr.io/v2/{image}/manifests/{version}{rebuild}",
                     {**auth, "Accept": "application/vnd.oci.image.index.v1+json"}) as r:
                index = json.load(r)
        except urllib.error.HTTPError:
            continue
        for m in index["manifests"]:
            a = m.get("annotations", {})
            ref = a.get("org.opencontainers.image.ref.name", "")
            if ref == f"{version}.{TAG}" or ref.startswith(f"{version}.{TAG}."):
                found = a["sh.brew.bottle.digest"]
    if not found:
        sys.exit(f"{formula} {version}: Homebrew has none for {TAG}")
    os.makedirs(f"{KEEP}/{TAG}", exist_ok=True)
    tar = dest + ".tar.gz"
    with get(f"https://ghcr.io/v2/{image}/blobs/sha256:{found}", auth) as r, open(tar, "wb") as f:
        shutil.copyfileobj(r, f)
    with open(tar, "rb") as f:
        if hashlib.sha256(f.read()).hexdigest() != found:
            sys.exit(f"{formula}: not the file Homebrew published")
    part = dest + ".part"
    shutil.rmtree(part, ignore_errors=True)
    with tarfile.open(tar) as t:
        t.extractall(part)
    os.remove(tar)
    os.rename(part, dest)
    print(f"  {formula} {version}")
    return dest


def inside(dep):
    """a library's name, as looked for inside the app"""
    m = re.search(r"([^/]+\.framework/.+)$", dep)
    return "@rpath/" + (m.group(1) if m else os.path.basename(dep))


def foreign(dep):
    return dep.startswith(("@@HOMEBREW", BREW, "@loader_path"))


def put(source, dest):
    """copied in, and pointed at what is inside the app"""
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    if os.path.exists(dest):
        os.chmod(dest, 0o755)
    shutil.copyfile(source, dest)
    os.chmod(dest, 0o755)
    args = []
    ident = run("otool", "-D", dest).strip().split("\n")[1:]
    if ident:
        args += ["-id", inside(ident[0].strip())]
    deps = [l.strip().split(" (")[0] for l in run("otool", "-L", dest).split("\n")[1:] if l.strip()]
    for d in dict.fromkeys(deps):
        if foreign(d):
            args += ["-change", d, inside(d)]
    paths = re.findall(r"cmd LC_RPATH[\s\S]*?path (\S+)", run("otool", "-l", dest))
    for p in dict.fromkeys(paths):
        if p != "@executable_path/../Frameworks":
            args += ["-delete_rpath", p]
    if "@executable_path/../Frameworks" not in paths:
        args += ["-add_rpath", "@executable_path/../Frameworks"]
    if args:
        run("install_name_tool", *args, dest)


def prune():
    """the plugins whose part of Qt is not in the app, before anything is fetched"""
    here = {f.split(".")[0] for f in os.listdir(FRAMEWORKS) if f.endswith(".framework")}
    out = 0
    for p in list(all_machos()):
        if p.startswith(FRAMEWORKS) or "/MacOS/" in p:
            continue
        asked = set(re.findall(r"/?(Qt\w+)\.framework/", run("otool", "-L", p)))
        if asked - here:
            os.remove(p)
            out += 1
    # (the links the QML modules had to them)
    for d, dirs, files in os.walk(APP + "/Contents/Resources/qml"):
        for f in files:
            q = os.path.join(d, f)
            if os.path.islink(q) and not os.path.exists(q):
                os.remove(q)
    print(f"{out} plugins of Qt out: what they need is not in the app")


def main():
    print(f"for macOS {TARGET} ({TAG}):")
    prune()
    changed = 0
    for p in list(all_machos()):
        if number(needs(p)) <= number(TARGET):
            continue
        o = original(p)
        if not o:
            continue
        formula, version, rel = o
        source = f"{bottle(formula, version)}/{formula}/{version}/{rel}"
        if not os.path.exists(source):
            sys.exit(f"{formula} {version}: no {rel} in it")
        put(os.path.realpath(source), p)
        changed += 1
    print(f"{changed} libraries changed")
    # what they ask for: all of it inside the app. A plugin that asks for a part
    # of Qt that is not in it (3D, PDF, the virtual keyboard: macdeployqt brings
    # plugins of every module) could never load: out. A library more than here
    # (a build for another system may use one): in
    for _ in range(12):
        missing, idle = {}, set()
        for p in all_machos():
            for line in run("otool", "-L", p).split("\n")[1:]:
                d = line.strip().split(" (")[0]
                if d.startswith("@rpath/") and not os.path.exists(f"{FRAMEWORKS}/{d[7:]}"):
                    if ".framework/" in d:
                        idle.add((p, d[7:]))
                    elif d[7:] != os.path.basename(p):
                        missing[d[7:]] = p
        if not missing and not idle:
            break
        for p, name in sorted(idle):
            if p.startswith(FRAMEWORKS):
                sys.exit(f"{os.path.relpath(p, APP)} asks for {name}, not in the app")
            if os.path.exists(p):
                os.remove(p)
                print(f"  out: {os.path.basename(p)} ({name.split('.')[0]})")
        for name in sorted(missing):
            o = original(f"{FRAMEWORKS}/{name}")
            if not o:
                sys.exit(f"asked for and not here: {name}")
            formula, version, rel = o
            put(os.path.realpath(f"{bottle(formula, version)}/{formula}/{version}/{rel}"), f"{FRAMEWORKS}/{name}")
            print(f"  in: {name}")
    left = [f"{os.path.relpath(p, APP)} {needs(p)}" for p in all_machos() if number(needs(p)) > number(TARGET)]
    if left:
        sys.exit("STILL FOR A NEWER macOS:\n" + "\n".join(left))
    print(f"every file inside runs from macOS {TARGET}")


main()
