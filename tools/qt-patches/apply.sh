#!/bin/sh
# builds the patched Qt Quick files and puts them into the static libQt6Quick.a
# usage: apply.sh <mingw contrib prefix> <host Qt (moc)>
set -e
C="$1"; H="$2"; V=6.8.3
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
cp "$here/qsgthreadedrenderloop.cpp" "$work/"
cd "$work"
I="$C/include"
INC="-I. -I$I"
for m in QtCore QtGui QtQml QtQuick QtQmlModels QtQmlMeta; do INC="$INC -I$I/$m -I$I/$m/$V -I$I/$m/$V/$m"; done
INC="$INC -I$I/QtQuick/$V/QtQuick/private"
# (tracing is off in this Qt: its generated header, empty)
echo '#include <QtCore/private/qtrace_p.h>' > qtquick_tracepoints_p.h
"$H/libexec/moc" -DQT_STATIC -DQT_NO_DEBUG $INC qsgthreadedrenderloop.cpp -o qsgthreadedrenderloop.moc
"$H/libexec/moc" -DQT_STATIC -DQT_NO_DEBUG $INC "$I/QtQuick/$V/QtQuick/private/qsgthreadedrenderloop_p.h" -o moc_qsgthreadedrenderloop_p.cpp
x86_64-w64-mingw32-g++ -c -std=c++17 -O2 -fno-exceptions -fstack-protector-strong -DNDEBUG -DQT_STATIC -DQT_NO_DEBUG \
    -DQT_NO_EXCEPTIONS -DQT_BUILD_QUICK_LIB -DUNICODE -D_UNICODE -DWIN32 -D_WIN32_WINNT=0x0A00 -DQT_NO_CAST_TO_ASCII \
    $INC qsgthreadedrenderloop.cpp -o qsgthreadedrenderloop.cpp.obj
x86_64-w64-mingw32-ar r "$C/lib/libQt6Quick.a" qsgthreadedrenderloop.cpp.obj
x86_64-w64-mingw32-ranlib "$C/lib/libQt6Quick.a"
echo "patched: $C/lib/libQt6Quick.a"
