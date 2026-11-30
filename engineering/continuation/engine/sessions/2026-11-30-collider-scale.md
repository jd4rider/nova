# Session: fitted collider follows the entity scale

Date: 2026-11-30
Branch: `main`
Owner prompt: "next" after the collider-offset slice, i.e. the recorded
ENG-07.001 limit that a fitted box ignores a later scale edit.

## What shipped

- `world_half_x`/`world_half_y` multiply a fitted box by the entity's absolute
  scale, so a model scaled in the Inspector or a drag is collided at the size
  it is drawn. A plain `world_set_collider` still returns half the scale and is
  scaled exactly once.
- New `world_offset_x`/`world_offset_y` apply the entity's signed scale to the
  bounds-centre offset. `world_tick` now builds every mover, wall and pair box
  at `px + world_offset_x(...)` and converts a resolved box position back the
  same way, so the two passes still agree about where a body is.
- The trace line reports `collider_half=`, the sweep's extents, beside the
  authored `collider_box=`.
- Studio 0.20.0.

## Decisions

- The authored extents and offset stay in model-space metres. Making the stored
  values world-space would rewrite every saved scene and lose the meaning of a
  later scale edit; applying the scale at tick time keeps `nova-scene 8`
  unchanged and older files exact.
- Negative scale mirrors the geometry, so the offset multiplies by the signed
  scale while the extents use the absolute value.
- A fitted box with a zero half extent still falls back to half the entity
  scale for that axis, matching the previous behaviour.

## Verification

- Engine: `68 passed, 0 failed`, including the new
  `mesh_collider_follows_the_entity_scale` (a `1 x 2` model-metre box on a
  `2, 2, 1` entity sweeps `2 x 4` with a 4 m offset and rests feet-on at
  `-0.50`; unscaled extents and offset would sink it 3 m; a plain collider at
  scale 2 is `1`, not `2`; the scene round trip is byte-identical).
- Studio acceptance: `sh tests/shell.sh` exit 0, 42 `shell:` groups. The new
  group scales the showcase player to `2, 2, 1`, fits the collider and requires
  `collider_box=0.40, 0.86 collider_half=0.80, 1.72`.
- Install: `/Applications/Nova Engine Studio.app` 0.20.0, signature verified.

## Open

- Triangle-level colliders remain the only recorded ENG-07.001 gap. They need a
  polygon segment substrate rather than the swept AABB, so they stay a separate
  slice; the 4096-triangle cap, per-group materials and byte-length cache
  invalidation also remain as recorded.
