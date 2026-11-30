# Session 9 — hazards, distance fog, creative mode

Date: 2026-11-30
Milestones: NC-12.02.01, NC-08.02.01, NC-15.01.01
Version: 0.3.7

## What was asked

`next` (the next READY milestone), plus creative mode, plus all three suggested
followups: more damage sources, distance fog and eating feedback.

## What shipped

### Damage sources and the cost of dying (NC-12.02.01)

`survival_hazard_tick` joins the hunger tick and runs on the same 20 Hz step:

- **Lava** — the feet or head cell is lava: 4 health every 500 ms.
- **Cactus** — a cactus cell within 1/8 block of the body: 1 health every
  500 ms. A cactus is solid, so the box test is expanded rather than the body
  ever overlapping the cell.
- **Drowning** — a head under water empties 12 s of breath, then costs 1 health
  per second. Air refills four times faster on land, and lava suppresses
  drowning so a lava bath is not billed twice.

`SurvivalState` now carries `air_ms`, `burn_ms`, `cactus_ms` and `drown_ms`
beside the hunger timers, so a 50 ms step never rounds damage away.

Death is deliberately costly: `survival_after_death` discards the inventory and
returns one apple. The app applies it at the death transition and the respawn
keeps that kit.

### Distance fog and the sky (NC-08.02.01)

The master directive gates new non-Nova shader source behind a recorded
exception; the owner's request for fog is that approval, recorded as D25.
`runtime/metal.m` gained a `view_depth` varying (`clip.w`) and a `fog` fragment
uniform (rgb plus end distance in blocks), set through `nova_metal_fog` and
mirrored by `metal_fog` in Nova. The app fades to `sky_colour` over
`distance * 16` blocks and to a water tint when the head is submerged.

Two bugs surfaced while checking it:

- `sky_rgb` called `metal_sky(0, …)` while `NOVA_METAL_SESSION` is 1, so neither
  the sky tint nor the new fog ever reached the frame. The capture showed the
  same blue at midnight as at noon; the handle is now passed in.
- With the sky live, a fresh world rendered at midnight because `world_new`
  started at time 0. It now starts at `world_day_start()` (3600, morning), and
  the capture reads "day 3m".

### Creative mode (NC-15.01.01)

`player_tick_mode(..., hurt)` switches fall damage without duplicating the
physics, and the app skips both survival ticks in creative. `C` toggles the
mode, restores both bars, writes `settings.txt` and stores `world.mode`; a
loaded world re-enables creative when either source says so. Instant break,
infinite placement and the inventory palette already existed and now operate
from a mode that cannot be killed.

### Eating feedback

Right-clicking food now reports `ate apple · +25 hunger`, triggers the hand
swing and highlights the hunger bar for 900 ms. The HUD also grows an air bar
while breath is below full.

### Fall damage that never happened

`fx_floor_int((drop - fx(12)) * 100 / fx(10))` treated a Q16.16 drop as whole
blocks, so every fall floored to 0 damage. It is now
`fx_floor_int(drop) - 12`, and landing is detected as the airborne-to-grounded
transition, which also catches a snap exactly onto a block top.

## Checks

- `nova-tool test`: **46 passed, 0 failed** (six new hazard tests).
- `nova-tool build`: 0.3.7.
- Capture `/tmp/nc-fog6.png`: fog washes the horizon into the sky, ground intact.
- Capture `/tmp/nc-dead2.png`: death screen with the new subtitle and button.
- `./install-macos.sh`: `/Applications/NovaCraft.app` 0.3.7.

## Limits

Air bar, eat toast and hunger highlight were not seen in a rendered frame.
Fog is a colour fade only. Creative has no spawn/platform tools and no menu
switch for a saved world's mode.
