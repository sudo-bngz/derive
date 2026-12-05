# Running Dérive

## On a computer (no headset)

The project falls back to a normal window when no OpenXR headset is found, so
you can work on the world without putting the Quest on. This is also the only
way to run it on macOS, which has no OpenXR runtime.

1. Install Godot 4.7, standard build.
2. Import the folder and press Play (F5, or Cmd+B on macOS).

| Input            | Action                                      |
|------------------|---------------------------------------------|
| Click            | Capture the mouse (Esc releases it)         |
| Mouse            | Look                                        |
| `W A S D`        | Move. Physical keys, so `Z Q S D` on AZERTY |
| `Shift`          | Run (or fly faster)                         |
| `F`              | Toggle flying. You fly where you look       |
| `Space` / `C`    | Up / down while flying                      |
| `M` or `Tab`     | Show / hide the map                         |

Flying is the fastest way to inspect the terrain: 28 m/s, 70 m/s with Shift.
Look down and move forward to descend; press `F` again to drop to the ground.

## On the Quest 2

The reference is Godot's own page, "Deploying to Android", in the XR section
of the manual. Since Godot 4.6 the Meta plugin is optional: Godot builds a
Quest app directly, and the repository has the export preset ready.

### On the Mac, once

1. **Java**: `brew install openjdk@17`. Its path is then
   `/opt/homebrew/opt/openjdk@17` (Apple Silicon).
2. **Android SDK**: install Android Studio, open it once and let it download
   the SDK. Its path is `~/Library/Android/sdk`. In Android Studio's SDK
   Manager, check that "Android SDK Platform-Tools" and "Android SDK
   Build-Tools" are installed.
3. **In Godot**: Editor > Editor Settings > Export > Android: set **Java SDK
   Path** and **Android SDK Path** to the two paths above. Godot creates the
   debug signing key by itself.
4. **Export templates**: Editor > Manage Export Templates > Download and
   Install (about 1 GB, for 4.7.2).

### On the headset, once

5. Enable developer mode: in the Meta Horizon app on your phone, Menu >
   Devices > your Quest > Headset settings > Developer mode. Meta asks you
   to create a (free) developer organisation the first time.
6. Plug the Quest into the Mac with a USB-C cable that carries data, put the
   headset on and accept **Allow USB debugging** (tick "Always allow").

### Every time

7. Project > Export: the **Meta Quest** preset is already there. It should
   show no red error once steps 1 to 4 are done. Nothing to change.
8. Close that window and click the small Android icon at the top right of
   the editor (remote deploy). The first build takes a minute or two; the
   game then starts in the headset and stays in the library under
   "Unknown sources".

To build a file instead: Project > Export > Export Project, which writes
`build/derive.apk`; install it with `adb install -r build/derive.apk`.

### What the preset contains

`export_presets.cfg`: Android, arm64, XR Mode **OpenXR**, package
`com.sudobngz.derive`, the real cities (`*.city`) included, the test
scripts and tools left out. No Gradle build and no plugin. It holds no
passwords: Godot keeps signing details in the editor settings.

If the game opens flat in a window inside the headset, or stays black, take
the longer route of Godot's page: Project > Install Android Build Template,
install "Godot OpenXR Vendors" from the Asset Store, enable it, and in the
preset turn on **Use Gradle Build** and the **Meta** entry under XR
Features.

## Measuring on the headset

The game carries its own measuring tools (`scripts/perf.gd`):

| | Headset | Computer |
|-|---------|----------|
| Show or hide the overlay | Click the left stick | F3 |
| Change the quality level | Click the right stick | F2 |
| Recorded flight | Hold the left stick 2 s | F4 |

**The overlay** sits on the right wrist: frames per second, frame time and
the worst frame of the last half second, draw calls, triangles, chunks,
video memory, quality level.

**Quality levels**, switched instantly, kept for the next start:

| Level | Sees | Textures | Anti-aliasing | Distant towers |
|-------|------|----------|---------------|----------------|
| Low | 384 m | off | off | off |
| Medium (default on the Quest) | 512 m | on | 2x | on |
| High (default on a computer) | 640 m | on | 2x | on |

**The recorded flight** measures five views at 22:00, always the same, from
the starting point: the street ahead, the street behind, walking down the
street, 120 m above the roofs, 420 m above the city. It ignores the first
2 seconds of each view (loading), measures 6, then brings you back. The
results stay on the overlay: take a photo of them with the Quest (Meta
button, then the camera icon), or read them on the Mac with
`adb logcat -s godot`. They are also written to `user://benchmark.txt`.

The Quest 2 shows 72 frames per second: a frame has 13.9 ms. A line
reading 72 fps with 95 % of frames under 14 ms is smooth; under about 60 fps
it will feel jerky.

## Settings already applied

These live in `project.godot`:

| Setting | Value | Why |
|---------|-------|-----|
| Renderer | Compatibility (OpenGL) | The one Godot recommends for standalone headsets |
| MSAA 3D | 2x | Cheap on the Quest's tile-based GPU, and edges shimmer badly in VR without it |
| OpenXR | enabled, XR shaders enabled | Required for VR |
| Foveation | level high, dynamic | Renders the edge of the view at lower resolution |
| OpenXR start-up alert | off | No error popup when starting without a headset |
| ETC2/ASTC import | on | Required by the Android export |

## Performance

The Quest 2 targets 72 frames per second, about 13.8 ms per frame. This has
not been measured on the device yet. If it stutters, first try the Low
quality level (right stick). Beyond that, in order:

1. Lower `view` in `LEVELS` at the top of `scripts/perf.gd`. The number of
   chunks grows with the square of it.
2. In `scripts/terrain.gd`, lower the first values of `LOD_LIMIT` so fewer
   chunks use the detailed ground and full trees.
3. In `scripts/world_gen.gd`, lower `TREE_CELLS` (trees per chunk side).
4. In `project.godot`, set `anti_aliasing/quality/msaa_3d` to 0.

To see where time goes, use Debugger > Monitors (draw calls, primitives,
frame time) with the game running in the headset from the editor.

## Troubleshooting

| Symptom | Likely cause |
|---------|--------------|
| Script error at start-up | Check the Godot version (4.7 or later), then open Debugger > Errors and report the line |
| Game opens flat in a window inside the headset | XR Mode is not OpenXR in the export preset |
| Black screen in the headset | Take the longer route above: Android build template, OpenXR Vendors plugin, Meta entry under XR Features |
| Red errors in the Meta Quest preset | Java or Android SDK path not set, or export templates not installed (steps 1 to 4) |
| Headset not listed for deploy | Developer mode off, or the USB debugging prompt was not accepted |
| Ground appears a second after start | Normal: chunks are generated nearest first |
| Stick does nothing | The default OpenXR action map is expected; delete any `openxr_action_map.tres` that redefines `primary`, `trigger` or `ax_button` |
