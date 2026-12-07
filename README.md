# oneasr-ffmpeg

Slim, static, pure-LGPL FFmpeg builds for [OneAsr](https://github.com/eclipse005/OneAsr).

[OneAsr](https://github.com/eclipse005/OneAsr) only invokes `ffmpeg` for two operations:

1. Probing media duration (`ffmpeg -hide_banner -probesize 5M -analyzeduration 5M -i <input>`)
2. Extracting & resampling audio to 16 kHz mono `pcm_s16le` WAV (`-vn -ac 1 -ar 16000 -c:a pcm_s16le`)

This repository builds official unmodified FFmpeg source via GitHub Actions with `--disable-everything` and enables only container demuxers, audio decoders, resampling filters, `pcm_s16le` encoder, and `wav` muxer under **LGPL** (no GPL/nonfree code, no `ffplay`, no `ffprobe`, no video encoders, no network protocols).

## Assets

Each release ships the five archives expected by `OneAsr/scripts/ffmpeg-checksums.txt`:

- `ffmpeg-windows-x64.zip` (`ffmpeg.exe`)
- `ffmpeg-linux-x64.zip` (`ffmpeg`)
- `ffmpeg-linux-arm64.zip` (`ffmpeg`)
- `ffmpeg-osx-x64.zip` (`ffmpeg`)
- `ffmpeg-osx-arm64.zip` (`ffmpeg`)

## Triggering a Build / Release

- Push a tag matching `*-lite` (for example `7.1.2-lite`), or run **Build Slim FFmpeg** manually via **Actions -> workflow_dispatch**.
- Updating `OneAsr` afterwards only requires updating `# base-url` in `OneAsr/scripts/ffmpeg-checksums.txt` and running `python3 scripts/verify-ffmpeg-manifest.py --print-manifest`.
