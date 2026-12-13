#!/usr/bin/env bash
# Linux build script, executed INSIDE the Alpine container on the Ubuntu
# (glibc) CI runner:
#   docker run --rm -v "$PWD:/work" -w /work alpine:3.21 sh -c \
#     'apk add --no-cache build-base bash coreutils pkgconf gperf xz bzip2 curl file make;
#      [ "$(uname -m)" = x86_64 ] && apk add --no-cache nasm;
#      bash ./linux-build.sh'
#
# Alpine's gcc/g++ are native musl builds, so CC and CXX are one consistent
# toolchain: HarfBuzz (C++) objects and the C code link against the same
# musl libstdc++, unlike Ubuntu's musl-gcc paired with a glibc g++.
# The resulting ffmpeg is fully static (musl) and runs on any Linux.
set -euo pipefail

ROOT="$PWD"
export CC=gcc CXX=g++

bash ./build-deps.sh "$ROOT/deps-install" "$ROOT/deps-build"

source ./configure-flags.sh
mapfile -t FLAGS < <(print_ffmpeg_configure_flags)
export PKG_CONFIG_PATH="$ROOT/deps-install/lib/pkgconfig:$ROOT/deps-install/usr/lib/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"

mkdir -p build
cd build
../src/configure \
  --cc=gcc \
  --pkg-config-flags=--static \
  --extra-cflags="-I$ROOT/deps-install/include" \
  --extra-ldflags="-static -L$ROOT/deps-install/lib" \
  --extra-libs=-lstdc++ \
  "${FLAGS[@]}"

# Fail loudly if configure silently skipped a required component instead
# of producing a binary that only fails later (or worse, ships broken).
# Shared with the macOS/Windows jobs; checks config.h and
# config_components.h (FFmpeg 7.1 splits feature/component defines).
assert_ffmpeg_config .

make -j"$(nproc)" ffmpeg
strip ffmpeg
file ffmpeg
ls -lh ffmpeg
