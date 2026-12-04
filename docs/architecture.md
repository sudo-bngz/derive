# Architecture

Dérive has five scripts and one scene with a single node. Everything visible
is created in code at start-up or generated while you move.

## Overview

```
main.gd ──creates──▶ WorldGen   (world_gen.gd)  pure maths, no nodes
   │                    ▲   ▲
   │                    │   │ height / trees / villages
   ├──creates──▶ Terrain (terrain.gd) ──uses──▶ Props (props.gd)
   │                    ▲
   │                    │ origin_chunk
   └──creates──▶ Player  (player.gd)
```

| Script | Type | Responsibility |
|--------|------|----------------|
| `main.gd` | `Node3D` | Starts OpenXR, builds sky, sun, fog and water, runs the per-frame loop |
| `world_gen.gd` | `RefCounted` | Answers questions about the world at any position. Holds no scene state |
| `terrain.gd` | `Node3D` | Decides which chunks should exist, builds them on threads, shows them |
| `props.gd` | `RefCounted` | Triangle lists for trees and houses, and for the stones read from `assets/stones/` |
| `player.gd` | `XROrigin3D` | Input, movement, collisions, VR rig or desktop camera |

`world_gen.gd` is the single source of truth. The terrain mesh, the height
the player stands on, tree collisions and village walls all come from the
same functions, so they cannot disagree.

## The frame

`main.gd` drives everything from one `_process`, in a fixed order:

1. `player.step(delta)`: read input, move, resolve collisions, follow the
   ground.
2. Re-centre the scene if the player is more than 2048 m from the origin.
3. `terrain.update(head)`: if the player entered a new chunk, recompute which
   chunks are wanted; then install finished chunks.
4. Move the water plane under the player.

Neither the player nor the terrain has its own `_process`, which keeps the
order explicit.

## Chunks

The world is cut into 64 × 64 m chunks, identified by integer coordinates
(`Vector2i`). A chunk is one `MeshInstance3D` with one `ArrayMesh`:

- **Surface 0, the ground**: an indexed grid with smooth normals and vertex
  colours, plus a "skirt" (a short wall hanging from each border).
- **Surface 1, the props**: every tree, house and stone of the chunk merged into one
  non-indexed triangle list. Present only if the chunk has any.

- **Surface 2, the lights**: in a city, the faces of towers and the
  characters of neon signs (see [atmosphere.md](atmosphere.md)).

So a chunk costs one to three draw calls. Surfaces 0 and 1 share one shader
(`shaders/props.gdshader`): flat vertex colours, the haze, and a glow for
what the vertex alpha marks as a light. Surface 2 has its own
(`shaders/lights.gdshader`).

### Levels of detail

The level depends on the distance to the player's chunk, measured in chunks:

| Level | Distance | Ground grid | Quad size | Trees |
|-------|----------|-------------|-----------|-------|
| 0 | up to 1.5 | 32 × 32 | 2 m | Full |
| 1 | up to 3.5 | 16 × 16 | 4 m | Full |
| 2 | up to 6.5 | 8 × 8 | 8 m | Simplified (4 to 8 triangles each) |
| 3 | up to `view_radius` | 4 × 4 | 16 m | None |

Houses are drawn at every level, so villages are visible from far away.

Where two levels meet, their edges do not line up exactly and thin gaps would
show the sky. The skirts hide those gaps without any stitching logic.

When a chunk changes level, the old mesh stays on screen until the new one is
ready, so there is never a hole.

### Lifecycle

```
_retarget()         main thread   list wanted chunks, queue missing ones (nearest first)
   │
_worker()           2 threads     pop a job, build_chunk(), push the result
   │
_apply_finished()   main thread   upload meshes, at most 2.5 ms per frame
   │
_install()          main thread   create the node, free the one it replaces
```

`_retarget()` runs only when the player crosses into another chunk. It
replaces the whole queue, which cancels jobs that are no longer useful. A
result that arrives too late (the player moved on) is dropped in `_install()`.

## Threads

Two worker threads build chunk geometry. They share three structures with the
main thread, all protected by one mutex: the job queue, the "being built"
table and the list of finished results. A semaphore wakes the workers.

What the workers are allowed to touch:

- `WorldGen`: read-only noise generators, plus the village cache, which has
  its own mutex.
- `Props`: tree and stone templates built once at start-up (on the main
  thread, since stones are loaded resources), then only read.
- Their own local arrays.

They never touch a node or the rendering server. Meshes are created on the
main thread from the arrays the workers return.

On exit, `_exit_tree()` sets a quit flag, wakes the workers and waits for
them.

## Player

There is no physics engine. Each frame the player:

1. Computes the wanted horizontal move from the stick (or keys), relative to
   the head's direction.
2. Is pushed out of house walls (oriented boxes) and tree trunks (circles).
   Trees are looked up only for the 3 × 3 tree cells around the player, and
   only when the player changes cell.
3. Reads the ground height from `WorldGen.height()` and eases toward it, or
   falls if well above it.

In VR the node is the `XROrigin3D` (the centre of the play space on the
floor); the headset moves the `XRCamera3D` inside it. Snap turns rotate the
origin around the head so the view turns on the spot.

## Staying precise far away

Rendering uses 32-bit floats, which become visibly imprecise a few tens of
kilometres from the origin. Two things prevent that:

- Chunk vertices are local to the chunk; only the node position is large.
- When the player is more than 2048 m from the scene origin, `main.gd` moves
  the origin: `terrain.shift_origin()` repositions every chunk and the player
  is moved by the same amount. Nothing changes on screen.

World generation always works in absolute coordinates, in 64-bit floats, and
`terrain.origin_chunk` converts between the two. The practical limit is the
noise library, which samples in 32-bit: the terrain keeps its detail for
several hundred kilometres in each direction.

## Rendering choices for the Quest 2

| Choice | Reason |
|--------|--------|
| Compatibility renderer | Godot's recommendation for standalone headsets |
| Vertex colours, no textures | No texture memory, no sampling cost, one material for everything |
| No real-time shadows | Directional shadows are among the most expensive features on mobile GPUs |
| Flat ambient colour instead of sky lighting | Avoids computing sky radiance maps |
| Depth fog ending before the last chunks | Hides chunk loading at the horizon |
| One transparent water plane following the player | A single draw call for all lakes |
