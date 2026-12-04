# Roadmap

What Dérive does not do yet, roughly in the order it makes sense to build.

## 1. First run

- Run in Godot on a computer and fix what the first launch reveals.
- Run on the Quest 2 and measure: frame time, draw calls, chunk build time.
- Adjust `view_radius` and the level-of-detail distances to hold 72 fps.

## 2. Underground

The ground is a height field: one height per position. That cannot represent
a cave, an overhang or a tunnel.

A workable approach that keeps the current terrain:

- Keep the height field for the surface everywhere.
- Add cave regions generated from 3D noise and meshed with marching cubes (or
  surface nets), in their own small chunks, only near the player.
- Cut an opening in the surface mesh where a cave reaches it, by skipping the
  ground triangles inside the entrance.
- Give the player a second "floor" function inside cave regions.

Caves are dark, so this step also needs a light the player carries.

## 3. Atmosphere

- Done: day and night, sky, haze, lit windows (see
  [atmosphere.md](atmosphere.md)). Still missing: a lantern for the
  countryside at night, rain, sounds for the flying cars, a way to change
  the hour in the headset.
- Ambient sound that changes with the surroundings (forest, shore, wind at
  altitude). Sound adds a lot to presence in VR for little rendering cost.
- Weather: fog density and colour are already driven from code, so mist and
  overcast are cheap to add.

## 4. A world worth walking

- Roads between neighbouring villages, flattened and coloured like village
  ground. They also give the walker something to follow.
- Rivers flowing from the mountains to the lakes.
- More to find. Standing stones, boulders, broken columns and urns are in
  (see "Stones" in world-generation.md). Still to do: ruins made of several
  pieces, bridges, lone cabins.
- Distinct regions (dry plateau, marsh, birch forest) from an additional
  low-frequency noise layer.

## 5. Comfort and options

- Teleport locomotion and a vignette while moving, for people prone to motion
  sickness.
- An in-headset menu: seed, view distance, turn angle.
- A "return to this place" feature: since the world is deterministic, a place
  is just a seed and two coordinates.
