#!/bin/sh
# Makes the cars again from car.alea: one model per seed, named for the game.
# Needs alea (https://github.com/sudo-bngz/alea) on the PATH.
#   assets/cars/build.sh          seeds 1 2 3
#   assets/cars/build.sh 7 8 9    other models (town.gd loads cars 1 to 3)
set -e
cd "$(dirname "$0")"
out=$(mktemp -d)
n=1
for seed in ${@:-1 2 3}; do
  alea car.alea --seed "$seed" -o "$out" > /dev/null
  base="$out/car-$(printf '%016x' "$seed")"
  cp "$base.glb" "body-$n.glb"
  cp "$base-1.glb" "body-$n-low.glb"
  cp "$base-2.glb" "wheel.glb"
  n=$((n + 1))
done
rm -r "$out"
