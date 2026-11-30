#!/bin/sh
# Makes the stones again from stones.alea: one set per seed, named for the game.
# Needs alea (https://github.com/sudo-bngz/alea) on the PATH.
#   assets/stones/build.sh          seeds 1 2 3
#   assets/stones/build.sh 4 5 6    other sets (props.gd loads sets 1 to 3)
set -e
cd "$(dirname "$0")"
out=$(mktemp -d)
for seed in ${@:-1 2 3}; do
  alea stones.alea --seed "$seed" -o "$out" > /dev/null
  base="$out/stones-$(printf '%016x' "$seed")"
  cp "$base.glb" "menhir-$seed.glb"
  cp "$base-1.glb" "boulder-$seed.glb"
  cp "$base-2.glb" "column-$seed.glb"
  cp "$base-3.glb" "urn-$seed.glb"
done
rm -r "$out"
