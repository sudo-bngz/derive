# Towns, cities and roads

Besides villages, the world has **towns** (about ten blocks around a small
place), **cities** (one to two kilometres of streets radiating from great
places) and **country roads** that link them. All of it is computed from the
seed; nothing is stored.

![A city from above: avenues meeting at a place](city-above.jpg)

This runs in Godot 4.7.2 in desktop mode. It has not been tried on a headset.

The towers, signs, lights and colours of a city are described in
[atmosphere.md](atmosphere.md). Most pictures on this page were taken before
that darker look, in daylight: they show the layout, not the present colours.

## Where towns appear

Towns use the same 640 m cell grid as villages (`world_gen.gd`,
`_make_town()`). A cell holds a town, a village, or nothing.

1. With probability `TOWN_CHANCE` (0.32) a cell is a candidate.
2. The centre is placed in the middle 20 % of the cell, so the town and its
   flattened surroundings always fit inside the cell.
3. The site is rejected in the mountains, if the land under any corner of
   the outline is under 1.5 m (water), or if the corners differ by more than
   22 m.

![A small town: four streets from a place with a fountain, and the roads that reach its gates](town.jpg)

With the default seed that gives about one town per 6 km² and one village per
2.6 km².

## Street plans

![A city plan: avenues from two places, side streets, blocks with courtyards](plan.png)

A town is laid out the way old European cities look from above
(`scripts/town_plan.gd`):

1. **An outline.** An irregular convex shape, 1.1 to 1.8 km across for a
   city, about 200 m for a town. A ring street runs just inside it.
2. **Places and avenues.** A city has a great place, usually a second one,
   and six or eight straight avenues radiating from the first (four from the
   second), each running across the whole city to a gate on the outline. A
   town has one small place and four streets. Two more boulevards cross a
   city without passing through a place.
3. **Side streets.** Each piece between the avenues is cut by a straight
   street across its long side, at a right angle to its longest edge (give or
   take four degrees), and the halves are cut again until they are the size
   of a block. Streets therefore end on other streets, and each quarter has
   its own direction.
4. **Blocks.** What is left between the streets: convex polygons, mostly
   four-sided, no two alike. The pointed ends of the blocks around a place
   are cut off, which is what opens the place.

Every street is straight. Avenues are 20 m wide with a planted strip and a
row of trees down the middle; main side streets are 12 m, the others 10 m.

**Buildings follow their block.** Each side of a block gets a row of
buildings whose footprints are cut from the block's own shape: a building's
front is on the street, its sides are shared with its neighbours, and at a
corner the two rows meet along the bisector. Rows are 11 to 13 m deep and
leave a courtyard in the middle; in a tower district they are deep enough to
meet, and the block is solid. A building can be a trapezoid or a triangle
with a cut corner, like a real corner building.

**Places** are paved, with a monument: a triumphal arch on a city's great
place, facing down the first avenue; a column on the second; a fountain in a
town.

**Country roads** now arrive at the gates, so the road from the next town
runs straight into an avenue.

Checked on the start city (164 blocks, 3 139 buildings): every block is
convex and found by position; no building leaves its block or overlaps
another; every one of the 2 923 doors is detected from the sidewalk and none
is blocked; the paths of the cars never touch a block.

What this plan does not have: curved streets, streets of different ages
(a medieval core inside a newer grid), a river, or bridges.

## Industry

![The industrial district of a city](industry.jpg)

Each city has an industrial district: a sector of its edge, where blocks are
three times larger. A third of small towns have one too. A block holds one
of:

| Plant | What stands there |
|-------|-------------------|
| Factory | One great hall that takes the shape of its block, under a saw-tooth roof, with one to three banded chimneys and loading doors |
| Warehouses | Rows of sheds with dock doors and lorries, a small office |
| Tank farm | Storage tanks and silos, a small office |
| Container yard | Rows of container stacks up to four high, a small office |

Factory halls and warehouses can be entered: a shop floor with lines of
machines and a conveyor, plus storage, an office and a break room.

## Cities

A city is a town at another scale (`_make_city()` in `world_gen.gd`). It uses
the same streets, sidewalks, furniture, traffic and walkers; what changes is
the size and the buildings.

![An avenue, with the arch at its end](city-avenue.jpg)

![The great place, from above an avenue](place.jpg)

![A side street](streets.jpg)

| | Town | City |
|---|------|------|
| Size | about 200 m | 1.1 to 1.8 km |
| Blocks | about 10 | 160 to 200 |
| Places | one, with a fountain | one or two, with an arch and a column |
| Cell | one per 640 m cell | one candidate per 4480 m cell, 40 % chance |
| Buildings | 2 to 4 floors | 4 to about 270 floors |

- **Towers** stand around the second place (a business district), with
  some height around the great place too; elsewhere buildings have 4 to 7
  floors, most under a zinc roof. Towers (10 floors and more) step back as
  they rise and have a glazed lobby; the largest blocks of the district
  carry one giant tower each (see [atmosphere.md](atmosphere.md)).
- **A large park** takes one whole piece of the plan near the great place,
  and a few blocks elsewhere are squares with trees and a fountain.
- **Mountains make room**: a city is too large to wait for a naturally flat
  site, so mountain ranges fade out within 440 m of one (`mountain_mask()`).
  The city sits at the average height of the land around it; low parts are
  filled in, so a city next to a lake gets a waterfront.
- Villages and small towns keep out of a city's surroundings.

With the default seed there is one city per 66 km² on average; the nearest is
about 2.3 km from the world origin, and the game starts on one of its avenues.

The plan of a city (outline, streets, blocks) is made at once, in about 15 ms.
The buildings of a block are made the first time something needs them
(`buildings_of()`). Only the blocks around the player have moving cars
(within 190 m) and walkers (within 90 m).

Measured in the city with the default view distance, in desktop mode: about
156 000 triangles and 355 draw calls per frame on an avenue (see
[atmosphere.md](atmosphere.md) for more). That is untested on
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

## The ground

The whole town sits at one height. The terrain mesh is lowered 35 cm under
it, so the ground can never show through the road, and the town ends in a low
step. Around it the land stays flat for 16 m, then returns to its natural
shape over 66 m (220 m around a city).

## What is on a street

Built in `scripts/town.gd`, one side of a block at a time. A side is built
as if it ran along the x axis, then turned into place, so the same code
serves streets at any angle.

| Element | Rule |
|---------|------|
| Street lamps | Every 15 m on the kerb, arm over the road |
| Poles and wires | As in a Japanese street: concrete poles on the kerb of three streets in four (not on avenues), two crossarms, a transformer on some; three wires and a thick cable from pole to pole, and a line down to the fronts. In a real city, along one side of the smaller streets |
| Street trees | Between lamps, around 60 % of blocks; a row down the middle of every avenue |
| Traffic lights | One per block corner, facing the lane that arrives there |
| Road signs | Pedestrian-crossing squares before crossings, some no-entry discs |
| Zebra crossings | One across each side's street, at the downstream corner |
| Centre lines | Dashed, on streets; avenues have a planted strip instead |
| Parked cars | Along every kerb, half of the slots taken, 7 colours, 3 models |
| Benches and bins | Against the facades, on some sides |
| Street name plates | Blue plate on the first building of each row |
| Monuments | An arch, a column or a fountain on each place |

Traffic lights do not change, and signs carry no text.

All of this is appended to the chunk's props surface, like trees and houses,
so a street costs no extra draw call. Each piece belongs to the chunk that
contains its centre; the road surface is the town's outline cut to each
chunk. Detail depends on the chunk's level:

| Level | Drawn |
|-------|-------|
| 0 and 1 | Everything |
| 2 | Roads, sidewalks, buildings and towers without windows, park trees (simplified) |
| 3 | Roads, sidewalks, building volumes |

## What moves

`scripts/town_life.gd` animates cars and walkers without simulating anything:
each one loops around a block, and its position is a function of the clock.

- **Cars** drive in the lane next to their block's kerb, with the block on
  their right, following the block's outline whatever its shape. With
  right-hand traffic that is always the correct lane, every turn is a turn
  around the block's corner, and the paths of cars from different blocks
  never cross. A block has 0 to 2 cars, at about 25 km/h.
- **Walkers** go around their block on the sidewalk, some clockwise and some
  the other way, at slightly different speeds. A block has 1 to 4.

### The cars

![The three car models, and one of the earlier boxes behind](cars.jpg)

![Parked cars in a side street](cars-street.jpg)

The cars are made with alea (`assets/cars/car.alea`, `build.sh`). The body
is a relief seen from above: a field giving the height of the car at each
point, low at the nose, a cabin with sloping glass, shoulders over the
wheels; heights give the colours, white paint up to the beltline and dark
glass above. Each seed is another model (hood, beltline and rear window
vary); the game ships three. The wheel is a small grooved cylinder.

A relief has no underside, so `make_fine_car()` in `town.gd` finishes the
job: it cuts the skirt at the sill and arches it over the wheels, lays the
wheels on their side, and adds headlights, a line of red across the back,
mirrors, hubs and plates. A car is about 1 200 triangles, against 60 for the
boxes used before, so it is used sparingly: up to 10 moving cars within
70 m get the full model; parked cars in the chunk you are in and the ones
around it get the same body with fewer points and plain wheels (about 400
triangles); farther cars are still boxes.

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
| Size of a town or city | `ax` (and `az`) at the top of `build()` in `town_plan.gd`. Keep a city under 880 m from its centre and a town under 120 m, or enlarge `CITY_CELL` / `VILLAGE_CELL` |
| Number of avenues | `spokes` in `build()` |
| Size of blocks | `block_area` in `build()` |
| How regular the side streets are | The `0.07` (angle) and `0.12` (position) in the cutting loop of `build()`. With 0 every quarter is a perfect grid |
| Street widths | `AVENUE`, `STREET`, `LANE` in `town_plan.gd`. `LANE` in `town_life.gd` (where cars drive) assumes streets at least 10 m wide |
| Depth of the rows of buildings, width of lots | `depth`, `lot_min`, `lot_max` in `fill()` in `town_plan.gd` |
| Building heights, roofs, shops | `dress_building()` in `world_gen.gd` |
| Where the towers are | `block.core` in `build()` |
| Wall, shop and tower colours | `TOWN_WALLS`, `SHOP_COLORS`, `TOWER_COLORS` in `world_gen.gd` |
| Industry | `_fill_plant()` in `town_plan.gd`, `dress_plant()` in `world_gen.gd` |
| Parked car density | The `0.5` in `_street_side()` in `town.gd` |
| Traffic and crowd | `block.cars` and `block.walkers` in `build()`; speeds and ranges at the top of `town_life.gd` |
| How far roads reach | `ROAD_REACH` in `world_gen.gd` |
| Road width and banks | `ROAD_HALF`, `ROAD_BANK`, `ROAD_SINK` in `world_gen.gd` |
