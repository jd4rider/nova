# Session: fitted collider offset

Date: 2026-11-29
Branch: `main`
Owner prompt: "next" after the mesh-cache slice, i.e. the remaining recorded
ENG-07.001 gap that a box could close.

## What shipped

- `World` gained `coll_ox`/`coll_oy`, the offset from the entity origin to the
  centre of a mesh-fitted box, with `world_collider_offset`. The box setter is
  now `world_set_collider_box(world, id, kind, bounce, half_x, half_y, off_x,
  off_y)`; a plain `world_set_collider` clears extents and offset together.
- `world_tick` builds every mover, wall and pair box at `px + coll_ox`,
  `py + coll_oy` and converts a resolved box position back to the origin, so a
  scene with zero offsets ticks exactly as before and the static and dynamic
  passes agree about where a body is.
- `mesh_center` returns the midpoint of the mesh bounds. Component > Fit Mesh
  Collider now stores that centre as the offset, so a model modelled standing
  on Y 0 (the showcase player, whose bounds are `0.00..1.72`) gets a body where
  it is drawn instead of one centred on the entity origin.
- `nova-scene 8` appends `coll_ox coll_oy` after the half extents: 27 entity
  columns. Version 7 lines still load with a centred box, and versions 1-6 are
  unchanged. The trace line reports `collider_offset=`.
- Studio 0.19.0.

## Decisions

- The offset is stored in metres in model space and is not multiplied by the
  entity scale, matching the fitted half extents, which also ignore scale. A
  later scale edit still leaves the body where it was; that limit is unchanged.
- Only a fitted box carries an offset. `world_set_collider` zeroes it, so a
  scale-sized body can never be silently displaced.
- The offset applies to the fitted box as a whole (X/Y), not to individual
  triangles: the physics substrate is still one swept AABB.

## Verification

- Engine: `67 passed, 0 failed`, including the new
  `mesh_collider_offset_centres_the_fitted_box` (centre `0.00, 1.00`, body
  origin rests at `-0.50` instead of `0.50`, round trip byte-identical, v7
  fallback offset `0`).
- Studio acceptance: `sh tests/shell.sh` exit 0. Fit Mesh Collider now reports
  `collider_box=0.40, 0.86 collider_offset=0.00, 0.86`; the saved scene is
  `nova-scene 8` with 27 fields and a non-zero fourth-from-last column, and the
  reopen still reports the offset at `dim=3d`.
- Install: `/Applications/Nova Engine Studio.app` 0.19.0, signature verified.

## Open

- Triangle-level colliders remain the only recorded ENG-07.001 gap. They need a
  polygon segment substrate rather than the current swept AABB, so they are a
  separate slice. The 4096-triangle cap, per-group materials, byte-length cache
  invalidation and the scale-independent box all remain as recorded.
