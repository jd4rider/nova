# NovaCraft tasks

Format: `ID — scope — status — acceptance — evidence`.

## READY (next)

- **NC-07.02.01** Skinned creature animation — READY — the grazer's `idle`,
  `walk` and `hurt` clips drive its armature in game instead of the bind pose.
  Acceptance: a host or Nova skinning path moves the imported vertices from the
  glTF skin data, and a capture shows two different poses of the same creature.

## VERIFIED (session 11)

- **NC-07.01.01** Blender hand/creature asset + `nova-mesh 1` import — VERIFIED —
  a right hand rig with a stone pick and a four-legged grazer were authored in
  Blender 5.2 (headless, own Python API), exported to tracked GLBs, baked by a
  pure-Nova tool into `nova-mesh 1`, and both are drawn in game: the hand as a
  camera-relative viewmodel, the grazer as a prop on the first flat dry column
  near the origin. Acceptance: the hand's sleeve hangs below the grip and its
  pick points forward, the grazer stands with its feet at zero and is 1.07
  blocks tall, both GLBs import to the same triangle counts as their baked
  assets (96 and 216), and a capture shows each on screen. Evidence: 53 tests
  pass, including four `model_test.nova` cases; `/tmp/nc-hand3.png` shows the
  viewmodel and `/tmp/nc-grazer7.png` the grazer; the installed 0.3.9 bundle
  loads both from `Contents/Resources`; frames stay at 2.5 ms median present
  with the per-frame viewmodel upload.

## VERIFIED (session 10)

- **NC-08.01.03** Sideways skylight under overhangs — VERIFIED — daylight now
  reaches sideways from an opening, so a cave mouth lights the wall beside it
  and a covered cell deep in a cave reads as dark instead of the old flat 46%.
  Acceptance: at the mouth's height the first three blocks in are 74/58/48% and
  a cell with an opening only past the reach stays 46%; six blocks of cover with
  no opening nearby is 20%; the mesher's floor vertices follow it (the corner by
  the mouth is brighter than the same floor deep inside). Evidence: 49 tests
  pass, including `sky_light_reaches_sideways_under_an_overhang`; the same-seed
  capture is still `chunks=25 vertices=422322`, so geometry did not change.
- **NC-10.02.01** Interrupted write recovery — VERIFIED — a save killed mid-write
  cannot leave a partial world, and the temp file it leaves is either finished
  or cleaned instead of confusing the next start. Acceptance: a world file cut
  off mid-chunk is rejected (`world_parse` needs the `end` marker) while a
  complete `.tmp` beside it is recovered and renamed into place; two broken files
  load nothing; a healthy world beside a stale `.tmp` wins and the temp is
  deleted. Evidence: 49 tests pass, including
  `an_interrupted_save_never_loads_a_partial_world` and
  `two_broken_saves_are_rejected_instead_of_half_loading`; the process test below
  cut a real save to 200 B, left the whole one as `.tmp`, and the app logged
  `recovered interrupted save`, then `cmp` showed the world byte-identical to the
  intact save with no temp left behind.

## VERIFIED (session 9)

- **NC-12.02.01** Damage sources and death consequences — VERIFIED — lava,
  cactus spines and deep water hurt; death costs the run's inventory and the
  respawn carries one apple. Acceptance: two seconds against a cactus costs 4
  health while a step away costs 0; two seconds in lava costs 16; twenty seconds
  submerged empties the breath (12 s) and costs 8, then surfacing refills it in
  3 s with no further damage; `survival_after_death` keeps no building stock and
  exactly one apple. Evidence: 46 tests pass, including six
  `hazard_test.nova` cases; lava/cactus/drowning all run through
  `survival_hazard_tick` at the app's 20 Hz step.
- **NC-08.02.01** Day/night sky and distance fog — VERIFIED — the sky colour now
  reaches the frame and far terrain fades into it instead of ending at a hard
  edge. Acceptance: a fresh world starts in daylight (phase 3600), fog colour
  follows `sky_colour` and the fade completes at `distance * 16` blocks. Evidence:
  the `/tmp/nc-fog6.png` capture shows hills washing into a blue horizon at
  radius 2 with the nearby ground untouched; the earlier `/tmp/nc-fog5.png`
  capture (before the world-start fix) rendered the same scene at night, so both
  ends of the cycle are observed. Recorded as D25, the approved shader
  exception.
- **NC-15.01.01** Creative mode is safe and persistent — VERIFIED — a creative
  player cannot starve, burn, drown or take fall damage, breaks a block in one
  click, places without spending the stack and has the palette in the inventory.
  Acceptance: `creative_takes_no_fall_damage` shows the same 29-block drop
  costing 0 health with `hurt=false` and 17 with `hurt=true`; `C` writes the mode
  to `settings.txt` and `world.mode`, and a loaded world restores it. Evidence:
  the creative path reuses `player_tick_mode`, `place_block` and the existing
  palette; the hotbar labels the mode.

## VERIFIED (session 8)

- **NC-12.01.01** Hunger drain, food and respawn — VERIFIED — hunger drains
  faster with effort, an apple restores it and is consumed, zero hunger costs
  health, a fed player heals, and death offers a respawn that restores both
  bars at a safe land column. Acceptance: 120 s of fixed steps leaves rest at
  98 and sprinting at 85; 12 s at zero hunger costs 3 health; 20 s fed heals 4;
  eating an apple goes 40 → 65 and 2 → 1; a respawned player has 100/100, feet
  at y=41 and no box overlap; a leaf drops an apple only where the coordinate
  hash says so; an apple in hand cannot be placed. Evidence: 40 tests pass,
  including the seven `survival_test.nova` cases; the play capture shows both
  bars and the apple stack in slot 8, and the death screen capture shows the
  overlay and Respawn button. Eating and respawn are driven through the app's
  own right-click and click paths, which share the tested functions.

## VERIFIED (session 7)

- **NC-08.03.01** Per-vertex smooth lighting and ambient occlusion — VERIFIED —
  a face interpolates between its four corners instead of taking one brightness,
  and a corner with solid neighbours darkens. Acceptance: in the session-6 torch
  room the near and far corners of the same floor quad differ (the face used to
  be one flat 55705); on a lit plain a floor vertex against a stone block is
  darker than an open one (100% → 85%); quads/vertices unchanged. Evidence: 33
  tests pass, including `mesh_shade_varies_across_one_face` and
  `mesh_ambient_occlusion_darkens_a_corner`; the mesher's per-chunk sky columns
  are cached, taking nine chunks from 617–666 ms to 190–196 ms.

## VERIFIED (session 6)

- **NC-08.02.02** Torch falloff — VERIFIED — a placed torch darkens smoothly
  with distance instead of a fixed rim. Acceptance: a radius-13 flood fill
  seeds every torch/lava in the 3x3 chunk neighbourhood, decays one level per
  block, stops at opaque cells and lifts the face brightness from 46% to 100%
  beside the flame. Evidence: 31 tests pass, including
  `block_light_falls_off_with_distance` (levels 13, 12, 9, 1, 0 along a row),
  `block_light_stops_at_a_wall` and
  `mesh_shade_falls_off_away_from_a_torch` (vertex colour falls with distance
  through the real mesher).
- **NC-08.01.02** Block light across chunk borders — VERIFIED — the fill reads
  the whole 3x3 neighbourhood, and `remesh_edit` already rebuilds the neighbour
  a border block touches, so placing a torch at x=15 lights chunk 1.
  Evidence: `a_torch_lights_the_neighbouring_chunk` (levels 12 and 11 in the
  chunk to the east).

## VERIFIED (session 5)

- **NC-05.02.01** Shore-safe spawn — VERIFIED — a new world never puts the
  player's feet under water. Acceptance: spawn candidates are land above the
  waterline, the search expands in rings beyond the 25×25 square, and
  `player_spawn` lifts a flooded column to the surface. Evidence: 27 tests pass,
  including `a_new_world_never_starts_the_player_under_water` (seeds 12345 and
  777) and `a_flooded_column_spawns_the_player_at_the_waterline`.
- **NC-05.03.01** Swimming — VERIFIED — Space rises, Ctrl dives, an idle player
  floats at the surface, and forward climbs a one-block shore. Evidence:
  `swimming_rises_with_space_from_the_seabed`,
  `an_idle_swimmer_floats_at_the_surface`, and
  `swimming_climbs_onto_a_one_block_shore` (ends grounded at y=40 past the
  ledge); normal-terrain autowalk stays grounded with `water=false`.

## VERIFIED (session 4)

- **NC-01.04.01** Smooth movement — VERIFIED — walking and looking stay smooth
  at the display rate while the simulation keeps its fixed 20 Hz step.
  Acceptance: the step advances on real elapsed time, not on `frames % 3`, and
  the render camera interpolates between the last two steps. Evidence: 22 tests
  pass; autowalk covers 4.3 blocks/s with the tick count tracking wall clock;
  trace shows 15–17 ms frames at rest and no positional jumps while walking.

## IN_PROGRESS

- **NC-06.02.01** Mining feedback — PARTIAL — selection outline exists; crack
  progress and material-specific timing do not.
- **NC-11.02.01** Crafting UI — PARTIAL — recipe table and tests exist; no
  screen.

## VERIFIED (session 2)

- **NC-01.02.01** Title / Create / Settings / Pause / Inventory screens — four
  captured screens, one layout pass each.
- **NC-01.03.01** Captured-mouse look and click-to-play, fullscreen toggle,
  settings persisted to `settings.txt`.
- **NC-01.04.01** New world from a seed with Normal and Flat presets; preset
  survives save/load (test `preset_survives_a_save_round_trip`).
- **NC-04.02.01** Chunk eviction and mesh release; scripted walk on flat ground
  travels 21 blocks in 101 ticks with a bounded store.
- **NC-08.01.01** Lighting v1: sky occlusion plus emissive blocks.
- **NC-11.01.01** Inventory click transactions (`inventory_click_takes_places_and_merges`).
- **NC-11.02.01** Crafting list with workbench gate and creative palette.

## VERIFIED (session 1)

- **NC-00.01.01** Compiler/engine audit — 16-game-ready engine APIs confirmed.
- **NC-01.01.01** Window, input, pause, install.
- **NC-02.01.01** Signed coordinates and floor division for negatives.
- **NC-02.02.01** Palette section encode/decode with packed indices.
- **NC-02.03.01** Chunk hash store with explicit iteration.
- **NC-03.01.01** Seeded terrain heights and biome selection.
- **NC-03.02.01** Culled meshing: no internal faces between solid blocks.
- **NC-03.03.01** Atlas PNG written by Nova and sampled by the mesh pass.
- **NC-05.01.01** AABB collision and safe spawn search.
- **NC-06.01.01** DDA raycast selecting the exact block face.
- **NC-10.01.01** Save and reload of edited chunks and inventory.

## TODO (later milestones)

Survival loop, creatures, fluids, farming, creative palette, structures,
menus/settings, audio, automation, server, multiplayer, benchmarks/soak,
release docs and licences.

## Session 3 — VERIFIED

- **NC-01.02.01** Title/Create/Settings buttons dispatch on a real click
  (button 1), proven by scripted clicks reaching `screen=1/2/3`.
- **NC-01.03.01** Continue loads the last world at startup, so the title shows
  and resumes it.
- **NC-06.02.01** Hold-to-mine completes through the click path (leaves broken
  at -12,63,-13) and `place_and_break_along_the_look_ray` covers place/break.
- **NC-04.04.01** A newly created world is textured: arena reset rebinds the
  atlas (`reset_arena`).

