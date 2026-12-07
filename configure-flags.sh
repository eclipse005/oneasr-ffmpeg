#!/usr/bin/env bash
# Shared FFmpeg ./configure flags for OneAsr slim LGPL builds.
#
# OneAsr only invokes ffmpeg for two operations:
#   1. Probing media duration (`ffmpeg -hide_banner -probesize 5M -analyzeduration 5M -i <input>`)
#   2. Converting audio/video streams to 16 kHz mono 16-bit PCM WAV
#      (`ffmpeg -hide_banner -loglevel error -nostdin -y -i <input> -vn -ac 1 -ar 16000 -c:a pcm_s16le <out.wav>`)
#
# Therefore we start from `--disable-everything`, disable network/ffplay/ffprobe/docs/autodetect,
# and selectively enable only containers, audio decoders, audio resampling filters, `pcm_s16le`
# encoder, and `wav` muxer under pure LGPL (no `--enable-gpl`, no `--enable-nonfree`).

print_ffmpeg_configure_flags() {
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

    # Protocols (local file & stdio pipe)
    --enable-protocol=file
    --enable-protocol=pipe

    # Output format & sample encoder
    --enable-muxer=wav
    --enable-muxer=null
    --enable-encoder=pcm_s16le

    # Audio resampling / channel mixing filter graph
    --enable-filter=aresample
    --enable-filter=aformat
    --enable-filter=anull
    --enable-filter=abuffer
    --enable-filter=abuffersink

    # Container demuxers (audio & video)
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
    --enable-demuxer=mpegps
    --enable-demuxer=mpegts
    --enable-demuxer=mpegvideo
    --enable-demuxer=mxf
    --enable-demuxer=nut
    --enable-demuxer=ogg
    --enable-demuxer=pcm_s16be
    --enable-demuxer=pcm_s16le
    --enable-demuxer=pcm_f32le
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
    --enable-decoder=ra_144
    --enable-decoder=ra_288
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

    # Parsers for stream duration probing & frame boundary detection
    --enable-parser=aac
    --enable-parser=aac_latm
    --enable-parser=ac3
    --enable-parser=amr
    --enable-parser=cook
    --enable-parser=dca
    --enable-parser=flac
    --enable-parser=h264
    --enable-parser=hevc
    --enable-parser=mlp
    --enable-parser=mpeg4video
    --enable-parser=mpegaudio
    --enable-parser=mpegvideo
    --enable-parser=opus
    --enable-parser=sipr
    --enable-parser=vorbis
    --enable-parser=vp8
    --enable-parser=vp9
    --enable-parser=av1
  )
  printf '%s\n' "${flags[@]}"
}
