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
of the manual. The steps below are that page applied to this project.

### One-time setup

1. Install OpenJDK 17 and Android Studio (for the Android SDK).
2. In Godot: Editor Settings > Export > Android, set the Java SDK and Android
   SDK paths.
3. Editor > Manage Export Templates > download the templates for your version.
4. On the headset: enable developer mode (from the Meta Horizon phone app,
   which requires a developer account).

### Project setup

5. Project > Install Android Build Template. This creates an `android/`
   folder, which is ignored by git.
6. Recommended: open the Asset Store tab, install "Godot OpenXR Vendors",
   then enable it in Project Settings > Plugins. It adds the Meta-specific
   export options. Since Godot 4.6 it is optional; without it, use the
   Khronos entry in step 7.
7. Project > Export > Add > Android. In the preset:
   - enable **Use Gradle Build**
   - set **XR Mode** to OpenXR
   - under **XR Features**, enable the **Meta** entry (or the Khronos plugin)
   - set a package **Unique Name**, for example `com.yourname.derive`
   - keep **Runnable** enabled
   - in the **Resources** tab, add `*.city` to "Filters to export
     non-resource files", so the real city is part of the build

The export preset is deliberately not committed: it is created by the editor
and contains paths that are specific to your machine.

### Deploy

8. Plug the headset in over USB and accept the "Allow USB debugging" prompt
   inside the headset.
9. Click the remote-deploy button at the top right of the editor (the small
   Android icon). The game builds, installs and starts in the headset. It then
   stays installed under "Unknown sources" in the app library.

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
not been measured on the device yet. If it stutters, in order:

1. Lower `view_radius` on the `Main` node from 10 to 8 or 7. The number of
   chunks grows with the square of the radius.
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
| Black screen in the headset | Meta / Khronos entry not enabled under XR Features |
| Headset not listed for deploy | Developer mode off, or the USB debugging prompt was not accepted |
| Ground appears a second after start | Normal: chunks are generated nearest first |
| Stick does nothing | The default OpenXR action map is expected; delete any `openxr_action_map.tres` that redefines `primary`, `trigger` or `ax_button` |
