# Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
# ARIS for Windows (x86_64), cross-compiled from Linux with MinGW-w64 (posix threads):
#   ARIS_CONTRIB=<prefix with Qt 6.8 static, FFmpeg, GnuTLS, nettle, gmp> \
#   PKG_CONFIG_LIBDIR=$ARIS_CONTRIB/lib/pkgconfig \
#   cmake -G Ninja -B build-win -DCMAKE_BUILD_TYPE=Release -DCMAKE_TOOLCHAIN_FILE=installer/mingw-w64.cmake \
#     -DQT_HOST_PATH=<Qt 6.8 for Linux> -DCMAKE_PREFIX_PATH=$ARIS_CONTRIB -DMPV_DIR=... -DLIBTORRENT_DIR=... \
#     -DLIBTORRENT_BOOST_DIR=... -DLIBTORRENT_DEPS_DIR=$ARIS_CONTRIB -DWEBP_DIR=... -DSDL3_DIR=...
# The C and C++ runtimes go inside ARIS.exe (its only DLL beside it is
# libmpv-2.dll), without symbols.
set(CMAKE_SYSTEM_NAME Windows)
set(CMAKE_SYSTEM_PROCESSOR x86_64)
set(CMAKE_C_COMPILER x86_64-w64-mingw32-gcc-posix)
set(CMAKE_CXX_COMPILER x86_64-w64-mingw32-g++-posix)
set(CMAKE_RC_COMPILER x86_64-w64-mingw32-windres)
set(CMAKE_FIND_ROOT_PATH $ENV{ARIS_CONTRIB} /usr/x86_64-w64-mingw32)
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
set(CMAKE_EXE_LINKER_FLAGS_INIT "-static -s")
