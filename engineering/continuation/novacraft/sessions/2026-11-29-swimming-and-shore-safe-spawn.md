# Session 5 — swimming and shore-safe spawn

## Problem

A normal world whose 25×25 spawn square was all ocean left `spawn_x/spawn_z` at
0, 0. `player_spawn` then stood the player on `store_surface_y`, which skips
water, so the feet landed on the seabed and the camera looked through the sea
from below. Swimming only damped the fall and let Space push up at 2.5 blocks/s,
but nothing kept a player at the surface, and step assist required `grounded`,
so a swimmer could never climb a one-block beach.

## Change

- `world_spawn_column_ok` replaces the inline spawn column test: land at or
  above `sea_level + 1` with a 3×3 patch of four open cells. `world_new` scores
  the same 25×25 square, then walks rings out to radius 32 (the edge of the
  generated −2..2 chunks) and takes the most open land column in the first ring
  that has any. Ocean columns reject on the centre surface, so an all-water
  square costs only one surface scan per candidate.
- `player_spawn` lifts a flooded column to `sea_level + 1`, so even a world with
  no land in range starts above the waves instead of on the seabed.
- `world_safe_player` applies the same lift on load for a save made before this
  change, but only below sea level so a mountain lake is untouched.
- Water tick: `submerged` is the head cell being water. Space rises, Ctrl (the
  existing `down` input) dives, and with neither held a player whose head is
  above the waterline floats instead of sinking. Terminal sink is 3 blocks/s.
- Step assist now also runs for `work.in_water`, which is what lets a swimmer
  with forward held climb a one- or two-block shore; the lift is unchanged.

## Verification

```
$ ../../examples/nova-tool/target/nova/nova-tool test
27 passed, 0 failed
```

Five new tests: `a_flooded_column_spawns_the_player_at_the_waterline`,
`a_new_world_never_starts_the_player_under_water` (seeds 12345 and 777),
`swimming_rises_with_space_from_the_seabed`, `an_idle_swimmer_floats_at_the_surface`,
and `swimming_climbs_onto_a_one_block_shore` (water at sea level next to a
one-block sand ledge: the player ends at y=40, grounded, x past the shore).

Runtime, normal terrain save (`NOVACRAFT_AUTOWALK=420`):

```
novacraft: autowalk start x=0 z=-12 chunks=25
novacraft: walk t=60  x=6 y=50 z=-17 grounded=true water=false
novacraft: walk t=180 x=6 y=50 z=-17 grounded=true water=false
novacraft: quit saved=true frames=420 ticks=188 seed=1059657057
```

The walk stops at x=6, z=-17 because a hillside there is taller than the
two-block step assist; the ground stays under the player and no water is
entered. The build is `target/nova/novacraft` and the app reports 0.3.3.

## Limits

- Water is still a static block, no flow or level propagation.
- Swimming is vertical only via Space/Ctrl; there is no oxygen, current, or
  underwater tint.
- An all-ocean world is not terraformed: the ring search falls back to the
  waterline lift, so the player starts on the surface and swims.
