# Nova Engine checkpoint

Updated: 2026-11-30 (tile palette and erase brush)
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
Play); **ENG-05.004 DONE** (dynamic-vs-dynamic 2D collision: `bbox_pair` plus a
slot-ordered pair pass in `world_tick`); **ENG-X.005 DONE** (the test driver runs
one test per process, so a suite no longer grows to gigabytes and is killed);
**ENG-04.010 DONE** (right-drag orbit, middle-drag pan and wheel zoom decoded
from the live event path, plus empty-space deselect); **ENG-06.002 DONE**
(the Script view has a real caret, ⇧ selection, line/edge navigation, ⌘A,
mouse placement, PageUp/PageDown and wheel scrolling with a scrollbar);
**ENG-06.003 DONE** (token syntax colouring with an error-line tint, Tab
completion with an inline ghost and popup, script undo/redo and a Vim mode with
NORMAL/INSERT); **ENG-04.011 DONE** (any hierarchy entity opens, saves and
instances as its own scene); **ENG-06.004 DONE** (NovaScript values are tagged
numbers/strings/arrays, with `fn` parameters, locals, returns and recursion,
array literals and indexed writes, `len`/`push`, string concat/equality/`str`,
`break`/`continue` and sqrt/abs/min/max/sin/cos/tan/floor/round; the Script
view selects by pointer drag and ⌘Z is accepted end to end); **ENG-06.005
DONE** (`on timer(seconds)` and `on contact` sections, fixed-step timers, a
host-seeded `other` for contacts); **ENG-04.012 DONE** (the Script view edits a
per-document active script with switchable pills, not the selected entity);
**ENG-11.005 DONE** (host material cells replace the debug checker, axis
handles end in chevrons, rotate mode draws draggable rings); **ENG-04.013 DONE**
(right-hand object explorer, 2D tile painting, and Update Prefabs refreshing
untouched columns of instanced scenes); **ENG-07.001 PARTIAL** (Wavefront OBJ
import: `mesh.nova`, a `mesh` column in `World`, the Metal mesh pass drawing
world-space triangles with per-vertex material UVs, `usemtl` groups mapped to
the eight material cells, an Inspector Model row with a native `.obj` picker,
an Assets menu and a Blender showcase scene, plus `nova-mesh 1` cache assets
with bounds, per-corner `vn` smooth normals and mesh-fitted box colliders in
`nova-scene 8` with a bounds-centre offset so a model that stands on its
origin collides where it is drawn, and both the box and the offset are
model-space data scaled by the entity at tick time, so scaling a model scales
its body; arbitrary-polygon colliders are still missing); **ENG-11.006 DONE**
(authored material column and the Inspector swatch picker, `nova-scene 8`);
**ENG-06.006 DONE** (`on contact` measures the same scaled, fitted and offset
boxes as the sweep, with an end-to-end acceptance); **ENG-06.007 DONE**
(`on contact begin`/`end` fire on the edge of a pair, `on contact` keeps its
per-tick meaning); **ENG-06.008 DONE** (`on area entered`/`on area exited`
fire from a trigger volume (collider kind 3) that reports overlaps without
blocking, sweeping or falling, and the volume's own script runs with `other`
naming the body); **ENG-04.014 DONE** (a document's Instance Scene links are
saved as `prefab` lines in `nova-scene 9`, so Update Prefabs works after a
reopen and an edited transform group stays an override); **ENG-04.015 DONE**
(the Inspector authors collider kind 0/2/3 with Off/Solid/Trigger chips, the

drawer has a Prefabs tab with Unlink and Update All, and Update Prefabs also
refreshes orientation, components and the prefab's own scripts);
**ENG-04.016 DONE** (the 2D paint mode draws a Brick/Crate/Ball/Erase palette
under the PAINT badge, and painted tiles are tag 8 so the eraser deletes only
the brush's own work). Studio 0.26.0.

## Verified this session

| Check | Command | Result |
|---|---|---|
| Engine tests | `cd examples/engine-lab && ../../examples/nova-tool/target/nova/nova-tool test` | `57 passed, 0 failed` (43 `engine_test.nova` + 14 `effects_test.nova`), including the two NovaScript v2 tests. The run is no longer SIGKILLed: the driver re-executes itself per test and its peak RSS is 8-9 MB, against 6.3 GB for the previous in-process driver |
| Test driver, codegen suite | `sh examples/nova-tool/tests/codegen.sh` | `passed 264, failed 0` through the per-test child driver |
| Physics/scene suite | `sh examples/physics-lab/tests/physics.sh` | 22 passed, 0 failed |
| Studio acceptance | `sh examples/scene-gui/tests/shell.sh` | exit 0: every earlier group plus `docs=3 active=2` (8 entities, 2D) vs `docs=3 active=0` (7 entities, 3D) for two tabs, Cancel/Discard on a dirty tab, `scene_kind=1`/`2` templates, `script=attached script_ok=1`, 60 script ticks moving the Player to `1.97`, a typed compile error (`script_ok=0 script_error=unknown statement`), Remove Script, and a `nova-scene 5` script block reopened as an attached component |
| Viewport navigation | `sh examples/scene-gui/tests/shell.sh` | exit 0: `rmb:80,-20` through `handle()` reaches the same `camera=8.90, 2.99, 5.19` as the direct orbit, `mmb:40,10` reaches the same `target=0.18, 0.45, -0.11` as the shift+right-drag pan with a byte-identical crop, and Game ignores both |
| Studio scene authoring | `sh examples/scene-gui/tests/shell.sh` | exit 0: explorer row 1 selects `1:1`, two painted cells give `entities=10 colliders=10 sprites=10`, a branch+instance+rewrite+refresh gives `entities=8 scale=2.00, 1.70, 0.80`, `on timer(0.25)` moves the Player to `4.00, 1.40, 1.00`, and the Script view keeps a two-script scene at `script_at=1` after selecting another entity |
| Script editor | `sh examples/scene-gui/tests/shell.sh` | exit 0: a click at line 3 column 3 lands at `script_line=2 script_col=2`; `down,down,end` reaches `3:12`; a ⇧ selection (`caret=4 anchor=2 selected=2`) changes the viewport crop at the identical caret; typing at caret 4 writes `# 3ZD component script:` into the saved scene; backspacing a one-character selection writes `# 3 component script:`; a 77-line buffer scrolls to `script_line=76` with a visible scrollbar, and ⌘A (`scroll=0`), PageDown and the wheel (`scroll=6`) move the top line; a press-drag-release from `2,2` to `10,4` gives `script_caret=141 script_anchor=111 script_selected=30` at `4:10` with a changed crop, and ⌘Z after typing restores `# 3D component script:` into a saved scene with no `# 3ZD` left |
| Script highlighting, completion, Vim | `sh examples/scene-gui/tests/shell.sh` | exit 0: coloured and plain captures differ; `se` reports `script_suggest=se` and Tab plus `speed = 1` compiles at `script_line=16 script_col=13`; Vim NORMAL reaches `0:0` with `g,g`, `x` deletes `#` (`script_ok=0`, `undo=1/1`), `u` restores (`script_ok=1`, `undo=0/1`), `dd` leaves 16 lines and `i Z Esc` returns to NORMAL |
| Scenes of anything | `sh examples/scene-gui/tests/shell.sh` | exit 0: double-click and right-click > Open Scene on `Player`/`Crate 1` open `docs=2 active=1` at `scenes/Player.nova` with 1 entity; Save Branch as Scene writes a `nova-scene 5` file with an `entity` line; Instance Scene adds one entity (`entities=8`) through both the env hook and the context-menu hit test |
| Studio install | `sh examples/scene-gui/install-macos.sh` | `/Applications/Nova Engine Studio.app` 0.19.0, `codesign --verify --strict` clean; the installed binary renders a 2880×1800 offscreen showcase with `meshes=3 mesh_assets=3 material=0` |
| Imported models | `cd examples/engine-lab && ../../examples/nova-tool/target/nova/nova-tool test` | `66 passed, 0 failed`, including quad fan-triangulation, `v/vt/vn` corners, negative indices, decimal/exponent numbers, whole-file rejection, `usemtl` name-to-cell mapping (case-insensitive, unknown names fall back), per-corner `vn` smooth normals with bounds and half extents, `nova-mesh 1` write/read with bounds rejection, mesh-fitted collider boxes (`0.50` vs `0.00` resting height), a fitted box centred on the model's bounds (`-0.50` resting origin for a figure standing on Y 0, offset `0.00, 1.00`) and material+model+collider round trips through `nova-scene 8` with version 7 and 6 fallbacks |
| Blender showcase | `sh examples/scene-gui/tests/shell.sh` | exit 0: `meshes=3 mesh_assets=3 model=builtin:player.obj material=0`, a blue shirt pixel and a wood boot pixel from the OBJ's `usemtl` groups, a wood-crate probe, a pressed material swatch turning shirt and boots red (`material=5`), a typed `assets/models/camera.obj` surviving save/reopen (`mesh_assets=1 material=4`), a `player wide.obj` path stored as `%20` and reopening, the native picker importing `assets/models/lamp.obj` (`mesh_assets=4`) and cancelling without a change, and builtin models reloading as `meshes=3`. The camera import writes `assets/models/camera.obj.novamesh` (`nova-mesh 1` + `bounds`) and the reopen reports `mesh_source=6779`; Component > Fit Mesh Collider on the player gives `mesh_bounds=0.40, 0.86, 0.24 collider_box=0.40, 0.86 collider_offset=0.00, 0.86` (the model stands on Y 0, so its body is centred half its height up), a 27-field `nova-scene 8` line whose last four columns are the box and offset, and a reopen with the collider still fitted, still offset and still 3D |
| Fitted collider scale | `cd examples/engine-lab && ../../examples/nova-tool/target/nova/nova-tool test` and `sh examples/scene-gui/tests/shell.sh` | `68 passed, 0 failed` with `mesh_collider_follows_the_entity_scale`; shell exit 0 with `collider_box=0.40, 0.86 collider_half=0.80, 1.72` after scaling the fitted showcase player to `2, 2, 1`, the authored box unchanged and the scene file still `nova-scene 8` |
| Contact boxes | `cd examples/engine-lab && ../../examples/nova-tool/target/nova/nova-tool test` and `sh examples/scene-gui/tests/shell.sh` | `69 passed, 0 failed` with `contact_pairs_use_the_physics_boxes`; shell exit 0 with `contacts=1` and `position=0.00, 0.86, 9.00` for a static probe and an `on contact` script at the fitted showcase player's bounds centre |
| Contact edges | `cd examples/engine-lab && ../../examples/nova-tool/target/nova/nova-tool test` and `sh examples/scene-gui/tests/shell.sh` | `70 passed, 0 failed` with `contact_edges_fire_once_per_pair`; shell exit 0 with `contacts=0` and `position=30.00, 1.86, 1.00`, where the `on contact begin` counter reached 1, the probe's tick body moved it out and the `on contact end` counter reached 1 |
| Trigger areas | `cd examples/engine-lab && ../../examples/nova-tool/target/nova/nova-tool test` and `sh examples/scene-gui/tests/shell.sh` | `71 passed, 0 failed` with `area_triggers_report_bodies_without_blocking`; shell exit 0 with `areas=0 contacts=0` and `position=20.00, 2.00, 2.00`, where the area's enter counter reached 1, the static runner crossed it, the exit counter reached 1, and the area pair is gone by the capture |
| Prefab links | `cd examples/engine-lab && ../../examples/nova-tool/target/nova/nova-tool test` and `sh examples/scene-gui/tests/shell.sh` | `72 passed, 0 failed` with `prefab_links_survive_a_scene_roundtrip`; shell exit 0 with a save holding `nova-scene 9` and `prefab scenes/Player.nova 1`, `instance=2.00, 1.40, 1.00 scale=3.00, 3.00, 3.00`, then a fresh process reopening it (`prefabs=1`) with the prefab's x moved to 1.00 and reaching `instance=1.00, 1.40, 1.00 scale=3.00, 3.00, 3.00` |
| Collider row, prefab panel and refresh | `sh examples/scene-gui/tests/shell.sh` | exit 0: a real click on the Inspector's Trigger chip reports `collider_kind=3` and reopens as kind 3; editing a prefab's material, collider and script then Edit > Update Prefabs reaches `instance=0.00, 1.40, 1.00 scale=0.80, 1.70, 0.80 material=5 collider_kind=3 scripts=1`; the Prefabs tab's Unlink saves `prefabs=0` with `entities=8` and no `prefab` line, and a fresh reopen is still `prefabs=0` |
| Tile palette and erase | `sh examples/scene-gui/tests/shell.sh` | exit 0: with paint armed, the Crate palette chip paints two cells (`brush=crate tiles=2 tile_sprite=4`, `entities=10 colliders=10 sprites=10`) and the Erase chip then deletes one (`brush=erase tiles=1`, `entities=9 colliders=9`) while the second tile and every demo entity stay |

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
  and exit, contact resolution and restitution; `bbox_pair` resolves two
  dynamic boxes along the shallower axis with an equal-mass impulse.
- `libraries/nova-engine/src/tilemap.nova` — deterministic `nova-tiles 1`
  asset and a builder that spawns static collider tiles and dynamic spawns.
- `libraries/nova-engine/src/sprite.nova` — deterministic `nova-atlas 1` asset:
  named grid cells, Q16.16 UV rects, a built-in four-cell sheet.
- `libraries/nova-engine/src/mesh.nova` — Wavefront OBJ subset parser: `v`,
  `vn` and `f` (polygons fan-triangulated, `v/vt/vn` corners, negative
  indices), decimal/exponent numbers to Q16.16, a normal per corner (from
  `vn`, else the computed face normal), bounds and half extents, the
  deterministic `nova-mesh 1` cache writer/reader (`name`, `source`, validated
  `bounds`, one `tri` line per triangle), a 4096-triangle cap and
  all-or-nothing diagnostics. Pure, no I/O.
- `libraries/nova-engine/src/script.nova` — NovaScript: lexer, Pratt
  expression compiler, block compiler, 20,000-instruction VM with tagged
  number/string/array values, `fn` bodies on 32-deep call frames, `self.*`
  bindings and four templates. Pure: no I/O, no globals.
- `libraries/nova-engine/src/scene_file.nova` — deterministic `nova-scene 9`
  text format: Q16.16 entity columns with stable ids, authored material and
  imported-model path, mesh-collider half extents and bounds-centre offset,
  the atlas path, the scene id,
  `script <uid> begin … script end` blocks and one `prefab` line per Instance
  Scene link. Versions 1-8 still load; parsing is strict and all-or-nothing,
  and the module does no I/O.
- `libraries/nova-engine/src/{scene,render}.nova` — Phase 0 2D scene and Nova
  GUI drawing.
- `libraries/nova-game/src/physics.nova` — integer swept-AABB substrate.
- `libraries/nova-render/src/metal.nova` + `runtime/metal.m` — the Metal FFI
  and host: Int handles, polled input slots, lit textured cube, per-draw UV
  rects, bounded editor draw list, offscreen frame and shared BGRA buffer.
- `examples/metal-lab` — quad, colour cube, lit cube and physics-camera
  acceptances with captures and sampled pixels.
- `examples/scene-gui` — Studio 0.26.0: Unity-first panels plus a Godot-style
  document strip (scene tabs with dirty dots and close boxes), per-tab World /
  selection / camera / history / scripts, Scene/Game/Script views, a real
  script editor (caret, ⇧ selection, ⌘A, click placement, PageUp/PageDown and
  wheel scrolling, caret-following scrollbar, syntax colouring, completion,
  undo/redo and Vim NORMAL/INSERT), NovaScript attach/edit/remove with
  per-scene-kind templates, scripts ticking on Play, scene save/open including
  script blocks, scenes of anything (double-click or right-click any entity to
  open, save or instance it as a scene), and the earlier toolbar, gizmos, 2D
  workspace, tilemap, sprite atlas, persisted layout, offscreen Metal viewport
  and signed installer. 3D objects can carry an imported OBJ model (Model row
  in the Inspector, Assets menu, or the File > Blender Showcase scene) and an
  authored material picked from eight Inspector swatches. OBJ `usemtl` names
  become per-part material cells (auto material 0) and an authored material
  overrides them; Assets > Import OBJ… uses the native `.obj` picker and model
  paths with spaces are stored `%20`. Ring parts carry `vn` normals, so lens
  barrels, the dial and the lamp shade shade smoothly. The first parse writes
  a `nova-mesh 1` sidecar (`<obj>.novamesh`) that later loads prefer when its
  source length still matches, and Component > Fit Mesh Collider sizes a static
  body from the model's bounds, offset to the bounds centre so a model standing
  on its origin gets a body where it is drawn. The fitted box and offset are
  model-space data and the tick scales them by the entity, so a scaled model
  keeps its body fitted to the drawn size. The showcase's player (head, hair, hands,
  backpack, boots), tripod camera and desk lamp are modelled OBJ assets kept as
  text in `src/models.nova` and mirrored in `assets/models/`. The Inspector's
  Entity card authors collider kind with Off/Solid/Trigger chips, the drawer's
  Prefabs tab lists Instance Scene links with Unlink and Update All, and Update
  Prefabs also refreshes orientation, components and the prefab's own scripts.
  The 2D paint mode has a Brick/Crate/Ball palette and an Erase brush; painted
  tiles are tag 8 (`Tile`), so the eraser leaves authored entities alone.
- `examples/engine-lab` — 72-test engine suite; `examples/engine-soak` — 10k
  measured run.

## Exact next action

1. 2D menu designer (ENG-08.001): panel/label/button component columns, a menu
   scene kind and Game-view pointer routing.
2. Finish 3D asset import (ENG-07.001): triangle-level colliders. The fitted
   box now offsets to the bounds centre and follows the entity scale.
3. Tilemap assets and layers: paint into `nova-tiles 1` rather than only
   spawning entities, with a flood fill and a per-document brush palette.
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
- NovaScript has numbers (Q16.16), immutable strings, arrays of numbers and
  `fn` functions, but no maps, closures, `for`, `else if`, string indexing or
  methods; arrays hold numbers only and strings are compared by value while
  arrays are reference values. Trig is an approximation in Q16.16 radians and
  a script that recurses past 32 frames fails with `call depth exceeded`.
  The editor has syntax colouring, completion, Vim mode and drag selection,
  but no multi-caret or horizontal scrolling for very long lines.
- Scene-of-anything opens one entity per tab. There is no parent/child
  hierarchy. Instance Scene's link back to the source scene is saved with the
  document (the `prefab` lines of `nova-scene 9`), so Update Prefabs still
  works after a reopen; it refreshes the position, velocity and scale groups
  that still match the import snapshot, so a group the user edited is the
  override and survives save and reopen. Orientation, components (model,
  material, collider and camera) and the prefab's own scripts follow the prefab
  as a whole; extra scripts added to a copy are left alone, and the override
  unit is a whole transform group rather than one axis. The drawer's Prefabs
  tab lists the document's links with Update All and one Unlink per link
  (unlinking forgets the link and keeps the entities); a copy whose prefab file
  has gone is reported but not dropped. A 2D menu designer is not implemented. Bindings are
  position/velocity/scale plus read-only `time`, `step`, `dt`/`delta` and
  `gravity`; there is no rotation, tag or component write.
- Tile painting places one 1 m collider tile per click on the 2D grid as an
  ordinary entity. The palette offers the atlas's brick, crate and ball cells
  plus an Erase brush that deletes painted tiles (tag 8) under the pointer;
  there is no flood fill, no layer model and the brush does not paint into
  tilemap assets.
- The 3D pass samples eight host-built material cells. An entity's authored
  material cell wins, then the older sprite-slot convention, then the tag
  default; there is no material asset or texture assignment. OBJ import reads
  positions, `vn` normals, faces and `usemtl` group names: the eight standard
  names select material cells, any other name uses the entity material, and
  there is one material per named group rather than per Blender material
  definition. A face without `vn` is flat-shaded from its computed normal.
  Models are capped at 4096 triangles; the `nova-mesh 1` cache is written by a
  host, not authored. Paths travel as one scene token (spaces as `%20`) and
  the picker filters `.obj`. Player, camera and light still compose boxes at
  draw time when they carry no model. The Script view's pills do not scroll when a
  scene has more scripts than fit the header.
- The script editor has no save-as-asset and no horizontal scrolling for very
  long lines. Scripts run only while Play is on; there is no per-script enable
  flag, and a script edit replaces the history's top entry rather than merging
  keystrokes.
- Scene kind is authored (0 3D, 1 2D, 2 tilemap) and drives the Attach Script
  template; it is not serialised, so a reopened 2D scene reports 2D rather than
  tilemap.
- Inspector history is per document and per session. Grouped undo covers drags
  and single-field edits, not create/delete/duplicate. Layout and history are
  not persisted across restart.
- The gizmo is three screen-space lines with square tips: no rotation rings,
  per-axis scale handles or plane handles.
- Viewport navigation is right-drag orbit, middle-drag pan, wheel zoom and
  `Shift`+right-drag pan (2D: any drag pans). There is no cursor-centred zoom,
  no drag threshold and no numeric camera field.
- 2D sprites come from a hand-written `nova-atlas 1` asset and its PNG; there
  is no file picker, importer UI, atlas editor or tile painting.
- Collision resolves dynamic-vs-static in the sweep and dynamic-vs-dynamic in
  one post-integration pass. The pair impulse is equal-mass: scale is not
  treated as mass, there is no rotation or friction, and a separated body can
  be pushed back into a wall by its partner for one tick. The physics field is
  a 2D X/Y plane at fixed Z. A mesh-fitted collider is the model's X/Y bounds:
  its centre is the model's bounds centre, so a model that stands on its
  origin is boxed where it is drawn, and the tick scales it by the entity so a
  later scale edit resizes the body. There is no per-triangle shape.   `on
  contact` reads those same boxes, so a fitted body signals where it is drawn,
  and `on contact begin`/`on contact end` report the edge of a pair instead of
  every tick. The edge is measured against the last tick, so a pair that is
  already overlapping when a scene opens reports no enter, and there is no
  per-pair filtering beyond the two bodies' boxes (no layers or masks).
- A trigger area is collider kind 3: `world_area_pairs` reports it against any
  other body, `on area entered`/`on area exited` run on the area's own script
  with `other` naming the body, and the pair is never a contact. An area   does not sweep, resolve, block or fall, so a dynamic body crosses it. The
  Inspector's Entity card authors kind 0/2/3 with Off/Solid/Trigger chips
  (keeping a fitted box and its bounce), and areas have no layers, masks, stay
  event or list of bodies currently inside.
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
