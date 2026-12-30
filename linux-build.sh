#!/usr/bin/env bash
# Linux build script, executed INSIDE an ubuntu:22.04 (glibc 2.35) container
# on the Ubuntu CI runner so all third-party libraries (libass, libx264,
# fonts, zlib, libvpl) remain statically linked while libc/libm/libdl/pthread
# stay dynamic — allowing dlopen() of user GPU drivers (NVENC / oneVPL QSV)
# at runtime with broad glibc >= 2.35 compatibility.
set -euo pipefail

ROOT="$PWD"
export CC=gcc CXX=g++
P="$ROOT/deps-install"

source ./configure-flags.sh
ARCH="$(detect_ffmpeg_arch)"
export TARGET_OS=linux TARGET_ARCH="$ARCH"

bash ./build-deps.sh "$P" "$ROOT/deps-build"

# Ensure any `-lstdc++` emitted by static .pc files resolves to libstdc++.a
# rather than dragging in libstdc++.so.6.
STDCPP_A="$(g++ -print-file-name=libstdc++.a)"
if [[ ! -f "$STDCPP_A" ]]; then
  echo "ERROR: could not locate static libstdc++.a (got '$STDCPP_A')" >&2
  exit 1
fi
ln -sf "$STDCPP_A" "$P/lib/libstdc++.a"

mapfile -t FLAGS < <(print_ffmpeg_configure_flags linux "$ARCH")
export PKG_CONFIG_LIBDIR="$P/lib/pkgconfig:$P/usr/lib/pkgconfig"
unset PKG_CONFIG_PATH

mkdir -p build
cd build
../src/configure \
  --cc=gcc \
  --ld=g++ \
  --pkg-config-flags=--static \
  --extra-cflags="-I$P/include" \
  --extra-ldflags="-L$P/lib -L$P/usr/lib -static-libgcc -static-libstdc++" \
  --extra-libs="-lm -ldl -pthread" \
  "${FLAGS[@]}"

assert_ffmpeg_config . linux "$ARCH"

make -j"$(nproc)" ffmpeg
strip ffmpeg
file ffmpeg
readelf -dW ffmpeg | grep -E 'NEEDED|RPATH|RUNPATH' || true
ls -lh ffmpeg
