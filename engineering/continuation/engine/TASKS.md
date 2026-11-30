# Nova Engine tasks

Statuses: done / in-progress / ready / blocked / planned. Every task records a
reproducible acceptance check before it is marked done. Stable identifiers are  `ENG-<milestone>.<slice>`; sub-slices append `.a`, `.b`.

## ENG-00 — Audit and architecture

- **ENG-00.001 — Ecosystem audit.** DONE.
  Evidence: `EVIDENCE.md`; `../../continuation/STATE.md`;
  `docs/engineering/ecosystem-audit.md`.
- **ENG-00.002 — Engine continuation state.** DONE. This directory, registered
  in root `AGENTS.md`.
- **ENG-00.003 — Architecture decision records.** PARTIAL. ADR-ENG-001..013
  recorded; renderer, scripting VM, physics backend and asset format ADRs are
  still open. Acceptance: each subsystem has an ADR before its first line of
  code.

## ENG-01 — Runtime core and math

- **ENG-01.00 — Scene tick write-loss regression.** DONE.
  `scene_tick` and the three setters now return a rebuilt `Scene`.
  Acceptance: `sh examples/physics-lab/tests/physics.sh` → 22 passed, 0 failed
  (baseline 20/2).
- **ENG-01.001 — Deterministic scalar and vector math.** DONE.
  Q16.16 math, sqrt, trig, vectors, quaternions, matrices. Acceptance: engine
  suite (26 passed, 0 failed), tolerance-checked rotation/projection/ortho.
- **ENG-01.002 — Generational entity handles.** DONE. Spawn/reuse/destroy,
  stale-handle rejection, idempotent destroy.
- **ENG-01.003 — Fixed timestep.** DONE. Whole-step consumption, Q16.16 alpha,
  stall clamp with `dropped_us`.
- **ENG-01.004 — Component storage.** DONE for semantics; scale gate folded into
  ENG-01.007. `world.nova`: concrete position/rotation/scale/velocity/tag
  columns, O(1) slot access through `EntityId`, idempotent despawn. Acceptance:
  spawn/recycle, component roundtrip, stale-handle zero, deferred flush.
- **ENG-01.005 — World tick.** DONE. Snapshot, gravity, integration, ordered
  deferred spawn/destroy flush at step end. Acceptance: structural test
  (dying entity simulated this step, queued spawn absent until next step) and a
  600-step golden trace hash identical across two runs.
- **ENG-01.006 — Render interpolation.** DONE. `world_lerp_position` clamps
  alpha and returns exact prev/current endpoints; midpoint asserted at 546.
- **ENG-01.007 — Headless soak and budget.** DONE. 10,000 entities over 10,000
  fixed steps in `examples/engine-soak`: 8.80–9.61 s real (5.89–6.00 user,
  2.00–2.12 sys), 10,000 live at the end, trace hash `6639442` on both runs.
  The 1,000-entity spawn/remove-half gate passes in the engine suite (27/0).
  This is a host record, not a target.
- **ENG-01.008 — Installable Studio bundle.** DONE. `examples/scene-gui` builds
  with the fresh compiler, `install-macos.sh` renders a 1024 px icon, signs and
  installs `/Applications/Nova Engine Studio.app` (0.1.0,
  `dev.nova.engine.studio`). Acceptance: `codesign --verify` clean, icon
  present, installed binary renders a 2400×1520 PNG. This was the Phase 0
  scene/inspector surface, superseded at 0.2.0 by ENG-04.002.

## ENG-02 — Native graphics foundation

- **ENG-02.001 — Device layer ADR.** DONE (ADR-ENG-008): Metal behind a thin
  Objective-C host at `runtime/metal.m`, opaque Int handles and scalar ABI,
  Nova owns the frame loop, no callbacks, explicit idempotent destroy. One
  session is implemented; the per-window handle table is deferred.
- **ENG-02.002 — Triangle.** DONE. `runtime/metal.m` + `nova-render/metal.nova`:
  real Metal window, runtime-compiled shaders, 3 submitted frames, explicit
  resize, offscreen PNG capture at 1800×1280 and 1280×960, clean idempotent
  shutdown. `sh examples/metal-lab/tests/metal.sh` exits 0, and
  `tests/shutdown.sh` runs 5/5 full teardown cycles clean (regression for the
  reported `objc_release` crash). Driver detects `@nova_metal_` and links
  Metal/MetalKit only when referenced.
- **ENG-02.003 — Textured quad.** DONE. A 64×64 four-quadrant PNG is decoded
  with ImageIO (`CGImageSource`) in `runtime/metal.m`, uploaded as a BGRA8
  texture, and sampled through a UV attribute with a linear clamp-to-edge
  sampler. A white 1×1 fallback keeps the draw path valid before load. The ABI
  stays Int handles, Ints and strings. Acceptance:
  `sh examples/metal-lab/tests/metal.sh` exits 0 with `texture=1`, captures at
  1800×1280 and 1280×960, and samples all four quadrants within ±12 at both
  sizes; `tests/shutdown.sh` stays 5/5 clean.
- **ENG-02.004 — Depth and 3D cube.** DONE. A Depth32Float attachment and a
  less-than/write depth state now render a 36-vertex cube with per-face
  colours. The camera is built in `math.nova` (`mat4_perspective`, `mat4_look_at`,
  `mat4_mul`) and sent as 16 Q16.16 Ints, transposed by the host into Metal's
  column-major `float4x4`; the shader remaps OpenGL-style NDC z [-1,1] to
  Metal's [0,1]. Acceptance: `sh examples/metal-lab/tests/cube.sh` exits 0 with
  `geometry=1`, `camera=1`, `camera_resized=1`, captures at 1800×1280 and
  1280×960, visible +Z/+Y/+X face pixels within ±12, and no hidden -Z/-X face
  leak; `metal.sh` and `shutdown.sh` stay green.

## ENG-03 — Scene and asset system

- **ENG-03.001 — Scene save/load.** DONE.
  `libraries/nova-engine/src/scene_file.nova` writes a World as a
  deterministic `nova-scene` text file and parses it back (the format is now
  version 3 with the sprite column; version 1 and 2 files still load); the
  collider columns ride along with the camera. Values are raw
  Q16.16 integers, so the round trip is bit-exact; each entity's tag,
  position, rotation, scale, velocity and camera component is written in slot
  order, with gravity in the header. Parsing is strict and all-or-nothing, and
  the module does no I/O: Studio owns the path and calls `gui.read`/`gui.write`.
  File > Save Scene (`⌘S`) and File > Open Scene (`⌘O`) write and rebuild the
  World, keep a selection that still resolves, clear history, and drive the
  title strip's file name and saved/unsaved state. Acceptance:
  `engine_test.nova::scene_file_roundtrip` (hash equality, byte-identical
  second write, camera preserved) and `::scene_file_rejects_broken_input`;
  `shell.sh` saves seven entities, reopens in a second process with a
  byte-identical Scene viewport crop, edits the Player to `2.50`, saves,
  reopens and matches the edited crop while differing from the untouched
  scene. Installed as 0.10.0.
- **ENG-03.002 — Camera component.** DONE. `World` gained `cams`/`cam_fov`
  columns with `world_has_camera`, `world_camera_fov`, `world_set_camera`,
  `world_clear_camera`, `world_first_camera` and `world_camera_count`. Game
  renders through the first live camera in slot order, using that entity's
  transform and field of view, and falls back to the editor camera when no
  entity has one. Component > Add Camera / Remove Camera, `Create Camera`,
  duplication and scene save/load all maintain the column, and the viewport
  footer names the active camera and its field of view. The demo camera keeps
  50°; new cameras default to 60°. Acceptance:
  `engine_test.nova::camera_component_lifecycle` (presence, fov, slot order,
  clear, despawn, reused slot) and `shell.sh` removes the component
  (`cameras=0`, Game crop changes), replaces it at 60° at the same transform
  (crop changes, which only the fov can cause) and adds one to the Player
  (`cameras=2`, active by slot order).

- **ENG-03.003 — Scene and entity identity.** DONE. `identity.nova` generates
  canonical UUID text from a deterministic 128-bit mix of a caller seed and a
  key (no entropy source, so a scene replays reproducibly), and validates it
  strictly. `World` gained a `uid` column generated at spawn from the slot,
  the generation and `uid_seed`; `world_uid`, `world_set_uid`,
  `world_set_uid_seed` and `world_find_uid` are the public surface. The scene
  file is now `nova-scene 5`: it carries the document's stable id, its atlas
  path and a UUID per entity, parsed strictly with duplicate detection, and
  versions 1-4 still load. New and Open stop at a Save / Discard / Cancel
  modal when the document is dirty, and Save adopts a path-derived id once.
  Acceptance: `engine_test.nova::scene_file_roundtrip` (ids written and read
  verbatim, reseeded world, duplicate/malformed ids rejected) and
  `shell.sh` save/open crops; the prompt is exercised by the scene-tab close
  check.

## Cross-cutting

- **ENG-X.001 — Imported qualified struct signatures.** DONE.
  `cg_unqualified` normalises `gui.Theme` to `Theme` at type lookup, and
  parameter/field/return/enum-payload types are stored unqualified.
  Acceptance: `scene-gui` builds; codegen suite 255/0. The browser can now
  migrate off primitive accessors, but has not done so yet.
- **ENG-X.002 — Float codegen and full-build evidence.** DONE.
  `examples/nova-tool/tests/codegen-float.nova`: Float parameters, literals,
  var, assignment, `fadd`, `fmul`, `fdiv`, `fcmp`. The full codegen suite is
  255/0, and `cli.sh` now builds the same source through `nova build`, links it
  and runs it with exit 7 (35/0). Wasm float behaviour remains unmeasured.
- **ENG-X.003 — Refresh stage-0 bootstrap.** BLOCKED on BOOT-02. The checked-in
  `bootstrap/nova` predates the codegen fixes. Acceptance: self-build IR
  equality plus the full suite, then replace the binary.
- **ENG-X.004 — `gui.save_png` parent directories.** DONE. The nova-gui wrapper
  now creates each missing parent with `nova_fs_mkdir` before writing, so a
  headless capture can target a new nested folder without a shell `mkdir`.
  Acceptance: `tests/shell.sh` saves `target/nested/capture/shell.png`, asserts
  `saved=true` and the file exists; the Scene/Game checks remain green.
- **ENG-X.005 — Bounded `nova test` driver.** DONE. The compiler keeps a large
  arena alive for every build and nothing reclaims it, so the test driver
  compiled every test into one address space: the 55-test engine suite reached
  6.3 GB and macOS SIGKILLed it (exit 137) before the summary, which earlier
  sessions recorded as an unexplained flake. `nt_test_command` now re-executes
  itself once per test (`nova test --one <file> <name> <index>`) and the parent
  no longer expands or compiles anything, so each AST and IR dies with its
  child. Acceptance: `cd examples/engine-lab &&
  ../../examples/nova-tool/target/nova/nova-tool test` reports `55 passed,
  0 failed` on four consecutive runs with the driver's peak RSS at 8-9 MB (was
  6.3 GB and killed); `sh examples/nova-tool/tests/codegen.sh` reports
  `passed 264, failed 0`; a filtered run still builds in place.

## ENG-04 — Editor shell

- **ENG-04.001 — UX contract.** DONE (ADR-ENG-009). Unity-first information
  architecture; Godot/GDevelop/Defold may inform local patterns only; every
  panel must read real runtime state; no mock editor.
- **ENG-04.002 — Shell layout.** DONE. Hierarchy left, Scene/Game centre with
  play/pause/step, inspector right, project/console drawer bottom, dark theme.
  The 1440×900 shell is driven by one six-entity `world.nova` value: hierarchy,
  selection, perspective grid/wireframe view, inspector fields, play/step and
  console all read it. Acceptance: `sh examples/scene-gui/tests/shell.sh`
  captures 2880×1800 at 2x with `selected=3:1`, and 15 panel/selection pixel
  checks pass. The Game tab is reached through its real mouse-down hit test and
  gets its own active state, camera label and overlay-free view; the title strip
  places the traffic lights at y=14 and starts the brand at x=84. Installed as
  Studio 0.2.0; 0.3.0 adds the Metal viewport (ENG-11.003).
- **ENG-04.003 — Inspector edits and undo.** DONE. Position, rotation and
  scale rows accept composed text, parse decimal values to Q16.16, and commit
  through `world_set_position/rotation/scale`. A 16-entry editor-only command
  stack stores before/after values; Undo/Redo buttons and ⌘Z/⇧⌘Z replay it.
  Invalid input keeps the field active, and a new edit truncates redo.
  Acceptance: `sh examples/scene-gui/tests/shell.sh` captures base, edit, undo
  and redo, checks `history=1/1 → 0/1 → 1/1`, and compares Scene viewport
  crops so undo restores the base image and redo restores the edit exactly.
  Installed as Studio 0.4.0.
- **ENG-04.004 — Persisted panel layout.** DONE. Hierarchy, Inspector and the
  bottom drawer resize through splitters and hide/show through menu-bar chips.
  A `Panels` value lives in the editor `App`; `layout.txt` stores sizes and
  visibility under `~/Library/Application Support/Nova Engine Studio/` (or
  `NOVA_SCENE_LAYOUT` for tests). Hiding a panel never clears the World or the
  selection. Acceptance: `sh examples/scene-gui/tests/shell.sh` drags the
  splitters to `320,260,150`, hides Inspector and drawer through the real chip
  hit test, launches a second process and gets a byte-identical full capture
  with `layout=320,260,150 h=1 i=0 d=0`, seven entities and Player `3:1`.
  Installed as Studio 0.5.0.
- **ENG-04.006 — Working toolbar, menus and scene editing.** DONE. The centre
  toolbar now has working Play/Pause/Step, Select/Move/Rotate/Scale, Snap/Grid
  and Add/Dup/Del controls; File/Edit/Assets/GameObject/Component/Window/Help
  open real dropdowns. Move/Rotate/Scale drag in Scene with snapping and record
  one undo command on release; Add/Duplicate/Delete spawn or despawn real World
  entities. `Q`/`W`/`E`/`R`, `G`, `Shift+S`, `⌘D`, `⌘R`, `⌘Q` and `Escape`
  share the same command path, and Escape no longer quits the editor.
  Acceptance: `sh examples/scene-gui/tests/shell.sh` clicks the real toolbar
  and menu rectangles, drags Player to `4.00, 1.40, 0.00`, rotates 90°, scales
  to `1.20, 2.60, 1.20`, creates entity `7:1`, duplicates, deletes, toggles
  snap/grid, opens GameObject and Window menus, and checks drag undo. Installed
  as Studio 0.6.0.
- **ENG-04.007 — Gizmo handles, local/world space and grouped undo.** DONE.
  Move/Rotate/Scale draw X/Y/Z handles from the selected entity (X/Y only in
  the 2D workspace). Pressing a handle constrains the drag to that axis, and a
  14 px dead zone keeps a press on the entity body a free drag. `L` toggles
  local space, where the handles rotate with the entity and a Move follows the
  rotated axis. ⇧-click adds or removes a hierarchy or Scene entity; one drag
  moves the whole selection and records one `EditBatch`, so a single undo
  restores every member. History is now a list of batches; a typed edit or a
  single-entity drag is a batch of one. Acceptance:
  `sh examples/scene-gui/tests/shell.sh` presses the X handle with an 80,40
  delta and requires Z to stay at `1.00`, presses the Y handle to `4.40`,
  rotates to `0.71,0,0.71,0` and requires the local X handle to move along -Z
  (`-0.04, 1.40, -3.54`, `history=2/2`), and ⇧-clicks the Key Light so one drag
  yields `group=3:4.00,1.40,0.00|4:6.40,2.60,-2.40|` with `history=1/1`, then
  `group=3:0.00,1.40,1.00|4:2.40,2.60,-1.40|` and `history=0/1` after one undo.
  Installed as Studio 0.8.0.
- **ENG-04.005 — Editor camera controls.** DONE. Scene keeps an editor-only
  `CameraState { eye, target, fov }` in `ToolState`, separate from the World.
  Right-drag orbits, Shift+right-drag pans, Option+left-drag orbits and scroll
  zooms; all input goes through the same GUI mouse/scroll handlers as a live
  window. The default eye/target are unchanged, so earlier pixel probes still
  pass. Game remains the tag-6 Game Camera entity and ignores Scene camera
  input. Acceptance: `sh examples/scene-gui/tests/shell.sh` synthesizes orbit
  `80,-20`, pan `40,10` and zoom `120`; Scene eye/target/distance and crops
  change, while the same orbit in Game leaves the Game crop byte-identical.
  Installed as Studio 0.7.0.
- **ENG-04.008 — Camera focus, presets and keyboard fly.** DONE. `F` and
  View > Focus Selected keep the current viewing direction and distance and
  move the Scene target onto the selected entity. A View menu sets Perspective,
  Front, Top and Right while preserving the current distance, so a zoomed-in
  camera stays zoomed in; `mat4_look_at` already falls back to a +Z up vector
  when the view is vertical, so Top renders. Arrow keys fly the editor camera
  one 48 px step in its screen plane, PageUp/PageDown dolly, and the 2D camera
  uses the same keys in XY. Every path is gated on the Scene tab, so Game keeps
  its tag-6 camera and ignores the keys. Acceptance:
  `sh examples/scene-gui/tests/shell.sh` sends `F` through `handle_key` and
  requires `camera=6.00, 4.90, 9.00 target=0.00, 1.40, 1.00` at the unchanged
  `10.59 m`; clicks View > Front/Top/Right and requires
  `0.00, 0.50, 10.59`, `0.00, 11.09, 0.00` and `10.59, 0.50, 0.00`, with
  Perspective back at `6.00, 4.00, 8.00`; presses Right then PageUp and
  requires `5.84, 3.79, 7.37 target=0.20, 0.50, -0.15` at `9.96 m`; pans the 2D
  camera to `target=0.66, 0.00, 0.00` and focuses the paddle at
  `camera=0.00, -3.20, 10.00`; and requires the same keys in Game to leave the
  Game crop byte-identical. Installed as Studio 0.9.0.

- **ENG-04.009 — Godot-style scene tabs.** DONE. A `SceneDoc` holds one
  document's World, selection, editor camera, tool state, undo history and
  scene state; the live `App` fields mirror the active tab and every switch
  stashes them back. The title strip is the document strip: name, unsaved dot,
  close box and a `+` that opens a scene. New Scene, New 2D Scene, Create
  Tilemap Scene, Reset Demo and Open Scene all open a tab instead of replacing
  the current document, so none of them can destroy authored work; closing the
  active dirty tab goes through the existing Save / Discard / Cancel modal
  (close codes are `10 + index`). Opening a file carries the previous
  selection by stable id, so the camera, workspace and inspected entity come
  back. Acceptance: `sh examples/scene-gui/tests/shell.sh` requires
  `docs=3 active=2` with 8 entities in 2D, then `docs=3 active=0` with 7
  entities in 3D after clicking tab 0, requires the two viewport crops to
  differ, and requires Cancel to keep three tabs while Discard closes the one
  the prompt names.
- **ENG-06.001 — NovaScript core and Script view.** DONE.
  `libraries/nova-engine/src/script.nova` is a real compiler and VM: a
  line-oriented lexer with Q16.16 decimal literals, a Pratt expression compiler
  (`+ - * / %`, comparisons, `&&`, `||`, unary minus, parentheses), a block
  compiler for `if`/`else`/`end` and `while`/`end`, and a flat instruction list
  with integer jumps executed by a stack VM under a 20,000-instruction budget.
  Sections follow Godot's node lifecycle (`on _ready`, `on _process`,
  `on _physics_process(delta)`, with `on start`/`on tick` as short spellings)
  and `let` declares persistent per-entity variables. Bindings are
  `self.x/y/z`, `self.vx/vy/vz` and `self.sx/sy/sz` plus read-only `time`,
  `step`, `dt`/`delta` and `gravity`; every write goes through the `world_set_*`
  mutators, so a script cannot corrupt a column, and a despawned entity is an
  error rather than a silent write. Three templates (3D bounce, 2D wander,
  tilemap body) are chosen by the authored scene kind, attached through
  Component > Attach Script (`⌘K`) and written into the scene file as
  `script <uid> begin … script end` blocks. The Script view draws the source
  with line numbers, section highlighting, compile status and the last runtime
  message, and typing appends to the real buffer and recompiles per keystroke.
  Acceptance: `engine_test.nova::novascript_compiles_expressions`,
  `::novascript_runs_start_and_tick_with_statics`,
  `::novascript_rejects_bad_scripts`,
  `::novascript_accepts_godot_lifecycle_headers` (39 passed) and `shell.sh`
  (`scene_kind=1`/`2` templates, `script=attached script_ok=1`, 60 script ticks
  moving the Player to `1.97`, a typed compile error, Remove Script, and a
  save/reopen with the block intact). Installed as Studio 0.14.0.
- **ENG-06.002 — Script view caret, selection and scrolling.** DONE.
  The Script view is a real editor instead of an append-only buffer. Each
  `ScriptSlot` now carries a caret, an anchor and a first-visible line; typing
  inserts at the caret (replacing the selection), Enter and Tab insert, ⌫/⌦
  delete one character or the selection, ←/→ move by character and ↑/↓ by line
  keeping the column, Home/End go to the line edge, ⇧ extends, ⌘A selects all,
  PageUp/PageDown and the wheel scroll, and the view follows the caret. A thin
  scrollbar appears when the source is taller than the window. Clicks map their
  row through the visible window and their column through the same mono cell
  width the text is drawn with; ⇧-click extends. The status line reports
  `line:col`, the selected character count and the top line. Acceptance:
  `sh examples/scene-gui/tests/shell.sh` clicks line 3 column 3 and requires
  `script_line=2 script_col=2`, navigates `selectall,left,down,down,end` to
  `3:12`, compares the same caret with and without a ⇧ selection
  (`caret=4 anchor=2 selected=2`) so the highlight must change the pixels,
  types at caret 4 into the template and reads `# 3ZD component script:` back
  out of the saved scene, backspaces a one-character selection to
  `# 3 component script:`, and replaces the template with a 77-line buffer to
  require `script_line=76` with a non-zero scroll; ⌘A returns `scroll=0`, and
  the wheel at `-120` gives `scroll=6`. A left press-drag-release in the text
  area extends the selection from the press to the release through the live
  drag path (`script_caret=141 script_anchor=111 script_selected=30` at
  `4:10`, with the crop changing), and ⌘Z after typing restores the template
  into a saved scene (`script_caret=4 script_selected=0`, `# 3D component
  script:` back, no `# 3ZD`). Installed as Studio 0.16.0; drag-select and the
  script-undo acceptance shipped in 0.17.0.
- **ENG-06.003 — Syntax highlighting, completion, script undo and Vim mode.**
  DONE. The Script view draws each line as coloured runs: keywords (`on`, `if`,
  `else`, `end`, `set`, `let`, `while`, `print`) purple, lifecycle names
  (`_ready`, `_process`, `_physics_process`, `start`, `tick`) yellow, engine
  bindings (`self.*`, `time`, `step`, `dt`, `delta`, `gravity`) aqua, numbers
  orange, comments green and punctuation muted; the compiler's `on line N` tint
  marks the failing row red. A completion list follows the word before the
  caret (`on …`, `set `, `let `, `if `, `self.x` …), draws up to six rows plus
  an inline ghost, and Tab accepts the first match or inserts two spaces.
  `ScriptSlot` now carries its own undo stack (⌘Z / ⇧⌘Z, capped at 100
  snapshots) and a Vim mode (⌘E, or `NOVA_SCENE_VIM`): NORMAL maps
  h/j/k/l, w/b, 0/$, gg/G, i/a/I/A, o/O, x, dd and u, INSERT is the ordinary
  editor, Esc returns to NORMAL and a block caret marks NORMAL. Acceptance:
  `sh examples/scene-gui/tests/shell.sh` requires coloured and plain crops to
  differ, `se` → `script_suggest=se` → Tab → `set speed = 1` compiling at
  `16:13`, `g,g` at `0:0`, `x` making `script_ok=0` with `undo=1/1`, `u`
  restoring `script_ok=1` with `undo=0/1`, `dd` leaving 16 lines and `i Z Esc`
  returning to NORMAL. Installed as Studio 0.17.0.
- **ENG-06.004 — NovaScript functions, arrays, strings and builtins.**
  DONE. Values are tagged, so a variable holds a number (Q16.16), an interned
  string or an array reference. `fn name(a, b)` … `end` compiles a body past
  `code_end`; a prescan lets calls precede declarations, calls run on frames
  that hold parameters and locals, `return` carries any value, arity is
  checked at compile time and recursion is cut off at 32 frames with `call
  depth exceeded`. Strings are immutable with literals and escapes, `+`
  concatenation, `==`/`!=`, `len`, `print` and `str(number)`. Arrays are
  reference values with literals `[1, 2]`, `a[i]` reads, `a[i] = x` writes,
  `len` and `push`; counts cross the boundary as Q16.16 and an index must be a
  whole Q16.16 number, otherwise the script fails with `array index out of
  range`. `while` gained `break`/`continue`, and `sqrt abs min max sin cos tan
  floor round` are expressions (trig takes Q16.16 radians). Acceptance:
  engine suite `57 passed, 0 failed`, including
  `::novascript_functions_arrays_strings_and_builtins` (parameters, a local,
  `5! = 120`, call-depth cut-off, array literal/write/push/len `9/4/5`,
  string concat/len/equality with `print runner 2.00`, break/continue summing
  `12` and sin+cos at 0) and `::novascript_rejects_bad_v2_scripts` (arity,
  unknown function, builtin shadowing, duplicate and unclosed `fn`, `return`
  outside a function, unterminated string, a string pushed into an array, a
  string stored into a binding, out-of-range index and indexing a number).
  Studio 0.17.0 runs the same VM unchanged.
- **ENG-06.005 — `on timer` and `on contact` sections.** DONE. Sections are
  addressed by an explicit start table (1 start, 2 tick, 3 timer, 4 contact),
  and a run stops at the next section's start, so bodies never fall into each
  other and may appear in any order. `on timer(0.25)` parses a Q16.16 interval
  (one second by default); Play accumulates fixed steps and fires when the
  interval's rounded step count passes, so 0.25 s fires at steps 15/30/45/60
  without Q16.16 drift. `on contact` runs once per overlapping collider pair
  using the same box math as the sweep, and the host seeds the `other` static
  with the other entity's name through `script_bind_text`. An undeclared
  section is a valid empty run, not a fallthrough. Acceptance: engine
  `58 passed, 0 failed`, including `::novascript_timer_and_contact_sections`
  (interval 16384, tick and timer bodies separate, default one second, seeded
  `other`, missing section a no-op, malformed interval rejected); Studio
  `sh tests/shell.sh` runs `on timer(0.25)` on the Player for 60 steps and
  requires `position=4.00, 1.40, 1.00`.   Contact dispatch was engine-tested only until ENG-06.006 added an end-to-end
  acceptance.
- **ENG-06.006 — `on contact` reads the physics boxes.** DONE. The pair scan
  moved out of the Studio into `world_contact_pairs`, so a contact signal uses
  the same boxes the sweep and the dynamic pair pass resolve, and
  `world_collider_center` reports where that body sits. A fitted box follows
  the entity scale and the bounds-centre offset, so a model standing on its
  origin now signals where it is drawn instead of at the entity origin.
  Acceptance: engine suite `69 passed, 0 failed`, including
  `::contact_pairs_use_the_physics_boxes` (a probe at a fitted box's centre
  `0.86` above the entity origin reports one pair where the plain scale-sized
  box reports none, the pair survives a scale of `2`, moving out of the box
  leaves no pair, and two scale-sized bodies still report one), and
  `sh tests/shell.sh` puts a static probe with an `on contact` script at the
  fitted showcase player's bounds centre and requires `contacts=1` with the
  script's `set self.z = 9` (`position=0.00, 0.86, 9.00`). Studio 0.21.0.
- **ENG-06.007 — `on contact begin` and `on contact end` edges.** DONE. The
  section table grew two slots (5 enter, 6 exit) and `script_contact_level`
  reads the word after `contact`, so `on contact begin`, `entered` or `began`
  is an enter edge and `end`, `exited` or `left` is an exit edge; an unknown
  word there is a bad header instead of a silently per-tick handler. Plain `on
  contact` keeps its every-tick meaning. The edge state lives in the document
  (`SceneState.contacts`), and `world_contact_begun`/`world_contact_ended`
  compare the tick's `world_contact_pairs` against it, so a resting pair
  informs a script once instead of on every step. Acceptance: engine suite `70
  passed, 0 failed`, including `::contact_edges_fire_once_per_pair` (the three
  headers map to 4/5/6 and a typo is rejected, each section runs only its own
  body, one overlap is one enter and no exit, moving out is one exit, and pair
  order does not change the pair), and `sh tests/shell.sh` requires `contacts=0`
  with `position=30.00, 1.86, 1.00` after eight ticks: the probe's enter
  counter reached `1`, its tick body moved it out, and its exit counter reached
  `1`. Studio 0.22.0.
- **ENG-06.008 — Trigger areas with `on area entered`/`on area exited`.**
  DONE. The collider column gained kind 3, an authored trigger volume: it
  reports overlaps through `world_area_pairs` (area against any other body)
  but is never swept, resolved or integrated, so gravity leaves it where it
  was placed and a dynamic body crosses it instead of bouncing off it. A pair
  with an area is not a contact, so `on contact`/`begin`/`end` cannot fire for
  a zone the author walks through. Two more section slots (7 enter, 8 exit)
  read `on area entered`/`exited` plus the `enter`/`began` and
  `exit`/`left` spellings and `on area_entered`/`on area_exited`; the edge word
  is required, so `on area` alone is a bad header. `world_area_begun` and
  `world_area_ended` diff the pair list against the document's last tick, and
  the Studio runs the sections only on the area entity's own script, seeding
  `other` with the body's name. Acceptance: engine suite `71 passed, 0 failed`,
  including `::area_triggers_report_bodies_without_blocking` (headers 7/8 plus
  aliases and a typo rejected, each section writing only its own amount, one
  area pair and no contact pair, moving out giving one exit, and an area under
  gravity staying put while a dynamic body crosses it), and `sh tests/shell.sh`
  requires `areas=0 contacts=0 position=20.00, 2.00, 2.00` after 100 ticks as a
  static runner crosses the zone once. Studio 0.23.0.
- **ENG-04.012 — The Script view belongs to the open scene.** DONE. The editor
  tracks a per-document `script_at` instead of the hierarchy selection: header
  pills list every script in the scene (red dot on a compile error), a pill or
  Attach Script switches the edited file, and selecting another entity no
  longer replaces it. Acceptance attaches scripts to Player and Crate 1, then
  selects Player and requires `script_at=1 script_pills=2` with a 17-line
  editor, and a picked `on timer` script proves the edited file is the Player's.
- **ENG-11.005 — Materials, axis arrows and rotate rings.** DONE. The host
  builds an eight-cell material sheet (steel, wood, stone, gold, red, green
  and blue plastic, pale emissive) with grain and a lit top edge, bound as the
  3D scene texture; each entity samples a cell from its sprite slot or a
  per-tag default, so the debug checker no longer colours every object. Axis
  handles end in a chevron, and Rotate mode draws a ring per axis whose screen
  tangent starts a constrained rotation. Acceptance requires the stone ground
  (`102,102,96`), the blue Player face (`30,87,144`), `NOVA_SCENE_MATERIALS=0`
  to change the viewport, `ringy:0,60` to give `history=1/1` and
  `rotation=0.87, 0.00, 0.50, 0.00`, and rotate mode to change the crop.
  Player, camera and light entities draw composed objects in entity-local
  space instead of one box: a person (pale head, blue torso and arms, dark
  legs), a camera (steel body, lens barrel, handle, record light) and a lamp
  (pale shade, gold bulb, steel stem), each part rotating and scaling with the
  entity. Acceptance samples the pale head (`114,117,119`) and blue torso
  (`30,87,144`).
- **ENG-04.013 — Object explorer, tile painting and refreshing prefabs.**
  DONE. The viewport carries a right-hand OBJECT EXPLORER card (name, tag,
  selection highlight) whose rows select entities before the scene pick.
  `B` arms a 2D paint brush: a click maps the orthographic plane back through
  two reference points and snaps to the cell, spawning a 1 m collider tile
  with the atlas brick. Instance Scene records the path, copied uids and each
  copy's transform; Update Prefabs re-reads the file and refreshes only the
  columns that still match the snapshot, which keeps per-instance edits.
  Acceptance: explorer row 1 selects `1:1`; two painted cells reach
  `entities=10 colliders=10 sprites=10` in the 2D workspace; branch, instance,
  a rewritten scale-x and a refresh give `entities=8` with
  `scale=2.00, 1.70, 0.80` on the instance. The link itself is saved with the
  document by ENG-04.014.
- **ENG-04.014 — Prefab links saved with the scene.** DONE. `scene_file.nova`
  is `nova-scene 9`: after the script blocks it writes one `prefab` line per
  Instance Scene call (the saved scene's path and ten tokens per copy: the
  stable entity id plus the snapshot position, velocity and scale), and
  `scene_read` returns them as `ScenePrefab`. `scene_write_prefabs` appends the
  links and `scene_write` still writes a link-free document, so an older scene
  is unchanged. Studio saves the open document's links and restores them on
  Open, so Update Prefabs still knows the prefab after a reopen: a transform
  group the copy has edited is the override and stays, while a group that still
  matches the snapshot follows the prefab file. The trace reports `prefabs=`,
  `prefab=` and `instance=` (the newest copy's live position and scale).
  Acceptance: `engine_test.nova::prefab_links_survive_a_scene_roundtrip` (both
  copies' ids and transforms written and read, byte-identical rewrite, and a
  link rejected in a version 8 file, on a token count that disagrees with the
  copy count, on an invalid copy id and on a missing path) and `shell.sh`, which
  instances the player with a 3,3,3 override, saves `nova-scene 9` with a
  `prefab scenes/Player.nova 1` line and `instance=2.00, 1.40, 1.00 scale=3.00,
  3.00, 3.00`, then reopens it in a second process with the prefab's x moved to
  1.00: `prefabs=1` and `instance=1.00, 1.40, 1.00 scale=3.00, 3.00, 3.00`
  means the position followed the prefab and the scale override stayed.
- **ENG-04.015 — Collider row, Prefabs panel and refreshing components.** DONE.
  The Inspector's Entity card carries a Collider row with Off / Solid / Trigger
  chips: a chip writes collider kind 0, 2 or 3, keeps a fitted box and its
  bounce, marks the document dirty and says what the kind does. The drawer
  gains a Prefabs tab listing each Instance Scene link with its copy count, an
  Unlink button per link and Update All; Unlink forgets the link and leaves the
  copied entities in the scene. Edit > Update Prefabs is now a real menu entry
  (the notice no longer points at a command that was only reachable by env
  hook). Update Prefabs also refreshes orientation, the copied components
  (model path, material, collider box and camera) and the prefab's own scripts,
  while position, velocity and scale keep their per-instance overrides. The
  trace reports `collider_kind=` and the newest copy's `material=`, `collider`
  and `scripts=` alongside `instance=`. Acceptance: a real chip press reaches
  `collider_kind=3` and survives save/reopen; editing a prefab's material,
  collider and script and then choosing Edit > Update Prefabs gives
  `material=5 collider_kind=3 scripts=1` on the copy while the transform
  snapshot still governs position; and a Prefabs-tab Unlink saves a document
  with no `prefab` line and `prefabs=0` while `entities=8`.
- **ENG-04.016 — Tile palette and erase brush.** DONE. The 2D paint mode draws
  a four-chip palette under the PAINT badge: Brick, Crate and Ball place a 1 m
  collider tile with that atlas cell, and Erase deletes the tile under the
  pointer. Painted tiles are tag 8 (`Tile`), so the eraser only removes the
  brush's own work and never an authored crate that happens to stand on the
  grid. The painter and the hit test share `paint_palette_x`/`paint_palette_y`/
  `paint_palette_w`, a chip press goes through `paint_set_brush`, and the cell
  rounds the pointer's world position because a 1 m tile is centred on whole
  coordinates. The trace reports `brush=`, `tiles=` and `tile_sprite=` at the
  end of the capture line. Acceptance: with paint armed, the Crate chip paints
  two cells (`brush=crate tiles=2 tile_sprite=4`, `entities=10 colliders=10
  sprites=10`), and the Erase chip then deletes one (`brush=erase tiles=1`,
  `entities=9 colliders=9`) while the other tile and every demo entity stay.
- **ENG-04.011 — Scenes of anything: open, save and instance any entity.**
  DONE. Every hierarchy row is a scene document: double-clicking it, or
  right-click > Open Scene, opens a tab containing that entity with every
  component column copied (camera, collider, sprite, velocity, transform) and
  its NovaScript component, at `scenes/<name>.nova`. Save Branch as Scene writes
  that branch through the existing `nova-scene 5` writer, so no new format is
  needed. Instance Scene imports a saved scene back into the current World with
  fresh entity ids, copies its script components and lands the selection on the
  first imported entity. The context menu is a real menu (`menu == 7`) anchored
  at the click and hit-tested through `menu_item_at`. Acceptance:
  `sh examples/scene-gui/tests/shell.sh` double-clicks `Player` and requires
  `docs=2 active=1 scene=Player entities=1`, right-clicks `Crate 1` and requires
  `scene=Crate 1`, checks `scenes/Player.nova` starts with `nova-scene 5` and
  has an `entity` line, and requires Instance Scene to reach `entities=8` from
  both the env hook and the context-menu click.
- **ENG-04.010 — Viewport navigation with the real buttons.** DONE. Two
  defects were behind "right-drag does nothing": `gui.m` puts the button number
  in the event's `delta` slot (the `code` slot is the click count) and the
  Studio decoded `code`, so a live right press arrived as a left click and
  selected the entity under the cursor; and AppKit's `otherMouseDown:` was
  never implemented, so a middle drag never reached Nova. `handle()` now reads
  the button from `event.delta`, `gui.m` emits `otherMouseDown:`,
  `otherMouseUp:` and `otherMouseDragged:` with button 3 plus a matching
  `rightMouseUp:`, and `camera_drag_mode` pans on the middle button in both
  workspaces while the right button keeps orbiting (`Shift`+right and
  `Option`+right pan). `rmb:`/`mmb:` test kinds build a real `gui.Event` and go
  through `handle()` → `handle_drag` → `handle_mouse_up`, so the decoding is
  covered by acceptance, not only by a direct call to the handler. Clicking
  empty space still clears the selection. Installed as Studio 0.15.0.

## ENG-05 — 2D vertical slice

- **ENG-05.002 — Tilemap scene and 2D collision.** DONE.
  `libraries/nova-engine/src/collide.nova` is a Q16.16 swept AABB: axis entry
  and exit, earliest contact, snap-to-face resolution and percent restitution,
  with no metre/millipixel conversion. `libraries/nova-engine/src/tilemap.nova`
  parses and writes `nova-tiles 1` (`tile`, `size`, rows of `.`, `#`, `o`) and
  builds a World with one static collider per `#` and a dynamic spawn per `o`,
  centred on the origin; parse is strict and all-or-nothing. `World` gained
  `coll` (0 none, 1 dynamic, 2 static) and `coll_bounce` columns plus
  `world_coll_kind`, `world_coll_bounce`, `world_set_collider`,
  `world_clear_collider` and `world_collider_count`. The fixed tick leaves
  static tiles untouched, sweeps dynamic colliders against every static tile
  and reflects by restitution; scenes with no colliders tick exactly as before.
  Studio 0.11.0 adds Assets > Create Tilemap Scene (built-in 10×7 arena or
  `NOVA_TILEMAP`), gives the 2D scene paddle/brick static colliders and a
  dynamic ball, draws 2D entities as unlit XY plates instead of lit cubes, and
  reports `colliders=` and the ball position in the trace. Acceptance:
  `engine_test.nova::collision_2d_sweeps_and_bounces` (3 m step over a 1 m gap
  contacts at 21845/65536, reflection and a dead bounce),
  `::dynamic_body_rests_on_static_tile` (gravity, 300 steps, rest at -0.55,
  static tile unmoved), `::tilemap_builds_real_tiles` (strict rejects, 38 solid
  tiles + 1 spawn, 39 colliders, 240 steps bouncing on both axes inside the
  border) and the collider round trip in `::scene_file_roundtrip`; `shell.sh`
  builds the scene through the Assets menu, requires 39 entities/39 colliders,
  and requires 120 Play ticks to move the ball from `-0.38,-1.50` to
  `-0.22,-1.35` with a changed viewport crop. Installed as 0.11.0.
- **ENG-05.003 — Sprite sheet import and atlas cells.** DONE.
  `libraries/nova-engine/src/sprite.nova` parses and writes `nova-atlas 1`
  (`image`, `size`, `cell`, then named `name col row` entries), rejects a bad
  grid, a bad entry or a duplicate name whole, and returns Q16.16 UV rects for
  a row-major cell index. `World` gained a `spr` column (0 none, N selects cell
  N-1) with `world_sprite`, `world_set_sprite`, `world_clear_sprite` and
  `world_sprite_count`; spawn resets it, and `nova-scene 3` writes it as the
  20th entity column while version 1 and 2 files still load. `runtime/metal.m`
  gained a cached scene texture, a synthesized four-cell sheet, per-draw UV
  rects applied by the vertex shader and a slot clear; the ABI is still Int
  handles, Ints and strings. Studio 0.12.0 loads `assets/sprites.nova` and its
  PNG (`NOVA_SPRITES` overrides, `builtin` forces the host sheet), maps the
  crate/brick/paddle/ball tags to cells in the 2D and tilemap scenes, and draws
  one atlas cell per plate. Open switches to the 2D workspace when a loaded
  scene carries 2D colliders. Acceptance:
  `engine_test.nova::atlas_parses_and_maps_cells` (cell names, the 32768..49152
  UV quarter, strict rejects), `::sprite_component_lifecycle` (set, clear,
  count, tick persistence, despawn) and the sprite column in
  `::scene_file_roundtrip` plus version 2 compatibility; `shell.sh` requires
  `sprites=39 atlas=sprites.png`, a built-in run whose crop differs, a
  `nova-scene 3` file with 20 fields, and a reopened tilemap scene with 39
  entities, 39 colliders, 39 sprites and a byte-identical viewport crop.
  Installed as 0.12.0.
- **ENG-05.004 — Dynamic-vs-dynamic 2D collision.** DONE.
  `collide.nova` gained `bbox_pair`, which takes two dynamic boxes and returns
  both corrected positions and velocities: the overlap is measured on each
  axis, the shallower axis is the contact normal, both bodies move out by half
  the penetration (the odd unit goes to `b`, so the pair ends exactly
  touching), and an equal-mass impulse with the smaller of the two restitutions
  exchanges the normal velocity. A pair already moving apart is separated but
  keeps its velocities, so a bounce cannot reverse itself. `world_tick` runs
  one pair pass in slot order after the static pass, which means a scene with a
  single dynamic body takes exactly the previous path and a scene with none is
  untouched. Acceptance: `engine_test.nova::dynamic_pair_separates_and_exchanges`
  (100% restitution swaps 2/-1, 0% merges both at 1, a separating pair keeps
  its velocities, a vertical overlap resolves on Y, touching and missing pairs
  report no hit) and `::dynamic_bodies_bounce_off_each_other` (two 1 m bodies
  close a 3 m gap, leave with each other's speed and end on their own sides).
- **ENG-05.001 — Studio 2D workspace.** DONE. File > New 2D Scene builds a real
  eight-entity World — paddle, ball and six bricks as flat plates — and switches
  the centre view to an orthographic XY camera built from `mat4_ortho` over a
  look-at from `(0,0,10)`. `2` and the toolbar `2D` chip toggle the workspace
  over any existing World, so the 3D demo can be inspected in 2D without
  rebuilding it. Move drags X/Y with screen-down as -Y, the gizmo shows X/Y
  only, right-drag pans in the plane and scroll converts to ortho half-height.
  Game renders the same orthographic view with its overlays hidden. Acceptance:
  `sh examples/scene-gui/tests/shell.sh` creates the 2D scene through the File
  menu (`entities=8`, `selected=0:1`, `dim=2d`), free-drags the paddle to
  `3.00, -1.00, 0.00` with `history=1/1`, drags its Y handle to
  `0.00, 0.80, 0.00`, and requires the 2D viewport crop to differ from both the
  3D base and the dragged crop. Installed as Studio 0.8.0.

## ENG-11 — 3D vertical slice

- **ENG-11.001 — Lit textured mesh.** DONE. The Metal vertex is now 48 bytes
  with a packed normal; a third geometry is a white-tinted checker cube with
  per-face normals. `nova_metal_light(handle, enabled, x, y, z)` sets one
  directional light from Q16.16 scalars, and lighting defaults off so the quad
  and colour cube are unchanged. Acceptance: `sh examples/metal-lab/tests/lit.sh`
  reports `mode=lit geometry=2 light=1 texture=1`, captures at 1800×1280 and
  1280×960, and passes 19 face/texture/lighting probes. The same red texture
  quadrant reads 213 on top, 165 on front and 149 on right.
- **ENG-11.002 — 3D camera and cube physics.** DONE in the Metal lab. The host
  exposes polled orbit/pan/zoom deltas as five Int slots, still with no
  callbacks. A lit checker cube is driven by the existing swept-AABB physics
  with gravity and bounce; `NOVA_METAL_CAMERA=front|orbit` selects the same
  camera state used by the input path. Acceptance:
  `sh examples/metal-lab/tests/physics.sh` captures the same step through two
  camera poses and a second state after 60 ticks; cube pixels move from
  `body=204,148` to `111,170`, and 11 camera/motion probes pass. The interactive
  path is `NOVA_METAL_MODE=physics` with no `NOVA_METAL_SHOT` (drag orbits,
  shift/right-drag pans, scroll zooms).
- **ENG-11.003 — Studio 3D viewport.** DONE. `runtime/metal.m` now has an
  offscreen session, a bounded 64-entry MVP draw list, a built-in checker
  texture and a shared BGRA frame. `runtime/gui.m` composites that frame into
  the shell bitmap through a weak internal symbol, so `gui.save_png` includes
  the viewport without a child window. Studio builds one Q16.16 MVP per live
  entity, keeps the grid and selected-player box as Nova GUI overlays, and Game
  suppresses those overlays while keeping the Metal scene. Acceptance:
  `sh examples/scene-gui/tests/shell.sh` reports `viewport=metal`, passes 15
  pixel checks including Metal clear/texture and grid/Game differences, and
  completes a 5-frame live loop. Both captures are 2880×1800; installed as
  Studio 0.3.0, signature verified.
- **ENG-11.004 — Studio Game Camera view.** DONE. The demo world adds a tag-6
  Game Camera at `(0, 2.60, 7.50)` with a -12° pitch. Game derives eye,
  forward and up from its World position/rotation, hides the camera entity and
  editor overlays, and leaves Scene on the editor camera. Moving the
  camera through the inspector changes Game without a runtime camera API.
  Acceptance: the shell test compares Scene and Game crops, then selects the
  camera, edits Position to `(0, 2.20, 4.00)` and requires the Game crop to
  change; `selected=6:1 history=1/1`.

## Next action

Grow NovaScript with functions, arrays, strings, `break`/`continue` and trig,
followed by signal-style hooks beyond the tick. Prefabs and prefab references,
then tile painting, remain the next content slices. Free panel docking and
draggable/reorderable scene tabs remain later editor work.

## Open — requested, scoped, not started

- **ENG-07.001 — 3D asset importer.** PARTIAL. Shipped: a Wavefront OBJ
  parser (`mesh.nova`) for `v` and `f` with fan-triangulated polygons,
  `v/vt/vn` corners, negative indices, decimal/exponent numbers, computed face
  normals, a 4096-triangle cap and all-or-nothing errors; a `mesh` path column
  on `World`; `nova-scene 6` carrying that path next to an authored material
  cell; and the Studio path — type a path into the Inspector Model row, press
  Assets > Import OBJ… for the native `.obj` picker, or use Import
  Player/Camera/Lamp Model, to draw the model through the host's mesh pass in
  world space. OBJ `usemtl` names map to the eight host material cells
  (`steel`, `wood`, `stone`, `gold`, `red`, `green`, `blue`, `pale`,
  case-insensitive), so one model carries real part colours; an authored
  entity material overrides every part. Paths with spaces are stored `%20` in
  the scene token. File > Blender Showcase loads a starter scene whose player
  (head, hair, hands, backpack, boots), tripod camera and desk lamp are
  modelled OBJ files kept in `src/models.nova` and `assets/models/`.
  Acceptance: engine parser/group/scene round-trip tests, showcase probes on
  shirt and boots, a swatch repaint covering every part, a typed path (with
  spaces) surviving save/reopen, the picker importing and cancelling through
  `NOVA_GUI_OPEN_PANEL_PROBE`, and builtin models reloading. Also shipped:
  per-corner `vn` normals (a face without one keeps its computed normal),
  `mesh_bounds`/`mesh_half_extents`, and a deterministic `nova-mesh 1` cache
  asset (`name`, `source`, validated `bounds`, one `tri` line per triangle)
  that Studio writes beside the OBJ and prefers while its source length still
  matches; and mesh-fitted box colliders (`World.coll_hw/coll_hh` plus the
  `coll_ox/coll_oy` bounds-centre offset, `world_set_collider_box`,
  `world_collider_offset`, `nova-scene 8` writing the extents and offset after
  the entity id, Component > Fit Mesh Collider). A fitted box and its offset
  are model-space data, so the tick scales both by the entity: scaling a model
  now scales its body instead of leaving it at the pre-edit size. Acceptance: engine
  `mesh_obj_smooth_normals_and_bounds`, `mesh_asset_roundtrip_and_rejects`,
  `mesh_collider_fits_model_bounds` (a fitted body rests at `0.50` where a
  scale collider rests at `0.00`, with a version 6 fallback) and
  `mesh_collider_offset_centres_the_fitted_box` (a figure standing on Y 0 gets
  offset `0.00, 1.00` and rests at `-0.50` instead of sinking 1 m, with a
  version 7 fallback) and `mesh_collider_follows_the_entity_scale` (a box of
  `1 x 2` model metres on a `2, 2, 1` entity sweeps `2 x 4` and rests feet-on
  at `-0.50` where unscaled extents would sink it 3 m, while a plain collider
  still scales once); `shell.sh` writes and reads `camera.obj.novamesh`
  (`mesh_source=6779`), fits `collider_box=0.40, 0.86 collider_offset=0.00,
  0.86` on the player, requires `collider_half=0.80, 1.72` after scaling it to
  `2, 2, 1`, saves 27-field `nova-scene 8` entities and reopens them still
  fitted, still offset and still 3D. Missing: triangle-level colliders.
- **ENG-08.001 — Menu designer in the 2D scene.** OPEN. Scope: 2D UI components
  (panel, label, button) as World component columns with rects in Q16.16, a
  `menu` scene kind whose template is a NovaScript menu controller, a designer
  overlay that draws and drags the rects in the 2D workspace, and Game-view
  pointer events that reach the component under the cursor. Save/load through
  the existing `nova-scene` writer, with a `menu` block only if the rects cannot
  ride the entity columns. Acceptance: draw/drag/resize through the real hit
  test, a saved/reopened menu, and a click in Game switching the selected item.
  Not started; there is no UI component or pointer-routing model yet.
