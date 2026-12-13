# oneasr-ffmpeg

Static, self-contained GPL FFmpeg builds for [OneAsr](https://github.com/eclipse005/OneAsr):
**one binary per platform** that covers both audio transcription and subtitle video.

[OneAsr](https://github.com/eclipse005/OneAsr) invokes `ffmpeg` for:

1. Probing media duration (`ffmpeg -hide_banner -probesize 5M -analyzeduration 5M -i <input>`)
2. Extracting & resampling audio to 16 kHz mono `pcm_s16le` WAV (`-vn -ac 1 -ar 16000 -c:a pcm_s16le`)
3. Subtitle preview frames — one burned PNG frame and a continuous PNG preview
   stream (the `ass`/`setpts`/`fps`/`scale` filter chain, `png` encoder,
   `image2pipe` muxer; see `extract_frame_inner` / `preview_stream_inner` in
   OneAsr's `crates/oneasr-core/src/subtitle/burn.rs`)
4. Hard-burning subtitles into a new MP4 — `ass` filter + `libx264`
   (`-preset medium -crf 18 -pix_fmt yuv420p`), audio copied (`-c:a copy`),
   `+faststart` (see `burn_mp4` in the same file)

This repository builds official, unmodified FFmpeg source with
`--disable-everything` and enables only the containers, decoders, filters,
bitstream filters, encoders and muxers those operations need, plus
`--enable-libass` and `--enable-libx264`. No network protocols (local `file`
and `pipe` only), no `ffplay`, no `ffprobe`, no hardware decoding.

## License

libx264 is licensed under the GPLv2+, so these binaries as a whole are
distributed under the **GNU General Public License v2 or later** (FFmpeg's
own code is LGPL/GPL; enabling libx264 makes the combination GPL).
`--enable-gpl` is required and **`--enable-nonfree` is never used**.

| Component | License | Role |
| --- | --- | --- |
| FFmpeg | LGPL-2.1+ / GPLv2+ (GPL as built here) | the binary |
| libx264 | GPLv2+ | H.264 encoder |
| libass | MIT-style | `ass` subtitle rendering |
| fontconfig | MIT-style | font discovery for libass on Linux (CoreText on macOS, DirectWrite on Windows; system fonts at runtime, none bundled) |
| freetype | FTL (or GPLv2) | glyph rendering |
| harfbuzz | MIT | text shaping |
| fribidi | LGPL-2.1+ | bidirectional text |
| expat | MIT | XML for fontconfig (Linux) |
| zlib | Zlib | PNG and other zlib components in FFmpeg |

Every `*-gpl` release carries the corresponding source for GPL compliance:
the exact `ffmpeg-<version>.tar.xz` and every static-dependency tarball are
attached to the GitHub Release, together with `SOURCES.txt` (all versions,
URLs and SHA-256 hashes, plus the full FFmpeg configure command) and copies
of the build scripts in this repository.

## Static dependencies

`--enable-libass` / `--enable-libx264` never link libraries that merely
happen to exist on a CI runner. `build-deps.sh` downloads the pinned
sources listed in `deps-versions.sh` (exact version + URL + SHA-256),
verifies each hash, and builds them static, in order:

zlib → expat → freetype → harfbuzz → fribidi → fontconfig → libass, and x264.
(expat/fontconfig are Linux-only; see font providers below.)

FFmpeg is then configured with that prefix first on the pkg-config path
plus `--pkg-config-flags=--static`, so `libass.a` / `libx264.a` (and their
private dependencies) are linked in, and each job asserts the resulting
`config.h` actually enabled the required components instead of silently
skipping them. Linux builds in an Alpine container with native musl
gcc/g++ (one consistent C/C++ toolchain — see `linux-build.sh`) and links
fully static. The smoke test asserts there are no extra dynamic
dependencies (fully static on Linux, system libraries only on macOS,
standard Windows system DLLs only on Windows).

Font discovery per platform: macOS uses CoreText and Windows uses
DirectWrite (libass's native providers, preferred by its runtime
autodetect), Linux uses fontconfig. On Linux, fontconfig is configured
with the distro runtime paths (`--sysconfdir=/etc`,
`--localstatedir=/var`) and staged into the dependency prefix with
`DESTDIR`, so the shipped binary reads the target system's
`/etc/fonts/fonts.conf` (falling back to the compiled-in `/usr/share/fonts`
directory) rather than a temporary CI prefix.

Current pins (authoritative list: `deps-versions.sh`):

| Dep | Version | Source |
| --- | --- | --- |
| zlib | 1.3.1 | zlib.net/fossils |
| expat | 2.6.2 | github.com/libexpat/libexpat |
| freetype | 2.13.2 | download.savannah.gnu.org |
| harfbuzz | 7.3.0 | github.com/harfbuzz/harfbuzz |
| fribidi | 1.0.14 | github.com/fribidi/fribidi |
| fontconfig | 2.14.2 | freedesktop.org/software/fontconfig |
| libass | 0.17.1 | github.com/libass/libass |
| x264 | b35605ac (stable, 2025-06-08) | code.videolan.org/videolan/x264 archive |

## Assets

Each `*-gpl` release ships the five archives (each containing a single
`ffmpeg` binary), with the same names and platforms as before:

- `ffmpeg-windows-x64.zip` (`ffmpeg.exe`)
- `ffmpeg-linux-x64.zip` (`ffmpeg`)
- `ffmpeg-linux-arm64.zip` (`ffmpeg`)
- `ffmpeg-osx-x64.zip` (`ffmpeg`)
- `ffmpeg-osx-arm64.zip` (`ffmpeg`)

## Triggering a Build / Release

- Push a tag matching `*-gpl` (for example `7.1.2-gpl` — the FFmpeg version
  is the tag with the `-gpl` suffix stripped): this builds and publishes
  the GitHub Release.
- Or run **Build GPL FFmpeg** manually via **Actions ->
  workflow_dispatch** (the release tag input must end in `-gpl`). The
  `publish` checkbox defaults to off: an unchecked run only builds, uploads
  the five artifacts, and writes the stripped binary/zip sizes (MiB) to the
  run's step summary — check `publish` to also create the GitHub Release.
  Measure first, publish deliberately.
- The FFmpeg tarball is GPG-verified against the FFmpeg release key and its
  SHA-256 is re-checked in every platform job; dependency tarballs are
  SHA-256-verified against `deps-versions.sh`.
- Older `*-lite` tags and releases are **not** rebuilt or re-uploaded; those
  published LGPL assets stay as they are. This workflow only builds
  `*-gpl` tags now.
- Updating `OneAsr` afterwards only requires updating `# base-url` in
  `OneAsr/scripts/ffmpeg-checksums.txt` to the new `*-gpl` release and
  running `python3 scripts/verify-ffmpeg-manifest.py --print-manifest`.

## Building from source

Prerequisites per platform: a C toolchain (`clang` on macOS, MSYS2
MinGW-w64 GCC on Windows; Linux CI uses the Alpine container in
`build.yml` — for a local Linux build use Alpine's native gcc/g++ or a
musl gcc/g++ pair, never musl-gcc with a glibc g++), `pkg-config`, `gperf`
(fontconfig build, Linux), `nasm` on x86_64, `curl`, `make`,
`xz`/`bzip2` for the tarballs.

```sh
# 1. Static libass/libx264 dependency tree (pinned + SHA-256 verified)
bash ./build-deps.sh "$PWD/deps-install" "$PWD/deps-build"

# 2. FFmpeg (official tarball, GPG/SHA-256 verification as in build.yml)
source ./configure-flags.sh
mapfile -t FLAGS < <(print_ffmpeg_configure_flags)   # bash 4+; macOS: array loop as in build.yml
export PKG_CONFIG_PATH="$PWD/deps-install/lib/pkgconfig"
../src/configure \
  --pkg-config-flags=--static \
  --extra-cflags="-I$PWD/deps-install/include" \
  --extra-ldflags="-L$PWD/deps-install/lib" \
  "${FLAGS[@]}"
make -j ffmpeg
```

Platform notes (all in `build.yml`): Linux builds inside
`alpine:3.21` via `linux-build.sh` (`--cc=gcc`, `-static`,
`-lstdc++`); macOS adds `-mmacosx-version-min` (11.0 on arm64, 10.15 on
x64) to dependency and FFmpeg CFLAGS/LDFLAGS and `-lc++`; Windows builds
under MSYS2 MINGW64 with `-static` and `-lstdc++`. Each platform job
writes the stripped executable and zip sizes (MiB) to the GitHub Actions
step summary.

Quick local syntax check of the scripts themselves (no build):

```sh
bash -n configure-flags.sh deps-versions.sh build-deps.sh linux-build.sh smoke-test.sh
bash -c 'source ./configure-flags.sh; print_ffmpeg_configure_flags'
bash -c 'source ./deps-versions.sh; print_static_deps'
```

## Smoke test

`./smoke-test.sh <ffmpeg-bin> <fixtures-dir>` verifies, in order:

1. `--enable-gpl` + `--enable-libass` + `--enable-libx264` are reported and
   the build is not nonfree; the exact filters/encoders/muxers/bitstream
   filters OneAsr probes for are present.
2. The original transcription path: every fixture probes for `Duration:`
   and converts to a 16 kHz mono `pcm_s16le` WAV.
3. Subtitle paths over `fixtures/burn.mp4` (640×360 testsrc2 + AAC, 3 s)
   with a real ASS dialogue, using the same command lines as `burn.rs`:
   a burned PNG frame must differ from the plain frame in pixels, the
   preview stream must yield multiple distinct PNG frames, and the hard
   burn must produce a valid MP4 (H.264 video, copied AAC audio, both
   streams decode, source file untouched).
4. No extra dynamic dependencies.

The workflow `prep` job generates the fixtures (including `burn.mp4`) with
a system ffmpeg and passes them to every platform job.
