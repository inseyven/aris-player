#!/bin/bash
# ARIS for macOS: a self-contained ARIS.app (Qt, mpv, FFmpeg, libtorrent and
# SDL inside it, nothing from Homebrew needed) in a .dmg.
# usage: package.sh <build dir with ARIS.app> <out dir>
# Signed ad hoc: the first time, macOS asks to allow it in Privacy & Security.
set -euo pipefail
BUILD=$(cd "$1" && pwd)
OUT=$(mkdir -p "$2" && cd "$2" && pwd)
SRC=$(cd "$(dirname "$0")/../.." && pwd)
eval "$(/opt/homebrew/bin/brew shellenv)"
QT=$(brew --prefix qt)
VER=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$BUILD/ARIS.app/Contents/Info.plist")

# what is not the app's: Homebrew, and ARIS's own libmpv (build-mpv.sh)
OUTSIDE="^(/opt/homebrew|/usr/local|$HOME/\.aris-mpv)/"

WORK=$(mktemp -d)
STAGE="$WORK/ARIS"
mkdir -p "$STAGE"
ditto "$BUILD/ARIS.app" "$STAGE/ARIS.app"
APP="$STAGE/ARIS.app"

# Qt's frameworks and QML modules (the QML files say which), and every other
# library the app and they use, with their install names pointing inside
"$QT/bin/macdeployqt" "$APP" -qmldir="$SRC/qml" -verbose=1 2>&1 | grep -viE "^Log: " || true

# what is not used and would pull in more of Qt (the virtual keyboard, PDF
# images, multimedia): left out
rm -f "$APP"/Contents/PlugIns/platforminputcontexts/libqtvirtualkeyboard*.dylib \
      "$APP"/Contents/PlugIns/imageformats/libqpdf.dylib
rm -rf "$APP"/Contents/Resources/qml/QtQuick/VirtualKeyboard "$APP"/Contents/Resources/qml/QtMultimedia \
       "$APP"/Contents/Resources/qml/QtQuick/Pdf "$APP"/Contents/Frameworks/QtVirtualKeyboard*.framework \
       "$APP"/Contents/Frameworks/QtPdf*.framework "$APP"/Contents/Frameworks/QtMultimedia*.framework

# whatever still points outside the app (macdeployqt misses @rpath chains now
# and then): copied in and pointed at, until nothing does
machos() { find "$APP/Contents" -type f \( -name "*.dylib" -o -perm -u+x \) -print0 | xargs -0 file | grep "Mach-O" | cut -d: -f1; }
for pass in 1 2 3 4 5; do
  missing=0
  while read -r bin; do
    while read -r dep; do
      name=$(basename "$dep")
      dest="$APP/Contents/Frameworks/$name"
      if [ ! -f "$dest" ]; then cp -L "$dep" "$dest"; chmod u+w "$dest"; install_name_tool -id "@rpath/$name" "$dest" 2>/dev/null || true; missing=1; fi
      install_name_tool -change "$dep" "@rpath/$name" "$bin" 2>/dev/null || true
    done < <(otool -L "$bin" | tail -n +2 | awk '{print $1}' | grep -E "$OUTSIDE" || true)
  done < <(machos)
  [ $missing = 0 ] && break
done
# search paths: Homebrew's own (absolute, left in its libraries) out, so
# nothing is found there before the app's copy; the app's Frameworks in
machos | while read -r b; do
  for rp in $(otool -l "$b" | awk '/LC_RPATH/{r=1} r&&/ path /{print $2; r=0}' | grep -E "$OUTSIDE" || true); do
    install_name_tool -delete_rpath "$rp" "$b" 2>/dev/null || true
  done
  otool -l "$b" | grep -q "@executable_path/../Frameworks" || install_name_tool -add_rpath "@executable_path/../Frameworks" "$b" 2>/dev/null || true
done

left=$(machos | while read -r b; do otool -L "$b" | tail -n +2 | awk '{print $1}'; otool -l "$b" | awk '/LC_RPATH/{r=1} r&&/ path /{print $2; r=0}'; done | grep -E "$OUTSIDE" | sort -u || true)
if [ -n "$left" ]; then echo "STILL OUTSIDE THE APP:"; echo "$left"; exit 1; fi

# for the macOS it says it runs on (LSMinimumSystemVersion), not only this one
MIN=$(/usr/libexec/PlistBuddy -c "Print :LSMinimumSystemVersion" "$APP/Contents/Info.plist")
case "$MIN" in 15.*) TAG=arm64_sequoia;; 26.*) TAG=arm64_tahoe;; *) echo "no Homebrew libraries known for macOS $MIN"; exit 1;; esac
/usr/bin/python3 "$SRC/installer/macos/older-macos.py" "$APP" "$MIN" "$TAG"

# signed inside out: with Seyven's certificate when this Mac has it (its own
# keychain, ~/.aris-signing), so macOS knows every update as the same app
# (its permissions stay); ad hoc otherwise
SIGN=-; KCARGS=()
KC="$HOME/Library/Keychains/aris-signing.keychain-db"; PW="$HOME/.aris-signing/keychain-password"
if [ -f "$KC" ] && [ -f "$PW" ]; then
  security unlock-keychain -p "$(cat "$PW")" "$KC"
  SIGN="Seyven (ARIS)"; KCARGS=(--keychain "$KC")
fi
sign() { codesign --force --sign "$SIGN" "${KCARGS[@]}" --timestamp=none "$@"; }
machos | grep -v "/Contents/MacOS/ARIS$" | while read -r b; do sign "$b" 2>/dev/null || true; done
find "$APP/Contents/Frameworks" -maxdepth 1 -name "*.framework" | while read -r f; do sign "$f" 2>/dev/null || true; done
sign "$APP"
codesign --verify --deep --strict "$APP" && echo "signature: ok ($SIGN)"
if [ "$SIGN" != "-" ]; then
  codesign --verify --deep --strict -R='identifier "org.seyven.aris" and certificate root = H"29ff01c81d2f3949a5863855ec1131b395c25b9b"' "$APP" \
    && echo "signed by Seyven: ok"
fi

# the update: the app zipped as it is (the updater unpacks it with ditto)
ZIP="$OUT/Aris-Player-$VER-mac.zip"
rm -f "$ZIP"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
ls -la "$ZIP"

# the disk image: the app and the way to Applications
ln -s /Applications "$STAGE/Applications"
DMG="$OUT/Aris-Player-$VER-mac.dmg"
rm -f "$DMG"
hdiutil create -quiet -volname "Aris Player $VER" -srcfolder "$STAGE" -fs HFS+ -format ULFO -ov "$DMG"
du -sh "$APP" | awk '{print "app: " $1}'
ls -la "$DMG"
echo "wrote $DMG"
rm -rf "$WORK"
