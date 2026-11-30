# Session: imported OBJ models and an authored material picker

Date: 2026-11-29
Branch: `main`

## What the owner asked for

"actual camera shaped camera... light shaped light... not just boxes.... player
should be some kind of player.... use blender...." and then "do followups too"
for OBJ import, a material picker and a Blender-friendly starter scene.

## What shipped

- `libraries/nova-engine/src/mesh.nova`: an OBJ subset parser (vertices, faces,
  quads fan-triangulated, `v/vt/vn` corners, negative indices, decimal and
  exponent numbers to Q16.16, computed flat normals, 4096-triangle cap,
  all-or-nothing errors). Pure; the host reads the file.
- `World` gained an authored `material` column (0 = auto, 1-8 = material cell)
  and an imported `mesh` path column, plus setters/getters and `world_mesh_count`.
  A reused pool slot resets both, so a new entity cannot inherit a dead
  entity's model.
- `nova-scene 6` writes `mat` and `mesh` before the entity id (`-` for none) and
  still reads versions 1-5. The shell's header/column checks moved to 6/23.
- Studio draws an entity's model through the host's existing mesh pass: world
  space corners are transformed in Nova, each vertex samples the centre of the
  entity's material cell on the material sheet, and the shader lights it with
  the computed normal. `nova_metal_mesh_texture_materials` binds that sheet to
  the mesh pass.
- Inspector: a Material swatch row in the Entity card (steel, wood, stone,
  gold, red, green, blue, pale) and a Model row in the World card that accepts
  a typed `.obj` path. Assets menu: Import Player/Camera/Lamp Model and Clear
  Model. File menu: Blender Showcase, a starter scene authored in metres with
  imported player, camera and lamp plus a wood crate.
- `examples/scene-gui/src/models.nova` holds the three OBJ files as text, byte
  for byte with `examples/scene-gui/assets/models/*.obj`, so the installed app
  (which bundles only its binary) draws the same showcase. The `.mtl` files are
  there for Blender.

## Decisions

- Reused the voxel mesh pass instead of adding a triangle path to the scene
  draw list: it already has a camera, depth and vertex colours, and the Int ABI
  did not change beyond one texture-binding function.
- Paths are stored as one scene token, so spaces are rejected while typing and
  a path cannot silently corrupt the scene line.
- Server-side scene files carry the model path, not geometry, matching how the
  atlas is referenced; a missing model falls back to the entity's box.
- OBJ `usemtl` is ignored: one material per entity, chosen in the Inspector.
  Multicolour models would need per-triangle material slots and are recorded as
  the next step.

## Verification

- Engine: 62 passed, 0 failed (four new tests).
- Studio acceptance: exit 0 with four new groups (showcase, swatch repaint,
  typed OBJ save/reopen, builtin model reopen) and the scene format checks
  updated to version 6 with 23 entity columns.

## Open

- `nova-mesh 1` cache asset with bounds; `vn` smooth normals; mesh colliders;
  prefab provenance still unsaved.

## Followups (same day)

- **Per-part colours.** `mesh.nova` tracks the last `usemtl` and records a cell
  per triangle (`mesh_group`), mapping `steel wood stone gold red green blue
  pale` case-insensitively and leaving other names at -1. `draw_model` samples
  the group's cell unless the entity has an authored material, which overrides
  the whole model. The generated OBJ files now name their materials after the
  cells (`o Torso` + `usemtl blue`), and the showcase entities use auto
  material 0. Engine test `mesh_obj_named_groups_pick_material_cells`.
- **Native picker.** `nova_gui_panel(2)` filters `.obj` and a new
  `NOVA_GUI_OPEN_PANEL_PROBE` answers it without a modal (it is checked before
  `NSApp`, because the offscreen capture has no app). `gui.pick_model()` wraps
  it; Assets gains Import OBJ… as item 4 and Clear Model moves to 5.
  `import_model_dialog` calls the same loader a typed path uses.
- **Paths with spaces.** `app_load_model` stores the path with spaces as `%20`
  and decodes for reading, the Inspector row and the summary, so a picked file
  under `Application Support` works; the typed field accepts spaces again.
- **Better models.** Player: separate hips/chest/backpack, upper and lower
  arms, hands, upper/lower legs, boots, neck, head and hair (18 parts, 108
  triangles). Camera: body, top plate, two-stage lens with hood, handle,
  record light, viewfinder, dial and a three-leg tripod whose feet sit at the
  showroom floor (13 parts, 150 triangles, lens down -Z so Game looks through
  it). Lamp: base, stem, gold joint, angled arm, shade and bulb (6 parts, 126
  triangles).

## Verification (followups)

- Engine: 63 passed, 0 failed.
- Studio acceptance: exit 0; the showcase probes are now `1360,740` blue shirt
  and `1360,890` wood boots (both from `usemtl`), red override covers both, and
  the new space-path and picker groups pass.
