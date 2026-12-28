#!/bin/bash
# llama.cpp's server for ARIS (Leer › Translate), Windows x64, cross-built with
# MinGW: Vulkan for any graphics card, and the CPU (AVX2) without one.
# Source: llama.cpp commit f5e6915 (as vendored by llama-cpp-python 0.3.38).
# Needs: MinGW-w64 (posix threads), glslc, SPIR-V headers, Vulkan headers/loader import lib.
set -e
SRC=${1:?llama.cpp source}; OUT=${2:-/tmp/llama-win}; CONTRIB=${ARIS_CONTRIB:?}
# (MinGW's headers have no THREAD_POWER_THROTTLING_STATE)
sed -i 's/#if _WIN32_WINNT >= 0x0602$/#if _WIN32_WINNT >= 0x0602 \&\& defined(THREAD_POWER_THROTTLING_CURRENT_VERSION)/' "$SRC/ggml/src/ggml-cpu/ggml-cpu.c"
mkdir -p "$OUT/spirv-include" && cp -r /usr/include/spirv "$OUT/spirv-include/"
cmake -S "$SRC" -B "$OUT" -G Ninja -DCMAKE_TOOLCHAIN_FILE="$(dirname "$0")/../../installer/mingw-w64.cmake" \
  -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF -DGGML_VULKAN=ON \
  -DSPIRV-Headers_DIR=/usr/share/cmake/SPIRV-Headers -DGGML_VULKAN_SPIRV_INCLUDE_DIR="$OUT/spirv-include" \
  -DGGML_NATIVE=OFF -DGGML_AVX2=ON -DGGML_FMA=ON -DGGML_F16C=ON -DGGML_OPENMP=OFF \
  -DLLAMA_CURL=OFF -DLLAMA_OPENSSL=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=ON \
  -DCMAKE_C_FLAGS="-D_WIN32_WINNT=0x0A00" -DCMAKE_CXX_FLAGS="-D_WIN32_WINNT=0x0A00" \
  -DCMAKE_EXE_LINKER_FLAGS="-static -static-libgcc -static-libstdc++"
ninja -C "$OUT" llama-server
x86_64-w64-mingw32-strip -o "$OUT/llama-server.exe" "$OUT/bin/llama-server.exe"
sha256sum "$OUT/llama-server.exe"
