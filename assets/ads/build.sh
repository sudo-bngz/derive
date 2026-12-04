#!/bin/sh
# Makes the advertisements again from the .alea files next to this script:
# each becomes a sheet of 64 frames (8 by 8, 256 x 144 each) that the game
# plays on the screens of its towers.
# Needs alea (https://github.com/sudo-bngz/alea) and ffmpeg on the PATH.
#
#   assets/ads/build.sh
#
# Every seed is another cut of each film: change SEED to get others.
set -e
cd "$(dirname "$0")"
SEED=${SEED:-1}
out=$(mktemp -d)
for ad in ubik orbital; do
  alea "$ad.alea" --seed "$SEED" -o "$out" > /dev/null
  ffmpeg -v error -y -i "$out/$ad-$(printf '%016x' "$SEED").mp4" -frames:v 1 -vf "tile=8x8" "$ad.png"
done
rm -r "$out"
