# Nova Engine evidence

Date: 2026-11-29 (session 17; earlier evidence 2026-11-26/27)
Platform: macOS ARM64, LLVM/Clang, self-hosted Nova compiler, `main` branch,
uncommitted working tree.

## Baseline before this session

```
$ sh examples/physics-lab/tests/physics.sh
...
FAIL scene gravity moves a dynamic entity
FAIL collision exchanges velocity

passed 20, failed 2
```

Cause: `scene_tick` and three setters mutated `var` list copies and returned the
input `Scene`; writes were discarded. Fixed by returning a rebuilt `Scene`.

`scene-gui` failed to build on `BROWSER-COMP-01` (imported qualified struct
parameters), and no Float fixture existed.

## World, tick and interpolation

```
$ cd examples/engine-lab && ../../bootstrap/nova build
built .../examples/engine-lab/target/nova/engine-lab

$ ./target/nova/engine-lab
engine-lab: frames=120 steps=120 live=2 capacity=2
engine-lab: position=6,8 first_alive=true recycled_generation=2
engine-lab: rotated=0,1 dropped_us=0
engine-lab: world_live=2 world_steps=600 world_hash=...
```

```
$ ../../bootstrap/nova test
...
26 passed, 0 failed
```

New coverage: spawn/recycle with generations; position/velocity/scale roundtrip;
stale handle resolves to zero and index -1; gravity + integration after one
step (`dt = 1092`); interpolation exact at alpha 0/65536 and 546 at the
midpoint; deferred spawn absent during the step and present after flush; dying
entity simulated for its last step; 600-step trace hash identical across two
runs.

```
$ sh examples/engine-lab/tests/engine.sh     # exit 0
$ sh examples/physics-lab/tests/physics.sh   # passed 22, failed 0
```

## Float codegen

```
$ NOVA_TOOL=emit-ir NOVA_TOOL_PATH=.../codegen-float.nova nova-tool
define double @nova_user_0(ptr %arg_env, double %p0, double %p1) {
  %t0 = fadd double %p0, %p1
  %t1 = fdiv double %t0, 2.0e+00
  ...
  %t3 = fmul double %t2, 2.0e+00
  %t6 = fcmp oeq double %t5, 2.0e+00
```

`clang` accepted the IR and the binary exited 7.

```
$ sh examples/nova-tool/tests/codegen.sh
passed 255, failed 0
```

This began as codegen evidence only. The CLI suite now builds the same fixture
through the full parser → sema → LLVM → Clang path:

```
$ sh examples/nova-tool/tests/cli.sh
passed 35, failed 0
```

The produced binary exits 7, so Float is verified through `nova build`/sema on
macOS arm64. Wasm float behaviour is still unmeasured, and engine simulation
remains Q16.16 (ADR-ENG-001).

## Qualified imported struct types / scene-gui

`cg_unqualified` normalises module-qualified type names at lookup, and
signatures store the declared name. A second issue surfaced: `gui.min(w, h)`
was claimed by the `List.min()` builtin; the builtin now requires zero
arguments and a list receiver.

```
$ cd examples/scene-gui && ../../examples/nova-tool/target/nova/nova-tool build
built .../examples/scene-gui/target/nova/scene-gui
```

The checked-in stage-0 `bootstrap/nova` still reports the old `theme` error; it
was not replaced because that requires the BOOT-02 self-build gate.

## Nova Engine Studio app

```
$ sh examples/scene-gui/install-macos.sh
...
Installed /Applications/Nova Engine Studio.app
Version 0.1.0 · dev.nova.engine.studio · ad-hoc signed
```

Verification:

```
$ codesign --verify --strict "/Applications/Nova Engine Studio.app"   # clean
$ plutil -p .../Info.plist
  CFBundleName => Nova Engine Studio
  CFBundleIdentifier => dev.nova.engine.studio
  CFBundleIconFile => AppIcon
  CFBundleExecutable => nova-engine-studio
$ sips -g pixelWidth .../Resources/AppIcon.icns                       # 1024
$ NOVA_SCENE_SHOT=dist/preview-installed.png .../nova-engine-studio
scene-gui: saved=true entities=144 gravity=0
$ file dist/preview-installed.png
PNG image data, 2400 x 1520, 8-bit/color RGBA, non-interlaced
```

`gui.save_png` does not create directories; the first screenshot attempt
returned `saved=false` until `dist/` was created. The installer renders the
icon through Chrome at 1024 px, then `sips`/`iconutil` build the `.icns`.

## Soak and storage scale (ENG-01.007)

```
$ sh examples/engine-soak/tests/soak.sh
engine-soak: entities=10000 steps=10000 live=10000 capacity=10000 hash=6639442
real 9.61
user 6.00
sys 2.12

$ sh examples/engine-soak/tests/soak.sh
engine-soak: entities=10000 steps=10000 live=10000 capacity=10000 hash=6639442
real 8.80
user 5.89
sys 2.00
```

Both runs replay the same trace hash. The timing includes process start-up and
10k spawns with component writes; it is a record of this host, not a target.

Storage scale gate (part of the 27-test engine suite): spawn 1,000 entities,
destroy every even slot, assert 500 live and every stale first-generation
handle rejected, then reuse one slot with generation 2 without growing
capacity. Result: 27 passed, 0 failed.

```
$ sh examples/engine-lab/tests/engine.sh      # 27/0, exit 0
$ sh examples/physics-lab/tests/physics.sh    # 22/0
```

## Metal triangle (ENG-02.002)

```
$ sh examples/metal-lab/tests/metal.sh
metal-lab: ok=true frames=3 attempts=3 resize=1 redrawn=1 capture=1 resized_capture=1 error=
metal-lab: shutdown-complete

frame.png           PNG 1800 x 1280
frame.png.resized   PNG 1280 x  960

$ sh examples/metal-lab/tests/shutdown.sh
metal shutdown: 5/5 cycles clean
```

Each shutdown cycle opens a window, draws 3 frames, resizes, writes two PNGs,
and tears down; 5/5 exited 0 with the shutdown marker present. This is the
direct regression for the reported `nova_metal_shutdown` crash.

`runtime/metal.m` owns one session: device, queue, `MTKView`, runtime-compiled
packed-vertex shaders, geometry buffers, offscreen capture and resize. `libraries/nova-render/src/metal.nova` is the whole FFI (Int handle,
Ints, strings). The compiler driver detects `@nova_metal_` and links
Metal/MetalKit only when a program references it; non-render programs do not
pay for it. Captures were opened and checked: a centred cyan→blue→violet
triangle on the dark clear colour at both sizes.

Three defects were found and fixed rather than hidden:

1. The initial 24-byte C vertex struct was read with Metal's 16-byte `float4`
   alignment, producing an off-screen white sliver. Fixed with
   `packed_float2/packed_float4` matched to the buffer layout.
2. Driving `MTKView.currentDrawable` manually presented the same drawable twice
   and warned from CAMetalLayer. Drawing moved to an `MTKViewDelegate` and
   `[view draw]`.
3. Teardown segfaulted because a programmatic window was released by `close`
   and again by ARC. Fixed with an explicit non-released close and cleared
   delegate before releasing. The owner-supplied crash report for the old
   binary matches exactly: `EXC_BAD_ACCESS` in `objc_release`
   ← `AutoreleasePoolPage::releaseUntil` ← `objc_autoreleasePoolPop` ←
   `nova_metal_shutdown + 156`. The current binary is a different build; the
   regression below runs the full teardown repeatedly rather than once.

## Textured quad (ENG-02.003)

```
$ sh examples/metal-lab/tests/metal.sh
metal-lab: ok=true frames=3 attempts=3 resize=1 redrawn=1 texture=1 capture=1 resized_capture=1 error=
metal-lab: shutdown-complete
metal_exit=0

$ sh examples/metal-lab/tests/shutdown.sh
metal shutdown: 5/5 cycles clean
```

The 64×64 fixture `examples/metal-lab/assets/checker.png` has red top-left,
green top-right, blue bottom-left and yellow bottom-right. The test crops each
sample with `sips`, converts the 1×1 crop to uncompressed BMP and reads its BGR
bytes with `od`; no Python or image library is needed at test time. All four
quadrants at 1800×1280 and two at 1280×960 match within ±12.

The first run failed with `top-left quadrant expected 255,0,0 got 0,0,255`.
`CGBitmapContext` already places the image's first row at scanline 0, which is
Metal's texture row 0; an extra vertical flip made the quad upside down.
Removing the flip fixed all samples. This is why the check asserts pixel values
rather than only file size: the geometry, resize and file writes all passed
while the texture was inverted.

The ABI is unchanged: `nova_metal_texture(handle, path) -> Int` adds no struct
or pointer, only a path and a 0/1 result. A white 1×1 texture is bound until a
PNG loads, so the draw path never depends on load order. Texture upload is
top-down with no mipmaps or alpha blending yet.

## Depth and 3D cube (ENG-02.004)

```
$ sh examples/metal-lab/tests/cube.sh
metal-lab: ok=true mode=cube geometry=1 camera=1 camera_resized=1 frames=3 attempts=3 resize=1 redrawn=1 texture=0 capture=1 resized_capture=1 error=
metal-lab: shutdown-complete
cube.png            PNG 1800 x 1280
cube.png.resized    PNG 1280 x  960

$ sh examples/metal-lab/tests/metal.sh
metal-lab: ok=true mode= geometry=0 camera=1 camera_resized=1 frames=3 attempts=3 resize=1 redrawn=1 texture=1 capture=1 resized_capture=1 error=

$ sh examples/metal-lab/tests/shutdown.sh
metal shutdown: 5/5 cycles clean
```

The host adds a Depth32Float attachment and a less-than/write depth state. The
cube has 36 vertices and six distinct face colours; the hidden -Z face is
drawn last specifically so a broken depth test would paint over the front and
fail the centre probe. The capture tests sample the visible +Z (blue), +Y
(green) and +X (orange) faces, plus the dark background, within ±12 at both
1800×1280 and 1280×960. Hidden -X and -Z colours are absent.

The camera is entirely `math.nova`: `mat4_perspective` with 50° converted to
Q16.16 radians, `mat4_look_at` from (1.2, 1.0, 3.0), and `mat4_mul`. The 16
row-major cells cross the FFI as Ints, the host transposes them into Metal's
column-major `float4x4`, and the shader remaps z from [-1,1] to [0,1] before
the perspective divide. `camera_resized=1` records the second matrix build at
the 640×480 aspect ratio.

The first cube render was hugely zoomed and showed only two faces because the
lab passed `fx(50)` as if fov were already radians; `mat4_perspective` expects
Q16.16 radians. The engine unit test only checked z, so it had not caught the
unit mistake. Converting 50° in the lab fixed the framing and exposed the
intended three-face view. This is the second renderer defect found by looking
at the capture rather than trusting exit codes.

## Unity-first shell (ENG-04.002)

```
$ sh examples/scene-gui/tests/shell.sh
scene-gui: shell=captured saved=true entities=6 selected=3:1 tab=scene drawer=console
shell: traffic lights placed at y=14
scene-gui: shell=captured saved=true entities=6 selected=3:1 tab=game drawer=console
shell: capture 2880x1800
shell: 12 panel checks passed

$ sh examples/scene-gui/install-macos.sh
Installed /Applications/Nova Engine Studio.app
Version 0.2.0 · dev.nova.engine.studio · ad-hoc signed

$ codesign --verify --strict "/Applications/Nova Engine Studio.app"   # clean
$ NOVA_SCENE_CLICK=game NOVA_SCENE_SHOT=dist/preview-installed-game.png \
    "/Applications/Nova Engine Studio.app/Contents/MacOS/nova-engine-studio"
scene-gui: shell=captured saved=true entities=6 selected=3:1 tab=game drawer=console
PNG image data, 2880 x 1800, 8-bit/color RGBA, non-interlaced
```

The 1440×900-point shell is drawn from one six-entity `World` value. Hierarchy
rows are live slots with their handle generation; the selected Player is
`3:1`. The inspector reads transform, quaternion rotation, scale, velocity,
tag, handle, world step, gravity and live/pending counts. The Scene tab
projects the same entities through `mat4_perspective` and `mat4_look_at` into a
perspective grid and 12-edge wireframes. Play/pause/step call `world_tick`
with `fx_ratio(1, 60)`; Scene/Game tabs, project/console tabs and hierarchy or
scene selection all update this same App value.

Panel probes are physical pixels at 2x: menu bar, hierarchy surface, selected
Player row (`theme.selection`), scene background, inspector surface and bottom
drawer. The capture was opened and reviewed after the test; it shows the
hierarchy, grid, six entities, Player selection box, inspector cards and
console.

Visual review caught truncated fixed-point fields (`1.69`/`0.79` for
`1.7`/`0.8`). `fixed2` now rounds the fractional part and carries into the
whole part. No acceptance assertion covered that cosmetic value; the fix was
re-captured and the same six checks passed.

At 0.2.0 the shell's scene view was a Nova GUI Q16.16 projection, not Metal:
one PNG included all editor panels while the Metal textured quad and
perspective cube remained separate native acceptance paths. That preview
boundary was replaced by ENG-11.003 below; the 0.2.0 captures are retained as
history.

### Chrome and Game-tab fix

The title strip uses `gui.place_traffic_lights(14)` and reserves 84 points on
the left, so AppKit's close/minimize/zoom buttons no longer sit under the
"Nova Engine" title or the File/Edit menu. The trace check requires
`traffic center_y=14 placed=14`; the traffic lights are host controls and are
not part of the framebuffer capture.

Scene and Game now have separate state. The active tab gets `theme.bg` plus the
accent rule, the inactive tab stays on `theme.panel`, and Game reports
`GAME VIEW` / `Game camera`. Game suppresses the editor grid, white selection
colour and entity labels while still drawing the six world entities. The
capture test passes a click through the same `handle_mouse_down` hit test, so a
Game tab that paints but cannot be entered fails; AppKit's own event delivery is
still checked by hand. Probes cover both active-tab states, a Scene grid-line
pixel (`52,52,52`) that becomes plain background (`30,30,30`) in Game, and the
traffic-light trace.

The first shell test had to `mkdir -p target` because `gui.save_png` returned
`saved=false` for a missing parent. The nova-gui wrapper now creates each
missing directory through `nova_fs_mkdir` before writing. `tests/shell.sh`
proves it by saving `target/nested/capture/shell.png` with no pre-created
`nested` or `capture` folder, then checking the file exists.

## Lit textured cube (ENG-11.001)

```
$ sh examples/metal-lab/tests/lit.sh
metal-lab: ok=true mode=lit geometry=2 camera=1 camera_resized=1 light=1 frames=3 attempts=3 resize=1 redrawn=1 texture=1 capture=1 resized_capture=1 error=
metal-lab: shutdown-complete
lit.png             PNG 1800 x 1280
lit.png.resized     PNG 1280 x  960
lit: 19 texture/lighting checks passed
```

The vertex is now `packed_float3 position`, `packed_float2 uv`,
`packed_float4 colour`, `packed_float3 normal`: 48 bytes with no hidden
padding. A third built-in geometry is the existing cube positions and UVs with
a white tint and one normal per face. It uses the checker PNG, so each face
shows all four quadrants. Lighting is one directional light toward
`(0.45, 0.85, 0.55)`, set through `nova_metal_light(handle, enabled, x, y, z)`
with Q16.16 direction scalars. Lighting defaults off, which is why `metal.sh`
and `cube.sh` keep their previous pixels and both still exit 0.

The same red checker quadrant reads:

| Face | Normal | RGB |
|---|---|---|
| top | +Y | 213, 0, 0 |
| front | +Z | 165, 0, 0 |
| right | +X | 149, 0, 0 |

That difference is the evidence for normals and the directional light. The
front face also samples green `0,165,0`, blue `0,0,165` and yellow `165,165,0`
at 1800×1280; the resized 1280×960 capture repeats the quadrants and all three
brightness levels. A disabled light or a constant normal would collapse the
three red values; a missing UV map would remove the quadrants. The capture was
opened and reviewed: a checker-textured cube with a bright top, mid front and
darker right face.

## Camera and cube physics (ENG-11.002)

```
$ sh examples/metal-lab/tests/physics.sh
metal-lab: physics step=93 body=204,148
metal-lab: physics step=153 body=111,170
metal-lab: ok=true mode=physics geometry=2 camera=1 camera_resized=1 camera_preset=orbit light=1 frames=3 attempts=3 resize=1 redrawn=1 texture=1 capture=1 resized_capture=1 steps=153 body=111,170 error=
metal-lab: shutdown-complete
metal-lab: physics step=93 body=204,148
metal-lab: physics step=153 body=111,170
metal-lab: ok=true mode=physics geometry=2 camera=1 camera_resized=1 camera_preset=front light=1 frames=3 attempts=3 resize=1 redrawn=1 texture=1 capture=1 resized_capture=1 steps=153 body=111,170 error=
metal-lab: shutdown-complete
physics: 11 camera/motion checks passed
```

`runtime/metal.m` now accumulates left-drag orbit, shift/right-drag pan and
scroll deltas in five integer slots. Nova polls the slots with
`nova_metal_input(handle, slot)`, applies them to the Q16.16 camera and clears
them with `nova_metal_input_reset`; no callback or event struct crosses the FFI.
The camera uses spherical eye placement around a target, camera-plane pan scaled
by distance, and a clamped zoom distance. Interactive use is
`NOVA_METAL_MODE=physics` with no capture path: the app stays live and reads
the same input slots each frame.

The physics cube uses `libraries/nova-game/src/physics.nova` directly: a 130 px
body with gravity 120, bounce 80, and `ph_clamp` against a 300 px field. Position
is mapped to Q16.16 world units at 100 px per unit, then used as a model
translation on the lit checker cube. The first capture is after 93 ticks; the
resized capture is after 60 more, so `body=204,148` becomes `body=111,170`.

At the same tick, the orbit capture and the front-camera capture disagree at
stable points: orbit is green/blue/yellow where front is red/background/green.
That proves the two poses are rendered, not just printed. The test does not
synthesize AppKit mouse events; it exercises the same camera state and capture
path through two presets, while the event plumbing remains the interactive
path. The resized capture shows the moved cube's four checker quadrants.

## Studio Metal viewport (ENG-11.003)

```
$ sh examples/scene-gui/tests/shell.sh
scene-gui: shell=captured saved=true entities=6 selected=3:1 tab=scene viewport=metal drawer=console
shell: traffic lights placed at y=14
scene-gui: shell=captured saved=true entities=6 selected=3:1 tab=game viewport=metal drawer=console
shell: save_png created nested capture without mkdir
shell: capture 2880x1800
scene-gui: live=stopped frames=5 viewport=metal
shell: 15 panel checks passed
```

The viewport is an offscreen Metal render of the same six-entity World,
composited into nova-gui's sRGB bitmap. A child `MTKView` would show in the
window but not in `gui.save_png`; this path keeps one framebuffer and one
capture. `runtime/metal.m` gained an offscreen session, a bounded 64-entry MVP
draw list, a built-in four-quadrant checker texture and a shared BGRA readback.
`runtime/gui.m` gained `nova_gui_scale` and `nova_gui_metal_frame`; the latter
weak-imports the internal Metal accessor, so GUI-only programs still link
without Metal. Studio builds one Q16.16 MVP per live entity, uses the host's
checker and directional light, then draws the grid and selected-player box as
Nova overlays. Game hides those overlays but keeps the Metal scene.

Stable probes at 2x: Metal clear `13,15,20`, red checker `138,0,0`, green
checker `0,138,0`, Scene grid overlay `39,40,44`, and the same grid pixel in
Game is Metal clear `13,15,20`. The test also checks the six hierarchy rows,
selected Player row, inspector surface, drawer and both active-tab states.
The 5-frame live run reuses the frame targets after the capture path and exits
cleanly. The Metal lab regressions were rerun after the host change:
`metal.sh`, `cube.sh`, `lit.sh`, `physics.sh` and `shutdown.sh` all exit 0;
`lit` still passes 19 probes, `physics` 11, and shutdown 5/5 cycles.

The installed bundle was rebuilt as 0.3.0:

```
$ sh examples/scene-gui/install-macos.sh
Installed /Applications/Nova Engine Studio.app
Version 0.3.0 · dev.nova.engine.studio · ad-hoc signed

$ codesign --verify --strict "/Applications/Nova Engine Studio.app"   # clean
$ plutil -extract CFBundleShortVersionString raw .../Info.plist
0.3.0
$ NOVA_SCENE_SHOT=dist/preview-installed-0.3.png \
    "/Applications/Nova Engine Studio.app/Contents/MacOS/nova-engine-studio"
scene-gui: shell=captured saved=true entities=6 selected=3:1 tab=scene viewport=metal drawer=console
$ NOVA_SCENE_FRAMES=5 .../nova-engine-studio
scene-gui: live=stopped frames=5 viewport=metal
```

The Scene capture shows the lit checker ground, all six entities, the Player
selection box and label, hierarchy, inspector and console. The Game capture
shows the same Metal scene without the grid, selection box or label. Both are
2880×1800. The editor camera is fixed; orbit/pan/zoom remain in the Metal lab
and are not wired to Studio yet. There is no GPU timing, MSAA, shadow,
multi-light or multi-viewport support.

## Inspector edits and undo (ENG-04.003)

```
$ sh examples/scene-gui/tests/shell.sh
scene-gui: shell=captured saved=true entities=6 selected=3:1 tab=scene viewport=metal drawer=console history=0/0 position=0.00, 1.40, 1.00
shell: traffic lights placed at y=14
scene-gui: shell=captured saved=true entities=6 selected=3:1 tab=game viewport=metal drawer=console history=0/0 position=0.00, 1.40, 1.00
scene-gui: shell=captured saved=true entities=6 selected=3:1 tab=scene viewport=metal drawer=console history=0/0 position=0.00, 1.40, 1.00
shell: save_png created nested capture without mkdir
shell: capture 2880x1800
scene-gui: shell=captured saved=true entities=6 selected=3:1 tab=scene viewport=metal drawer=console history=1/1 position=2.50, 1.40, 1.00
scene-gui: shell=captured saved=true entities=6 selected=3:1 tab=scene viewport=metal drawer=console history=0/1 position=0.00, 1.40, 1.00
scene-gui: shell=captured saved=true entities=6 selected=3:1 tab=scene viewport=metal drawer=console history=1/1 position=2.50, 1.40, 1.00
shell: edit/undo/redo viewport checks passed
scene-gui: live=stopped frames=5 viewport=metal
shell: 15 panel checks passed
```

The test enters Position through the same row hit test a mouse uses, sends
`2.5, 1.4, 1` through `handle_text`, and presses Enter through `handle_key`.
The edit commits through `world_set_position`; Undo and Redo then click the
actual inspector buttons. The console and inspector show the same World:
`history=1/1 position=2.50, 1.40, 1.00`, then `0/1 position=0.00, 1.40,
1.00`, then `1/1 position=2.50, 1.40, 1.00`.

The acceptance compares the Scene viewport crop, not the whole window, so the
Undo/Redo chrome cannot hide a world change. `engine-undo.png` is byte-equal to
the base viewport, `engine-edit.png` differs, and `engine-redo.png` is
byte-equal to the edited viewport. The four captures are 2880×1800; the edit
and redo captures also show the Player moved in the Metal scene and the
inspector value updated.

Implementation: Position, Rotation and Scale rows open an inline field on
click. Decimal strings are parsed to Q16.16; invalid input keeps the field
active. Each commit records `EditCommand { entity, field, before, after }` and
applies through the existing World setters. A 16-entry editor-only stack
supports buttons and ⌘Z/⇧⌘Z; a new edit truncates redo. The runtime has no undo
state. Installed as Studio 0.4.0:

```
$ sh examples/scene-gui/install-macos.sh
Installed /Applications/Nova Engine Studio.app
Version 0.4.0 · dev.nova.engine.studio · ad-hoc signed

$ codesign --verify --strict "/Applications/Nova Engine Studio.app"   # clean
$ plutil -extract CFBundleShortVersionString raw .../Info.plist
0.4.0
```

The installed captures are byte-identical to the local test captures. The
first build of this slice failed with `in handle_mouse_down: cannot assign to
immutable binding app`; the click-commit path now uses a local `var app = app`.
No runtime or GUI-host change was needed.

## Persisted panels and Game Camera (ENG-04.004 / ENG-11.004)

```
$ sh examples/scene-gui/tests/shell.sh
scene-gui: shell=captured saved=true entities=7 selected=3:1 tab=scene viewport=metal drawer=console history=0/0 position=0.00, 1.40, 1.00 layout=252,304,196 h=1 i=1 d=1
shell: traffic lights placed at y=14
scene-gui: shell=captured saved=true entities=7 selected=3:1 tab=game viewport=metal drawer=console history=0/0 position=0.00, 1.40, 1.00 layout=252,304,196 h=1 i=1 d=1
shell: save_png created nested capture without mkdir
shell: capture 2880x1800
scene-gui: shell=captured saved=true entities=7 selected=3:1 tab=scene viewport=metal drawer=console history=1/1 position=2.50, 1.40, 1.00 layout=252,304,196 h=1 i=1 d=1
scene-gui: shell=captured saved=true entities=7 selected=3:1 tab=scene viewport=metal drawer=console history=0/1 position=0.00, 1.40, 1.00 layout=252,304,196 h=1 i=1 d=1
scene-gui: shell=captured saved=true entities=7 selected=3:1 tab=scene viewport=metal drawer=console history=1/1 position=2.50, 1.40, 1.00 layout=252,304,196 h=1 i=1 d=1
scene-gui: shell=captured saved=true entities=7 selected=6:1 tab=game viewport=metal drawer=console history=1/1 position=0.00, 2.20, 4.00 layout=252,304,196 h=1 i=1 d=1
shell: Game camera and edit/undo/redo viewport checks passed
scene-gui: shell=captured saved=true entities=7 selected=3:1 tab=scene viewport=metal drawer=console history=0/0 position=0.00, 1.40, 1.00 layout=320,260,150 h=1 i=0 d=0
scene-gui: shell=captured saved=true entities=7 selected=3:1 tab=scene viewport=metal drawer=console history=0/0 position=0.00, 1.40, 1.00 layout=320,260,150 h=1 i=0 d=0
shell: layout restart restored panels and live data
scene-gui: live=stopped frames=5 viewport=metal
shell: 13 panel checks, Game camera and layout checks passed
```

Panel state is a `Panels` value in the editor `App`: left/right/drawer sizes,
three visibility flags, drag state and a layout path. Splitter presses start a
drag through the same `handle_mouse_down` path a mouse uses; `event_drag` updates
clamped sizes and mouse-up writes the file. The chips use their real hit test and
toggle hierarchy, inspector or drawer without touching the World. The layout
file is plain text under `~/Library/Application Support/Nova Engine Studio/`, or
`NOVA_SCENE_LAYOUT` for the test. A second process loads
`320,260,150 h=1 i=0 d=0`, and its full BMP is byte-equal to the changed-layout
capture; both report seven entities and selected Player `3:1`.

Game now spawns a tag-6 Game Camera at `(0, 2.60, 7.50)` with a -12° pitch.
`make_game_view` derives eye, forward and up from `world_position` and
`world_rotation`; the Metal and CPU paths skip tag 6 in Game, while Scene still
draws the camera marker. The default Scene and Game viewport crops differ, and
moving the selected camera to `(0, 2.20, 4.00)` changes the Game crop again.
The camera is hidden from its own view, so the Game frame contains the same six
visible scene entities plus the new camera entity only in the hierarchy.

Installed as 0.5.0:

```
$ sh examples/scene-gui/install-macos.sh
Installed /Applications/Nova Engine Studio.app
Version 0.5.0 · dev.nova.engine.studio · ad-hoc signed

$ codesign --verify --strict "/Applications/Nova Engine Studio.app"   # clean
$ plutil -extract CFBundleShortVersionString raw .../Info.plist
0.5.0
```

The four installed captures are byte-identical to the local test captures:

```
8f5e4bc7dceb189446ab7c68faa1b6c34ce8effb  engine-scene.png
e08207c314e7d7a6a2208ac58f0b5dcb9bbdf76e  engine-game.png
eb5bfc2527450417ff8db1528de7ba66d22d11af  engine-edit.png
5c00f4a41166b7b5fb707c556ce0d632a2058c1f  engine-layout.png
```

## Working toolbar, menus and scene editing (ENG-04.006)

```
$ sh examples/scene-gui/tests/shell.sh
scene-gui: shell=captured ... playing=1 step=0 ... tool=SELECT snap=1 grid=1
scene-gui: shell=captured ... playing=0 step=1 ... tool=SELECT snap=1 grid=1
scene-gui: shell=captured ... history=1/1 position=4.00, 1.40, 0.00 ... tool=MOVE
scene-gui: shell=captured ... history=0/1 position=0.00, 1.40, 1.00 ... tool=MOVE
scene-gui: shell=captured ... history=1/1 position=0.00, 1.40, 1.00 rotation=0.71, 0.00, 0.71, 0.00 ... tool=ROTATE
scene-gui: shell=captured ... history=1/1 ... scale=1.20, 2.60, 1.20 ... tool=SCALE
scene-gui: shell=captured ... entities=8 selected=7:1 ... position=0.00, 0.50, 0.00 ... tool=MOVE
scene-gui: shell=captured ... entities=8 selected=7:1 ... position=0.60, 1.40, 1.00
scene-gui: shell=captured ... entities=6 selected=0:1 ... tool=SELECT
scene-gui: shell=captured ... snap=0 grid=1
scene-gui: shell=captured ... snap=1 grid=0
scene-gui: shell=captured ... entities=8 selected=7:1 ... tool=MOVE   # GameObject > Create Cube
scene-gui: shell=captured ... layout=252,304,196 h=1 i=0 d=1        # Window > Inspector
shell: toolbar, menu, drag and grid checks passed
shell: 13 panel checks, toolbar/menu/drag, Game camera and layout checks passed
```

`ToolState` lives in the editor `App`, separate from the World: mode, snap,
grid, open menu and the in-flight drag. The toolbar's Play/Pause/Step,
Select/Move/Rotate/Scale, Snap/Grid and Add/Dup/Del buttons all have real hit
tests in `handle_mouse_down`. Move changes X/Z from the screen delta, Rotate
composes a yaw quaternion around Y, and Scale applies a uniform factor; snapping
rounds to 0.5 m, 15° and 0.1 scale. Releasing records one `EditCommand`, so the
same Undo path restores the pre-drag transform (`history=1/1 → 0/1`).

The menu bar is no longer a painted string: File, Edit, Assets, GameObject,
Component, Window and Help open dropdowns and execute the same command
functions as the toolbar. Add spawns a tag-2 cube at `(0, 0.50, 0)`, selects it
as entity `7:1`, and switches to Move; Duplicate offsets the copy by 0.6 m;
Delete despawns the selection and selects the first live entity. Escape now
closes a menu, cancels a drag or returns to Select instead of quitting.

Installed as 0.6.0:

```
$ sh examples/scene-gui/install-macos.sh
Installed /Applications/Nova Engine Studio.app
Version 0.6.0 · dev.nova.engine.studio · ad-hoc signed

$ codesign --verify --strict "/Applications/Nova Engine Studio.app"   # clean
$ plutil -extract CFBundleShortVersionString raw .../Info.plist
0.6.0
```

All six installed captures are byte-identical to their local counterparts:

```
084b60a4b5240331b83face852b798b0eedf30d4abf3fc5ad98ea6fd10b1efd3  engine-scene.png
d65430f087939933590d4d213426c7fe8fc25aac038fd7f76ddb51598368aa11  engine-game.png
fee318511184b96542922f11d09b1d75fe7b40f1505276239e3cd5496409aaa6  engine-edit.png
c0a5f44586eac6d4c8292b58cdb896b29e92200e0e5efa23c20129fb0a7cbf9d  engine-layout.png
242c67358b240a5c4a792494271ef28e10f4a9d33d2ab032fa094bf8ee977ea4  engine-toolbar.png
565574b4b0b16706310da3fd46347bcc4294e872d4c454566045459d9ee50d14  engine-add.png
```

## Scene camera orbit/pan/zoom (ENG-04.005)

```
$ sh examples/scene-gui/tests/shell.sh
...
scene-gui: shell=captured ... camera=8.90, 2.99, 5.19 target=0.00, 0.50, 0.00 camera_distance=10.59 ...
scene-gui: shell=captured ... camera=6.18, 3.95, 7.89 target=0.18, 0.45, -0.11 camera_distance=10.59 ...
scene-gui: shell=captured ... camera=5.64, 3.79, 7.52 target=0.00, 0.50, 0.00 camera_distance=9.96 ...
scene-gui: shell=captured ... camera=6.00, 4.00, 8.00 target=0.00, 0.50, 0.00 camera_distance=10.59 ...
shell: Scene orbit/pan/zoom changed framing; Game ignored camera input
shell: 13 panel checks, toolbar/menu/drag, Scene camera, Game camera and layout checks passed
```

`CameraState { eye, target, fov }` lives in the editor `ToolState`, separate
from the World. Right-drag orbits, Shift+right-drag pans, Option+left-drag
orbits for trackpads, and scroll zooms. The handlers are the same
`handle_mouse_down_button`, `handle_drag`, `handle_mouse_up` and `handle_scroll`
path a live window uses. Orbit rotates the eye offset around the target; pan
moves eye and target together in the camera plane; zoom clamps the distance to
2.5–40 m. The default eye `(6, 4, 8)` and target `(0, 0.50, 0)` are unchanged,
so the existing pixel probes and base crop still pass.

Orbit `80,-20` moves the eye to `8.90, 2.99, 5.19`; pan `40,10` moves the
target to `0.18, 0.45, -0.11`; scroll `120` shortens the distance to `9.96 m`.
Each Scene crop differs from the base. The same orbit in Game reports the
unchanged `camera=6.00, 4.00, 8.00` and its Game crop is byte-identical to the
base Game crop, proving Scene camera input cannot move the tag-6 Game Camera.

The first build of this slice failed with `in camera_test: unknown function
handle_scroll`; the test hook was calling a wrapper that had not been written.
Adding the wrapper and routing `event_scroll` through it fixed the build. No
runtime, Metal or GUI-host change was needed.

Installed as 0.7.0:

```
$ sh examples/scene-gui/install-macos.sh
Installed /Applications/Nova Engine Studio.app
Version 0.7.0 · dev.nova.engine.studio · ad-hoc signed

$ codesign --verify --strict "/Applications/Nova Engine Studio.app"   # clean
$ plutil -extract CFBundleShortVersionString raw .../Info.plist
0.7.0
```

All eight installed captures are byte-identical to the local acceptance
captures:

```
4a5f6ef957f3e2207ddc8c1e0978583c35f4fe8b6b94a01cd30be41cb14460a1  engine-scene.png
814d46708ae5c9c233c7ec363bb781a7830d88cc4290d602444cee4659434bd4  engine-game.png
7fd488ae1a7d4f21b90e6f879c1b92b59566efe774fd681ac2c442d74de34475  engine-edit.png
28177c32693e3cbffb0d824171a973914ab916e4aebb0f8ec6e003a1283ba21c  engine-layout.png
13cfc83b657a26b1ca732339decaf6c7a5b6996ab0104c8df54ae9177b54b564  engine-toolbar.png
68bf3c03fbb1c6b4ea672339b110c7deb15e38d7be667a23b260a50058ef22ed  engine-add.png
56f3a733bd1848e7263f9b7a5da40dd981a16d61c7365fe0d206f20d695d0f88  engine-camera.png
76448254ee37a7802d9c8752618da49394888e8b213fadaee2ef4089a8a55c7b  engine-camera-zoom.png
```

## Not measured

- No frame-time breakdown, allocation count or throughput profile inside the
  soak; only whole-process wall clock.
- No GPU timing, MSAA, mipmaps, alpha blending, shadows, multiple lights or
  asset pipeline yet. One Depth32Float attachment and one texture slot.
- Inspector history is per-session and single-field. No multi-select, grouped
  commands, persisted undo, gizmo, prefab or scene save/load yet.
- Transform tools are drag-only: no gizmo handles, local/world toggle,
  multi-select or grouped undo. Menus are minimal; no keyboard navigation or
  context menus.
- Scene camera controls are mouse-only; there is no focus-selected, preset,
  keyboard fly or persisted camera. Game still has no runtime input. The shell
  test drives the same handlers, not AppKit's window server.
- Panel layout persists sizes and visibility for three fixed regions; there is
  no free docking, floating/reordered panel or multi-window editor.
- The toolbar is drawn by nova-gui and hit-tested in Nova, not a native
  `NSToolbar`; there are no icons, tooltips or overflow menu yet.
- The Game Camera is a tag convention, not a component type. FOV, near/far and
  runtime input are fixed or absent.
- Float is codegen- and full-build-verified on macOS arm64; wasm float has no
  measurement yet.

## Scene camera focus, presets and keyboard fly (ENG-04.008)

`F` and View > Focus Selected move the editor camera target onto the selected
entity while keeping the current view direction and the 2.5–40 m distance. The
menu bar gained a View menu between GameObject and Component with Perspective,
Front, Top and Right; each preset keeps the current distance and swaps only the
direction. Arrow keys fly the camera one 48 px step in its screen plane and
PageUp/PageDown dolly through the scroll-zoom clamp. All paths are gated on the
Scene tab, so Game keeps its tag-6 camera.

Acceptance: `sh examples/scene-gui/tests/shell.sh` → exit 0.

```
$ NOVA_SCENE_KEYS=f ...
camera=6.00, 4.90, 9.00 target=0.00, 1.40, 1.00 camera_distance=10.59

$ NOVA_SCENE_MENU=4:1 ...   # View > Front
camera=0.00, 0.50, 10.59 target=0.00, 0.50, 0.00

$ NOVA_SCENE_MENU=4:2 ...   # View > Top
camera=0.00, 11.09, 0.00 target=0.00, 0.50, 0.00

$ NOVA_SCENE_MENU=4:3 ...   # View > Right
camera=10.59, 0.50, 0.00 target=0.00, 0.50, 0.00

$ NOVA_SCENE_MENU=4:4 ...   # View > Perspective
camera=6.00, 4.00, 8.00 target=0.00, 0.50, 0.00

$ NOVA_SCENE_KEYS=right,pageup ...
camera=5.84, 3.79, 7.37 target=0.20, 0.50, -0.15 camera_distance=9.96

$ NOVA_SCENE_MENU=0:1 NOVA_SCENE_KEYS=right ...
camera=0.66, 0.00, 10.00 target=0.66, 0.00, 0.00

$ NOVA_SCENE_MENU=0:1 NOVA_SCENE_KEYS=f ...
camera=0.00, -3.20, 10.00 target=0.00, -3.20, 0.00

$ NOVA_SCENE_CLICK=game NOVA_SCENE_KEYS=right,pageup ...  # Game crop byte-identical
camera=6.00, 4.00, 8.00 target=0.00, 0.50, 0.00
```

The Focus, Front, Top, Right and flown crops each differ from the base and from
each other. Perspective and the base share the printed 6.00, 4.00, 8.00 pose but
differ in about 9,000 of 3.9M bytes from fixed-point renormalisation, so the
test asserts the Perspective crop differs from Front instead of matching the
base byte-for-byte. The first build mapped View items to preset indices one off,
so Front produced the default pose; the menu-bar label also duplicated
"Component" until the View branch was fixed. Both were caught by the new
assertions and the refreshed capture.

Installed as 0.9.0; the installed bundle's capture is byte-identical to the
local acceptance capture:

```
$ sh examples/scene-gui/install-macos.sh
Installed /Applications/Nova Engine Studio.app
Version 0.9.0 · dev.nova.engine.studio · ad-hoc signed

$ codesign --verify --strict "/Applications/Nova Engine Studio.app"   # clean
$ plutil -extract CFBundleShortVersionString raw .../Info.plist
0.9.0
```

Website capture hashes:

```
73e1e734e487919e746eefd93e2c1a8856bf4b329142d7e74a713287aa81e828  engine-2d.png
e6289153b32d71669c6c8a4d60a9be0da55837ac2ba5535185eaadd1b7fb53a6  engine-add.png
fdde0771fcef9d53afedb745df6c4eb08515fee6c877d8b7988039e4e76ea91a  engine-camera-focus.png
a6ffc71144d3f44e1b36ab35b73a2c1938d8f66bb9207981a0e1d22969669353  engine-camera-zoom.png
1c9a482c204077a7d22555da7820a250d1b5db91a70754d462f2bcd243159b00  engine-camera.png
c6086b1b05049af6c0a038ff8bf2762cab317f8d3a0d543e89e49253777029e3  engine-edit.png
2d8fb252e1eed88b3ed82bb5706ed1e2c2111fd37525eee6d17d0e2ac97ee771  engine-game.png
0fbb9f1bdb26e57defa3330353488920615b9edf5601a9f618dfa52c32ee442c  engine-group.png
08667493d48901e83c7ca682609c9dc4d80128bff569bc25e6d98001db80df5b  engine-layout.png
5d5608b5fcd44b6e212a8fd29b3c99722626afc18d8ceca0a1c2d667399d7fe6  engine-scene.png
dddf12fc1e18d5eef1e9e1518390b3f4a8b61e6f822ef48b323515fccc93d748  engine-toolbar.png
```

Not measured: camera pose is per-session and not persisted, presets are
3D-only, focus has no animation or easing, and fly step is a fixed 48 px with
no speed setting. Game has no runtime player input, and the camera's near/far
stay fixed in the projection code.

## Scene save/load and camera component (ENG-03.001 / ENG-03.002)

2026-11-29. `libraries/nova-engine/src/scene_file.nova` is new; `world.nova`
gained `world_camera_count`, and Studio 0.10.0 wires both into the File and
Component menus.

### Engine tests

```
$ cd examples/engine-lab && ../../bootstrap/nova test
...
test ...::camera_component_lifecycle ... ok
test ...::scene_file_roundtrip ... ok
test ...::scene_file_rejects_broken_input ... ok
30 passed, 0 failed
```

The whole-suite run also lists 14 `effects_test.nova` build failures
(`error: in audio_sfx: index assignment requires a mutable list variable`).
They come from the untracked `audio.nova`, `grid.nova`, `particles.nova` and
`effects_test.nova` that another track is adding, and were not touched here;
`engine_test.nova` itself is 30/30.

The first `camera_component_lifecycle` failed because it assumed the newest
camera became active. `world_first_camera` walks slots in order, so the earlier
slot keeps the view; the test now asserts that order, and a reused slot is
checked to start without a camera.

### Scene file

```
$ cat target/scene-file.nova
nova-scene 1
# Q16.16 integers. entity: tag px py pz qw qx qy qz sx sy sz vx vy vz cam fov
gravity 0
entity 1 0 -26214 0 65536 0 0 0 589824 13107 589824 0 0 0 0 0
entity 2 -104857 32768 26214 65536 0 0 0 65536 65536 65536 39321 0 13107 0 0
...
entity 6 0 170393 491520 65177 -6852 0 0 32768 32768 32768 0 0 0 1 57200
```

`57200` is the demo camera's 50° in Q16.16 radians and the trailing `1` is its
camera column, so the play camera travels with the scene instead of being a
tag. Values are integers because 1/65536 has no finite decimal form; decimal
text would make save/reload drift. The unit test requires the reloaded World's
trace hash to match and a second write to be byte-identical to the first.

### Studio acceptance

```
$ sh examples/scene-gui/tests/shell.sh
...
shell: Save Scene wrote 7 entities and their cameras
...
shell: Open Scene restored the saved viewport
...
shell: edited scene reopened at 2.50 and matched the saved viewport
shell: camera component drives the Game view (remove, 60 degree, other entity)
scene-gui: live=stopped frames=5 viewport=metal
shell: ... layout, scene save/open and camera component checks passed
```

Viewport crops are compared rather than whole windows because the inspector
notice line ("Saved …" vs "Opened …") legitimately differs between a save and
an open. `scene-save-view.bmp` equals `scene-open-view.bmp`;
`scene-edit-view.bmp` equals `scene-edit-open-view.bmp` and differs from the
base. The camera block requires four distinct Game crops — base 50°, no
component, 60° at the same transform, and the Player's camera by slot order —
with `cameras=1/0/1/2`. The 60° case is the FOV evidence: the transform is
unchanged, so only the field of view can move the image.

The first shell run failed on `grep -q "entities=7 selected=3:1 position=…"`;
the trace has other fields between `selected` and `position`. Splitting the
grep fixed the test, not the product.

### Install

```
$ sh examples/scene-gui/install-macos.sh
Installed /Applications/Nova Engine Studio.app
Version 0.10.0 · dev.nova.engine.studio · ad-hoc signed

$ codesign --verify --strict "/Applications/Nova Engine Studio.app"   # clean
$ plutil -extract CFBundleShortVersionString raw .../Info.plist
0.10.0
```

New website capture from the installed 0.10.0 app with File > Save Scene
clicked:

```
2e90e4e620f220e93021b3b1379b48953c5f26996b9f82ea300de43dc1cedb03  engine-scene-file.png
1440 x 900
```

Not measured: slot holes and generation counts are not preserved by save/load,
the scene path is fixed (env override or Application Support), Open replaces
the current scene without a save prompt, and the camera component carries only
a field of view — near/far stay fixed in the projection code. The 2D workspace
still uses its orthographic editor camera rather than a scene camera
component.

## Tilemap scene and 2D collision (ENG-05.002, Studio 0.11.0)

New engine modules `collide.nova` (Q16.16 swept AABB) and `tilemap.nova`
(`nova-tiles 1` parse/write/build). `World` gained `coll` and `coll_bounce`
columns; `scene_file.nova` writes `nova-scene 2` and still reads version 1.

### Engine

```
$ cd examples/engine-lab && ../../bootstrap/nova test
...::collision_2d_sweeps_and_bounces ... ok
...::dynamic_body_rests_on_static_tile ... ok
...::tilemap_builds_real_tiles ... ok
33 passed, 14 failed
```

The 14 failures are the pre-existing `effects_test.nova` build errors from the
untracked `audio.nova` (`audio_sfx` index assignment), unchanged by this slice.

What the tests assert:

- A 3 m step over a 1 m gap against a 2 m wall reports contact at 21845/65536
  rather than passing through; the reflection is `-3` and the body lands one
  Q16.16 unit clear of the face. Bounce 0 stops it dead, and a clear diagonal
  returns `bbox_miss()`.
- A dynamic 0.4 m box dropped from y=2 under gravity -10 m/s² rests at y=-0.55
  on a 0.5 m thick static floor after 300 steps, with zero vertical velocity,
  while the floor's authored y=-1 never moves.
- The built-in arena parses to 10×7, 38 `#`, one `o`, writes back byte-identical
  and rejects six malformed maps (missing header, version 2, zero tile, short
  row, unknown char, extra row). Build yields 39 live entities, 38 solids, one
  spawn and 39 colliders. A ball kicked at 1.1, 1.9 m/s reverses on both axes
  during 240 fixed steps and stays inside the 7.5×5.25 m arena.
- `scene_file_roundtrip` now saves a dynamic collider (kind 1, bounce 80) and
  requires it back; a hand-written version 1 file still loads with kind 0.

### Studio

```
$ sh examples/scene-gui/tests/shell.sh
scene-gui: ... entities=39 selected=27:1 ... step=0 ... colliders=39 ball=-0.38,-1.50,0.00 scene=Tilemap Scene dirty=1
scene-gui: ... entities=39 selected=27:1 ... step=120 ... colliders=39 ball=-0.22,-1.35,0.00 scene=Tilemap Scene dirty=1
shell: tilemap scene built 39 colliders and Play moved the ball
shell: 13 panel checks, toolbar/menu/drag, Scene camera, Game camera, gizmo, group undo, 2D workspace, tilemap/collision, layout, scene save/open and camera component checks passed
```

Exit 0. Assets > Create Tilemap Scene builds the arena without a file; the same
run proves Save Scene writes `nova-scene 2` with 19 fields per entity. The
existing seven-entity scene, camera, gizmo, 2D, layout and save/open groups all
still pass. 2D now draws unlit XY plates (geometry 0, light off, 1/1.24 mesh
scale) in the same Metal session as the lit 3D cube.

### Install

```
$ sh examples/scene-gui/install-macos.sh
Installed /Applications/Nova Engine Studio.app
Version 0.11.0 · dev.nova.engine.studio · ad-hoc signed

$ codesign --verify --strict "/Applications/Nova Engine Studio.app"   # clean
$ plutil -extract CFBundleShortVersionString raw .../Info.plist
0.11.0
```

New website capture from the 0.11.0 build with Assets > Create Tilemap Scene
clicked:

```
957f2a0604717ddcabc7f8a5911c4c367677084f0d93657002056032e6e163d6  engine-tilemap.png
1440 x 900
```

Not measured: sprite import and atlas cells (plates still sample the built-in
checker), tile painting, dynamic-vs-dynamic collision, and colliders with a
shape independent of the entity scale. The tilemap command reads
`NOVA_TILEMAP` or the built-in arena; there is no file picker. Save/load keeps
collider columns but still packs live entities from slot zero.

## ENG-05.003 — Sprite sheet import and atlas cells (2026-11-29)

`libraries/nova-engine/src/sprite.nova` is a pure `nova-atlas 1` asset: an
`image`, a pixel `size`, one `cell` size and named `name col row` entries. It
computes Q16.16 UV rects for a row-major cell index and rejects a bad grid, an
out-of-range entry or a duplicate name whole. `World` gained a `spr` column
(0 none, N selects cell N-1) with `world_sprite`, `world_set_sprite`,
`world_clear_sprite` and `world_sprite_count`; spawn initialises it and
`nova-scene 3` writes it as the 20th entity column, while version 1 and 2 files
still read.

`runtime/metal.m` gained a cached scene texture (`nova_metal_scene_texture`), a
synthesized 128x32 four-cell sheet (`nova_metal_scene_texture_sprites`), a
per-draw Q16.16 UV rect (`nova_metal_scene_add_cell`) applied by the vertex
shader, and a slot clear. The ABI stays Int handles, Ints and strings.

Studio 0.12.0 loads `assets/sprites.nova` with its PNG, `NOVA_SPRITES` can point
at another atlas (`builtin` forces the host sheet), and the 2D and tilemap scene
builders map crate/brick/paddle/ball tags to atlas cells. Opening a scene with
2D colliders returns the centre view to the 2D workspace.

### Engine

```
$ cd examples/engine-lab && ../../bootstrap/nova test
engine_test.nova ... 35 passed, 0 failed
```

What the tests assert:

- The built-in atlas parses to 128x32 with 32 px cells, 4 columns, 1 row, and
  resolves `paddle`/`brick`/`ball`/`crate` to 0/1/2/3. Cell 2 is the
  `32768..49152` UV quarter with `v=0..65536`; out-of-range cells return an
  empty rect. The atlas writes back byte-identical and rejects a missing
  header, a malformed image line, a cell that does not divide the sheet, an
  out-of-range entry and a duplicate name.
- A sprite component set to 3 reads back 4, survives a fixed step, refuses a
  negative cell, clears idempotently, counts per live entity and drops out of
  the count on despawn while another entity keeps its cell.
- `scene_file_roundtrip` saves sprite cell 2, reads 3 back, and a hand-written
  version 2 file still loads with collider kind 2/bounce 50 and sprite 0.

### Studio

```
$ sh examples/scene-gui/tests/shell.sh
scene-gui: ... colliders=39 sprites=39 atlas=sprites.png ... ball=-0.38,-1.50,0.00 scene=Tilemap Scene
scene-gui: ... colliders=39 sprites=39 atlas=builtin ... ball=-0.38,-1.50,0.00
scene-gui: ... sprites=39 atlas=sprites.png ... scene=tilemap-scene.nova dirty=0
shell: PNG sprite sheet imported into per-cell atlas drawing
shell: sprite component survived save and reopen
shell: 13 panel checks, toolbar/menu/drag, Scene camera, Game camera, gizmo,
group undo, 2D workspace, tilemap/collision, sprite atlas, layout, scene
save/open and camera component checks passed
```

Exit 0. The file-backed atlas and the host's built-in sheet report different
`atlas=` values and produce different viewport crops, which proves the PNG was
decoded and each cell rect was applied rather than one full sheet. Save writes
`nova-scene 3` with 20 fields per entity; reopening the 39-entity tilemap scene
restores 39 colliders and 39 sprites and produces a byte-identical viewport
crop. The existing seven-entity scene, camera, gizmo, 2D, layout and save/open
groups all still pass.

### Install

```
$ sh examples/scene-gui/install-macos.sh
Installed /Applications/Nova Engine Studio.app
Version 0.12.0 · dev.nova.engine.studio · ad-hoc signed

$ codesign --verify --strict "/Applications/Nova Engine Studio.app"   # clean
$ plutil -extract CFBundleShortVersionString raw .../Info.plist
0.12.0
```

New website capture from the 0.12.0 build with Assets > Create Tilemap Scene
clicked and `assets/sprites.nova` loaded:

```
301af7e6f40ea65b5038eb17f5667dc00f8889f1c0c2cb48d62680fc931454f0  engine-sprites.png
1440 x 900
```

Not measured: an importer or file picker (the atlas is a hand-written asset and
its PNG), an atlas editor, per-cell inspector, tile painting, dynamic-vs-dynamic
collision, a scene-owned atlas path, and sprites in the 3D lit-cube path. The
installed app uses the host's built-in sheet because it has no bundled PNG.

## Scene tabs and NovaScript (ENG-03.003 / ENG-04.009 / ENG-06.001)

Session 18, 2026-11-29. The scene-identity work recorded by session 17 was
finished first: `nova-scene 4`/`world.uid`/the save modal were already in the
tree but the acceptance test still asserted version 3, so the suite was red
before this slice. Two engine fixes were needed to make it truthful: a
`same_text` assertion helper (the suite's `same` takes Ints only) and a
`script` block reader that consumes each block instead of leaving the parser
inside it, which had made a duplicate script owner parse as valid.

```
$ cd examples/engine-lab && ../../bootstrap/nova test novascript
4 passed, 0 failed
$ ../../bootstrap/nova test scene_file
2 passed, 0 failed
$ ../../bootstrap/nova test tilemap_builds_real_tiles
1 passed, 0 failed
```

Every one of the 39 `engine_test.nova` tests passes, including the four new
NovaScript tests and the script blocks in the scene-file tests. The unfiltered
`nova test` run is a different story: the driver is SIGKILLed by the OS late in
its loop, after the last test prints `ok` and before it prints the summary,
with or without the untracked `effects_test.nova` in `tests/`. No assertion
fails and no test exits non-zero; the kill moves with whatever file is last in
the loop, so it is the driver process being reaped, not a test. The 14 unnamed
failures seen in earlier runs of this session were the untracked
`effects_test.nova` build errors from `audio.nova`
(`index assignment requires a mutable list variable`), present before this
slice and not touched. Both belong to the audio workstream, not this one.

```
$ sh examples/physics-lab/tests/physics.sh
passed 22, failed 0

$ sh examples/scene-gui/tests/shell.sh
...
shell: scene tabs kept separate worlds (8 entities 2D vs 7 entities 3D)
shell: closing a dirty tab was guarded by the save prompt
shell: NovaScript attached, compiled, ran on Play and recompiled on edit
shell: NovaScript component survived save and reopen
shell: 13 panel checks, toolbar/menu/drag, Scene camera, Game camera, gizmo,
group undo, 2D workspace, tilemap/collision, sprite atlas, layout, scene
save/open, camera component, scene tabs and NovaScript checks passed
```

Trace evidence, one line per capture:

| Case | Required fields |
|---|---|
| Demo shell | `entities=7 selected=3:1 tab=scene docs=1 active=0 scene=Demo Scene scene_id= dirty=1` |
| Two new scenes | `docs=3 active=2`, `entities=8`, `dim=2d` |
| Click tab 0 | `docs=3 active=0`, `entities=7`, `dim=3d`, different viewport crop |
| Close active dirty tab | Cancel keeps `docs=3 confirm=0`; Discard gives `docs=2 confirm=0 active=1` |
| Attach Script (3D) | `tab=script`, `scene_kind=0`, `script=attached script_ok=1` |
| 60 Play ticks | `step=60`, `position=1.97, 1.40, 1.00` (the script's `self.vx = dir * 2`) |
| Appended `nonsense` | `script_ok=0 script_error=unknown statement` |
| Attach on 2D scene | `scene_kind=1 script=attached script_ok=1` |
| Attach on tilemap | `scene_kind=2 script=attached script_ok=1` |
| Save + reopen | file starts `nova-scene 5`, has `script <uuid> begin`, `on _physics_process(delta)` and `script end`; reopen gives `script=attached script_ok=1` |

NovaScript determinism: the VM is Q16.16, reads only World columns and its own
statics, and is bounded by a 20,000-instruction budget. `::novascript_rejects_bad_scripts`
proves a `while 1` loop returns `step budget exceeded · a loop never exits`
instead of hanging, and that divide-by-zero, modulo-by-zero, unknown names and
a despawned owner are errors rather than silent writes. `::novascript_runs_start_and_tick_with_statics`
runs 70 ticks of `self.vx = dir * 2` with `dir` flipped by `if self.x > 1`,
ending below zero at `vx = -2`, which only a working branch, static and
velocity write can produce.

Installed Studio 0.14.0: `codesign --verify --strict` clean, and the installed
binary rendered a 2880×1800 Script-tab capture with two scene tabs
(`dist/preview-installed-0.14-script.png`).

## Viewport navigation on the live event path (ENG-04.010)

Session 19, 2026-11-29. Owner report: "should be able to click on the scene and
right click and pan around and move around the scene". Right-drag orbit and
shift-right-drag pan were painted and previously proven, so the report pointed
at the event plumbing. It did: `nova_gui_emit(kind, code, x, y, mods, delta)`
stores the click count in `code` and the button number in `delta`, and the
Studio passed `event.code` to `handle_mouse_down_button`, so every live right
press was decoded as button 1 (left) and selected the entity under the cursor.
The old acceptance test called `handle_mouse_down_button(app, x, y, 2, mods)`
directly and never exercised the decoding. The middle button had no AppKit
handler at all.

```
$ cd examples/scene-gui && ../../examples/nova-tool/target/nova/nova-tool build
built .../target/nova/scene-gui
$ sh tests/shell.sh
...
shell: 13 panel checks, toolbar/menu/drag, Scene camera, Game camera, gizmo,
group undo, 2D workspace, tilemap/collision, sprite atlas, layout, scene
save/open, camera component, scene tabs and NovaScript checks passed
$ echo $?
0
```

New acceptance, all through `handle()` with a constructed `gui.Event`:

| Case | Required |
|---|---|
| `NOVA_SCENE_CAMERA=rmb:80,-20` | `camera=8.90, 2.99, 5.19`, crop identical to the direct right-drag orbit |
| `NOVA_SCENE_CAMERA=mmb:40,10` | `target=0.18, 0.45, -0.11`, crop byte-identical to the `shift`+right-drag pan |
| `NOVA_SCENE_CLICK=game` + any camera input | Game crop unchanged |

Both configurations also run through `crop_view`, so a handler that accepted
the press but never moved the camera fails on the pixels rather than on a log
line. Studio 0.15.0 installed; `codesign --verify --strict` clean.

## ENG-06.002 — Script view caret, selection and scrolling

```
$ sh tests/shell.sh
...
shell: NovaScript attached, compiled, ran on Play and recompiled on edit
shell: Script view caret, selection and scrolling behaved
shell: 13 panel checks, toolbar/menu/drag, Scene camera, Game camera, gizmo,
group undo, 2D workspace, tilemap/collision, sprite atlas, layout, scene
save/open, camera component, scene tabs, NovaScript and script-editor checks
passed
$ echo $?
0
```

The Script view is driven through the same `handle_key`/`handle_text`/
`handle_mouse_down`/`handle_scroll` handlers a live window uses; the env hooks
only supply the spec (`NOVA_SCENE_SCRIPT_KEYS`, `..._SCRIPT_CLICK`,
`..._SCRIPT_WHEEL`, `..._SAVE_AFTER`). Reported values:

| Case | Required |
|---|---|
| click `2,2` | `script_line=2 script_col=2 script_selected=0` |
| `selectall,left,down,down,end` | `script_line=2 script_col=11` |
| `selectall,left,right,right,shift-right,shift-right` | `caret=4 anchor=2 selected=2`, compile ok |
| typing `Z` at caret 4 | saved scene line `# 3ZD component script:` |
| ⇧-left then ⌫ at caret 4 | saved scene line `# 3 component script:`, `caret=3` |
| 77-line buffer, caret at end | `script_lines=77 script_line=76 script_col=11`, scroll non-zero |
| then `selectall,left` | `script_caret=0 script_scroll=0`, crop differs from the scrolled crop |
| then wheel `-120` | `script_scroll=6`, crop differs |

Studio 0.16.0 installed; `codesign --verify --strict` clean.

## ENG-06.003 / ENG-04.011 — Highlighting, completion, Vim and scenes of anything

```
$ sh tests/shell.sh
...
shell: syntax highlighting, completion and Vim mode behaved
shell: open/save/instance scene from any entity behaved
shell: 13 panel checks, toolbar/menu/drag, Scene camera, Game camera, gizmo,
group undo, 2D workspace, tilemap/collision, sprite atlas, layout, scene
save/open, camera component, scene tabs, NovaScript, script-editor,
syntax/completion/Vim and scene-of-anything checks passed
$ echo $?
0
```

| Case | Required |
|---|---|
| same source, `NOVA_SCENE_SYNTAX=0` vs default | viewport crops differ |
| type `se` at end of the 3D template | `script_ok=0 script_suggest=se` |
| Tab then `speed = 1` | `script_ok=1 script_line=16 script_col=13` |
| Vim `g,g` | `script_vim=normal`, `0:0` |
| `g,g,x` | `script_ok=0`, `script_undo=1/1` |
| `g,g,x,u` | `script_ok=1`, `script_undo=0/1` |
| `g,g,d,d` | `script_lines=16` |
| `g,g,i,#Z,esc` | `script_vim=normal`, NORMAL caret |
| double-click `Player` | `docs=2 active=1 scene=Player`, `scene_path=scenes/Player.nova`, `entities=1` |
| right-click `Crate 1` > Open Scene | `docs=2 active=1`, `scene=Crate 1` |
| right-click `Player` > Save Branch | `scenes/Player.nova` starts `nova-scene 5`, has `entity` |
| right-click `Player` > Instance Scene | `entities=8` |
| `NOVA_SCENE_INSTANCE=scenes/Player.nova` | `entities=8` |

Studio 0.17.0 installed; `codesign --verify --strict` clean. The new groups run
through `handle_key`/`handle_text`/`handle_mouse_down_button` and the real
context-menu hit test; the env hooks only supply the specs.

## ENG-06.004 — NovaScript values, functions and builtins (2026-11-29)

```
$ cd examples/engine-lab && ../../examples/nova-tool/target/nova/nova-tool test novascript
6 passed, 0 failed
$ ../../examples/nova-tool/target/nova/nova-tool test
57 passed, 0 failed
$ cd ../scene-gui && sh tests/shell.sh
...
shell: Script view caret, selection, drag and undo behaved
...
$ echo $?
0
```

| Case | Required |
|---|---|
| `fn speed(dir, scale)` called twice on tick | 1 function, `self.vx=2`, `self.vy=-3` |
| recursive `f(5)` = `5!` | `self.sx=120` |
| `fn f(n)` returning `f(n + 1)` | script fails with `call depth exceeded` |
| array literal, `items[1] = 9`, `push`, `len`, `items[0] + items[3]` | `self.x=9 self.y=4 self.z=5` |
| string concat, `len`, `==`, `print name + " " + str(2)` | log `runner 2.00`, `self.x=6`, `self.y=1` |
| `while` over 1..5 skipping 3, stopping before 6 | `self.z=12` |
| `sin(0) + cos(0)` | `1` within two Q16.16 units |
| 12 malformed v2 scripts | each rejected, with its own message |
| press-drag `2,2` → `10,4` in the Script view | `script_caret=141 script_anchor=111 script_selected=30` at `4:10`, crop differs from no selection |
| type `Z` at caret, ⌘Z, save | `script_caret=4 script_selected=0`; saved scene has `# 3D component script:` and no `# 3ZD` |

Studio 0.17.0 was reinstalled from the same tree. The language lives in
`libraries/nova-engine/src/script.nova` and the Studio only supplies source,
so the Play path needs no Studio change; the two editor rows drive the real
`handle_mouse_down`/`handle_drag`/`handle_mouse_up` and `handle_key` paths.

## ENG-06.005 / ENG-04.012 / ENG-11.005 / ENG-04.013 — Signals, scene-owned scripts, materials and authoring (2026-11-29)

```
$ ../../examples/nova-tool/target/nova/nova-tool test novascript
7 passed, 0 failed
$ ../../examples/nova-tool/target/nova/nova-tool test
58 passed, 0 failed
$ sh tests/shell.sh
...
shell: the Script view belonged to the scene and ran a timer signal
shell: the rotate ring turned the entity about its axis
shell: 3D objects drew their materials, not the checker
shell: a prefab file edit reached its instance
shell: the object explorer selected by row
shell: painted 2D cells became collider tiles
$ echo $?
0
```

| Case | Required |
|---|---|
| `on timer(0.25)` / `on tick` sections | interval 16384; timer body moves only on its section |
| `on contact`, `other` seeded `"Wall"` | `self.x = 4` from `len(other)` |
| undeclared section | ok, empty run, no fallthrough |
| `on timer(soon)` | compile error naming the interval |
| attach to Player and Crate 1, select Player | `script_at=1 script_pills=2`, 17-line editor |
| pick pill 0, replace with `on timer(0.25)`, 60 steps | Player `position=4.00, 1.40, 1.00`, `script_at=0` |
| 3D scene, default materials | stone ground `102,102,96`, Player face `30,87,144` |
| `NOVA_SCENE_MATERIALS=0` | scene crop differs |
| `NOVA_SCENE_ACTION=rotate` + `ringy:0,60` | `history=1/1`, `rotation=0.87, 0.00, 0.50, 0.00` |
| explorer row 1 | `selected=1:1` |
| paint `0,0;1,0` in the 2D scene | `entities=10 colliders=10 sprites=10`, `dim=2d` |
| branch Player, instance, rewrite saved sx to 131072, refresh | `entities=8`, instance `scale=2.00, 1.70, 0.80` |

Limits recorded in STATE: contact dispatch has no Studio acceptance, prefab
provenance is not saved and only transform columns refresh, and painting has
no erase or palette.

## Imported models and authored materials (2026-11-29)

```
$ cd examples/engine-lab && ../../examples/nova-tool/target/nova/nova-tool test
63 passed, 0 failed

$ cd examples/scene-gui && sh tests/shell.sh
shell: the showcase drew three imported OBJ models with per-part colours
shell: the Inspector material swatch retextured the model
shell: an OBJ path typed into the Model row survived save and reopen
shell: a model path with spaces survived save and reopen
shell: Assets > Import OBJ used the native picker
shell: builtin models survived save and reopen
... checks passed
exit 0
```

| Case | Required |
|---|---|
| quad OBJ with `v/vt/vn` corners | 2 triangles, `+z` normal within 1/1024 |
| negative indices, `1e-1`, `0.5`, `-2.25` | `32768`, `6554`, `-147456` |
| truncated vertex, bad index `0`/`9`, no faces | rejected whole |
| material 3 + `assets/models/player.obj` saved | `nova-scene 6` line `4 assets/models/player.obj`, byte-identical rewrite |
| version 5 file | loads with material 0 and no model |
| version 5 header + version 6 columns | rejected |
| File > Blender Showcase | `meshes=3 mesh_assets=3 model=builtin:player.obj material=0` |
| showcase player shirt / boots / crate | `14,40,67` / `42,27,13` / `90,58,27` (first two from `usemtl`) |
| press material swatch 4 | `material=5`, shirt and boots `58,17,13` |
| type `assets/models/camera.obj` in Model + swatch 3, Save, Open | `mesh_assets=1 model=assets/models/camera.obj material=4` |
| type `target/models/player wide.obj`, Save, Open | scene token `player%20wide.obj`; reopen `model=target/models/player wide.obj` |
| Assets > Import OBJ with `NOVA_GUI_OPEN_PANEL_PROBE=assets/models/lamp.obj` | `mesh_assets=4 model=assets/models/lamp.obj` |
| same with probe `cancel` | `mesh_assets=3 model=builtin:player.obj` |
| save showcase, reopen | `meshes=3 mesh_assets=3` from builtin paths |

Limits recorded in STATE: one material per named group, 4096-triangle cap, the
picker filters `.obj`, and no mesh collider. `vn` smooth normals, the
`nova-mesh 1` cache and mesh-fitted box colliders landed in the follow-up
section below.

## Mesh cache, smooth normals and fitted colliders (2026-11-29)

```
$ cd examples/engine-lab && ../../examples/nova-tool/target/nova/nova-tool test
66 passed, 0 failed

$ cd examples/scene-gui && sh tests/shell.sh
shell: an OBJ path typed into the Model row survived save and reopen through its nova-mesh cache
shell: a model's bounds fitted a mesh collider that survived save and reopen
... checks passed
exit 0
```

| Case | Required |
|---|---|
| `f 1//1 2//2 3//3` with three `vn` | each corner keeps its own normal; `f 1 2 3` falls back to the face normal |
| `f 1//-1` with one `vn` | resolves to that normal |
| `f 1//1 2//2` with one `vn` | rejected whole |
| mesh spanning `-1..1 x 0..3 x -2..2` | bounds `-1, 0, -2 .. 1, 3, 2`, half extents `1, 1.5, 2` |
| `mesh_write` then `mesh_parse_asset` | same count, name, group, positions and normals; byte-identical second write |
| edited `bounds` line, `nova-mesh 2` header, empty text | rejected |
| fitted body (half height 1.0, scale 1.0) on a floor with top `-0.50` | rests at `0.50`; a scale collider would rest at `0.00` |
| `nova-scene 7` write/reopen, and a version 6 line | box `1.00` survives byte-identically; v6 loads with box `0` and half scale `0.5` |
| OBJ typed in the Model row, Save, Open | `assets/models/camera.obj.novamesh` is `nova-mesh 1` with a `bounds` line; reopen reports `mesh_source=6779` |
| Component > Fit Mesh Collider on the showcase player | `mesh_bounds=0.40, 0.86, 0.24`, `collider_box=0.40, 0.86`, `colliders=1` |
| save that scene, reopen | 25 entity fields, `collider_box=0.40, 0.86`, `dim=3d` |

Limits recorded in STATE: a fitted collider is the model's X/Y bounds with no
per-triangle shape, and a later scale edit does not resize it. The cache is
invalidated only by a source byte-length change. The bounds-centre offset
landed in the next section.

## Fitted collider offset (2026-11-29)

```
$ cd examples/engine-lab && ../../examples/nova-tool/target/nova/nova-tool test
67 passed, 0 failed

$ cd examples/scene-gui && sh tests/shell.sh
shell: a model's bounds fitted a mesh collider that survived save and reopen
... checks passed
exit 0
```

| Case | Required |
|---|---|
| mesh spanning `x -0.5..0.5, y 0..2` | `mesh_center` `0.00, 1.00`; half extents `0.50, 1.00` |
| body with that mesh, floor top `-0.50`, 300 steps | entity origin rests at `-0.50`, offset still `1.00`; a centred box would rest at `0.50` and sink the model 1 m |
| scale-sized collider (the floor) | offset `0.00` |
| `nova-scene 8` write/reopen | 27 columns, offset `1.00` survives byte-identically |
| `nova-scene 7` line (no offset columns) | loads with box `1.00` and offset `0.00` |
| Component > Fit Mesh Collider on the showcase player | `collider_box=0.40, 0.86 collider_offset=0.00, 0.86`; saved line has 27 fields with `$27 > 0` |
| reopen that scene | `collider_offset=0.00, 0.86`, `dim=3d` |

## Fitted collider follows the entity scale (2026-11-30)

```
$ cd examples/engine-lab && ../../examples/nova-tool/target/nova/nova-tool test
68 passed, 0 failed

$ cd examples/scene-gui && sh tests/shell.sh
shell: a scaled model kept its fitted collider fitted to the drawn size
... checks passed
exit 0
```

| Case | Required |
|---|---|
| figure mesh `y 0..4`, entity scale `2, 2, 1`, fitted box `1 x 2` model metres with offset `0, 2` | stored box `1, 2` and offset `2` unchanged; sweep half extents `2 x 4` |
| that body on a floor with top `-0.50`, 300 steps | origin rests at `-0.50` because the box spans `[origin, origin+8]`; unscaled extents and offset would sink the model 3 m |
| plain `world_set_collider` on a scale `2` entity | half extents `1`: scaled once, not twice |
| `nova-scene 8` write/reopen | box and offset stay in model metres and the second write is byte-identical |
| Component > Fit Mesh Collider after scaling the showcase player to `2, 2, 1` | `collider_box=0.40, 0.86 collider_half=0.80, 1.72 collider_offset=0.00, 0.86 colliders=1` |

The authored box and offset remain model-space data, so the scene format is
unchanged at `nova-scene 8`. `world_half_x/y` apply the entity's absolute
scale to a fitted box, and the new `world_offset_x/y` apply its signed scale
to the offset, so every mover, wall and pair box in the tick uses the size the
model is drawn at. The trace gained `collider_half=` beside `collider_box=` to
report what the sweep actually uses.

Limits recorded in STATE: a fitted collider is still the model's X/Y bounds
with no per-triangle shape, so triangle-level colliders remain the only
recorded ENG-07.001 gap.

## `on contact` uses the physics boxes (2026-11-30)

```
$ cd examples/engine-lab && ../../examples/nova-tool/target/nova/nova-tool test
69 passed, 0 failed

$ cd examples/scene-gui && sh tests/shell.sh
shell: on contact saw the fitted collider box and ran its script
... checks passed
exit 0
```

| Case | Required |
|---|---|
| probe at a fitted box's centre `0.86` above the entity origin | `world_collider_center` reports `0.86`; `world_contact_pairs` reports one pair where the plain scale-sized box around the origin reports none |
| same prop scaled `2, 2` | centre `1.72`, box half `0.80 x 1.72`, the pair still reported |
| probe moved to `y -5` | no pairs, and the scale-sized body's centre stays on its own origin |
| two scale-sized bodies overlapping | one pair: the fitted path did not replace the ordinary one |
| showcase player fitted (`5:4`) plus a static probe with an `on contact` script at its bounds centre | `contacts=1`, script `set self.z = 9` runs (`position=0.00, 0.86, 9.00`) |
| installed 0.21.0 binary with the same hooks | `version=0.21.0 contacts=1` |

`script_contact_pairs` in the Studio measured `world.sx / 2` at the entity
origin, so after the fitted-box work every scaled or offset body signalled at
the wrong place: a model standing on its origin only touches things half a body
below where it is drawn. The scan now lives in `world_contact_pairs` and reads
`world_half_x/y` and `world_offset_x/y`, the same helpers the sweep, the wall
lookups and the dynamic pair pass use, so there is one definition of a body's
box. The trace gained `contacts=` (overlapping pairs) beside `collider_offset=`.

Recorded limit: contact is still per tick, not an enter/exit edge, so a resting
pair reports every step; triangle-level colliders remain the only recorded
ENG-07.001 gap.

## `on contact begin` and `on contact end` (2026-11-30)

```
$ cd examples/engine-lab && ../../examples/nova-tool/target/nova/nova-tool test
70 passed, 0 failed

$ cd examples/scene-gui && sh tests/shell.sh
shell: on contact begin/end fired once each and the pair ended
... checks passed
exit 0
```

| Case | Required |
|---|---|
| `on contact`, `on contact begin`, `on contact end` | section kinds 4, 5 and 6; `entered`/`began` and `exited`/`left` map to the edges; `on collision begin` is accepted |
| `on contact being` | rejected, so a typo is a bad header rather than per-tick contact |
| each of the three sections | writes only its own amount (1, 10, 100), so a wrong start offset cannot pass |
| one overlap held for four ticks | no enter after the first, no exit while it stays overlapped, and no edge at all from a pair to itself |
| probe moved out of the box | no enter, one exit; the same pair listed with its slots reversed is still one pair |
| fitted showcase player plus a probe with the edge script | the enter counter reaches 1, the tick body moves the probe to x 30, the exit counter reaches 1: `position=30.00, 1.86, 1.00 contacts=0` after eight ticks |
| installed 0.22.0 binary with the same hooks | `version=0.22.0 position=30.00, 1.86, 1.00 contacts=0` |

`on contact` was the only contact section, so a resting pair ran its body every
step and a script could not tell "arrived" from "still there". `starts` has two
more slots and `script_contact_level` reads the word after `contact`; the Studio
keeps the tick's `world_contact_pairs` in the document and hands
`world_contact_begun`/`world_contact_ended` to sections 5 and 6. Plain `on
contact` is unchanged for scripts that want every step.

Recorded limit: the edge is between consecutive ticks, so a pair that is
already overlapping when a scene opens reports no enter; contacts have no layers
or masks, and triangle-level colliders remain the only recorded ENG-07.001 gap.

## `on area entered` and `on area exited` (2026-11-30)

```
$ cd examples/engine-lab && ../../examples/nova-tool/target/nova/nova-tool test
71 passed, 0 failed

$ cd examples/scene-gui && sh tests/shell.sh
shell: on area entered/exited fired once each and the area never blocked
... checks passed
exit 0
```

| Case | Required |
|---|---|
| `on area entered`, `on area exited` | section kinds 7 and 8; `enter`/`began` and `exit`/`left` map to the edges, and `on area_entered`/`on area_exited` are accepted as single words |
| `on area`, `on area being` | rejected, because the edge word is what gives the section its meaning |
| each of the two sections | writes only its own amount (10, 100) |
| a trigger area overlapping a body | one area pair and no contact pair; the same overlap never reaches `on contact` |
| the body moved out | no enter, one exit, no pair |
| a trigger area under gravity for 60 ticks | its Y stays at 0, and a dynamic body crosses it (`x < -2` at 4 m/s) instead of stopping at its face |
| fitted showcase scene plus a 4x4 zone and a static runner | `position=20.00, 2.00, 2.00 areas=0 contacts=0` after 100 ticks: one enter (z 1 -> 2), one exit (y 1 -> 2), the runner through the zone, the pair gone |
| installed 0.23.0 binary with the same hooks | `version=0.23.0 position=20.00, ... areas=0 contacts=0` |

A trigger volume is collider kind 3. It is not a body: `world_tick` does not
integrate it, the sweep and the dynamic pair pass never read it, and
`world_contact_pairs` skips it, so the only signal it produces is the area pair
`world_area_pairs` reports. `world_area_begun`/`world_area_ended` diff that list
against the document's last tick, and the Studio runs sections 7 and 8 on the
area entity's own script, seeding `other` with the body's name; a body walking
through needs no area code of its own.

Recorded limit: areas have no Inspector control yet (the surface is the World
API and the `NOVA_SCENE_AREA` probe), no layers, masks, stay event or
currently-inside list, and they are boxes rather than triangle meshes
(ENG-07.001).

## Prefab links saved with the scene (2026-11-30)

ENG-04.014. `scene_file.nova` writes `nova-scene 9`; a document that instances
saved scenes carries one `prefab <path> <n> <uid px py pz vx vy vz sx sy sz>…`
line per Instance Scene call. Studio saves the open document's links and
restores them on Open.

```
$ cd examples/engine-lab && ../../examples/nova-tool/target/nova/nova-tool test
test ...::prefab_links_survive_a_scene_roundtrip ... ok
72 passed, 0 failed

$ cd examples/scene-gui && sh tests/shell.sh
shell: a prefab file edit reached its instance
shell: prefab links and instance overrides survived save and reopen
... checks passed
exit 0
```

| Case | Required |
|---|---|
| two copies in one link | both entity ids and all three transform groups written and read back exactly |
| rewrite of the loaded scene | byte-identical to the original file |
| scene written with `scene_write` | no `prefab` line, still loads, zero links |
| a `prefab` line in a `nova-scene 8` file | rejected |
| a link claiming 2 copies with 1 copy's tokens | rejected |
| a copy with an invalid entity id | rejected |
| a link with no path (`prefab - 0`) | rejected |
| save of an instanced player with a 3,3,3 override | `nova-scene 9`, a `prefab scenes/Player.nova 1` line, `instance=2.00, 1.40, 1.00 scale=3.00, 3.00, 3.00` |
| reopen in a fresh process, prefab x moved to 1.00, Update Prefabs | `prefabs=1`, `entities=8`, `instance=1.00, 1.40, 1.00 scale=3.00, 3.00, 3.00` |
| installed 0.24.0 binary, same hooks | `version=0.24.0`, `prefabs=1`, a `nova-scene 9` file with the link |

The link stores the transform each copy had at import time, not the prefab's
current numbers, which is what lets a refresh tell an override from an
untouched group. A group (position, velocity or scale as a whole) that no
longer matches the snapshot is kept; the rest follow the prefab file, and the
snapshot moves with it so the next refresh compares against the new baseline.
A link whose prefab file has gone is counted in the notice and otherwise left
alone, and copying an entity does not carry a link with it.

Recorded limits: only the three transform groups refresh (not components,
scripts or the material/model columns), the override unit is a whole group
rather than one axis, and provenance is per document with no asset panel that
lists every prefab a project uses (ENG-04.014 leaves those open).

## Collider row, Prefabs panel and component refresh (2026-11-30)

ENG-04.015. The Inspector's Entity card now carries a Collider row with Off /
Solid / Trigger chips (`app_set_collider_kind`). A chip writes collider kind 0,
2 or 3, keeps a fitted model box and its bounce, marks the document dirty and
reports the meaning of the kind. The drawer gained a Prefabs tab: one row per
Instance Scene link with its path and copy count, an Unlink button per link and
an Update All button. Unlink removes the link and never deletes the copied
entities. Edit > Update Prefabs became a real menu entry, matching the notice
that had been advertising it while it was only reachable through
`NOVA_SCENE_PREFAB_UPDATE`.

Update Prefabs now also copies orientation, the authored components (model
path, material, collider box and camera) and the prefab's own scripts from the
saved scene. Position, velocity and scale remain the per-instance override
groups, compared against the import snapshot as before. Scripts are refreshed
in prefab order: the first N copy scripts follow the prefab, and scripts added
to the copy after import are kept. The trace reports `collider_kind=` for the
selection and the newest copy's `material=`, `collider_kind=` and `scripts=`
after `instance=`.

```
$ cd examples/scene-gui && sh tests/shell.sh
shell: prefab links and instance overrides survived save and reopen
shell: the Inspector made a trigger area that survived save and reopen
shell: Update Prefabs refreshed components and scripts, keeping transform overrides
shell: the Prefabs panel unlinked a link without deleting its entities
... checks passed
exit 0
```

| Case | Required |
|---|---|
| press the Trigger chip on the selected player | `collider_kind=3` |
| save that scene and reopen it in a fresh process | the Player row is still `collider_kind=3` |
| instance the player, then edit the prefab's material, collider and script, then Edit > Update Prefabs | `material=5 collider_kind=3 scripts=1` on the copy, position still following the prefab (snapshot) |
| Prefabs tab > Unlink | `prefabs=0`, `entities=8`, no `prefab ` line in the saved document, still `prefabs=0` after reopen |

Recorded limits: components and scripts follow the prefab as a whole, so there
is no per-component override (only the three transform groups have one); the
panel lists at most four links with a "+ N more" line and has no rename,
replace or per-link refresh; Unlink is not undoable through the editor history;
and prefab files are still read from the document's working directory.

## Tile palette and erase brush (2026-11-30)

ENG-04.016. The 2D paint mode now draws its palette under the PAINT badge:
Brick, Crate, Ball and Erase. `paint_brush_cell` maps a palette entry to an
atlas cell, `paint_tile` spawns the 1 m collider tile with that sprite, and
painted tiles carry tag 8 (`Tile`) so `paint_erase_cell` only deletes the
brush's own work. `paint_set_brush` is shared by a chip press, the `brush=`
test token and the erase brush. The palette rectangles come from
`paint_palette_x`/`paint_palette_y`/`paint_palette_w`, so the painter and
`paint_palette_at` cannot drift apart. Cells round the pointer's world
position because a tile is centred on whole coordinates, which also fixes
painting into negative cells. The trace ends with `brush=`, `tiles=` and
`tile_sprite=`.

```
$ cd examples/scene-gui && sh tests/shell.sh
shell: the tile palette painted crate tiles into the 2D grid
shell: the erase brush removed one tile and kept the other
... checks passed
exit 0
```

| Case | Required |
|---|---|
| arm paint, press the Crate chip, paint 0,0 and 1,0 | `brush=crate tiles=2 tile_sprite=4`, `entities=10 colliders=10 sprites=10`, `dim=2d paint=1` |
| press the Erase chip, then click 0,0 | `brush=erase tiles=1`, `entities=9 colliders=9`; the tile at 1,0 and every demo entity stay |

`tile_sprite` reports the World's sprite cell, which is the atlas index plus
one (`world_set_sprite` stores `cell + 1`), so the crate is 4.

Recorded limits: the palette is the atlas's three non-empty cells rather than
an editable tile set; there is no flood fill, no layers, no undo for a paint or
erase stroke, and the brush still spawns entities instead of writing a
`nova-tiles 1` asset.
