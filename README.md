# Dérive

An infinite, procedural landscape to drift through on a Meta Quest 2: plains,
forests, lakes, mountain ranges with snow, villages, towns and cities with
avenues radiating from places, blocks of every shape, industry, traffic and
passers-by, roads between them, buildings to enter, and sound. Day turns to
night; the cities have towers that reach the clouds, neon signs, flying cars
and steam rising from the streets. There is no goal other than walking and
looking.

Built with Godot 4.7 and OpenXR, written in GDScript with a few shaders. No
plugins; the world is computed from a seed. The only textures are the sheet
of characters for the neon signs and the films shown on the towers' screens;
those films, the cars, the stones, the sounds and the music are made with
[alea](https://github.com/sudo-bngz/alea).

![The tower district at night](docs/night-towers.jpg)

![Top-down preview of the default seed, 16 x 16 km](docs/world-preview.png)

*16 × 16 km of the default seed, seen from above. Dots are villages.*

## Status

Early version. It runs in Godot 4.7.2 in desktop mode without script errors.
**It has not been tried on a headset yet**, so VR input and performance on the
Quest 2 are unverified.

## Quick start

1. Install Godot 4.7 (standard build, not .NET).
2. Import this folder (`project.godot`) and press Play.
3. Without a headset the game starts in desktop mode: click to capture the
   mouse, `W A S D` to move (`Z Q S D` on AZERTY), `Shift` to run, `F` to fly
   (you fly where you look; `Space` / `C` go up / down), `M` or `Tab` for the
   map, hold `T` to make the hours pass. `F3` shows the frame rate, `F2`
   changes the quality level, `F4` runs a recorded flight that measures it.

To run it on the headset, see [docs/quest-setup.md](docs/quest-setup.md).

## Controls in the headset

| Input                  | Action                            |
|------------------------|-----------------------------------|
| Left stick             | Walk, relative to where you look  |
| Left trigger           | Run                               |
| Right stick left/right | Snap turn (30°)                   |
| A button               | Toggle flying                     |
| Right stick up/down    | Up / down while flying            |
| B (right), X / Y (left)| Show / hide the map, on your left hand |

Walk into a building's street door to go inside. Houses, buildings, tree
trunks and stones block you. In lakes you wade with your
head above the
water.

## Documentation

| Document | What it covers |
|----------|----------------|
| [docs/quest-setup.md](docs/quest-setup.md) | Running on a computer, exporting to the Quest 2, performance tuning, troubleshooting |
| [docs/architecture.md](docs/architecture.md) | How the code is organised: chunk streaming, threads, levels of detail, rendering choices |
| [docs/world-generation.md](docs/world-generation.md) | How the world is computed from the seed, and how to reshape it |
| [docs/towns.md](docs/towns.md) | Towns, cities and country roads: street plans (places, radial avenues, polygon blocks), buildings, industry, street furniture, traffic and walkers |
| [docs/real-cities.md](docs/real-cities.md) | A real city at the centre of the world, from OpenStreetMap: getting Paris, what is taken from the map, the file format |
| [docs/textures.md](docs/textures.md) | The seven textures made with alea, where each goes, how to make others |
| [docs/atmosphere.md](docs/atmosphere.md) | Day and night, the sky, the haze, giant towers, neon signs, flying cars, steam |
| [docs/interiors.md](docs/interiors.md) | Going inside buildings (flats, shops, offices, malls, factories) and the map |
| [docs/sound.md](docs/sound.md) | Ambiences, footsteps and music, made with alea, and how to make them again |
| [docs/roadmap.md](docs/roadmap.md) | What is missing and how it could be built |

## Project layout

```
project.godot          Engine settings (Compatibility renderer, OpenXR, foveation)
main.tscn              One node; everything else is created in code
scripts/
  main.gd              OpenXR start-up, light, water, per-frame loop
  sky.gd               The hour: sky dome, light, haze
  perf.gd              Frame-rate overlay, quality levels, recorded flight (for the headset)
  skyline.gd           The towers of distant cities
  world_gen.gd         The world as maths: height, colour, trees, villages
  terrain.gd           Chunk streaming on worker threads, levels of detail
  props.gd             Low-poly tree and house geometry; loads the stones
  town_plan.gd         Street plan of a town: places, avenues, blocks, building lots
  town.gd              Streets, buildings, street furniture, parked cars
  real_city.gd         A city read from a map (OpenStreetMap): its file, its buildings
  real_town.gd         Streets, buildings and parks of such a city
  town_life.gd         Moving cars and walkers, flying cars, steam
  interior.gd          Floor plans: rooms, walls, furniture, stairs
  interiors.gd         Entering and leaving buildings, changing floor
  map.gd               The map panel
  audio.gd             Ambiences, footsteps, music
  player.gd            VR rig, locomotion, desktop fallback, collisions
shaders/               Sky, haze, glowing surfaces, tower faces and signs, steam
assets/signs/          The characters of the neon signs (glyphs.png, build.py)
assets/cities/         Real cities, converted from OpenStreetMap (Monaco is included)
tools/osm/             Download a city from OpenStreetMap and convert it
assets/textures/        Ground, rock, asphalt, paving, concrete, brick, foliage, made with alea
assets/cars/           The cars, as GLB, made with alea (car.alea, build.sh)
assets/ads/            Advertisements for the towers' screens, made with alea
assets/stones/         Stones to find, as GLB, made with alea (stones.alea, build.sh)
assets/audio/          Sounds and music, made with alea (*.alea, build.sh)
docs/                  Documentation (ignored by Godot via .gdignore)
```

## Tuning in one minute

Open `main.tscn`, select the `Main` node, and use the Inspector:

- `world_seed`: any integer gives a different world.
- `view_radius`: view distance in 64 m chunks (default 10 = 640 m). The main
  performance knob.
- `real_city`: the real city at the centre of the world (`paris`, once
  fetched; `monaco` until then; empty for none). See docs/real-cities.md.
- `sun_shadows`: off by default, too costly for a Quest 2.
- `start_hour`, `day_minutes`: when the game starts (-1: the real hour) and
  how long a day lasts (24 minutes; 0 stops the clock).
