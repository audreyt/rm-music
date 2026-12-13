#!/bin/bash
# Convert audio files into the player's format: raw PCM, S16_LE, 48 kHz, stereo.
# Output names are "NN Title.pcm" (the player sorts by name and strips the number).
#   scripts/convert-music.sh OUT_DIR file1.flac file2.mp3 ...
# Optionally write one line to OUT_DIR/album.txt; Now Playing shows it under the title.
set -euo pipefail
out=$1; shift
mkdir -p "$out"
n=0
for f in "$@"; do
  n=$((n + 1))
  title=$(basename "${f%.*}" | sed 's/^[0-9]*[ ._-]*//')
  ffmpeg -nostdin -loglevel error -y -i "$f" -f s16le -acodec pcm_s16le -ar 48000 -ac 2 \
    "$out/$(printf '%02d' $n) $title.pcm"
  echo "$(printf '%02d' $n) $title"
done
