# Towns, cities and roads

Besides villages, the world has **towns** (a few blocks), **cities** (one to
two kilometres of streets with a core of towers) and **country roads** that
link them. All of it is computed from the seed; nothing is stored.

![A city seen from the air](city-skyline.jpg)

This runs in Godot 4.7.2 in desktop mode. It has not been tried on a headset.

## Where towns appear

Towns use the same 640 m cell grid as villages (`world_gen.gd`,
`_make_town()`). A cell holds a town, a village, or nothing.

1. With probability `TOWN_CHANCE` (0.32) a cell is a candidate.
2. The centre is placed in the middle 30 % of the cell, so the town and its
   flattened surroundings always fit inside the cell.
3. The site is rejected in the mountains, if any of nine sample points is
   under 1.5 m (water), or if they differ by more than 22 m.

With the default seed that gives about one town per 6 km² and one village per
2.6 km².

## Streets that bend

![A city from above: uneven blocks, turned and bent](streets.jpg)

A town is designed on a grid, then deformed, so that no two streets are
parallel and none is straight:

1. **Uneven blocks.** Every column and every row of the grid has its own
   width (plus or minus 30 % in a city).
2. **An angle.** The whole town is turned by a random angle.
3. **A bend.** A smooth displacement (up to about 30 m in a city, 10 m in a
   town) moves every point, with broad curves and smaller wobbles on top. It
   fades to nothing at the town's edge, which stays a rectangle.

Everything about a town (blocks, buildings, doors, cars, walkers) is
described in the straight "grid coordinates" and bent on the way to the
world: `town_to_world()` and `town_to_grid()` in `world_gen.gd`. Roads and
sidewalks are cut into 12 m pieces so they follow the curves; buildings keep
straight walls but become slightly skewed, as in an old town. Collisions,
doors and the map use the inverse of the bend, exact to about a millimetre.

This is a deformed grid, not a plan grown from history: there are no
boulevards cutting diagonally through blocks and no squares where six
streets meet.

## Industry

![The industrial district of a city](industry.jpg)

![A small town with its factory, and the roads that reach it](town.jpg)

Each city has an industrial district: three wide columns of blocks on its
west or east side, over 40 % of its length. A third of small towns have one
industrial block. A block holds one of:

| Plant | What stands there |
|-------|-------------------|
| Factory | One great hall under a saw-tooth roof, one to three banded chimneys with smoke, loading doors, storage tanks |
| Warehouses | One to four sheds with dock doors and lorries |
| Tank farm | Storage tanks and silos, a small office |
| Container yard | Rows of container stacks up to four high, a small office |

Factory halls and warehouses can be entered: a shop floor with lines of
machines and a conveyor, plus storage, an office and a break room.

## Cities

A city is a town at another scale (`_make_city()` in `world_gen.gd`). It uses
the same streets, sidewalks, furniture, traffic and walkers; what changes is
the size and the buildings.

![An avenue in the city core](city-avenue.jpg)

| | Town | City |
|---|------|------|
| Grid | 3-4 by 2-4 blocks | 14-19 by 22-32 blocks |
| Size | up to 250 m | 1.2 to 1.85 km |
| Blocks | about 46 m by 40 m | about 78 m by 46 m, each column and row different |
| Cell | one per 640 m cell | one candidate per 4480 m cell, 40 % chance |
| Buildings | 2 to 5 floors | 3 to about 60 floors |

- **Two clusters of towers**: a large one south of the park and a smaller one
  near the southern end. Height falls off with the distance to them, down to
  3-6 floors at the edges.
- **Towers** (more than 8 floors) step back once or twice as they rise, have
  ribbons of glass on every side, a glazed lobby, and sometimes a spire. In
  the core, blocks have fewer, wider lots and no courtyard.
- **A large park**: three blocks wide, running over about 30 % of the city's
  length. Its blocks are lawns with trees; one in four has a fountain.
- **Mountains make room**: a city is too large to wait for a naturally flat
  site, so mountain ranges fade out within 440 m of one (`mountain_mask()`).
  The city sits at the average height of the land around it; low parts are
  filled in, so a city next to a lake gets a waterfront.
- Villages and small towns keep out of a city's surroundings.

With the default seed there is one city per 66 km² on average; the nearest is
about 2.3 km from the world origin, and the game starts on one of its avenues.

Blocks are created the first time something needs them (`get_block()`), since
a city has several hundred and most are never visited. Only the blocks around
the player have moving cars (2 by 3 blocks each way) and walkers (1 by 2).

Measured in the city with the default view distance, in desktop mode: about
100 000 triangles and 200 to 260 draw calls per frame at street level, twice
that from high above the centre. That is untested on
the Quest 2; if it is too much, lower `view_radius` first.

## Country roads

![A road between two towns](road.jpg)

Roads link towns and cities (`roads_from()` in `world_gen.gd`).

- **Which places are linked**: two settlements are joined when they are less
  than 4.2 km apart and no third settlement is closer to both of them. Every
  place is connected to its natural neighbours, and roads do not cross.
- **The route** leaves each town straight out of the street that points best
  at the other one, then follows a smooth curve with a slight wander. A route
  that would cross a mountain range is dropped.
- **The profile** is the land's height along the route, evened out. Where the
  route crosses a lake, the road stays 1.8 m above the water on a causeway.
- **The ground** is reshaped around the road: a flat bed under the asphalt,
  then a bank that rejoins the natural terrain 22 m away. Trees and stones
  keep off it.
- **The mesh** is a 7 m strip with a dashed centre line, cut into 32 m
  stretches that go into each chunk's props surface. Far chunks draw it
  slightly higher, because their coarse ground could cut through it.

With the default seed: about 0.25 km of road per km², steepest grade 19 %.
A few isolated towns have no road. Villages are not connected yet, and there
is no traffic on country roads.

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
- In a town the central block is always a park (lawn, trees, benches, a
  fountain), and a few other blocks are too.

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
| 2 | Roads, sidewalks, buildings and towers without windows, park trees (simplified) |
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
its own colour) and one per kind of walker, five in total. Only the blocks
around the player are animated.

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
| How common towns and cities are | `TOWN_CHANCE`, `CITY_CHANCE` in `world_gen.gd` |
| City size and block shape | `nx`, `nz` and `bsize` in `_make_city()`. Keep the half width under 925 m, or enlarge `CITY_CELL` |
| Skyline | The two clusters in `_make_block()`, and `boost` in `_make_building()` |
| Tower colours | `TOWER_COLORS` in `world_gen.gd` |
| How far roads reach | `ROAD_REACH` in `world_gen.gd` |
| Road width and banks | `ROAD_HALF`, `ROAD_BANK`, `ROAD_SINK` in `world_gen.gd` |
| Town size | `nx`, `nz` and `bsize` in `_make_town()`. Keep the half width under 125 m, or enlarge `VILLAGE_CELL` |
| Road and sidewalk width | `ROAD_WIDTH`, `SIDEWALK` in `world_gen.gd`. `LANE` in `town_life.gd` assumes a 2 m parking lane and 3 m lanes |
| Building heights | `_make_building()` in `world_gen.gd` |
| Wall and shop colours | `TOWN_WALLS`, `SHOP_COLORS` in `world_gen.gd` |
| Parked car density | The `0.5` in `_street_side()` in `town.gd` |
| Traffic and crowd | `block.cars` and `block.walkers` in `_make_block()`; speeds and limits at the top of `town_life.gd` |
