# Dérive

An infinite, procedural landscape to drift through on a Meta Quest 2: plains,
forests, lakes, mountain ranges with snow, villages, and towns with streets,
traffic and passers-by. There is no
goal other than walking and looking.

Built with Godot 4.7 and OpenXR, written entirely in GDScript. No assets, no
plugins, no textures: the whole world is computed from a seed.

![Top-down preview of the default seed, 16 x 16 km](docs/world-preview.png)

*16 × 16 km of the default seed, seen from above. Dots are villages.*

## Status

First version. The scripts pass a GDScript parser, and the terrain maths and
mesh winding were checked in a separate simulation, but **the project has not
yet been run inside Godot or on a headset**. Expect to fix a few things on the
first launch; Godot's Debugger > Errors panel points at the line.

## Quick start

1. Install Godot 4.7 (standard build, not .NET).
2. Import this folder (`project.godot`) and press Play.
3. Without a headset the game starts in desktop mode: click to capture the
   mouse, `W A S D` to move (`Z Q S D` on AZERTY), `Shift` to run, `F` to fly.

To run it on the headset, see [docs/quest-setup.md](docs/quest-setup.md).

## Controls in the headset

| Input                  | Action                            |
|------------------------|-----------------------------------|
| Left stick             | Walk, relative to where you look  |
| Left trigger           | Run                               |
| Right stick left/right | Snap turn (30°)                   |
| A button               | Toggle flying                     |
| Right stick up/down    | Up / down while flying            |

Houses, buildings, tree trunks and stones block you. In lakes you wade with your
head above the
water.

## Documentation

| Document | What it covers |
|----------|----------------|
| [docs/quest-setup.md](docs/quest-setup.md) | Running on a computer, exporting to the Quest 2, performance tuning, troubleshooting |
| [docs/architecture.md](docs/architecture.md) | How the code is organised: chunk streaming, threads, levels of detail, rendering choices |
| [docs/world-generation.md](docs/world-generation.md) | How the world is computed from the seed, and how to reshape it |
| [docs/towns.md](docs/towns.md) | Towns: street layout, buildings, street furniture, moving cars and walkers |
| [docs/roadmap.md](docs/roadmap.md) | What is missing and how it could be built |

## Project layout

```
project.godot          Engine settings (Compatibility renderer, OpenXR, foveation)
main.tscn              One node; everything else is created in code
scripts/
  main.gd              OpenXR start-up, sky, sun, fog, water, per-frame loop
  world_gen.gd         The world as maths: height, colour, trees, villages
  terrain.gd           Chunk streaming on worker threads, levels of detail
  props.gd             Low-poly tree and house geometry; loads the stones
  town.gd              Streets, buildings, street furniture, parked cars
  town_life.gd         Moving cars and walkers
  player.gd            VR rig, locomotion, desktop fallback, collisions
assets/stones/         Stones to find, as GLB, made with alea (stones.alea, build.sh)
docs/                  Documentation (ignored by Godot via .gdignore)
```

## Tuning in one minute

Open `main.tscn`, select the `Main` node, and use the Inspector:

- `world_seed`: any integer gives a different world.
- `view_radius`: view distance in 64 m chunks (default 10 = 640 m). The main
  performance knob.
- `sun_shadows`: off by default, too costly for a Quest 2.
