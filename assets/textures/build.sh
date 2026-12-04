#!/bin/sh
# Makes the textures again from textures.alea, named for the game.
# Needs alea (https://github.com/sudo-bngz/alea) and ffmpeg on the PATH
# (ffmpeg only stores the pictures as grey, a third of the size).
#   assets/textures/build.sh        seed 1
#   SEED=7 assets/textures/build.sh another set: other grain, cracks, stains
set -e
cd "$(dirname "$0")"
SEED=${SEED:-1}
out=$(mktemp -d)
alea textures.alea --seed "$SEED" -o "$out" > /dev/null
base="$out/textures-$(printf '%016x' "$SEED")"
ffmpeg -v error -y -i "$base.png" -pix_fmt gray ground.png
n=1
for name in rock asphalt paving concrete brick glass foliage; do
  ffmpeg -v error -y -i "$base-$n.png" -pix_fmt gray "$name.png"
  n=$((n + 1))
done
rm -r "$out"
