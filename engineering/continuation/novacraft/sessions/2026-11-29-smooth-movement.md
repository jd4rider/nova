# Session 2026-11-29 (latest) — movement smoothing

## Owner ask

"Must smooth out movement... super jerky now."

## What was jerky

The simulation advanced on `if frames % 3 == 0`, so at ~60 fps the player moved
once every three frames and the camera repeated the same position in between.
Each step covered 0.21 blocks at a cadence that drifted with frame cost, which
reads as a stutter on every step rather than as motion. Look was already
per-frame, so only walking felt broken.

## Changed

- `main.nova`: `sim_accum` collects `now_ms()` deltas (clamped to 250 ms) and a
  `while` runs whole 50 ms steps, at most five per frame. Paused or uncaptured
  frames clear the backlog.
- `libraries/nova-voxel/src/player.nova`: new `player_interpolated`, which
  lerps x/y/z between the last two steps and keeps the newest yaw/pitch.
- Render camera uses the interpolated player; the HUD and interaction keep the
  logical player.
- `right_click` is consumed by one step, so a slow frame cannot place twice.
- Streaming budget: one chunk generated and one chunk meshed per step, so
  walking into new terrain costs a little every frame instead of a stall.
- Frame loop sleeps `16 - spent` ms instead of a flat 14 ms on top of the work.
- New test `interpolation_between_steps_keeps_the_look` (22 total).

## Evidence

- 22 passed, 0 failed.
- Flat-preset autowalk: 295 ticks / 600 frames (20 Hz), z -12 → -64 over 240
  ticks (4.3 blocks/s).
- `NOVA_GUI_TRACE` present timings: 15–17 ms frames at rest (≈60 fps, present
  2.2–2.7 ms); walking averages 30 ms with 21 frames over 25 ms from chunk
  generation, no positional jumps.
- Scripted mine + place: one `broke`, one `placed`, one placement per click.

## Not done

- Swimming and shore-safe spawn (a normal world can still spawn over ocean).
- Chunk generation still runs synchronously inside a step; the ~30 ms frames
  while exploring are that work, not the step cadence.
