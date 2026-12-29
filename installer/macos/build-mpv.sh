#!/bin/bash
# ARIS's own libmpv for macOS: Homebrew's mpv (the same version, options and
# backports) with Dolby Vision in the renderer libmpv draws with
# (mpv/dolby-vision.patch: profiles 5 and 8 reshaped as libplacebo does it,
# not shown as the plain base layer). Into ~/.aris-mpv, which the build and
# installer/macos/package.sh then take before Homebrew's.
# usage: build-mpv.sh            (again after a new patch or mpv version)
set -euo pipefail
# (the oldest macOS ARIS runs on: see CMakeLists.txt)
export MACOSX_DEPLOYMENT_TARGET=15.0
VER=0.41.0
PREFIX="${ARIS_MPV_PREFIX:-$HOME/.aris-mpv}"
HERE=$(cd "$(dirname "$0")" && pwd)
eval "$(/opt/homebrew/bin/brew shellenv)"
for tool in meson ninja pkgconf; do
  brew list --versions "$tool" >/dev/null 2>&1 || brew install "$tool"
done
export PKG_CONFIG_PATH="$(brew --prefix libarchive)/lib/pkgconfig:$(brew --prefix ffmpeg)/lib/pkgconfig:$(brew --prefix)/lib/pkgconfig"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
curl -fsSL "https://github.com/mpv-player/mpv/archive/refs/tags/v$VER.tar.gz" | tar -xz -C "$WORK"
cd "$WORK/mpv-$VER"
# Homebrew's backports (Vapoursynth 74+, a crash on an audio device change)
for c in 75b2ccfeb1ce4ed5a40ac9860fa74f3d1265e13f c5d391adba7bd024954d0df1e0405f5749f4d4ca; do
  curl -fsSL "https://github.com/mpv-player/mpv/commit/$c.patch" | patch -p1 --forward
done
patch -p1 < "$HERE/mpv/dolby-vision.patch"

meson setup build --prefix="$PREFIX" --buildtype=release \
  -Dlibmpv=true -Dcplayer=false \
  -Dlua=luajit -Djavascript=enabled -Dlibarchive=enabled -Duchardet=enabled -Dvulkan=enabled \
  -Dmanpage-build=disabled -Dhtml-build=disabled -Dpdf-build=disabled
meson compile -C build
rm -rf "$PREFIX"
meson install -C build
# (pkg-config: libarchive is keg-only, as Homebrew's own mpv.pc says)
LA="$(brew --prefix libarchive)/lib/pkgconfig/libarchive.pc" perl -pi -e 's/^(Requires\.private:.*?)\blibarchive\b/$1$ENV{LA}/' "$PREFIX/lib/pkgconfig/mpv.pc"
echo "libmpv: $PREFIX/lib/libmpv.2.dylib"
