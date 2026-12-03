# Towns

Towns are the second kind of settlement, next to villages. A town is a small
street grid with closed blocks of buildings, a park, street furniture, parked
cars, and cars and people that move.

Like the rest of Dérive, a town is computed from the seed and nothing is
stored. Like the rest of the project, **this has not been run in Godot yet**.

## Where towns appear

Towns use the same 640 m cell grid as villages (`world_gen.gd`,
`_make_town()`). A cell holds a town, a village, or nothing.

1. With probability `TOWN_CHANCE` (0.32) a cell is a candidate.
2. The centre is placed in the middle 30 % of the cell, so the town and its
   flattened surroundings always fit inside the cell.
3. The site is rejected in the mountains, if any of nine sample points is
   under 1.5 m (water), or if they differ by more than 22 m.

With the default seed that gives about one town per 5 km² and one village per
2.6 km². The nearest town is about 450 m from the world origin, and the game
now starts at its southern edge, looking up a street.

## Layout

```
 road ─────────────────────────────────────────────
      ┌─sidewalk──────────────┐   ┌───────────────
      │ ┌────┬─────┬───┬────┐ │   │
      │ │    │     │   │    │ │ r │   3 or 4 blocks along x
      │ ├──┐ └─────┴───┘ ┌──┤ │ o │   2 to 4 blocks along z
      │ │  │  courtyard  │  │ │ a │   blocks 42-50 m by 36-46 m
      │ ├──┘ ┌────┬────┐ └──┤ │ d │   roads 10 m kerb to kerb
      │ │    │    │    │    │ │   │   sidewalks 3 m
      │ └────┴────┴────┴────┘ │   │
      └───────────────────────┘   └───────────────
 road ─────────────────────────────────────────────
```

- Streets are aligned with the world axes. A road runs around the whole town.
- Each block is a closed perimeter block: a row of buildings on its north and
  south streets, one building closing each end, a courtyard inside.
- Buildings have 2 to 5 floors (taller near the centre), a zinc roof storey or
  a flat roof, windows on the street side, and half of them a shop front with
  an awning.
- The central block is always a park (lawn, trees, benches, a fountain), and
  a few other blocks are too.

The whole town sits at one height. The terrain mesh is lowered 35 cm under
it, so the ground can never show through the road, and the town ends in a low
step. Around it the land stays flat for 16 m, then returns to its natural
shape over 70 m.

## What is on a street

Built in `scripts/town.gd`, block side by block side:

| Element | Rule |
|---------|------|
| Street lamps | Every 15 m on the kerb, arm over the road |
| Street trees | Between lamps, on the long sides of 60 % of blocks |
| Traffic lights | One per block corner, facing the lane that arrives there |
| Road signs | Pedestrian-crossing squares before crossings, some no-entry discs |
| Zebra crossings | One across each side's road, at the downstream corner |
| Centre lines | Dashed, on every road |
| Parked cars | Along every kerb, half of the slots taken, 7 colours |
| Benches and bins | Against the facades, on some sides |
| Street name plates | Blue plate on the first building of each row |

Traffic lights do not change, and signs carry no text.

All of this is appended to the chunk's props surface, like trees and houses,
so a street costs no extra draw call. Each piece belongs to the chunk that
contains its centre. Detail depends on the chunk's level:

| Level | Drawn |
|-------|-------|
| 0 and 1 | Everything |
| 2 | Roads, sidewalks, buildings without windows, park trees (simplified) |
| 3 | Roads, sidewalks, building volumes |

## What moves

`scripts/town_life.gd` animates cars and walkers without simulating anything:
each one loops around a block, and its position is a function of the clock.

- **Cars** drive in the lane next to their block's kerb, with the block on
  their right. With right-hand traffic that is always the correct lane, every
  turn is a right turn around the corner, and the paths of cars from
  different blocks never cross. A block has 0 to 2 cars, at about 25 km/h.
- **Walkers** go around their block on the sidewalk, some clockwise and some
  the other way, at slightly different speeds. A block has 1 to 4.

They are drawn with `MultiMesh`: one draw call for all cars (each tinted with
its own colour) and one per kind of walker, five in total. Only the town the
player is in or next to is animated.

Limits of this first version:

- Cars ignore traffic lights, crossings, the player and each other. Two cars
  of the same block keep their distance only because they move at the same
  speed.
- Walkers glide with a slight bob; they have no walking animation and never
  cross a road.
- You are not blocked by cars, walkers, lamps or benches, only by buildings.

## Tuning

| To change | Edit |
|-----------|------|
| How common towns are | `TOWN_CHANCE` in `world_gen.gd` |
| Town size | `nx`, `nz` and `bsize` in `_make_town()`. Keep the half width under 125 m, or enlarge `VILLAGE_CELL` |
| Road and sidewalk width | `ROAD_WIDTH`, `SIDEWALK` in `world_gen.gd`. `LANE` in `town_life.gd` assumes a 2 m parking lane and 3 m lanes |
| Building heights | `_make_building()` in `world_gen.gd` |
| Wall and shop colours | `TOWN_WALLS`, `SHOP_COLORS` in `world_gen.gd` |
| Parked car density | The `0.5` in `_street_side()` in `town.gd` |
| Traffic and crowd | `block.cars` and `block.walkers` in `_make_block()`; speeds and limits at the top of `town_life.gd` |
