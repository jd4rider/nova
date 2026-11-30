# Session — contact signals use the physics boxes (2026-11-30)

Studio 0.21.0. Closes the gap between the collider work and NovaScript's
`on contact`: the signal now measures the same boxes as the simulation.

## What changed

- `world.nova` gained `world_contact_pairs(world)`, the overlapping-pair scan
  the Studio used to own, and `world_collider_center(world, id)`, which reports
  the body centre (entity position plus the fitted box's scaled offset).
  `world_contact_pairs` reads `world_half_x/y` and `world_offset_x/y`, so a
  fitted box follows the entity scale and the bounds-centre offset exactly as
  the sweep, the wall lookups and the dynamic pair pass do.
- Studio `main.nova` dropped `script_contact_pairs` (which used
  `world.sx / 2` at the entity origin) and calls the engine helper. The trace
  gained `contacts=` beside `collider_offset=`. New `NOVA_SCENE_CONTACT=1` hook
  builds the acceptance scene: it fits the selected entity's collider if it has
  none, spawns a static 0.2 m probe at the body centre and attaches an
  `on contact` script that writes `self.z = 9`.
- Test `contact_pairs_use_the_physics_boxes`: a probe at the fitted centre is
  one pair (the plain box sees none), the pair survives a `2, 2` scale, moving
  out of the box leaves no pair, and two scale-sized bodies still pair.
- `shell.sh` new group: showcase player + `5:4` fit + probe + one tick requires
  `contacts=1` and `position=0.00, 0.86, 9.00`. Version gate 0.20.0 → 0.21.0.
- `VERSION`, `nova.toml` and the hardcoded `app_version()` → 0.21.0.

## Checks

- Engine suite `69 passed, 0 failed` (`contact_pairs_use_the_physics_boxes`
  68 → 69).
- `sh tests/shell.sh` exit 0; the new group prints
  `contacts=1 … position=0.00, 0.86, 9.00`.
- Installed `/Applications/Nova Engine Studio.app` 0.21.0, `codesign --verify
  --strict` clean; the installed binary with the same hooks reports
  `version=0.21.0 contacts=1` and wrote its capture.

## Notes

- Contact is still per tick rather than an enter/exit edge; a resting pair
  reports every step. The body box is now shared, so an edge signal would be a
  small follow-up on top of `world_contact_pairs`.
- Triangle-level colliders remain the only recorded ENG-07.001 gap.
