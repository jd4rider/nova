# 2026-11-30 — prefab links saved with the scene

One slice: Instance Scene's link back to a saved scene lived only in the open
document, so reopening a scene forgot its prefabs and Update Prefabs could not
run. The link is now part of the document, and an edited transform group stays
an override across a save and reopen.

## Changes

- `scene_file.nova`: the format is `nova-scene 9`. A document that instances
  saved scenes carries one line per Instance Scene call,
  `prefab <path> <n> <uid px py pz vx vy vz sx sy sz>…`, written after the
  script blocks. `ScenePrefab` is the parsed shape and `scene_write_prefabs`
  appends the lines; `scene_write` still writes a link-free document, so every
  earlier caller and file is unchanged. The reader rejects a `prefab` line in a
  version 8 file, a token count that disagrees with the copy count, a copy
  without a valid entity id and a link without a path, and versions 1–8 still
  load. A link's copy ids are validated as ids, not resolved: an entity the
  user has since deleted must not make the whole scene unreadable.
- Studio `main.nova`: `SceneState.prefabs` is written with the document
  (`scene_prefab_list`) and restored on Open (`prefab_ref_list`), so Update
  Prefabs works after a reopen. The trace reports `prefabs=`, `prefab=` (the
  newest link's path) and `instance=` (its first copy's live position and
  scale), because the copy is not necessarily the selected entity after a
  reopen. Two acceptance hooks sit next to the existing prefab ones:
  `NOVA_SCENE_PREFAB_OVERRIDE=<raw>` sets the copy's scale (the whole group,
  the same unit the refresh compares), and `NOVA_SCENE_PREFAB_MOVE=<raw>`
  rewrites the prefab file's position-x through the new
  `prefab_rewrite_column`.
- Studio version 0.24.0 in `VERSION`, `nova.toml`, `app_version()` and the
  shell gate.

## Acceptance

- Engine `72 passed, 0 failed`, including
  `prefab_links_survive_a_scene_roundtrip`: two copies round-trip ids,
  positions, velocities and scales, the loaded document rewrites byte-for-byte,
  a link-free `scene_write` document has no `prefab` line, and the four
  malformed variants above are rejected whole.
- `sh tests/shell.sh` exit 0. The new group instances the player, overrides the
  copy's scale to 3,3,3 and saves: the file starts `nova-scene 9`, carries
  `prefab scenes/Player.nova 1`, and the trace reads
  `instance=2.00, 1.40, 1.00 scale=3.00, 3.00, 3.00`. A second process reopens
  that file, moves the prefab's x to 1.00 and refreshes: `prefabs=1`,
  `entities=8` and `instance=1.00, 1.40, 1.00 scale=3.00, 3.00, 3.00` — the
  position followed the prefab, the scale override stayed.
- Installed `/Applications/Nova Engine Studio.app` 0.24.0,
  `codesign --verify --strict` clean (exit 0); the installed binary with the
  same hooks reports `version=0.24.0`, `prefabs=1` and writes a `nova-scene 9`
  file.

## Left open

- Only the position, velocity and scale groups refresh; components, scripts,
  the material cell and the model path still follow only at import.
- The override unit is a whole group, not a single axis.
- No asset panel listing a project's prefabs, and no way to unlink a prefab.
