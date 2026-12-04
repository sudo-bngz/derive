# Real cities

The world is still invented, but the city at its centre can be a real one:
its streets, the outlines of its buildings, its parks and its water come
from OpenStreetMap. What stands on that plan is still the game's own city:
heights where the map has none, tower districts, faces of light, neon,
screens, traffic, steam.

![Monaco, converted: buildings, streets, parks; pink marks the wall of each building that faces a street](real-plan.jpg)

Status: the whole chain works and is tested on **Monaco** (real data,
1 342 buildings), which ships in the repository, and on a 10 × 13 km test
city made by repeating Monaco (24 724 buildings). **Paris has to be fetched
on your computer** (below): the workspace this was written in cannot reach
the OpenStreetMap servers, so neither download route nor Paris's own data
has been tried from here. Nothing has been tried on a headset.

![A street of Monaco in the game](real-street.jpg)

## Getting Paris

```sh
python3 -m pip install shapely mapbox-earcut numpy osmium   # once
python3 tools/osm/fetch.py paris --extract   # downloads Ile-de-France from Geofabrik (about 350 MB), cuts Paris out
python3 tools/osm/convert.py paris           # writes assets/cities/paris.city, about 15 MB
python3 tools/osm/preview.py paris           # optional: a picture of the result (needs Pillow)
```

Then start the game. `real_city` on the `Main` node is `paris` by default;
while `paris.city` is missing the game uses `monaco`. Set it to an empty
text for a world with invented cities only.

The city is cut along its administrative boundary: Paris inside the ring
road, about 10 km across.

There is a second route, without `--extract`: `fetch.py paris` asks the
Overpass API directly, in 36 parts, and needs no `osmium`. The public
Overpass servers are often overloaded and answer with errors 429, 502 or
504; the parts that do arrive are kept in `tools/osm/cache/paris-parts/`,
so running the command again goes on where it stopped. Use it if the
extract route fails.

If you already have an extract, cut the city out of it yourself:
`python3 tools/osm/pbf_to_json.py file.osm.pbf paris 48.8155 2.2241 48.9022 2.4699`.

To add another city, add its box to `CITIES` in `fetch.py`.

When exporting to the Quest, add `*.city` to the export preset's
"Filters to export non-resource files", or the file is left out of the
build.

## What is taken from the map

| From OpenStreetMap | Becomes |
|--------------------|---------|
| Streets you can drive on, and pedestrian streets (not tunnels, footpaths, service lanes) | Roadways of their real shape. Width from the tags `width` or `lanes`, else from the class (14 m for a primary street, 8 m for a residential one) |
| Building outlines | Walls on the real footprint, simplified to 40 cm. Courtyards inside a building are filled in |
| `building:levels`, `height` | The number of floors, where the map has it (a third of Monaco's buildings) |
| Parks, gardens, woods, lawns, cemeteries | Lawn with trees |
| Water (rivers as areas, lakes, basins) | Dark water painted on the ground. Streets that cross it are its bridges |
| The administrative boundary | The edge of the city |

Not taken: the sea (a coastline is not an area: Monaco's harbour is bare
ground), relief (the city is flat), railways and metro, street names,
what each shop really is, monuments' real shapes, bridges and tunnels as
such.

## What the game adds

- **Heights**: a building without floors on the map gets 3 to 7. In **tower
  districts**, about a kilometre across and placed by the world's seed,
  buildings grow with the room they have; a footprint over 1 100 m² can
  become a giant tower of 340 m to 1 km, with screens on its long faces.
  Churches and listed monuments are left alone.
- **Faces**: every wall has windows drawn by the shader, lit at night.
- **Street fronts**: the wall nearest a street gets a door, often a shop
  window with a neon name, sometimes a vertical sign.
- **Doors**: walk into one and you are inside, as in the invented cities
  (flats, shops, offices; a tower has its elevator).
- **Streets**: a dashed line on the larger ones, lamps, manholes with
  steam, parked cars on the smaller ones.
- **Traffic**: cars and walkers follow the real streets from end to end;
  flying cars follow the main ones.
- **The far skyline** and **the map** work as for invented cities.

![The test city at night: real footprints grown into towers](real-night.jpg)

![The map over real streets](real-map.jpg)

## How it fits in the world

The city sits at the centre of the world (0, 0), where you start. Around it
the invented world goes on: the land is flattened under the city, mountains
fade as they approach it, and no invented city, town or village grows where
it stands. Farther away the invented cities are still there.

In the code the real city is a `Town` like the others, with `real` set
(`set_real_city()` in `world_gen.gd`), so flattening, the haze, sound and
the map treat it as a city. Where its content is needed there is a branch:

| File | For a real city |
|------|-----------------|
| `scripts/real_city.gd` | Reads the file one 64 m square at a time; dresses the buildings; answers "what is here" |
| `scripts/real_town.gd` | Builds a chunk's ground, streets, buildings, parks |
| `scripts/town_life.gd` | `_real_life()`: traffic along streets |
| `scripts/player.gd` | Collisions with footprints of any shape |
| `scripts/skyline.gd`, `scripts/map.gd` | Towers from afar, the map |

## The file

Little-endian. Lengths in metres from the city's centre, x east, z south.

| Part | Content |
|------|---------|
| Header | `DRVC`, version (u16), name (32 bytes), latitude and longitude of the centre (2 f64), first square and number of squares in x and z (4 i32), where to start (2 f32), counts of buildings, street pieces, triangles (3 u32), the city's edge as a convex outline (u16 count, then 2 f32 each) |
| Table | For each 64 m square, row by row: offset and size of its data (2 u32) |
| A square | Street pieces: from, to (4 i16, decimetres from the square's corner), width (u8, decimetres), class (u8), a number for the street (u16), where the piece starts on the street and the street's length (2 u16, metres). Buildings: number of points, floors (0 unknown), which wall faces a street (255 none), kind (1 monument), number of roof triangles (5 u8), the points (2 i16 each), the triangles (3 u8 each). Park and water triangles: kind (u8), three points (6 i16) |

A building is stored in the square that holds its centre, a piece of street
(at most 48 m long) in the square that holds its middle, so each belongs to
exactly one chunk.

## Measured

On the 10 × 13 km test city, on a computer:

| | |
|-|-|
| Converting (24 724 buildings) | 12 s |
| File | 3 MB (Paris has about four times as many buildings) |
| Finding every tower for the far skyline, once, on a worker thread | 0.3 s |
| Building a chunk at full detail | 1 to 2 ms |
| Triangles and draw calls in a street | about 76 000 and 318 |

## Limits

- Paris itself is untested, and so is the download.
- A real city is one plan: it does not change with the seed (the tower
  districts do).
- The plan is flat. Montmartre will be as level as the Marais.
- Roads between the real city and the invented towns are missing when the
  city is wide: roads link places whose centres are within 4.2 km.
- Lamps and parked cars are placed from the street's width, which the map
  rarely gives: in a narrow street some may touch a wall.
- Low buildings are plain walls with drawn windows: less detail than the
  invented buildings' fronts (no balconies, awnings or roofs with chimneys).

## Licence of the data

Map data © OpenStreetMap contributors, under the Open Database License.
The `.city` files are derived from it and stay under that licence; the game
prints the credit when it loads a city. If you publish the game, show
"© OpenStreetMap contributors" where players can see it.
