# World generation

All of this lives in `scripts/world_gen.gd`. The world is a pure function of
`(seed, position)`: nothing is saved, and the same place always looks the
same.

## Building blocks

### Noise layers

Six `FastNoiseLite` generators (smooth simplex, fractal), each with its own
seed derived from the world seed:

| Layer | Wavelength | Octaves | Role |
|-------|-----------|---------|------|
| `_n_cont` | 1700 m | 3 | Large-scale relief: where lakes and highlands are |
| `_n_hills` | 260 m | 4 | Rolling hills |
| `_n_detail` | 38 m | 2 | Small bumps, and colour variation |
| `_n_mount` | 2600 m | 2 | Where mountain ranges are |
| `_n_ridge` | 620 m | 4 | Shape of the ridges inside a range |
| `_n_moist` | 900 m | 3 | Moisture: grass colour and forests |

### Grid hash

`_rand(x, z, salt)` returns a uniform number in [0, 1) for an integer grid
cell. It is a hand-written integer hash rather than the engine's, so worlds
stay identical across Godot versions. Different `salt` values give
independent numbers for the same cell.

## Height

`base_height(x, z)`:

```
h = 7 + cont * 30 + hills * 13 + detail * 1.2
m = mountain_mask                       (0 in lowlands, 1 inside a range)
ridge = 1 - |ridge_noise|               (1 along ridge lines)
h += m * 30 + m² * ridge² * 190
```

Water is at height 0. Anything below it is a lake. `height(x, z)` is
`base_height` with the ground flattened around villages (see below).

Figures for the default seed, measured over 16 × 16 km:

| Measure | Value |
|---------|-------|
| Under water | 17 % |
| Median height | 12 m |
| Highest point | 251 m |
| Mountain ranges | about a quarter of the area |
| Above the snow line | 6 % |

## Ground colour

`ground_color()` blends, in this order:

1. Dry grass to green grass, by moisture.
2. Toward dark forest floor where forests grow.
3. Toward pale alpine grass between 70 and 120 m.
4. Toward packed earth inside villages.
5. Sand near the water line, darker lake bed below it.
6. Rock on steep slopes.
7. Snow above 160 m, except on steep faces.

A little noise then varies the brightness so large areas are not flat.

## Villages

The world is divided into 640 m cells. Each cell gets at most one village:

1. With probability `VILLAGE_CHANCE` (0.6) the cell is a candidate.
2. The centre is placed at random, at least 20 % away from the cell border.
3. The candidate is rejected if the centre is under 3 m or over 60 m high, in
   the mountains, or if six points around it differ by more than 10 m or
   touch water.

About one cell in five ends up with a village, one per 2 km² on average.

A village has a radius between 55 and 85 m. Inside 75 % of the radius the
ground is flattened to the centre's height; it blends back to natural terrain
by 150 % of the radius. Because the centre keeps its distance from the cell
border, a village never affects a neighbouring cell, so finding the village
for any position is a single lookup.

Layout: a tower in the middle, then 6 to 14 houses on a sunflower spiral,
which spaces them evenly. Each house faces the centre, give or take, and has
its own size, wall colour and roof height. A village has one main roof colour
with a few exceptions.

## Trees

Each chunk has a 12 × 12 grid of tree cells (5.3 m each). `tree_at(ix, iz)`
decides whether a cell holds a tree:

1. Chance from moisture: 3 % in open land, up to 75 % in dense forest.
2. No tree inside a village, under 1.8 m (beaches, lakes) or above the
   treeline (125 m); they thin out over the last 45 m below it.
3. No tree on slopes steeper than about 40°.

Pines become more likely with altitude, from 8 % at 25 m to 96 % at 80 m;
the rest are broadleaf trees. Size, height, rotation and tint come from the
hash.

The same function serves the chunk builder and the player's collision, so a
trunk you see is a trunk you bump into.

## Stones

`stone_at(ix, iz)` works like `tree_at`, on a coarser grid: `STONE_CELLS` = 2
cells per chunk side (32 m each), at most one stone per cell. A cell is empty
in water, inside a village, and most of the time.

| Kind | Where | How often |
|------|-------|-----------|
| Boulder | Anywhere, more with altitude (from 60 m up to the treeline) and on uneven ground | 5 % of cells in gentle lowland, up to 70 % on rough heights |
| Standing stone | Gentle, open lowland (below 70 m, little forest) | 2 % of those cells |
| Broken column | Same | 1 % |
| Urn | Same | 0.6 % |

![A standing stone, a boulder, a broken column and an urn in the world](stones.png)

Each kind has three models; the hash picks one, its size and its rotation.
Boulders are half buried. The same function gives the player's collision: a
circle of `radius` around each stone.

The models are not built in code like trees. They are GLB files in
`assets/stones/`, made with [alea](https://github.com/sudo-bngz/alea) from
`stones.alea`, where each seed draws another set. `props.gd` reads them once
at start-up into the same kind of template as a tree (a flat-shaded triangle
list with vertex colours), so stones join each chunk's props surface and cost
no extra draw call. `assets/stones/build.sh` makes them again; to add other
shapes, change `stones.alea`, or add a kind in `world_gen.gd` and its file
name in `props.gd`.

## Spawn

`find_spawn()` looks for the village nearest to the world origin, within a
few kilometres, and puts the player just outside it, facing the tower. Without a
village it picks the first dry, gentle spot on a spiral from the origin.

## Reshaping the world

| To change | Edit |
|-----------|------|
| The whole world | `world_seed` on the `Main` node |
| Flatter or hillier lowlands | The `30.0` and `13.0` factors in `base_height()` |
| More or fewer lakes | The `7.0` offset in `base_height()` (higher = less water) |
| How common mountains are | The `0.10` and `0.48` thresholds in `mountain_mask()` |
| Mountain height | The `190.0` factor in `base_height()` |
| More villages | `VILLAGE_CHANCE`, or the rejection limits in `_make_village()` |
| Denser forests | `0.72` in `tree_at()`, or `TREE_CELLS` (also raises the cost) |
| More or fewer stones | The chances in `stone_at()` |
| Other stones | `assets/stones/stones.alea`, then `assets/stones/build.sh` |
| Treeline and snow | `TREELINE`, `SNOWLINE` |
| Colours | The `COL_*` constants |

Two constraints to keep in mind:

- A village's influence (`radius × 1.5`, at most 127.5 m) must fit inside the
  20 % margin of its cell (128 m). If you enlarge villages, enlarge
  `VILLAGE_CELL` too, and keep it a multiple of the chunk size so a chunk
  never spans two cells.
- `TREE_CELL` is derived from the chunk size so tree cells line up with chunk
  borders. Change `TREE_CELLS`, not `TREE_CELL`.
