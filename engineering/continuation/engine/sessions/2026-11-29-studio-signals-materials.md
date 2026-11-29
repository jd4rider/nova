# 2026-11-29 — Signals, scene-owned scripts, materials and Studio authoring

Second slice after NovaScript v2, driven by owner feedback while work was in
progress: the Script tab must belong to the open scene (Godot-style), the 3D
view must stop showing red/green/blue boxes, the gizmo needs arrows and ring
rotation, and the Studio needs an object explorer, tile painting and prefabs.

## Done

- **ENG-06.005 — `on timer` and `on contact`.** Sections now live in an explicit
  start table (1 start, 2 tick, 3 timer, 4 contact) and a run stops at the next
  section's start, so bodies cannot fall into each other and order is free.
  `on timer(0.25)` parses a Q16.16 interval (one second default); Play counts
  fixed steps and fires on the rounded step count, so 0.25 s fires at steps
  15/30/45/60 exactly. `on contact` runs per overlapping collider pair, with
  `other` seeded as a string static by the host. Missing sections are empty
  runs. A regression surfaced here: top-level `let` initialisers above the
  first header belong to `on start`, so `starts[1] = 0` when a start section
  exists.
- **ENG-04.012 — the Script view belongs to the document.** `SceneState.script_at`
  plus header pills listing every script in the scene (red dot on error); the
  hierarchy selection no longer changes the edited file, and Attach Script
  selects the new slot. Editor functions that used the selected entity now use
  `app_script_active`.
- **ENG-11.005 — materials and gizmo.** The host builds an 8-cell material
  sheet (steel, wood, stone, gold, red/green/blue plastic, pale) and the 3D
  pass samples it through the existing per-instance UV rect; the debug checker
  was what made every object a coloured box. Defaults follow the tag (ground
  stone, crates wood, player blue, light pale, pedestal gold). Axis handles end
  in a chevron; Rotate mode draws a ring per axis whose screen tangent starts a
  constrained rotation.
- **ENG-04.013 — explorer, painting, prefabs.** Right-hand OBJECT EXPLORER card
  over the viewport, rows select. `B` toggles a 2D paint brush; the click maps
  back through two projected reference points and snaps to the cell, spawning a
  1 m collider tile with the atlas brick. Instance Scene records path, uids and
  each copy's transform; Update Prefabs re-reads the file and refreshes only
  columns that still match the snapshot, keeping per-instance edits.

## Checks

- `nova-tool test` in `examples/engine-lab` → `58 passed, 0 failed`
  (`::novascript_timer_and_contact_sections` is the new one).
- `sh examples/scene-gui/tests/shell.sh` → exit 0 with new groups for the
  scene-owned Script view, timer signal, rotate ring, material pass, prefab
  refresh, explorer selection and painting.
- Studio 0.17.0 reinstalled; `codesign --verify --strict` clean. The installer's
  icon step still logs a render failure in this headless shell.
- Visual check by capture: materials on the demo scene, Object Explorer card,
  rotate rings around the Player.

## Limits

- Contact dispatch has no Studio acceptance (engine-tested only).
- Prefab provenance is per document and unsaved; only transforms refresh, and
  the override branch has no acceptance.
- Painting has no erase, palette, flood fill or layer model, and painted cells
  are ordinary entities rather than tilemap data.
- The material sheet is host-built with no per-object picker or imported mesh.
