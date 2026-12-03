#!/bin/sh
# Makes the game's sounds again from the .alea files next to this script.
# Needs alea (https://github.com/sudo-bngz/alea) on the PATH, python3 with
# numpy and scipy, and ffmpeg.
#
#   assets/audio/build.sh
#
# Every seed is another edition: change the seeds below (or the .alea files)
# to get other footsteps, other ambiences, other music.
set -e
cd "$(dirname "$0")"
out=$(mktemp -d)
for seed in 1 2 3 4; do
  alea sounds.alea --seed "$seed" -o "$out" > /dev/null
done
for seed in 1 2 3; do
  alea music-country.alea --seed "$seed" -o "$out" > /dev/null
done
for seed in 1 2; do
  alea music-city.alea --seed "$seed" -o "$out" > /dev/null
done
python3 build.py "$out" .
rm -r "$out"
