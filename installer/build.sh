#!/bin/sh
# Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
# Builds the Windows installers from a folder with ARIS.exe, libmpv-2.dll,
# WebView2Loader.dll and ARIS-diagnostico.bat:
#   ARIS-Setup-<version>.exe   complete (first installation, new mpv runtime)
#   ARIS-Update-<version>.exe  ARIS.exe only, for installations with the same runtime
# usage: installer/build.sh <version> <package folder> <output folder>
set -e
version=$1
src=$2
out=$3
here=$(cd "$(dirname "$0")" && pwd)
[ -n "$version" ] && [ -f "$src/ARIS.exe" ] && [ -f "$src/libmpv-2.dll" ] || {
    echo "usage: $0 <version> <folder with ARIS.exe and libmpv-2.dll> <output folder>" >&2
    exit 1
}
mkdir -p "$out"
# the runtime id: an update only applies over the libmpv it was built with
runtime=$(sha256sum "$src/libmpv-2.dll" | cut -c1-16)
# the terms and the notices as Windows text (UTF-8 with its mark, CRLF): the
# installer shows the terms and puts both beside the program
legal=$(mktemp -d)
for f in LICENSE THIRD-PARTY-NOTICES; do
    { printf '\357\273\277'; sed 's/$/\r/' "$here/../$f.txt"; } > "$legal/$f.txt"
done
common="-DLICENSE=$legal/LICENSE.txt -DNOTICES=$legal/THIRD-PARTY-NOTICES.txt -V2 -DVERSION=$version -DRUNTIME=$runtime -DSRC=$src -DICON=$here/../assets/aris.ico"
makensis $common -DOUT="$out/ARIS-Setup-$version.exe" "$here/aris.nsi"
makensis $common -DUPDATE -DOUT="$out/ARIS-Update-$version.exe" "$here/aris.nsi"
ls -l "$out/ARIS-Setup-$version.exe" "$out/ARIS-Update-$version.exe"

# what the app's updater reads (published beside the installers as aris/latest.json)
entry() { printf '{"file": "%s", "size": %s, "sha256": "%s"}' "$1" "$(stat -c %s "$out/$1")" "$(sha256sum "$out/$1" | cut -c1-64)"; }
notes=$(printf '%s' "${NOTES:-}" | sed 's/\\/\\\\/g; s/"/\\"/g; s/\t/ /g' | awk '{ printf "%s%s", (NR > 1 ? "\\n" : ""), $0 }')
cat > "$out/latest.json" <<JSON
{
  "app": "ARIS",
  "version": "$version",
  "runtime": "$runtime",
  "notes": "$notes",
  "update": $(entry "ARIS-Update-$version.exe"),
  "setup": $(entry "ARIS-Setup-$version.exe")
}
JSON
# signed by the author (the key is never in the repository): the app takes no
# update whose latest.json is not
if [ -f "${SEYVEN_KEY:-keys/seyven-release.key}" ]; then
    python3 "$here/../tools/sign_release.py" manifest "$out/latest.json"
else
    echo "warning: no signing key: latest.json is NOT signed (the app will refuse it)" >&2
fi
cat "$out/latest.json"
