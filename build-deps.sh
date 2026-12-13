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
  local file="$destdir/$(basename "$url")"
  if [[ ! -f "$file" ]]; then
    echo "==> [$name] downloading $url"
    curl -fsSL --retry 3 -o "$file.tmp" "$url"
    mv "$file.tmp" "$file"
  fi
  local actual
  actual="$(sha256_of "$file")"
  if [[ "$actual" != "$sha" ]]; then
    echo "ERROR: SHA-256 mismatch for $name" >&2
    echo "  file:     $file" >&2
    echo "  expected: $sha" >&2
    echo "  actual:   $actual" >&2
    exit 1
  fi
  echo "==> [$name] SHA-256 OK (${file##*/})"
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
  export PKG_CONFIG_PATH="$prefix/lib/pkgconfig:$prefix/usr/lib/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
  export CPPFLAGS="-I$prefix/include ${CPPFLAGS:-}"
  export CFLAGS="${CFLAGS:-} -fPIC -I$prefix/include"
  export LDFLAGS="-L$prefix/lib ${LDFLAGS:-}"
  local jobs
  jobs="$(default_jobs)"

  # Font provider strategy per platform (libass runtime autodetect order is
  # CoreText > DirectWrite > Fontconfig): macOS prefers CoreText and Windows
  # prefers DirectWrite, so fontconfig/expat are Linux-only builds and the
  # compiled-in fontconfig paths only matter there.
  local plat
  case "$(uname -s)" in
    Darwin) plat="darwin" ;;
    MINGW*|MSYS*|CYGWIN*) plat="windows" ;;
    *) plat="linux" ;;
  esac
  echo "==> Platform: $plat"

  local name version url sha
  while IFS=$'\t' read -r name version url sha; do
    [[ -z "$name" ]] && continue
    if [[ "$plat" != "linux" && ( "$name" == "expat" || "$name" == "fontconfig" ) ]]; then
      echo "==> [$name $version] skipped on $plat (native font provider)"
      continue
    fi
    local src="$srcroot/$name"
    rm -rf "$src"
    mkdir -p "$src"
    echo "==> [$name $version] extracting, configuring, building (static, jobs=$jobs)"
    tar -xf "$distfiles/$(basename "$url")" -C "$src" --strip-components=1
    (
      cd "$src"
      case "$name" in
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
      make -j"$jobs"
      if [[ "$name" == "fontconfig" ]]; then
        make install DESTDIR="$prefix"
        sed -i.bak "s|^prefix=/usr$|prefix=$prefix/usr|" "$prefix/usr/lib/pkgconfig/fontconfig.pc"
        rm -f "$prefix/usr/lib/pkgconfig/fontconfig.pc.bak"
      else
        make install
      fi
    )
    # Fail here, not inside FFmpeg's configure, if a recipe stopped
    # installing its static archive.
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
  local p
  for p in $plist; do
    # pkg-config failing here (missing/broken .pc) aborts the build before
    # FFmpeg's configure gets a chance to silently skip a library.
    echo "  $p $(pkg-config --modversion "$p")"
  done
  echo "  libass static libs: $(pkg-config --static --libs libass)"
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
