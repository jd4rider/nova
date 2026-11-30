# 2026-11-30 — Collider row, Prefabs panel, prefab component refresh

Studio 0.25.0. Three follow-ups from the prefab-link slice, delivered together.

## What changed

- **Inspector Collider row.** The Entity card's middle line (which only repeated
  the entity handle already shown under the name) is now a Collider row with
  Off / Solid / Trigger chips. `app_set_collider_kind` writes collider kind 0,
  2 or 3 through `world_set_collider_box`, so a fitted mesh box and its bounce
  survive the change. The trace reports `collider_kind=`.
- **Prefabs drawer tab.** `drawer_tab_x` and the Prefabs panel list each
  Instance Scene link with its name, copy count and path, one Unlink button per
  link and Update All. `unlink_prefab` forgets the link but never the copied
  entities. Edit > Update Prefabs is now a real menu item (it had only been an
  env hook while the notices advertised it).
- **Update Prefabs refreshes more than transforms.** Orientation, the authored
  components (model path, material, collider box and camera) and the prefab's
  own scripts follow the prefab. The position, velocity and scale groups keep
  the existing snapshot-based override rule. Scripts refresh in prefab order;
  scripts added to a copy after import are kept. New model paths are parsed
  through `app_load_scene_models` after the refresh.
- **Trace.** The newest copy's line now ends with `material=`, `collider_kind=`
  and `scripts=`, so acceptance can see the refreshed components.
- Studio version 0.24.0 -> 0.25.0 in `VERSION`, `nova.toml`, `app_version()` and
  the shell gate.

## Evidence

`cd examples/scene-gui && sh tests/shell.sh` exits 0 with the four new groups:

- `shell: the Inspector made a trigger area that survived save and reopen`
  (Trigger chip -> `collider_kind=3`, saved, reopened as kind 3)
- `shell: Update Prefabs refreshed components and scripts, keeping transform
  overrides` (prefab edited to material 5, collider kind 3 and one script;
  Edit > Update Prefabs reaches `material=5 collider_kind=3 scripts=1` on the
  copy, with the position still following the prefab)
- `shell: the Prefabs panel unlinked a link without deleting its entities`
  (`prefabs=0`, `entities=8`, no `prefab` line, still 0 after a fresh reopen)

The engine suite is unchanged at 72 tests because this slice is Studio-only.

## Limits left open

- Components and scripts follow the prefab as a whole; only the three transform
  groups have per-instance overrides.
- The Prefabs panel shows four links and a "+ N more" line, and has no rename,
  replace or per-link refresh. Unlink is not undoable.
- Tile erase/palette and the 2D menu designer remain the next authoring work;
  triangle-level colliders remain the 3D import gap.
