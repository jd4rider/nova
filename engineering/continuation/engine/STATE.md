# Nova Engine checkpoint

Updated: 2026-11-29 (Scene tabs and NovaScript)
Branch: `main`
Master directive: owner-supplied 2026-11-26; tracked by `ROADMAP.md`.
Working tree: uncommitted. Unrelated browser/GUI changes were present before
this session and were not touched.

Active milestone: **ENG-04 editor shell** with **ENG-06 scripting ABI**
Status: **ENG-01 DONE** (measured soak); **ENG-02 DONE** (device host, textured
quad, depth-tested cube, resize, capture, pixel checks and teardown verified);
**ENG-04.002 DONE** (shell over real `World` state); **ENG-04.003 DONE**
(editable transform inspector with undo/redo); **ENG-04.004 DONE** (persisted
panel sizes and visibility); **ENG-04.006 DONE** (working toolbar and menus,
viewport drag tools, create/duplicate/delete); **ENG-04.005 DONE** (Scene
camera orbit/pan/zoom); **ENG-04.007 DONE** (axis gizmo handles, local/world
space, grouped undo); **ENG-04.008 DONE** (focus, presets, keyboard fly);
**ENG-05.001 DONE** (orthographic 2D workspace); **ENG-05.002 DONE**
(`nova-tiles 1`, swept 2D collision, 2D plates); **ENG-05.003 DONE**
(`nova-atlas 1` sprite sheets and per-draw UV cells); **ENG-03.001 DONE**
(deterministic scene save/open); **ENG-03.002 DONE** (camera component driving
Game); **ENG-11.001/002/003/004 DONE** (lit cube, polled camera and physics,
offscreen Metal viewport, Game Camera view); **ENG-03.003 DONE** (stable entity
ids, scene id, atlas path, save prompt, `nova-scene 5`); **ENG-04.009 DONE**
(Godot-style scene tabs: one document per tab with its own World, selection,
camera, undo history, dirty flag and scripts; New/Open open a tab; closing a
dirty tab prompts); **ENG-06.001 DONE** (NovaScript core: lexer, expression and
block compiler, budgeted VM over the `World` setters, Godot lifecycle headers,
per-scene-kind templates, Script view editing real source, scripts ticking on
Play). Studio 0.14.0.

## Verified this session

| Check | Command | Result |
|---|---|---|
| Engine tests | `cd examples/engine-lab && ../../bootstrap/nova test <name>` | All 39 `engine_test.nova` tests pass, including the 4 new NovaScript tests and the script blocks in the scene-file tests; `nova test novascript` → 4 passed, 0 failed and `nova test scene_file` → 2 passed, 0 failed. The unfiltered `nova test` run is SIGKILLed by the OS late in the driver loop (after the last test prints `ok`, before the summary), with or without the untracked `effects_test.nova` present; no test fails, and the 14 `effects_test.nova` builds still stop on the untracked `audio.nova` (`index assignment requires a mutable list variable`). Both are pre-existing and untouched |
| Physics/scene suite | `sh examples/physics-lab/tests/physics.sh` | 22 passed, 0 failed |
| Studio acceptance | `sh examples/scene-gui/tests/shell.sh` | exit 0: every earlier group plus `docs=3 active=2` (8 entities, 2D) vs `docs=3 active=0` (7 entities, 3D) for two tabs, Cancel/Discard on a dirty tab, `scene_kind=1`/`2` templates, `script=attached script_ok=1`, 60 script ticks moving the Player to `1.97`, a typed compile error (`script_ok=0 script_error=unknown statement`), Remove Script, and a `nova-scene 5` script block reopened as an attached component |
| Studio install | `sh examples/scene-gui/install-macos.sh` | `/Applications/Nova Engine Studio.app` 0.14.0, `codesign --verify --strict` clean; the installed binary renders a 2880×1800 Script-tab capture with two scene tabs |

Rows for the Metal lab, soak and codegen are carried from earlier sessions;
this session did not touch `runtime/metal.m`, `metal.nova` or the physics
library.

The checked-in `bootstrap/nova` is stage 0 and does not contain the codegen,
Metal or shell changes; use the freshly built
`examples/nova-tool/target/nova/nova-tool` for Metal, `scene-gui` and the
Studio installer. Replacing `bootstrap/nova` remains the BOOT-02 gate
(ENG-X.003).

## What exists

- `libraries/nova-engine/src/{math,core,world}.nova` — deterministic runtime
  core, component storage, fixed tick, interpolation, trace hash, camera,
  2D collider, sprite and stable-entity-id columns.
- `libraries/nova-engine/src/collide.nova` — Q16.16 swept AABB with axis entry
  and exit, contact resolution and restitution.
- `libraries/nova-engine/src/tilemap.nova` — deterministic `nova-tiles 1`
  asset and a builder that spawns static collider tiles and dynamic spawns.
- `libraries/nova-engine/src/sprite.nova` — deterministic `nova-atlas 1` asset:
  named grid cells, Q16.16 UV rects, a built-in four-cell sheet.
- `libraries/nova-engine/src/script.nova` — NovaScript: lexer, Pratt
  expression compiler, block compiler, 20,000-instruction VM, `self.*`
  bindings and four templates. Pure: no I/O, no globals.
- `libraries/nova-engine/src/scene_file.nova` — deterministic `nova-scene 5`
  text format: Q16.16 entity columns with stable ids, the atlas path, the scene
  id and `script <uid> begin … script end` blocks. Versions 1-4 still load;
  parsing is strict and all-or-nothing, and the module does no I/O.
- `libraries/nova-engine/src/{scene,render}.nova` — Phase 0 2D scene and Nova
  GUI drawing.
- `libraries/nova-game/src/physics.nova` — integer swept-AABB substrate.
- `libraries/nova-render/src/metal.nova` + `runtime/metal.m` — the Metal FFI
  and host: Int handles, polled input slots, lit textured cube, per-draw UV
  rects, bounded editor draw list, offscreen frame and shared BGRA buffer.
- `examples/metal-lab` — quad, colour cube, lit cube and physics-camera
  acceptances with captures and sampled pixels.
- `examples/scene-gui` — Studio 0.14.0: Unity-first panels plus a Godot-style
  document strip (scene tabs with dirty dots and close boxes), per-tab World /
  selection / camera / history / scripts, Scene/Game/Script views, NovaScript
  attach/edit/remove with per-scene-kind templates, scripts ticking on Play,
  scene save/open including script blocks, and the earlier toolbar, gizmos,
  2D workspace, tilemap, sprite atlas, persisted layout, offscreen Metal
  viewport and signed installer.
- `examples/engine-lab` — 39-test engine suite; `examples/engine-soak` — 10k
  measured run.

## Exact next action

1. Give the Script view a caret, selection and scrolling; today typing appends
   at the end of the buffer.
2. Grow NovaScript with functions, arrays, strings, `break`/`continue` and
   trig, then add signal-style hooks (area entered, timer) beyond the tick.
3. Add prefabs and prefab references, then tile painting and dynamic-vs-dynamic
   2D collision.
4. Keep `runtime/metal.m` to Int handles/scalars; no callback or event struct
   should cross the ABI.

## Limits

- The shell window is fixed at 1440×900 points. Hierarchy, Inspector and drawer
  resize and hide, but there is no free docking, floating/reordered panel or
  multi-window editor. Scene tabs cannot be dragged or reordered and the strip
  does not scroll.
- Tabs share one editor preference for the active view (Scene/Game/Script),
  the tool mode, snapping, grid and panel layout; only World, selection,
  camera, history, scene identity and scripts are per document.
- NovaScript is numbers and booleans only: no strings, functions, arrays,
  `break`/`continue`, or maths beyond `+ - * / %` and comparisons. Bindings are
  position/velocity/scale plus read-only `time`, `step`, `dt`/`delta` and
  `gravity`; there is no rotation, tag or component write.
- The script editor appends at the end of the buffer: no caret movement,
  selection, script undo or save-as-asset. Scripts run only while Play is on;
  there is no per-script enable flag.
- Scene kind is authored (0 3D, 1 2D, 2 tilemap) and drives the Attach Script
  template; it is not serialised, so a reopened 2D scene reports 2D rather than
  tilemap.
- Inspector history is per document and per session. Grouped undo covers drags
  and single-field edits, not create/delete/duplicate. Layout and history are
  not persisted across restart.
- The gizmo is three screen-space lines with square tips: no rotation rings,
  per-axis scale handles or plane handles.
- 2D sprites come from a hand-written `nova-atlas 1` asset and its PNG; there
  is no file picker, importer UI, atlas editor or tile painting.
- Collision is dynamic-vs-static only; dynamic pairs do not resolve against
  each other. The physics field is a 2D X/Y plane at fixed Z.
- One directional light and one texture slot; no shadows, multiple lights,
  smooth normals or material system.
- The Metal host owns exactly one session; no MSAA, GPU timing, mipmaps or
  alpha blending.
- Float is verified at codegen and through `nova build`/sema on macOS arm64;
  engine simulation stays Q16.16.
- AppKit event delivery remains a manual check; tests drive the same handlers,
  not the window server.
- `examples/metal-lab` scripts still assert their historical capture sizes
  while the lab opens 900×640 (pre-existing; the lab reports `ok=true`).
