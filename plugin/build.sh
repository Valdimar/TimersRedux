#!/bin/sh
# Build libs/_timersredux.dll: TimersReduxModule.cpp plus nui (plugin/nui), one static 32-bit DLL.
#   sh plugin/build.sh                  (MSYS2 MINGW32, or Linux/WSL with g++-mingw-w64-i686)
#   NUI_GXX=<g++> sh plugin/build.sh    pick the compiler
# Unload the addon first (//lua unload TimersRedux): the game locks a loaded DLL.
set -e
cd "$(dirname "$0")"
GXX="${NUI_GXX:-}"
if [ -z "$GXX" ]; then
    if command -v i686-w64-mingw32-g++ >/dev/null 2>&1; then GXX=i686-w64-mingw32-g++; else GXX=g++; fi
fi
OUT="${NUI_OUT:-../libs/_timersredux.dll}"
mkdir -p "$(dirname "$OUT")"
"$GXX" -std=c++17 -O2 -m32 -shared -Wall -Wextra -Inui \
    TimersReduxModule.cpp nui/*.cpp exports.def \
    -o "$OUT" -s -static -static-libgcc -static-libstdc++
echo "built libs/_timersredux.dll"
