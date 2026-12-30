#!/usr/bin/env bash
# Pinned sources for the static libraries that FFmpeg links against
# (`--enable-libass`, `--enable-libx264`). CI never links whatever happens to
# be installed on the runner: `build-deps.sh` downloads exactly these files,
# verifies each SHA-256 below, and builds them static into one prefix.
#
# To bump a version: download the new tarball, recompute its SHA-256
# (`sha256sum <file>` / `shasum -a 256 <file>`), and update the line here.
# The hashes below were taken from the tarballs at their URLs.
#
# Output (one dep per line, tab separated):  name  version  url  sha256
# Build order is the order of the lines: dependents come after their deps.
print_static_deps() {
  local deps=(
    # zlib: required by FFmpeg's png/zlib components (--enable-zlib).
    $'zlib\t1.3.1\thttps://zlib.net/fossils/zlib-1.3.1.tar.gz\t9a93b2b7dfdac77ceba5a558a580e74667dd6fede4585b91eefb60f03b72df23'
    # expat: XML parser required by fontconfig (Linux fontconfig only).
    $'expat\t2.6.2\thttps://github.com/libexpat/libexpat/releases/download/R_2_6_2/expat-2.6.2.tar.xz\tee14b4c5d8908b1bec37ad937607eab183d4d9806a08adee472c3c3121d27364'
    # freetype: glyph rendering, used by harfbuzz, fontconfig and libass.
    $'freetype\t2.13.2\thttps://download.savannah.gnu.org/releases/freetype/freetype-2.13.2.tar.xz\t12991c4e55c506dd7f9b765933e62fd2be2e06d421505d7950a132e4f1bb484d'
    # harfbuzz: text shaping, required by libass >= 0.17.
    $'harfbuzz\t7.3.0\thttps://github.com/harfbuzz/harfbuzz/releases/download/7.3.0/harfbuzz-7.3.0.tar.xz\t20770789749ac9ba846df33983dbda22db836c70d9f5d050cb9aa5347094a8fb'
    # fribidi: bidi algorithm, required by libass.
    $'fribidi\t1.0.14\thttps://github.com/fribidi/fribidi/releases/download/v1.0.14/fribidi-1.0.14.tar.xz\t76ae204a7027652ac3981b9fa5817c083ba23114340284c58e756b259cd2259a'
    # fontconfig: font discovery for libass on Linux (macOS uses CoreText,
    # Windows uses DirectWrite instead; see build-deps.sh).
    $'fontconfig\t2.14.2\thttps://www.freedesktop.org/software/fontconfig/release/fontconfig-2.14.2.tar.xz\tdba695b57bce15023d2ceedef82062c2b925e51f5d4cc4aef736cf13f60a468b'
    # libass: ASS subtitle rendering (the `ass` filter).
    $'libass\t0.17.1\thttps://github.com/libass/libass/releases/download/0.17.1/libass-0.17.1.tar.xz\tf0da0bbfba476c16ae3e1cfd862256d30915911f7abaa1b16ce62ee653192784'
    # x264: H.264 encoder (`libx264`). VideoLAN no longer publishes dated
    # snapshots after 2019, so pin the GitLab archive of the `stable`
    # branch commit b35605ac (2025-06-08) instead.
    $'x264\tb35605ac-20250608\thttps://code.videolan.org/videolan/x264/-/archive/b35605ace3ddf7c1a5d67a2eb553f034aef41d55/x264-b35605ace3ddf7c1a5d67a2eb553f034aef41d55.tar.bz2\t6eeb82934e69fd51e043bd8c5b0d152839638d1ce7aa4eea65a3fedcf83ff224'
    # nv-codec-headers: MIT header-only NVIDIA Video Codec SDK interface (Linux + Windows).
    $'nv-codec-headers\tn12.1.14.0\thttps://github.com/FFmpeg/nv-codec-headers/archive/refs/tags/n12.1.14.0.tar.gz\t2fefaa227d2a3b4170797796425a59d1dd2ed5fd231db9b4244468ba327acd0b'
    # AMF: MIT header-only AMD Advanced Media Framework SDK headers (Windows x64).
    $'amf\tv1.4.35\thttps://github.com/GPUOpen-LibrariesAndSDKs/AMF/archive/refs/tags/v1.4.35.tar.gz\t5d93101eae5895247bea58cff40bb84424158170ae7f931105666157cc187636'
    # libvpl: MIT Intel oneVPL static dispatcher library (Windows x64 + Linux x64).
    $'libvpl\tv2.13.0\thttps://github.com/intel/libvpl/archive/refs/tags/v2.13.0.tar.gz\t1c740e2b58f7853f56b618bdb7d4a7e5d37f8c1a9b30105a0b79ba80873e1cbd'
  )
  printf '%s\n' "${deps[@]}"
}
