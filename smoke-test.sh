#!/usr/bin/env bash
# Smoke-test a built slim ffmpeg binary against real media containers and WAV output specs.
# Usage: ./smoke-test.sh <path-to-ffmpeg> <fixtures-dir>
set -euo pipefail

FFMPEG="${1:?usage: smoke-test.sh <ffmpeg-bin> <fixtures-dir>}"
FIXTURES="${2:?usage: smoke-test.sh <ffmpeg-bin> <fixtures-dir>}"

echo "==> Checking version & license"
VERSION_OUT="$("$FFMPEG" -version)"
echo "$VERSION_OUT"
if echo "$VERSION_OUT" | grep -qiE 'nonfree|--enable-gpl'; then
  echo "ERROR: build is not pure LGPL!" >&2
  exit 1
fi

TMP_OUT="$(mktemp -d)"
trap 'rm -rf "$TMP_OUT"' EXIT

for f in "$FIXTURES"/*; do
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

echo "==> All smoke tests passed!"
