#!/usr/bin/env bash
# Shared FFmpeg ./configure flags for OneAsr builds.
#
# OneAsr invokes this one ffmpeg for:
#   1. Probing media duration (`ffmpeg -hide_banner -probesize 5M -analyzeduration 5M -i <input>`)
#   2. Converting audio/video streams to 16 kHz mono 16-bit PCM WAV
#      (`ffmpeg -hide_banner -loglevel error -nostdin -y -i <input> -vn -ac 1 -ar 16000 -c:a pcm_s16le <out.wav>`)
#   3. Subtitle preview frames: a single burned PNG frame and a continuous
#      PNG preview stream (exact command lines in OneAsr
#      `crates/oneasr-core/src/subtitle/burn.rs`).
#   4. Hard-burning subtitles into a new MP4 (libx264 video, audio copied).
#
# We start from `--disable-everything`, disable network/ffplay/ffprobe/docs/
# autodetect, and selectively enable only what those operations need.
# libx264 is GPLv2+, so the build as a whole is GPL: `--enable-gpl` is
# required and `--enable-nonfree` is forbidden (nonfree code must never be
# linked into a redistributable build).

# Detect normalized OS (linux|darwin|windows) and arch (x64|arm64).
detect_ffmpeg_os() {
  case "${TARGET_OS:-$(uname -s)}" in
    darwin|Darwin) echo "darwin" ;;
    windows|MINGW*|MSYS*|CYGWIN*|UCRT*) echo "windows" ;;
    *) echo "linux" ;;
  esac
}

detect_ffmpeg_arch() {
  case "${TARGET_ARCH:-$(uname -m)}" in
    x64|x86_64|amd64|AMD64) echo "x64" ;;
    arm64|aarch64|ARM64) echo "arm64" ;;
    *) echo "${TARGET_ARCH:-$(uname -m)}" ;;
  esac
}

print_ffmpeg_configure_flags() {
  local plat="${1:-$(detect_ffmpeg_os)}"
  local arch="${2:-$(detect_ffmpeg_arch)}"
  local flags=(
    --disable-everything
    --disable-avdevice
    --disable-postproc
    --enable-ffmpeg
    --disable-ffplay
    --disable-ffprobe
    --disable-doc
    --disable-htmlpages
    --disable-manpages
    --disable-podpages
    --disable-txtpages
    --disable-network
    --disable-autodetect
    --disable-debug
    --enable-small
    --enable-gpl

    # External libraries, built static from pinned sources by build-deps.sh
    # (CI passes their prefix via PKG_CONFIG_PATH / --extra-cflags /
    # --extra-ldflags; enabling the flags alone would link runner libraries).
    --enable-libass
    --enable-libx264
    # PNG (and other zlib users) select zlib; with autodetect off it must be
    # requested explicitly, against the static zlib from build-deps.sh.
    --enable-zlib

    # Protocols (local file & stdio pipe; still no network)
    --enable-protocol=file
    --enable-protocol=pipe

    # Output formats: WAV extraction, MP4 hard-burn output, PNG frames
    # (image2 = single-frame .png files, image2pipe = preview stream).
    --enable-muxer=wav
    --enable-muxer=null
    --enable-muxer=mp4
    --enable-muxer=image2
    --enable-muxer=image2pipe

    # Encoders: WAV samples, AAC (smoke-test source generation), PNG frames.
    # wrapped_avframe is what `-f null` encodes video with (decode checks).
    # libx264 must be enabled as an encoder component too: --enable-libx264
    # alone only turns on the external library feature, and with
    # --disable-everything the encoder itself stays disabled.
    --enable-encoder=libx264
    --enable-encoder=pcm_s16le
    --enable-encoder=aac
    --enable-encoder=png
    --enable-encoder=wrapped_avframe

    # Audio resampling / channel mixing filter graph
    --enable-filter=aresample
    --enable-filter=aformat
    --enable-filter=anull
    --enable-filter=abuffer
    --enable-filter=abuffersink

    # Video filter graph: buffer/sink plumbing plus exactly the filters the
    # subtitle commands use (ass rendering, fps, scale, setpts) and format
    # conversion for the libx264/pix_fmt path.
    --enable-filter=buffer
    --enable-filter=buffersink
    --enable-filter=null
    --enable-filter=format
    --enable-filter=ass
    --enable-filter=pad
    --enable-filter=scale
    --enable-filter=fps
    --enable-filter=setpts

    # Bitstream filters are auto-inserted by the ffmpeg CLI for MP4 paths:
    # decoding H.264/HEVC out of MP4 and copying AAC into MP4 fail without
    # the corresponding _mp4toannexb / aac_adtstoasc filters.
    --enable-bsf=null
    --enable-bsf=extract_extradata
    --enable-bsf=h264_mp4toannexb
    --enable-bsf=hevc_mp4toannexb
    --enable-bsf=aac_adtstoasc

    # Container demuxers (audio & video). The mov demuxer also covers
    # mp4/m4a/3gp, matroska also covers webm; there are no separate
    # mp4/webm demuxer components to enable.
    --enable-demuxer=aac
    --enable-demuxer=ac3
    --enable-demuxer=aiff
    --enable-demuxer=amr
    --enable-demuxer=ape
    --enable-demuxer=asf
    --enable-demuxer=au
    --enable-demuxer=avi
    --enable-demuxer=caf
    --enable-demuxer=dts
    --enable-demuxer=dv
    --enable-demuxer=eac3
    --enable-demuxer=flac
    --enable-demuxer=flv
    --enable-demuxer=ivf
    --enable-demuxer=live_flv
    --enable-demuxer=m4v
    --enable-demuxer=matroska
    --enable-demuxer=mov
    --enable-demuxer=mp3
    --enable-demuxer=mpeg
    --enable-demuxer=mpegts
    --enable-demuxer=mpegvideo
    --enable-demuxer=mxf
    --enable-demuxer=nut
    --enable-demuxer=ogg
    --enable-demuxer=s16be
    --enable-demuxer=s16le
    --enable-demuxer=f32le
    --enable-demuxer=rm
    --enable-demuxer=swf
    --enable-demuxer=tak
    --enable-demuxer=tta
    --enable-demuxer=wav
    --enable-demuxer=wv

    # Audio decoders
    --enable-decoder=aac
    --enable-decoder=aac_fixed
    --enable-decoder=aac_latm
    --enable-decoder=ac3
    --enable-decoder=ac3_fixed
    --enable-decoder=alac
    --enable-decoder=amrnb
    --enable-decoder=amrwb
    --enable-decoder=ape
    --enable-decoder=cook
    --enable-decoder=dca
    --enable-decoder=eac3
    --enable-decoder=flac
    --enable-decoder=g723_1
    --enable-decoder=g729
    --enable-decoder=gsm
    --enable-decoder=gsm_ms
    --enable-decoder=ilbc
    --enable-decoder=mlp
    --enable-decoder=mp1
    --enable-decoder=mp1float
    --enable-decoder=mp2
    --enable-decoder=mp2float
    --enable-decoder=mp3
    --enable-decoder=mp3adu
    --enable-decoder=mp3adufloat
    --enable-decoder=mp3float
    --enable-decoder=mp3on4
    --enable-decoder=mp3on4float
    --enable-decoder=opus
    --enable-decoder=real_144
    --enable-decoder=real_288
    --enable-decoder=ralf
    --enable-decoder=sipr
    --enable-decoder=tak
    --enable-decoder=truehd
    --enable-decoder=tta
    --enable-decoder=vorbis
    --enable-decoder=wavpack
    --enable-decoder=wmalossless
    --enable-decoder=wmapro
    --enable-decoder=wmav1
    --enable-decoder=wmav2
    --enable-decoder=wmavoice
    --enable-decoder='pcm_*'
    --enable-decoder='adpcm_*'

    # Video decoders: the codecs subtitle preview/burning inputs are
    # actually made of (MP4/MKV/MOV/WebM/AVI rips).
    --enable-decoder=av1
    --enable-decoder=ffv1
    --enable-decoder=flv
    --enable-decoder=h263
    --enable-decoder=h264
    --enable-decoder=hevc
    --enable-decoder=mjpeg
    --enable-decoder=mpeg1video
    --enable-decoder=mpeg2video
    --enable-decoder=mpeg4
    --enable-decoder=png
    --enable-decoder=prores
    --enable-decoder=theora
    --enable-decoder=vc1
    --enable-decoder=vp8
    --enable-decoder=vp9
    --enable-decoder=wmv1
    --enable-decoder=wmv2
    --enable-decoder=wmv3

    # Parsers for stream duration probing & frame boundary detection
    --enable-parser=aac
    --enable-parser=aac_latm
    --enable-parser=ac3
    --enable-parser=amr
    --enable-parser=cook
    --enable-parser=dca
    --enable-parser=flac
    --enable-parser=h263
    --enable-parser=h264
    --enable-parser=hevc
    --enable-parser=mjpeg
    --enable-parser=mlp
    --enable-parser=mpeg4video
    --enable-parser=mpegaudio
    --enable-parser=mpegvideo
    --enable-parser=opus
    --enable-parser=png
    --enable-parser=sipr
    --enable-parser=theora
    --enable-parser=vc1
    --enable-parser=vorbis
    --enable-parser=vp8
    --enable-parser=vp9
    --enable-parser=wmv3
    --enable-parser=av1
  )
  # Platform hardware H.264 encoders (runtime driver loading; no nonfree deps).
  case "$plat:$arch" in
    windows:x64)
      flags+=(
        --enable-ffnvcodec
        --enable-nvenc
        --enable-encoder=h264_nvenc
        --enable-amf
        --enable-encoder=h264_amf
        --enable-libvpl
        --enable-d3d11va
        --enable-encoder=h264_qsv
      )
      ;;
    linux:x64)
      flags+=(
        --enable-ffnvcodec
        --enable-nvenc
        --enable-encoder=h264_nvenc
        --enable-libvpl
        --enable-encoder=h264_qsv
      )
      ;;
    linux:arm64)
      flags+=(
        --enable-ffnvcodec
        --enable-nvenc
        --enable-encoder=h264_nvenc
      )
      ;;
    darwin:x64|darwin:arm64)
      flags+=(
        --enable-videotoolbox
        --enable-pthreads
        --enable-encoder=h264_videotoolbox
      )
      ;;
    *)
      echo "ERROR: unsupported target '$plat:$arch'" >&2
      return 1
      ;;
  esac
  printf '%s\n' "${flags[@]}"
}

# Verify a finished FFmpeg configure run did not silently skip required
# components. In FFmpeg 7.1, feature defines (CONFIG_ZLIB) land in
# config.h while component defines (CONFIG_*_ENCODER/_FILTER/_MUXER) land
# in config_components.h, so both headers must be checked. Call from the
# build directory after configure, before make: assert_ffmpeg_config . <os> <arch>
assert_ffmpeg_config() {
  local dir="${1:-.}"
  local plat="${2:-$(detect_ffmpeg_os)}"
  local arch="${3:-$(detect_ffmpeg_arch)}"
  local syms=(
    CONFIG_ZLIB
    CONFIG_LIBX264_ENCODER
    CONFIG_PNG_ENCODER
    CONFIG_AAC_ENCODER
    CONFIG_WRAPPED_AVFRAME_ENCODER
    CONFIG_ASS_FILTER
    CONFIG_PAD_FILTER
    CONFIG_SCALE_FILTER
    CONFIG_MP4_MUXER
    CONFIG_NULL_MUXER
    CONFIG_IMAGE2_MUXER
    CONFIG_IMAGE2PIPE_MUXER
  )
  case "$plat:$arch" in
    windows:x64)
      syms+=(CONFIG_H264_NVENC_ENCODER CONFIG_H264_AMF_ENCODER CONFIG_H264_QSV_ENCODER)
      ;;
    linux:x64)
      syms+=(CONFIG_H264_NVENC_ENCODER CONFIG_H264_QSV_ENCODER)
      ;;
    linux:arm64)
      syms+=(CONFIG_H264_NVENC_ENCODER)
      ;;
    darwin:x64|darwin:arm64)
      syms+=(CONFIG_H264_VIDEOTOOLBOX_ENCODER)
      ;;
    *)
      echo "ERROR: unsupported target '$plat:$arch'" >&2
      return 1
      ;;
  esac
  local sym missing=0
  for sym in "${syms[@]}"; do
    if ! grep -q "^#define $sym 1$" "$dir/config.h" "$dir/config_components.h" 2>/dev/null; then
      echo "ERROR: FFmpeg configure silently skipped $sym" >&2
      missing=1
    fi
  done
  if [[ "$missing" -ne 0 ]]; then
    return 1
  fi
  echo "==> FFmpeg configure result asserts OK ($plat:$arch)"
}
