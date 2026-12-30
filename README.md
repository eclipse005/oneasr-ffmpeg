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
4. Hard-burning subtitles into a new MP4 — `ass` + `pad`/`scale` filter +
   platform H.264 hardware encoder (`h264_nvenc` / `h264_qsv` / `h264_amf` /
   `h264_videotoolbox`) with `libx264` fallback (`-preset medium -crf 18 -pix_fmt yuv420p`),
   audio copied (or transcoded to AAC), `+faststart` (see `crates/oneasr-core/src/subtitle/burn.rs`)

This repository builds official, unmodified FFmpeg source with
`--disable-everything` and enables only the containers, decoders, filters,
bitstream filters, encoders and muxers those operations need, plus
`--enable-libass`, `--enable-libx264`, `--enable-filter=pad`, and per-platform
H.264 hardware encoders (runtime driver loading only; no bundled GPU drivers).
No network protocols (local `file` and `pipe` only), no `ffplay`, no `ffprobe`,
no hardware decoding.

| Platform | Hardware H.264 encoders | Runtime linkage |
| --- | --- | --- |
| Windows x64 (`UCRT64`) | `h264_nvenc`, `h264_qsv`, `h264_amf` | static third-party libs; standard Windows system DLLs only |
| Linux x64 (`ubuntu:22.04`) | `h264_nvenc`, `h264_qsv` | hybrid-static: third-party libs static; glibc `<= 2.35` base libs dynamic so `dlopen()` loads GPU drivers |
| Linux arm64 (`ubuntu:22.04`) | `h264_nvenc` | hybrid-static: third-party libs static; glibc `<= 2.35` base libs dynamic |
| macOS arm64 / x64 | `h264_videotoolbox` | static third-party libs; Apple system frameworks only |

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
plus `--pkg-config-flags=--static`, so `libass.a` / `libx264.a` / `libvpl.a`
(and their private dependencies) are linked in, and each job asserts the
resulting `config.h` and `config_components.h` actually enabled the required
components instead of silently skipping them. Linux builds in an
`ubuntu:22.04` container (glibc 2.35 hybrid-static: third-party libs static,
only glibc base libs dynamic so `dlopen()` loads user GPU drivers). The smoke
test enforces platform dynamic-dependency allowlists (glibc base allowlist +
`GLIBC_ <= 2.35` on Linux, system frameworks/libs only on macOS, standard
Windows system DLLs only on Windows).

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
| nv-codec-headers | n12.1.14.0 | github.com/FFmpeg/nv-codec-headers (MIT, header-only) |
| amf | v1.4.35 | github.com/GPUOpen-LibrariesAndSDKs/AMF (MIT, header-only, Windows x64) |
| libvpl | v2.13.0 | github.com/intel/libvpl (MIT, static dispatcher, Windows/Linux x64) |

## Assets

Each `*-gpl` release ships the five archives (each containing a single
`ffmpeg` binary), with the same names and platforms as before:

- `ffmpeg-windows-x64.zip` (`ffmpeg.exe`)
- `ffmpeg-linux-x64.zip` (`ffmpeg`)
- `ffmpeg-linux-arm64.zip` (`ffmpeg`)
- `ffmpeg-osx-x64.zip` (`ffmpeg`)
- `ffmpeg-osx-arm64.zip` (`ffmpeg`)

## Triggering a Build / Release

- Push a tag matching `X.Y.Z[-rN]-gpl` (for example `7.1.2-r2-gpl` — the FFmpeg
  version is the leading `X.Y.Z`): this builds and publishes a new GitHub
  Release and refuses to overwrite an existing tag.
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

Prerequisites per platform: a C/C++ toolchain (`clang` on macOS, MSYS2
`UCRT64` GCC on Windows, `ubuntu:22.04` `build-essential` on Linux — see
`build.yml`), `cmake`, `ninja`, `pkg-config`, `gperf` (fontconfig build,
Linux), `nasm` on x86_64, `curl`, `make`, `xz`/`bzip2` for the tarballs.

```sh
# 1. Static dependency tree (pinned + SHA-256 verified)
bash ./build-deps.sh "$PWD/deps-install" "$PWD/deps-build"

# 2. FFmpeg (official tarball, GPG/SHA-256 verification as in build.yml)
source ./configure-flags.sh
mapfile -t FLAGS < <(print_ffmpeg_configure_flags)   # bash 4+; macOS: array loop as in build.yml
export PKG_CONFIG_LIBDIR="$PWD/deps-install/lib/pkgconfig:$PWD/deps-install/usr/lib/pkgconfig"
unset PKG_CONFIG_PATH
../src/configure \
  --pkg-config-flags=--static \
  --extra-cflags="-I$PWD/deps-install/include" \
  --extra-ldflags="-L$PWD/deps-install/lib" \
  "${FLAGS[@]}"
make -j ffmpeg
```

Platform notes (all in `build.yml`): Linux builds inside `ubuntu:22.04` via
`linux-build.sh` (`--cc=gcc --ld=g++ -static-libgcc -static-libstdc++`,
glibc `<= 2.35` base libs dynamic, `libstdc++.a` symlinked into
`deps-install/lib`); macOS adds `-mmacosx-version-min` (11.0 on arm64, 10.15
on x64) plus `MACOSX_DEPLOYMENT_TARGET` to dependency and FFmpeg flags and
`-lc++`; Windows builds under MSYS2 `UCRT64` with `-static` and `-lstdc++`.
Each platform job writes the stripped executable and zip sizes (MiB) to the
GitHub Actions step summary.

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
