#!/usr/bin/env bash
# Smoke-test a built GPL ffmpeg binary.
#
# Coverage:
#   1. License/capabilities: the build must report --enable-gpl +
#      --enable-libass + --enable-libx264, must not be nonfree, and must
#      expose the exact filters/encoders/muxers/bsfs the subtitle code in
#      OneAsr (`subtitle/burn.rs`) probes for (ass, scale, fps, setpts,
#      libx264, png, mp4/image2/image2pipe).
#   2. Original transcription path: every fixture is probed for Duration
#      and converted to 16 kHz mono pcm_s16le WAV.
#   3. Subtitle paths over fixtures/burn.mp4 (640x360 testsrc2 + AAC, made
#      by the workflow prep job) with a real ASS dialogue:
#        - burned single frame differs from the plain frame (pixel diff),
#        - continuous preview stream yields multiple distinct PNG frames,
#        - hard burn produces a valid MP4 (H.264 video, copied AAC audio,
#          both streams decode, source file untouched).
#      Frame/stream/burn command lines mirror burn.rs exactly.
#   4. No extra dynamic dependencies: fully static on Linux, system
#      libraries only on macOS, standard Windows DLLs only on Windows.
#
# Usage: ./smoke-test.sh <path-to-ffmpeg> <fixtures-dir>
set -euo pipefail

FFMPEG="${1:?usage: smoke-test.sh <ffmpeg-bin> <fixtures-dir>}"
FIXTURES="${2:?usage: smoke-test.sh <ffmpeg-bin> <fixtures-dir>}"

TMP_OUT="$(mktemp -d)"
trap 'rm -rf "$TMP_OUT"' EXIT

fail() {
  echo "ERROR: $*" >&2
  exit 1
}

# Second-field equality, mirroring burn.rs `line_second_field_is`: a line
# whose flags column is followed by exactly $2. (`contains` would match
# `allpass` for `ass` or `libx264rgb` for `libx264`.)
has_item() {
  # $1 = file with `ffmpeg -<list>` output, $2 = exact name
  awk -v want="$2" '$2 == want { found = 1 } END { exit !found }' "$1"
}

check_items() {
  # $1 = list kind (filters/encoders/...), $2.. = exact names required
  local kind="$1"; shift
  local file="$TMP_OUT/list-$kind.txt"
  "$FFMPEG" -hide_banner "-$kind" > "$file" 2>/dev/null \
    || fail "ffmpeg -$kind failed"
  local name
  for name in "$@"; do
    if ! grep -qx "$name" "$file" && ! has_item "$file" "$name"; then
      fail "missing $kind entry: $name"
    fi
    echo "    OK: $kind has $name"
  done
}

echo "==> Checking version & license (GPL required, nonfree forbidden)"
VERSION_OUT="$("$FFMPEG" -version)"
echo "$VERSION_OUT"
CONFIG_LINE="$(echo "$VERSION_OUT" | grep '^configuration:' || true)"
echo "$CONFIG_LINE" | grep -q -- '--enable-gpl' \
  || fail "build does not report --enable-gpl (libx264 is GPL)"
echo "$CONFIG_LINE" | grep -q -- '--enable-libx264' \
  || fail "build does not report --enable-libx264"
echo "$CONFIG_LINE" | grep -q -- '--enable-libass' \
  || fail "build does not report --enable-libass"
if echo "$VERSION_OUT" | grep -qi 'nonfree'; then
  fail "build reports nonfree code"
fi

echo "==> Checking subtitle capabilities (burn.rs probe parity)"
check_items filters ass scale fps setpts
check_items encoders libx264 png aac pcm_s16le wrapped_avframe
check_items muxers mp4 image2 image2pipe wav
check_items decoders h264 hevc vp8 vp9 av1 mpeg4
# -bsfs prints bare names (one per line); has_item/grep -qx covers it.
check_items bsfs h264_mp4toannexb hevc_mp4toannexb aac_adtstoasc

BURN_SRC="$FIXTURES/burn.mp4"
[[ -f "$BURN_SRC" ]] \
  || fail "missing $BURN_SRC (workflow prep generates it: 640x360 testsrc2 + AAC)"

for f in "$FIXTURES"/*; do
  [[ -f "$f" ]] || continue
  base="$(basename "$f")"
  echo "==> Probing $base"
  PROBE_OUT="$("$FFMPEG" -hide_banner -probesize 5M -analyzeduration 5M -i "$f" 2>&1 || true)"
  if ! echo "$PROBE_OUT" | grep -q "Duration:"; then
    echo "ERROR: failed to probe Duration for $base" >&2
    echo "$PROBE_OUT" >&2
    exit 1
  fi

  out_wav="$TMP_OUT/${base}.wav"
  echo "==> Converting $base -> 16kHz mono pcm_s16le WAV"
  "$FFMPEG" -hide_banner -loglevel error -nostdin -y -i "$f" \
    -vn -ac 1 -ar 16000 -c:a pcm_s16le "$out_wav"

  python3 - "$out_wav" <<'PY'
import sys, wave
path = sys.argv[1]
with wave.open(path, "rb") as w:
    ch = w.getnchannels()
    sr = w.getframerate()
    sw = w.getsampwidth()
    frames = w.getnframes()
assert ch == 1, f"expected 1 channel, got {ch}"
assert sr == 16000, f"expected 16000 Hz, got {sr}"
assert sw == 2, f"expected 16-bit (2 bytes), got {sw}"
assert frames >= 8000, f"expected >= 0.5s audio, got {frames} frames"
print(f"    OK: {ch}ch {sr}Hz {sw*8}bit {frames} frames")
PY
done

echo "==> Subtitle smoke tests over $BURN_SRC"
SRC_HASH_BEFORE="$(python3 -c 'import hashlib,sys;print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$BURN_SRC")"

ASS_PATH="$TMP_OUT/burn.ass"
cat > "$ASS_PATH" <<'ASS'
[Script Info]
ScriptType: v4.00+
PlayResX: 640
PlayResY: 360

[V4+ Styles]
Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
Style: Default,Arial,48,&H00FFFFFF,&H000000FF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,2,0,2,10,10,20,1

[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
Dialogue: 0,0:00:00.50,0:00:02.50,Default,,0,0,0,,BurnSmokeTest
ASS

# Same escaping as burn.rs `ass_filter_arg`: backslashes to slashes, then
# escape quotes and colons, wrap in single quotes.
ass_filter_arg() {
  local raw="${1//\\//}"
  raw="${raw//\'/\\\'}"
  raw="${raw//:/\\:}"
  printf "ass='%s'" "$raw"
}
# On MSYS2, cygpath -m gives ffmpeg.exe a mixed Windows path
# (C:/.../...): an MSYS path embedded in the ass='...' filter string would
# not be converted by the runtime (only whole-path arguments are), and the
# default Git Bash /tmp/... location is unreadable to a native ffmpeg.
ASS_PATH_FOR_FILTER="$ASS_PATH"
if command -v cygpath >/dev/null 2>&1; then
  ASS_PATH_FOR_FILTER="$(cygpath -m "$ASS_PATH")"
fi
ASS_ARG="$(ass_filter_arg "$ASS_PATH_FOR_FILTER")"

echo "==> Single frame: burned vs plain at 1.000s (burn.rs extract_frame_inner)"
"$FFMPEG" -hide_banner -loglevel error -nostdin -copyts -start_at_zero \
  -ss 1.000 -i "$BURN_SRC" -vf "$ASS_ARG" -frames:v 1 -y "$TMP_OUT/burned.png"
"$FFMPEG" -hide_banner -loglevel error -nostdin -copyts -start_at_zero \
  -ss 1.000 -i "$BURN_SRC" -frames:v 1 -y "$TMP_OUT/plain.png"

python3 - "$TMP_OUT/burned.png" "$TMP_OUT/plain.png" <<'PY'
import struct, sys, zlib

def decode_png(path):
    data = open(path, "rb").read()
    assert data[:8] == b"\x89PNG\r\n\x1a\n", f"{path}: not a PNG"
    pos, idat = 8, b""
    w = h = bitdepth = ctype = interlace = None
    while pos < len(data):
        ln = struct.unpack(">I", data[pos:pos+4])[0]
        typ = data[pos+4:pos+8]
        chunk = data[pos+8:pos+8+ln]
        pos += 12 + ln
        if typ == b"IHDR":
            w, h, bitdepth, ctype, _comp, _filt, interlace = struct.unpack(">IIBBBBB", chunk)
        elif typ == b"IDAT":
            idat += chunk
        elif typ == b"IEND":
            break
    assert interlace == 0 and bitdepth == 8, f"unsupported PNG depth={bitdepth} interlace={interlace}"
    bpp = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}[ctype]
    raw = zlib.decompress(idat)
    stride = w * bpp
    out = bytearray()
    prev = bytearray(stride)
    p = 0
    for _y in range(h):
        ft = raw[p]; p += 1
        row = bytearray(raw[p:p+stride]); p += stride
        if ft == 1:
            for i in range(bpp, stride):
                row[i] = (row[i] + row[i-bpp]) & 0xFF
        elif ft == 2:
            for i in range(stride):
                row[i] = (row[i] + prev[i]) & 0xFF
        elif ft == 3:
            for i in range(stride):
                a = row[i-bpp] if i >= bpp else 0
                row[i] = (row[i] + ((a + prev[i]) // 2)) & 0xFF
        elif ft == 4:
            for i in range(stride):
                a = row[i-bpp] if i >= bpp else 0
                b = prev[i]
                c = prev[i-bpp] if i >= bpp else 0
                pp = a + b - c
                pa, pb, pc = abs(pp-a), abs(pp-b), abs(pp-c)
                pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                row[i] = (row[i] + pr) & 0xFF
        elif ft != 0:
            raise AssertionError(f"bad PNG filter {ft}")
        out += row
        prev = row
    return w, h, bpp, bytes(out)

wa, ha, bppa, pa = decode_png(sys.argv[1])
wb, hb, bppb, pb = decode_png(sys.argv[2])
assert (wa, ha) == (wb, hb), f"frame size mismatch {(wa, ha)} vs {(wb, hb)}"
assert bppa == bppb, f"pixel format mismatch bpp {bppa} vs {bppb}"
diff = sum(1 for i in range(0, len(pa), bppa) if pa[i:i+bppa] != pb[i:i+bppa])
print(f"    OK: {wa}x{ha} frames differ in {diff} pixels (subtitle rendered)")
assert diff > 100, f"subtitle barely rendered: only {diff} differing pixels"
PY

echo "==> Continuous preview stream (burn.rs preview_stream_inner)"
STREAM_FILTER="${ASS_ARG},setpts=PTS-STARTPTS,fps=24,scale='min(960,iw)':-2"
# Exactly one printf of the filter string: burn.rs builds the same chain as
# ass,setpts=PTS-STARTPTS,fps=24,scale='min(960,iw)':-2
"$FFMPEG" -v error -nostdin -copyts -start_at_zero -ss 0.000 -i "$BURN_SRC" \
  -an -vf "$STREAM_FILTER" -c:v png -compression_level 1 \
  -f image2pipe pipe:1 > "$TMP_OUT/stream.bin" 2> "$TMP_OUT/stream.log" \
  || { cat "$TMP_OUT/stream.log" >&2; fail "preview stream command failed"; }

python3 - "$TMP_OUT/stream.bin" <<'PY'
import hashlib, struct, sys
data = open(sys.argv[1], "rb").read()
frames = []
pos = 0
while pos < len(data):
    assert data[pos:pos+8] == b"\x89PNG\r\n\x1a\n", f"bad PNG signature at {pos}"
    start = pos
    pos += 8
    while True:
        assert pos + 8 <= len(data), "truncated PNG chunk"
        ln = struct.unpack(">I", data[pos:pos+4])[0]
        typ = data[pos+4:pos+8]
        pos += 12 + ln
        if typ == b"IEND":
            frames.append(data[start:pos])
            break
assert len(frames) >= 3, f"expected >= 3 preview frames, got {len(frames)}"
distinct = {hashlib.sha256(f).hexdigest() for f in frames}
print(f"    OK: {len(frames)} frames, {len(distinct)} distinct")
assert len(distinct) >= 2, "preview stream did not advance (all frames identical)"
PY

echo "==> Hard burn to MP4 (burn.rs burn_mp4)"
"$FFMPEG" -hide_banner -loglevel error -nostdin -y -i "$BURN_SRC" \
  -vf "$ASS_ARG" -c:v libx264 -preset medium -crf 18 -pix_fmt yuv420p \
  -c:a copy -movflags +faststart "$TMP_OUT/burned.tmp.mp4"
mv "$TMP_OUT/burned.tmp.mp4" "$TMP_OUT/burned.mp4"

BURN_PROBE="$("$FFMPEG" -hide_banner -i "$TMP_OUT/burned.mp4" 2>&1 || true)"
echo "$BURN_PROBE" | grep -q "Video: h264" || fail "burned MP4 has no H.264 video stream"
echo "$BURN_PROBE" | grep -q "Audio: aac" || fail "burned MP4 did not copy the AAC audio stream"
"$FFMPEG" -hide_banner -loglevel error -nostdin -y -i "$TMP_OUT/burned.mp4" \
  -map 0:v:0 -f null - || fail "burned MP4 video does not decode"
"$FFMPEG" -hide_banner -loglevel error -nostdin -y -i "$TMP_OUT/burned.mp4" \
  -map 0:a:0 -f null - || fail "burned MP4 audio does not decode"
echo "    OK: burned MP4 is H.264 + copied AAC, streams decode"

SRC_HASH_AFTER="$(python3 -c 'import hashlib,sys;print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$BURN_SRC")"
[[ "$SRC_HASH_BEFORE" == "$SRC_HASH_AFTER" ]] || fail "burn modified the source file"
echo "    OK: source file untouched"

echo "==> Checking for extra dynamic dependencies"
UNAME_S="$(uname -s)"
case "$UNAME_S" in
  Linux)
    if command -v file >/dev/null 2>&1 && file "$FFMPEG" | grep -q "statically linked"; then
      echo "    OK: statically linked ($(file "$FFMPEG"))"
    elif ldd "$FFMPEG" 2>&1 | grep -q "not a dynamic executable"; then
      echo "    OK: ldd reports a static executable"
    else
      ldd "$FFMPEG" 2>&1 || true
      fail "Linux build must be fully static (no dynamic dependencies)"
    fi
    ;;
  Darwin)
    otool -L "$FFMPEG" > "$TMP_OUT/otool.txt"
    bad=""
    while IFS= read -r libpath; do
      case "$libpath" in
        /usr/lib/*|/System/Library/*) ;;
        *) bad="$bad $libpath" ;;
      esac
    done < <(tail -n +2 "$TMP_OUT/otool.txt" | awk '{print $1}')
    [[ -z "$bad" ]] || fail "non-system libraries linked:$bad"
    echo "    OK: only macOS system libraries linked"
    cat "$TMP_OUT/otool.txt"
    ;;
  MINGW*|MSYS*|CYGWIN*)
    objdump -p "$FFMPEG" | grep "DLL Name:" | awk '{print tolower($NF)}' > "$TMP_OUT/dlls.txt"
    cat "$TMP_OUT/dlls.txt"
    bad=""
    while IFS= read -r dll; do
      case "$dll" in
        kernel32.dll|kernelbase.dll|msvcrt.dll|ucrtbase.dll|ntdll.dll|\
        user32.dll|gdi32.dll|advapi32.dll|shell32.dll|ole32.dll|\
        ws2_32.dll|mswsock.dll|bcrypt.dll|secur32.dll|crypt32.dll|\
        api-ms-win-*|ext-ms-win-*) ;;
        *) bad="$bad $dll" ;;
      esac
    done < "$TMP_OUT/dlls.txt"
    [[ -z "$bad" ]] || fail "non-system DLLs linked:$bad"
    echo "    OK: only standard Windows system DLLs linked"
    ;;
  *)
    echo "    WARNING: dynamic dependency check not implemented for $UNAME_S"
    ;;
esac

echo "==> All smoke tests passed!"
