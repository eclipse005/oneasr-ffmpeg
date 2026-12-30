#!/usr/bin/env bash
# Build the FFmpeg external libraries (libass + libx264 and their transitive
# deps) as static archives into one prefix, from the pinned sources in
# `deps-versions.sh`. This is what makes `--enable-libass --enable-libx264`
# a self-contained static build instead of a link against whatever shared
# library the CI runner happens to have.
#
# Usage:
#   ./build-deps.sh <install-prefix> <work-dir>   # fetch, verify, build, install
#   ./build-deps.sh --fetch-only <distfiles-dir>  # fetch + SHA-256 verify only
#
# Environment:
#   CC       compiler for all deps (default: cc). Linux CI builds inside an
#            Alpine container with native musl gcc/g++ (linux-build.sh);
#            a host musl-gcc build derives CXX=musl-g++ below so C++ never
#            mixes glibc libstdc++ objects into a musl binary. macOS CI sets
#            CFLAGS with the deployment target before calling.
#   CFLAGS / LDFLAGS  preserved and extended with -fPIC and the prefix paths.
#   JOBS     parallel make jobs (default: nproc / hw.ncpu / 2).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/deps-versions.sh"

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{print $1}'
  else
    echo "ERROR: neither sha256sum nor shasum found" >&2
    exit 1
  fi
}

fetch_one() {
  # $1=name $2=url $3=sha256 $4=destdir
  local name="$1" url="$2" sha="$3" destdir="$4"
  local base="$(basename "$url")"
  if [[ "$base" != "${name}"* ]]; then
    base="${name}-${base}"
  fi
  local file="$destdir/$base"
  local actual="" attempt
  for attempt in 1 2 3; do
    if [[ ! -f "$file" ]]; then
      echo "==> [$name] downloading $url (attempt $attempt/3)"
      curl -fsSL --retry 3 -o "$file.tmp" "$url"
      mv "$file.tmp" "$file"
    fi
    actual="$(sha256_of "$file")"
    if [[ "$actual" == "$sha" ]]; then
      echo "==> [$name] SHA-256 OK (${file##*/})"
      return 0
    fi
    echo "WARN: SHA-256 mismatch for $name (attempt $attempt/3): actual=$actual" >&2
    rm -f "$file"
    if [[ "$attempt" -lt 3 ]]; then
      sleep 2
    fi
  done
  echo "ERROR: SHA-256 mismatch for $name" >&2
  echo "  file:     $file" >&2
  echo "  expected: $sha" >&2
  echo "  actual:   $actual" >&2
  exit 1
}

fetch_all() {
  local destdir="$1"
  mkdir -p "$destdir"
  local name version url sha
  while IFS=$'\t' read -r name version url sha; do
    [[ -z "$name" ]] && continue
    fetch_one "$name" "$url" "$sha" "$destdir"
  done < <(print_static_deps)
}

abs_dir() {
  mkdir -p "$1"
  (cd "$1" && pwd)
}

default_jobs() {
  if [[ -n "${JOBS:-}" ]]; then
    echo "$JOBS"
  elif command -v nproc >/dev/null 2>&1; then
    nproc
  elif command -v sysctl >/dev/null 2>&1; then
    sysctl -n hw.ncpu
  else
    echo 2
  fi
}

build_all() {
  local prefix workdir
  prefix="$(abs_dir "$1")"
  workdir="$(abs_dir "$2")"
  local distfiles="$workdir/distfiles" srcroot="$workdir/src"
  mkdir -p "$distfiles" "$srcroot" "$prefix"

  fetch_all "$distfiles"

  # HarfBuzz is C++: on a musl build the C++ compiler must be the musl
  # wrapper too, or host g++ objects (glibc libstdc++) get mixed in.
  if [[ -z "${CXX:-}" && "${CC:-cc}" == *musl-gcc* ]] && command -v musl-g++ >/dev/null 2>&1; then
    export CXX="musl-g++"
  fi
  # Fontconfig on Linux is staged under $prefix/usr (see its recipe), so
  # search both pkgconfig dirs; the usr one simply does not exist elsewhere.
  export PKG_CONFIG_LIBDIR="$prefix/lib/pkgconfig:$prefix/usr/lib/pkgconfig"
  unset PKG_CONFIG_PATH
  export CPPFLAGS="-I$prefix/include ${CPPFLAGS:-}"
  export CFLAGS="${CFLAGS:-} -fPIC -I$prefix/include"
  export LDFLAGS="-L$prefix/lib ${LDFLAGS:-}"
  local jobs
  jobs="$(default_jobs)"

  local plat arch
  case "${TARGET_OS:-$(uname -s)}" in
    darwin|Darwin) plat="darwin" ;;
    windows|MINGW*|MSYS*|CYGWIN*|UCRT*) plat="windows" ;;
    *) plat="linux" ;;
  esac
  case "${TARGET_ARCH:-$(uname -m)}" in
    x64|x86_64|amd64|AMD64) arch="x64" ;;
    arm64|aarch64|ARM64) arch="arm64" ;;
    *) arch="${TARGET_ARCH:-$(uname -m)}" ;;
  esac
  echo "==> Platform: $plat:$arch"

  local name version url sha
  while IFS=$'\t' read -r name version url sha; do
    [[ -z "$name" ]] && continue
    if [[ "$plat" != "linux" && ( "$name" == "expat" || "$name" == "fontconfig" ) ]]; then
      echo "==> [$name $version] skipped on $plat (native font provider)"
      continue
    fi
    if [[ "$name" == "nv-codec-headers" && "$plat" == "darwin" ]]; then
      echo "==> [$name $version] skipped on $plat:$arch"
      continue
    fi
    if [[ "$name" == "amf" && "$plat:$arch" != "windows:x64" ]]; then
      echo "==> [$name $version] skipped on $plat:$arch"
      continue
    fi
    if [[ "$name" == "libvpl" && "$plat:$arch" != "windows:x64" && "$plat:$arch" != "linux:x64" ]]; then
      echo "==> [$name $version] skipped on $plat:$arch"
      continue
    fi
    local base="$(basename "$url")"
    if [[ "$base" != "${name}"* ]]; then
      base="${name}-${base}"
    fi
    local src="$srcroot/$name"
    rm -rf "$src"
    mkdir -p "$src"
    echo "==> [$name $version] extracting, configuring, building (static, jobs=$jobs)"
    tar -xf "$distfiles/$base" -C "$src" --strip-components=1
    (
      cd "$src"
      case "$name" in
        nv-codec-headers)
          make PREFIX="$prefix" LIBDIR=lib install
          ;;
        amf)
          mkdir -p "$prefix/include/AMF"
          cp -R amf/public/include/. "$prefix/include/AMF/"
          ;;
        libvpl)
          local cmake_prefix="$prefix"
          local extra_cmake=()
          if [[ "$plat" == "windows" ]]; then
            # libvpl v2.13.0 checks `#if _MSC_VER < 1400` without `defined(_MSC_VER)`,
            # redefining wcscpy_s and breaking MinGW UCRT64 stralign.h (fixed upstream in v2.18.0).
            sed -i 's/^#if _MSC_VER < 1400/#if defined(_MSC_VER) \&\& _MSC_VER < 1400/' \
              libvpl/src/windows/mfx_dispatcher_defs.h
            grep -q '^#if defined(_MSC_VER) && _MSC_VER < 1400' \
              libvpl/src/windows/mfx_dispatcher_defs.h
          fi
          if [[ "$plat" == "windows" ]] && command -v cygpath >/dev/null 2>&1; then
            cmake_prefix="$(cygpath -m "$prefix")"
          fi
          if [[ "$plat" == "linux" ]]; then
            extra_cmake+=(
              -DMFX_MODULES_DIR=/usr/lib/x86_64-linux-gnu
              -DENABLE_LIBDIR_IN_RUNTIME_SEARCH=OFF
            )
          fi
          cmake -S . -B b -G Ninja \
            -DCMAKE_BUILD_TYPE=Release \
            -DCMAKE_INSTALL_PREFIX="$cmake_prefix" \
            -DCMAKE_INSTALL_LIBDIR=lib \
            -DBUILD_SHARED_LIBS=OFF \
            -DBUILD_TESTS=OFF \
            -DBUILD_EXAMPLES=OFF \
            -DBUILD_EXPERIMENTAL=OFF \
            -DINSTALL_DEV=ON \
            -DINSTALL_LIB=ON \
            "${extra_cmake[@]}"
          cmake --build b --parallel "$jobs"
          cmake --install b
          ;;
        zlib)
          ./configure --prefix="$prefix" --static \
            --libdir="$prefix/lib" --includedir="$prefix/include"
          ;;
        expat)
          ./configure --prefix="$prefix" --enable-static --disable-shared --with-pic
          ;;
        freetype)
          # Features off explicitly: the CI host's zlib/png/brotli/bzip2 must
          # not leak into the static archive (musl/glibc mixing breaks Linux).
          ./configure --prefix="$prefix" --enable-static --disable-shared --with-pic \
            --without-zlib --without-bzip2 --without-png --without-brotli --without-harfbuzz
          ;;
        harfbuzz)
          ./configure --prefix="$prefix" --enable-static --disable-shared --with-pic \
            --with-freetype=yes --with-glib=no --with-gobject=no --with-cairo=no \
            --with-icu=no --with-graphite2=no
          ;;
        fribidi)
          ./configure --prefix="$prefix" --enable-static --disable-shared --with-pic
          ;;
        fontconfig)
          # Linux only. --disable-iconv: no libiconv dependency; font names
          # reach fontconfig as UTF-8, which is all libass needs.
          # Runtime paths are the distro ones (/etc/fonts, /var/cache), NOT
          # the temporary CI prefix: install is staged with DESTDIR below
          # and the .pc prefix is rewritten to the staged location, so the
          # shipped binary finds the target system's fonts.conf (or the
          # compiled-in /usr/share/fonts fallback) instead of a CI path
          # that does not exist on user machines.
          ./configure --prefix=/usr --sysconfdir=/etc --localstatedir=/var \
            --enable-static --disable-shared --with-pic \
            --disable-docs --disable-nls --disable-iconv
          ;;
        libass)
          # One system font provider is forced per platform so a missing
          # provider fails at configure time instead of silently losing
          # font discovery. HarfBuzz/FriBidi are hard requirements of
          # libass 0.17. libass autodetect order is coretext > directwrite
          # > fontconfig, matching these choices.
          case "$plat" in
            darwin)  provider_flags=(--disable-fontconfig --enable-coretext --disable-directwrite) ;;
            windows) provider_flags=(--disable-fontconfig --disable-coretext --enable-directwrite) ;;
            *)       provider_flags=(--enable-fontconfig --disable-coretext --disable-directwrite) ;;
          esac
          ./configure --prefix="$prefix" --enable-static --disable-shared --with-pic \
            "${provider_flags[@]}" --disable-asm --disable-compare --disable-test
          ;;
        x264)
          ./configure --prefix="$prefix" --enable-static --enable-pic \
            --disable-cli --disable-opencl
          ;;
        *)
          echo "ERROR: no build recipe for dep '$name'" >&2
          exit 1
          ;;
      esac
      if [[ "$name" == "nv-codec-headers" || "$name" == "amf" || "$name" == "libvpl" ]]; then
        : # installed directly in case branch above
      elif [[ "$name" == "fontconfig" ]]; then
        make -j"$jobs"
        make install DESTDIR="$prefix"
        sed -i.bak "s|^prefix=/usr$|prefix=$prefix/usr|" "$prefix/usr/lib/pkgconfig/fontconfig.pc"
        rm -f "$prefix/usr/lib/pkgconfig/fontconfig.pc.bak"
      else
        make -j"$jobs"
        make install
      fi
    )
    # Fail here, not inside FFmpeg's configure, if a recipe stopped
    # installing its static archive or required headers.
    case "$name" in
      nv-codec-headers)
        if [[ ! -f "$prefix/lib/pkgconfig/ffnvcodec.pc" ]]; then
          echo "ERROR: [nv-codec-headers] missing ffnvcodec.pc" >&2
          exit 1
        fi
        echo "==> [$name] installed $prefix/lib/pkgconfig/ffnvcodec.pc"
        continue
        ;;
      amf)
        if [[ ! -f "$prefix/include/AMF/core/Platform.h" ]]; then
          echo "ERROR: [amf] missing AMF/core/Platform.h" >&2
          exit 1
        fi
        echo "==> [$name] installed $prefix/include/AMF"
        continue
        ;;
    esac
    local lib="lib${name}.a"
    local libpath="$prefix/lib/$lib"
    case "$name" in
      zlib) lib="libz.a" ;;
      expat) lib="libexpat.a" ;;
      freetype) lib="libfreetype.a" ;;
      harfbuzz) lib="libharfbuzz.a" ;;
      fribidi) lib="libfribidi.a" ;;
      fontconfig) lib="libfontconfig.a"; libpath="$prefix/usr/lib/$lib" ;;
      libass) lib="libass.a" ;;
      x264) lib="libx264.a" ;;
      libvpl) lib="libvpl.a" ;;
    esac
    if [[ "$name" != "fontconfig" ]]; then
      libpath="$prefix/lib/$lib"
    fi
    if [[ ! -f "$libpath" ]]; then
      echo "ERROR: [$name] did not install $libpath" >&2
      exit 1
    fi
    echo "==> [$name] installed $libpath"
  done < <(print_static_deps)

  echo "==> Static dependency pkg-config summary:"
  local plist="zlib freetype2 harfbuzz fribidi libass x264"
  if [[ "$plat" == "linux" ]]; then
    plist="zlib expat freetype2 harfbuzz fribidi fontconfig libass x264"
  fi
  if [[ "$plat" != "darwin" ]]; then
    plist="$plist ffnvcodec"
  fi
  if [[ "$plat:$arch" == "windows:x64" || "$plat:$arch" == "linux:x64" ]]; then
    plist="$plist vpl"
  fi
  local p ver ass_libs
  for p in $plist; do
    # Assign separately so pkg-config failures abort instead of being swallowed by echo.
    ver="$(pkg-config --modversion "$p")"
    echo "  $p $ver"
  done
  ass_libs="$(pkg-config --static --libs libass)"
  echo "  libass static libs: $ass_libs"

  if [[ "$plat:$arch" == "windows:x64" || "$plat:$arch" == "linux:x64" ]]; then
    echo "==> Verifying static libvpl link (MFXLoad/MFXUnload)"
    local vpl_c="$workdir/vpl_link_test.c"
    local vpl_bin="$workdir/vpl_link_test"
    cat > "$vpl_c" <<'EOF'
#include <vpl/mfxdispatcher.h>
int main(void) {
  mfxLoader loader = MFXLoad();
  if (loader) MFXUnload(loader);
  return 0;
}
EOF
    local vpl_cflags vpl_libs
    vpl_cflags="$(pkg-config --cflags vpl)"
    vpl_libs="$(pkg-config --static --libs vpl)"
    if [[ "$plat" == "windows" ]]; then
      "${CC:-gcc}" $vpl_cflags "$vpl_c" -o "$vpl_bin" -static $vpl_libs -lstdc++
    else
      "${CC:-gcc}" $vpl_cflags "$vpl_c" -o "$vpl_bin" -static-libgcc -static-libstdc++ $vpl_libs -lstdc++ -lm -ldl -pthread
    fi
    rm -f "$vpl_c" "$vpl_bin" "$vpl_bin.exe"
    echo "  OK: static libvpl link verified"
  fi
  echo "==> Deps installed to $prefix"
}

if [[ "${1:-}" == "--fetch-only" ]]; then
  if [[ $# -ne 2 ]]; then
    echo "usage: $0 --fetch-only <distfiles-dir>" >&2
    exit 2
  fi
  fetch_all "$2"
elif [[ $# -eq 2 ]]; then
  build_all "$1" "$2"
else
  echo "usage: $0 <install-prefix> <work-dir>" >&2
  echo "       $0 --fetch-only <distfiles-dir>" >&2
  exit 2
fi
