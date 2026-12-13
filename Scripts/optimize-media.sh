#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUTPUT_DIRECTORY="$ROOT/docs/assets"

usage() {
  cat <<'USAGE'
Usage: Scripts/optimize-media.sh <input.mov>

Produces:
  docs/assets/demo.gif   1080 px wide, 15 fps, palette-optimized, no audio
  docs/assets/demo.mp4   1080 px wide, H.264, yuv420p, +faststart, no audio

Requires ffmpeg: brew install ffmpeg
USAGE
}

fail() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

case "${1:-}" in
  -h|--help)
    usage
    exit 0
    ;;
esac

if [ "$#" -ne 1 ]; then
  usage
  exit 1
fi

INPUT_PATH="$1"

[ -f "$INPUT_PATH" ] || fail "input video not found: $INPUT_PATH"

if ! command -v ffmpeg >/dev/null 2>&1; then
  fail "ffmpeg is required. Install it with: brew install ffmpeg"
fi

mkdir -p "$OUTPUT_DIRECTORY"

GIF_PATH="$OUTPUT_DIRECTORY/demo.gif"
MP4_PATH="$OUTPUT_DIRECTORY/demo.mp4"

printf 'Encoding palette-optimized GIF (1080 px, 15 fps)...\n'
ffmpeg \
  -hide_banner \
  -loglevel error \
  -i "$INPUT_PATH" \
  -filter_complex \
  "[0:v]fps=15,scale=1080:-2:flags=lanczos,split[frames][paletteSource];[paletteSource]palettegen=stats_mode=diff[palette];[frames][palette]paletteuse=dither=bayer:bayer_scale=5[out]" \
  -map "[out]" \
  -loop 0 \
  -an \
  -y "$GIF_PATH"

printf 'Encoding H.264 MP4 (1080 px, faststart)...\n'
ffmpeg \
  -hide_banner \
  -loglevel error \
  -i "$INPUT_PATH" \
  -vf "fps=30,scale=1080:-2:flags=lanczos" \
  -c:v libx264 \
  -preset slow \
  -crf 20 \
  -pix_fmt yuv420p \
  -movflags +faststart \
  -an \
  -y "$MP4_PATH"

[ -s "$GIF_PATH" ] || fail "GIF encoding produced an empty file"
[ -s "$MP4_PATH" ] || fail "MP4 encoding produced an empty file"

printf '\nGenerated media\n'
printf '  GIF: %s (%s)\n' "$GIF_PATH" "$(du -h "$GIF_PATH" | awk '{print $1}')"
printf '  MP4: %s (%s)\n' "$MP4_PATH" "$(du -h "$MP4_PATH" | awk '{print $1}')"
printf '\nUpdate the README demo block to use demo.gif or demo.mp4 when ready.\n'
