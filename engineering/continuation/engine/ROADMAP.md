# Nova Engine roadmap

Master directive: owner-supplied 2026-11-26. This file tracks it as
evidence-backed state.

Status vocabulary: **done** (tested), **implemented** (manual evidence),
**partial**, **ready**, **planned**, **blocked**. A milestone is a parent task,
never a session.

| ID | Deliverable | Status | Gate |
|---|---|---|---|
| ENG-00 | Audit, architecture, continuation state | partial | inventory + baselines recorded; ADRs for renderer/scripting/assets open |
| ENG-01 | Runtime core and math | done | math, handles, timestep, storage, tick, interpolation, 1k gate and 10k×10k soak measured |
| ENG-02 | Native graphics foundation | done | textured quad, PNG load, depth-tested perspective cube, resize, capture, pixel checks and teardown verified |
| ENG-03 | Scene and asset system | partial | deterministic `nova-scene 6` save/reopen with camera, collider, sprite, authored material, imported-model path, stable entity ids, scene id, atlas path and NovaScript blocks verified, plus a save prompt before destructive replacement; no prefab references yet |
| ENG-04 | Editor shell | partial | Unity-first layout with Godot-style scene tabs (one document per tab, per-document World/selection/camera/history/scripts), editable inspector with undo/redo, an authored material swatch row and an imported-model path row, persisted panel sizes/visibility, working toolbar/menu/drag tools, Scene camera orbit on right-drag, middle-drag pan and wheel zoom, gizmo handles, local/world space, grouped undo, Scene save/open, a camera component and a Script view with caret/selection/scrolling verified; free docking and tab reordering remain |
| ENG-05 | 2D vertical slice | partial | Studio's orthographic 2D workspace, `nova-tiles 1` tilemap scene, static/dynamic 2D collision, XY move plane and `nova-atlas 1` sprite-sheet cell drawing verified; no tile painting or standalone export pipeline yet |
| ENG-06 | Shared scripting ABI | partial | NovaScript compiler and VM with Godot lifecycle sections, per-entity statics, `self.*` bindings, tagged number/string/array values, `fn` functions with recursion, `break`/`continue`, maths builtins, `on timer(seconds)` and `on contact` sections, a scene-owned Script view with caret/selection/drag-select/scroll and per-scene-kind templates verified; no reflected properties or user-defined signals yet |
| ENG-07 | Compiled Nova scripting | planned | gameplay component runs in editor and export |
| ENG-08 | NovaScript core | planned | parser/VM with diagnostics and tests |
| ENG-09 | Visual scripting core | planned | graph compiles and runs headlessly |
| ENG-10 | Mixed scripting | planned | three-mode acceptance scene |
| ENG-11 | 3D vertical slice | partial | lit textured mesh with host material cells, imported OBJ models drawn through the Metal mesh pass with an Inspector material picker and a Blender showcase scene, orbit camera, cube physics, Studio's offscreen Metal viewport, Game Camera and Scene camera controls, axis arrows and rotate rings verified; shadows and a real asset pipeline remain |
| ENG-12 | Production editor workflows | planned | prefabs, browser, gizmos, play isolation |
| ENG-13 | Animation/audio/UI | planned | real transitions, mixer, responsive UI |
| ENG-14 | Advanced graphics | planned | PBR, shadows, particles, profiling |
| ENG-15 | Debugging and reload | planned | source/graph stepping, safe reload |
| ENG-16 | Navigation and networking | planned | tested navigation, optional multiplayer |
| ENG-17 | Packages and documentation | planned | Nova Boxes, templates, docs examples |
| ENG-18 | Export and platform expansion | planned | clean-machine builds per target |
| ENG-19 | Release hardening | planned | security review, regressions, benchmarks |

## Existing assets this builds on (verified 2026-11-27)

- `libraries/nova-engine/src/scene.nova` — Phase 0 scene: entity ids, parallel
  component columns, swept-AABB tick; simulation writes now persist.
- `libraries/nova-engine/src/world.nova` — generational component storage,
  deferred structural changes, fixed tick, interpolation, trace hash.
- `libraries/nova-engine/src/render.nova` — scene drawing on Nova GUI.
- `libraries/nova-game/src/physics.nova` — deterministic integer millipixel
  swept AABB.
- `libraries/nova-game/src/engine.nova` — playable Breakout simulation.
- `examples/engine-lab` — headless demo and the 35-test acceptance suite.
- `examples/engine-soak` — measured 10k entity × 10k step run.
- `libraries/nova-render` + `runtime/metal.m` — Metal session, textured quad,
  PNG texture load, depth-tested perspective cube, lit textured cube with
  per-face normals and one directional light, polled orbit/pan/zoom input,
  physics-driven cube, resize, offscreen PNG capture, a bounded editor draw
  list and a shared frame for GUI compositing; `examples/metal-lab` is its
  acceptance.
- `examples/scene-gui` — Nova Engine Studio 0.12.0: Unity-first shell over a
  real seven-entity `world.nova` world, with hierarchy, persisted
  resizable/hideable panels, working toolbar and menus,
  Select/Move/Rotate/Scale drag tools with axis gizmo handles, local/world
  space, snap/grid, multi-select and one-batch grouped undo, Add/Dup/Del,
  Scene camera orbit/pan/zoom plus focus/presets/keys, an orthographic 2D
  workspace and 2D scene, a `nova-tiles 1` tilemap scene with static/dynamic
  collision, a `nova-atlas 1` sprite sheet drawing per-entity cells, Scene
  view and a component-driven Game view, scene save/open,
  editable Position/Rotation/Scale inspector and 16-entry undo/redo,
  play/pause/step, project/console drawer and an offscreen Metal viewport
  composited into the same capture; installs with an icon.
- `libraries/nova-gui` — native macOS window, events, immediate-mode drawing,
  PNG capture, Metal-frame compositing and accessibility bridge.
- Nova compiler — self-hosted, LLVM/Clang, macOS ARM64. Float is verified
  through codegen and `nova build`/sema, and module-qualified struct signatures
  have a fixture; stage-0 bootstrap still needs a gated refresh.

## Ordering rule

Vertical slices first. ENG-01 is closed with a measured soak and the 1k storage
gate. ENG-02 proves the GPU path with a textured quad and a depth-tested
perspective cube. ENG-04.002 proves the Unity-first shell against real World
state, ENG-11.001 proves lit texture and normals on Metal, ENG-11.002 proves a
polled 3D camera with a physics-driven cube, and ENG-11.003 puts that Metal
scene inside Studio's capture path. ENG-04.003 adds editable transform rows
with an editor-only undo/redo stack. ENG-04.004 persists panel sizes and
visibility; ENG-11.004 renders Game through the tagged Game Camera entity.
ENG-04.006 makes the toolbar and menus execute real commands, including
Select/Move/Rotate/Scale drags with snap/grid and Add/Duplicate/Delete.
ENG-04.005 wires Studio's Scene camera through the GUI event path; orbit, pan
and zoom change only the editor framing. ENG-04.007 adds axis gizmo handles,
local/world space and multi-select with one-batch grouped undo, and ENG-05.001
adds an orthographic 2D workspace over the same World. ENG-04.008 adds
focus-selected, View camera presets and arrow-key fly/dolly over the same
editor-only camera. ENG-03.001 adds deterministic scene save/open and
ENG-03.002 replaces the tag-6 convention with a camera component that the Game
view reads by slot order. ENG-05.002 adds a deterministic `nova-tiles 1`
asset, Q16.16 swept 2D collision in the World tick, a Studio tilemap command
and flat 2D plates. ENG-05.003 adds a `nova-atlas 1` sprite sheet, a World
sprite column, per-draw Metal UV cell rects, a saved sprite column and a
built-in sheet fallback. ENG-03.003 adds stable scene and entity ids, a
scene-owned atlas path, `nova-scene 5` and a save prompt. ENG-04.009 turns
every scene into a tab with its own World, selection, camera, history and
scripts, and ENG-06.001 adds the NovaScript compiler, VM, lifecycle sections,
per-scene-kind templates and the Script view. ENG-06.002 turns that view into
a real editor with caret, ⇧ selection, drag-select, ⌘A, click placement,
PageUp/PageDown and wheel scrolling. ENG-06.004 gives the language tagged
values, so scripts now carry strings and arrays and define `fn` functions with
parameters, locals, returns and recursion, plus `break`/`continue` and maths
builtins. Next are signal-style hooks (area entered, timer), prefab references
and overrides on top of Instance Scene, and tile painting.
Editor panels must be built against real runtime APIs; no mock state.
