# NovaCraft checkpoint

Updated: 2026-11-30 (Blender hand and grazer imported and drawn)
Branch: `main`
Working tree: sessions 2–9 shipped as `7a054ec`, `225a7f5`, `2eeb635`,
`a46cc00`, `f28e67c`, `0dd6c59`, `bbf9390` and `17041b1`; sessions 10 and 11
are committed directly on top (see `git log -3 -- libraries/nova-voxel/src/mesh.nova`).
Nothing NovaCraft is left uncommitted (`games/novacraft/dist/` is build output).
Unrelated website, browser, engine and supabase changes were present before
this work and were not touched.

Active milestone: **NC-12 survival** (hunger, food, three hazards, death and
respawn), with NC-04 streaming, NC-08 lighting and atmosphere (sky occlusion,
sideways sky reach, block-light flood fill, per-vertex interpolation, ambient
occlusion, day/night sky and distance fog), NC-15 creative mode and the NC-07
Blender pipeline (hand viewmodel and a grazer prop imported from GLB) already
working.
Status: NC-00, NC-01 (menus, capture, fullscreen, settings), NC-02, NC-03,
NC-04 (generate/mesh/evict, scripted walk), NC-05 (step-up, swimming,
shore-safe spawn), NC-06 (mine/place, hold-to-mine), NC-11 (inventory, crafting
list, creative palette), NC-12.01.01 (hunger/food/respawn) and NC-12.02.01
(lava, cactus and drowning damage; death costs the inventory) are working;
NC-08.02.01 (sky colour and distance fog), NC-08.01.03 (sideways skylight),
NC-10.02.01 (interrupted-save recovery) and NC-15.01.01 (creative mode is safe
and persistent) are verified. NC-12 is PARTIAL (no creatures, combat or farming);
NC-08 is PARTIAL (no shadows); NC-10 is PARTIAL (untouched chunks still
regenerate, no checksum); NC-15 is PARTIAL (no creative-only tools); NC-07 is
PARTIAL (hand and grazer authored, imported and drawn; bind pose only, no clip
playback).

## Verified this session (11)

| Check | Command (from `games/novacraft`) | Result |
|---|---|---|
| Unit/acceptance tests | `../../examples/nova-tool/target/nova/nova-tool test` | `53 passed, 0 failed` (four new `model_test.nova` cases) |
| Blender authoring | `blender --background --python assets/blender/author_assets.py -- assets/blender` | hand 48 quads, grazer 108 quads and 7 bones; GLBs written with 4 and 3 materials, 3 clips on the grazer |
| Baker | `./tools/model/target/nova/novacraft-model` | `hand_arm_right tris=96 groups=4 … anims=0`, `creature_grazer tris=216 groups=3 … anims=3` |
| Float decoding | `glb_floats_decode_to_fixed_point` | 0.5 → 32768, −1.0 → −65536, 0.075 → 4915 |
| GLB triangle import | `glb_reader_takes_a_triangle_out_of_the_file` | exact corners and computed normal, material `fur` → group 4, `nova-mesh 1` round trip, truncated/junk files rejected |
| Placement | `model_placement_puts_triangles_in_the_world` | identity basis at the origin, half scale halves the spread, up face keeps full tint, sideways face darker |
| Shipped assets | `shipped_blender_assets_import_and_keep_their_silhouette` | both GLBs match their baked `.novamesh` (96 / 216 triangles), hand silhouette, grazer feet at 0 and 1.07 tall, three groups and three clips |
| Hand in game | `NOVACRAFT_CAPTURE=/tmp/nc-hand3.png … NOVACRAFT_AUTOPLAY=model-check` | `models hand=true tris=96 grazer=true tris=216`, `ready chunks=25 vertices=467466`; the viewmodel shows sleeve, fist and pick |
| Grazer in game | same with `NOVACRAFT_CAMERA=grazer` | `grazer ok=true x=0 y=46 z=4`; the capture shows the quadruped on a flat column at the snow edge |
| Frame pacing | `NOVA_GUI_TRACE=/tmp/nc-trace.log NOVACRAFT_AUTOCLICK="640,356" NOVACRAFT_FRAMES=240` | 480 present samples: min 2.0, median 2.5, p95 5.5, max 32.5 ms, two over 25 ms |
| Build | `../../examples/nova-tool/target/nova/nova-tool build` | `built target/nova/novacraft` (0.3.9) |
| Installed bundle | `./install-macos.sh` and the bundle binary | `installed /Applications/NovaCraft.app (0.3.9)`, `models hand=true … grazer=true …` from `Contents/Resources`, 60-frame run `saved=true` |

## Verified this session (10)

| Check | Command (from `games/novacraft`) | Result |
|---|---|---|
| Unit/acceptance tests | `../../examples/nova-tool/target/nova/nova-tool test` | `49 passed, 0 failed` (three new cases) |
| Sideways sky light | `sky_light_reaches_sideways_under_an_overhang` | 100 open, 74/58/48 one to three blocks inside a mouth, 46 past the reach, 20 six blocks under cover; the mesher's floor vertex by the mouth is brighter than deep inside |
| Partial world rejected | `an_interrupted_save_never_loads_a_partial_world` | half a save fails to parse; the whole `.tmp` is recovered with its edits; an intact main file beats a damaged temp |
| Two broken saves | `two_broken_saves_are_rejected_instead_of_half_loading` | nothing loads, `name` with no value is rejected instead of crashing, temp path is `path + ".tmp"` |
| Mesh cost | `cd debug && ../../../examples/nova-tool/target/nova/nova-tool build && ./target/nova/novacraft-debug` | 176/173/179 ms for nine chunks against 190/196/194 before, same `quads=37559 verts=225354` |
| Interrupted save, process level | cut a 582 B save to 200 B, left the whole save as `.tmp`, headless run | `recovered interrupted save /tmp/nc-rec.world.tmp`, loaded seed 1059657057, `.tmp` gone, `cmp` identical to the intact save |
| Stale temp | intact world plus a 200 B `.tmp` | loads the world and deletes the temp |
| Partial world, no temp | 200 B world only | `world load failed: unknown line 'sl'; starting a new world`; the file is left untouched |
| Geometry unchanged | `NOVACRAFT_AUTOPLAY=fog-check` capture | `ready chunks=25 vertices=422322`, the same seed and count as session 9 |
| Capture | `/tmp/nc-lit2.png` | inspected at 1100 px: sunlit terrain, no dark bands or seams, sky/fog as before |
| Build | `../../examples/nova-tool/target/nova/nova-tool build` | `built target/nova/novacraft` (0.3.8) |
| Installed bundle | `./install-macos.sh` | `installed /Applications/NovaCraft.app (0.3.8)`, 60-frame run quit cleanly |

## Verified this session (9)

| Check | Command (from `games/novacraft`) | Result |
|---|---|---|
| Unit/acceptance tests | `../../examples/nova-tool/target/nova/nova-tool test` | `46 passed, 0 failed` (six new hazard tests) |
| Cactus | `a_cactus_hurts_a_player_who_touches_it` | 2 s of contact: 96 health; one block away: 100 |
| Lava | `lava_burns_faster_than_a_cactus` | 2 s in lava: 84 health (16 points), worse than spines |
| Drowning | `a_submerged_player_runs_out_of_air_and_drowns` | air 0 after 12 s, 8 points by 20 s, full air 3 s after surfacing |
| Death cost | `death_costs_the_inventory_and_leaves_an_apple` | building stock dropped, exactly one apple kept |
| Creative | `creative_takes_no_fall_damage` | same 29-block drop: 100 creative, 83 survival |
| Fall damage fix | `player_tick_mode` | formula was always 0; now `fx_floor_int(drop) - 12`, landing = airborne→grounded |
| Sky handle fix | `sky_rgb(handle, …)` | `metal_sky(0, …)` never applied; day/night now reach the frame |
| Morning start | `world_new` | `world_day_start()` 3600, so a new world is not midnight |
| Fog | `NOVACRAFT_CAPTURE=/tmp/nc-fog6.png NOVACRAFT_WORLD=/tmp/nc-fog6.world NOVACRAFT_AUTOPLAY=fog-check` | `ready chunks=25 vertices=422322`; horizon fades into the sky, clock "day 3m" |
| Night sky | `/tmp/nc-fog5.png` (same seed, before the start-time fix) | full night sky, proving the time-of-day colour applies |
| Death screen | `NOVACRAFT_CAPTURE=/tmp/nc-dead2.png NOVACRAFT_CAPTURE_SCREEN=dead …` | `screen=dead saved=true`; new subtitle names lava, cactus and water |
| Build | `../../examples/nova-tool/target/nova/nova-tool build` | `built target/nova/novacraft` (0.3.7) |
| Installed bundle | `./install-macos.sh` | `installed /Applications/NovaCraft.app (0.3.7)`, 60-frame run quit cleanly |

## Verified in session 8

| Check | Command (from `games/novacraft`) | Result |
|---|---|---|
| Unit/acceptance tests | `../../examples/nova-tool/target/nova/nova-tool test` | `40 passed, 0 failed` (7 new survival tests) |
| Hunger drain | `hunger_drains_slower_at_rest_than_sprinting` | 120 s of 50 ms steps: rest 100 → 98, sprint 100 → 85; mining effort is the highest |
| Starvation | `an_empty_hunger_bar_costs_health` | 12 s at hunger 0 costs 3 health (1 per 4 s) |
| Regeneration | `a_fed_player_heals_slowly` | 20 s at hunger 90 heals 4 (1 per 5 s), hunger stays ≥ 90 |
| Food | `eating_an_apple_restores_hunger_and_uses_one` | apple +25 hunger, count 2 → 1; a full player refuses and keeps it |
| Respawning | `a_respawned_player_is_whole_and_on_land` | full bars, feet at y=41 on the flat store, no box overlap, grounded after 40 ticks |
| Renewable food | `leaves_drop_an_apple_sometimes` | coordinate-hashed leaf drops one apple; the neighbouring leaf drops none |
| Items cannot build | `a_food_item_cannot_be_placed` | right click with an apple changes nothing and keeps the stack |
| Play capture | `NOVACRAFT_CAPTURE=/tmp/nc-survival.png NOVACRAFT_WORLD=/tmp/nc-survival.world` | `ready chunks=25 vertices=457290`; health/hunger bars full, apple x2 in hotbar slot 8 with a red icon |
| Death screen | `NOVACRAFT_CAPTURE=/tmp/nc-dead.png NOVACRAFT_CAPTURE_SCREEN=dead …` | `screen=dead saved=true`; inspected: red overlay, "You died", subtitle and a legible Respawn button |
| Build | `../../examples/nova-tool/target/nova/nova-tool build` | `built target/nova/novacraft` (0.3.6) |
| Installed bundle | `./install-macos.sh` | `installed /Applications/NovaCraft.app (0.3.6)`, 60-frame run quit cleanly |

## Verified in session 7

| Check | Command (from `games/novacraft`) | Result |
|---|---|---|
| Unit/acceptance tests | `../../examples/nova-tool/target/nova/nova-tool test` | `33 passed, 0 failed` (2 new lighting tests) |
| Per-vertex falloff | `mesh_shade_varies_across_one_face` | near and far corners of one floor quad differ by more than 1000/Q16; the face used to be one flat 55705 |
| Ambient occlusion | `mesh_ambient_occlusion_darkens_a_corner` | pinched floor corner darker than an open one, open corner exactly 65536, pinched still above 80%; AO table 100/85/72/58 asserted directly |
| Geometry unchanged | test culling counts | same `quads=37559 verts=225354` on the nine-chunk bench as the committed tree |
| Mesh cost | `debug/target/nova/novacraft-debug` | 190/196/194 ms for nine chunks against 617/625/666 ms at `f28e67c` (same generator) |
| Frame pacing | `NOVA_GUI_TRACE=/tmp/nc-trace.log NOVACRAFT_AUTOCLICK="640,356" NOVACRAFT_FRAMES=240` | `play ready chunks=25 vertices=596208`; spacing min 6 ms, median 17 ms, p95 21 ms, three frames over 25 ms, longest 753 ms (down from 3039 ms) |
| Headless render | `NOVACRAFT_CAPTURE=/tmp/nc-smooth.png NOVACRAFT_WORLD=/tmp/nc-smooth.world` | `ready chunks=25 vertices=457290`; terrain/sky/water/hotbar unchanged, no black faces |
| Build | `../../examples/nova-tool/target/nova/nova-tool build` | `built target/nova/novacraft` (0.3.5) |
| Installed bundle | `./install-macos.sh` | `installed /Applications/NovaCraft.app (0.3.5)`, 60-frame run quit cleanly, headless capture from the bundle `composited=true verts=457290` |

## Verified in session 6

| Check | Command (from `games/novacraft`) | Result |
|---|---|---|
| Unit/acceptance tests | `../../examples/nova-tool/target/nova/nova-tool test` | `31 passed, 0 failed` (4 new light tests) |
| Torch falloff | tests driving `light_grid_build` + `mesh_chunk` | levels 13, 12, 9, 1, 0 along a row from the flame; a wall leaves the far side at 0; vertex colour 65536 → 55705 → 45875 at one, four and seven blocks |
| Cross-chunk light | `a_torch_lights_the_neighbouring_chunk` | a torch at x=15 gives levels 12 and 11 in chunk 1 |
| Mesh cost | `debug/target/nova/novacraft-debug` | `mesh9_ms=612`; the same tree with the fill disabled is `620`, so the pass is inside the noise floor |
| Frame pacing | `NOVA_GUI_TRACE=… NOVACRAFT_AUTOCLICK="640,356" NOVACRAFT_FRAMES=240` | `play ready chunks=25 vertices=596208`, spacing min 6 ms, only two frames over 25 ms, one 3 s frame building all 25 meshes |
| Headless render | `NOVACRAFT_CAPTURE=/tmp/nc-light.png …` | `ready chunks=25 vertices=457290`, terrain/sky/water/hotbar unchanged |
| Build | `../../examples/nova-tool/target/nova/nova-tool build` | `built target/nova/novacraft` (0.3.4) |
| Installed bundle | `./install-macos.sh` | `installed /Applications/NovaCraft.app (0.3.4)`, 60-frame run quit cleanly |

## Verified in session 4

| Check | Command (from `games/novacraft`) | Result |
|---|---|---|
| Unit/acceptance tests | `../../examples/nova-tool/target/nova/nova-tool test` | `22 passed, 0 failed` |
| Simulation cadence | `NOVACRAFT_AUTOWALK=600 NOVACRAFT_PRESET=1` | 295 ticks in 600 frames, 20 Hz on wall clock; walk z=-12→-64 in 240 ticks (4.3 blocks/s) |
| Frame pacing at rest | `NOVA_GUI_TRACE=/tmp/t.log` + `NOVACRAFT_AUTOCLICK="640,356"` | present ≈ 2.5 ms, frames 15–17 ms (≈60 fps) |
| Frame pacing while walking | same trace, flat preset, 600 frames | min 19 ms, avg 30 ms, 21 frames over 25 ms (chunk generation), no positional jumps |
| Build | `../../examples/nova-tool/target/nova/nova-tool build` | produces `target/nova/novacraft` |
| Headless render | `NOVACRAFT_CAPTURE=/tmp/novacraft.png NOVACRAFT_WORLD=/tmp/w.world ./target/nova/novacraft` | `atlas=assets/blocks.png texture=1 light=1 scale=2`, `ready chunks=25 vertices=470892`, `headless=done seed=1059657057` |
| Frame-limited play loop | `NOVACRAFT_FRAMES=90 NOVACRAFT_WORLD=/tmp/novacraft-smoke.world ./target/nova/novacraft` | `first-frame composited=true render=1`, `quit saved=true frames=90 ticks=30 chunks=30 seed=1059657057` |
| Save round-trip | rerun with the same `NOVACRAFT_WORLD` | reloads the same seed and player, no error line |
| Installed bundle | `./install-macos.sh` | `installed /Applications/NovaCraft.app (0.3.0)` |
| Installed bundle runs | `NOVACRAFT_FRAMES=60 /Applications/NovaCraft.app/Contents/MacOS/NovaCraft` | `atlas=…/Application Support/NovaCraft/worlds/blocks.png texture=1 light=1 scale=2`, `chunks=25 vertices=470892`, `quit saved=true` |
| Atlas tool | `./tools/atlas/target/nova/novacraft-atlas` | `size=512x512 bytes=1049236 ok=1` |
| Menu screens | `NOVACRAFT_CAPTURE=… NOVACRAFT_CAPTURE_SCREEN=title\|create\|settings\|inventory` | each writes a PNG; title/create/settings/inventory inspected, layout fixed after two passes |
| Flat world | `NOVACRAFT_AUTOPLAY=flat-test NOVACRAFT_PRESET=1` | `ready chunks=25 vertices=209280`, capture is a flat grass plane, surface y=50 in tests |
| Scripted walk (movement) | `NOVACRAFT_AUTOWALK=300 NOVACRAFT_PRESET=1` | flat: `x=-12 z=-33` in 101 ticks (21 blocks, 4.3 m/s), `chunks=44 meshed=44` |
| Menu clicks | `NOVACRAFT_AUTOCLICK="640,422;520,558"` | `autoclick 640,422` → `screen=1`, `autoclick 520,558` → `play ready chunks=25` and `screen=3` | 
| Continue from the title | relaunch, `NOVACRAFT_AUTOCLICK="640,356"` | `continue available name=World_135`, click → `screen=3`, `chunks=25 verts=557208` |
| Created world is textured | same run, `NOVACRAFT_SHOT=/tmp/nc-play.png` | capture inspected: grass, snow, water, trees, flowers (the pre-fix capture was uniform grey) |
| Hold-to-mine through the click path | `NOVACRAFT_AUTOHOLD=220` after Create | `mine tick=20 hit=-12,63,-13 leaves progress=72`, `broke -12,63,-13 leaves` |
| Chunk eviction | `world_trim` test + autowalk | `trim_keeps_only_nearby_chunks` passes; walking leaves at most (2·r+1)² resident |
| Visual check | capture `/tmp/novacraft-fp.png` (2560×1600, 2x) | terraced hillside, ocean, grass/dirt/sand/stone tiles, flowers, hotbar and debug overlay all legible |

The screenshot used on the website (`apps/website/public/images/novacraft.jpg`,
also `src/assets/novacraft.jpg`) is this capture, downscaled to 1280 px.

## Changed files

- Session 11: `assets/blender/{author_assets.py,hand_arm_right.blend,
  hand_arm_right.glb,creature_grazer.blend,creature_grazer.glb,README.md}`,
  `libraries/nova-voxel/src/{glb,model}.nova` (new), `libraries/nova-render/src/
  metal.nova` and `runtime/metal.m` (`nova_metal_mesh_chunk_upload`),
  `tools/model/` (new), `tools/atlas/src/main.nova` (flat white cell 63),
  `games/novacraft/src/main.nova` (model load, hand viewmodel, grazer anchor,
  `draw_arms` removed), `tests/model_test.nova` (new), `install-macos.sh` (bake
  and bundle the models), `VERSION`.
- Session 10: `libraries/nova-voxel/src/mesh.nova` (`mesh_sky_shade`,
  `mesh_sky_open_at`, `mesh_sky_side_reach`/`mesh_sky_side_shade`,
  `mesh_sky_cave_depth`, a 26x26 `mesh_sky_grid`), `voxel.nova`
  (`chunk_surface_y`, section-level `store_surface_y`), `world.nova`
  (`world_temp_path`, `world_load_recover`, length guards in `world_parse`),
  `games/novacraft/src/main.nova` (recovering `load_world`, `save_world` that
  cleans its temp, `try_remove` clears it too), `tests/core_test.nova`,
  `tests/world_test.nova`, `VERSION`.
- `libraries/nova-voxel/src/mesh.nova` (`mesh_vertex_shade`, `mesh_ao_shade`,
  `mesh_sky_grid`/`mesh_surface_at`, `mesh_block_at`, `mesh_cell_light`)
- `libraries/nova-voxel/src/survival.nova` (new: hunger/effort, starvation,
  regeneration, eating, respawn), `voxel.nova` (`item_apple`, `block_food`,
  `block_item`), `interaction.nova` (leaf drops, items cannot be placed),
  `player.nova` (`player_with_vitals`, `player_restore`), `world.nova`
  (`world_spawn_search` shared by spawn and respawn, starter apples)

- `libraries/nova-voxel/src/{voxel,noise,worldgen,mesh,player,world,png}.nova`
- `libraries/nova-render/src/metal.nova` (mesh arena, sky, texture FFI)
- `runtime/metal.m` (mesh arena + sky host code)
- `runtime/gui.m`, `libraries/nova-gui/src/gui.nova` (raw key events, pointer
  capture and look deltas, fullscreen, stroke_rect)
- `libraries/nova-voxel/src/light.nova` (block-light flood fill),
  `mesh.nova` (samples it and maps a level to a shade),
  `voxel.nova` (emitters: torch and lava)
- `libraries/nova-voxel/src/interaction.nova` (mine/place rules, so tests drive
  the same code the mouse drives)
- `libraries/nova-voxel/src/player.nova` (waterline spawn, surface float, dive,
  water step assist), `world.nova` (spawn column check, ring search, load lift)
- `games/novacraft/{src/main.nova,tests/*.nova,tools/atlas/*,assets/*,install-macos.sh,VERSION}`
- `apps/website/` (project carousel, NovaCraft docs page, screenshot)
- `engineering/continuation/novacraft/*`

## Exact next action

1. NC-07.02.01: skin and play the grazer's `idle`/`walk`/`hurt` clips at runtime
   (the glTF skin data and the clips are already in the GLB and counted).
2. NC-13: turn the grazer prop into an entity with collision and a wander tick,
   then combat.
3. Optional: creative-only building tools (fill/platform) for NC-15.

## Known limits

- Render radius 2 chunks; one host arena of 800k vertices; greedy meshing
  deferred pending a texture-array sampling decision.
- Lighting: sky occlusion above/below the column surface, a three-block
  sideways reach into overhangs (74/58/48%) with a cave-dark 20% six blocks down
  (D28), a radius-13 block-light flood fill from torches and lava, and
  per-vertex interpolation with ambient occlusion (100/85/72/58). Sky light does
  not travel upward out of a shaft and the sideways step is orthogonal only; no
  shadows. Distance fog fades geometry into the sky colour over `distance * 16`
  blocks (D25), and crystal ore no longer glows because it only generates inside
  stone (D22, D23).
- Water is a static surface, no flow; no entities, creatures, crafting UI,
  farming, multiplayer or dedicated server yet.
- Only modified chunks are persisted; untouched chunks regenerate from the seed
  and the manifest carries a generator version. Saves go to `path.tmp` and are
  renamed into place, and a start recovers a complete temp file left by a crash
  or deletes a stale one (D29); there is no checksum, so bit rot inside a
  complete file is a parse error and a new world.
- Pointer capture is window-level; the cursor is hidden while playing and Esc
  releases it. Menus use ordinary clicks.
- Water is a static block: no flow or level propagation, and no oxygen or
  underwater tint. Swimming is Space up and Ctrl down; a column with no land in
  range starts at the waterline rather than being terraformed.
- Movement is stepped at 20 Hz and drawn at the display rate through
  interpolation; a frame that generates and uploads a chunk can still cost
  ~30 ms, which reads as a short slowdown, not a positional jump.
- Models: the hand and the grazer arrive from Blender as `nova-mesh 1`, drawn
  in their bind pose with eight tint groups against a flat white atlas cell and
  no textures or UVs. The GLB reader covers the subset those files use (one
  mesh, `POSITION`/`NORMAL`, optional indices, materials by name); node
  transforms, skins and clips are ignored. The hand is rebuilt from the eye
  every frame, so the held block is no longer drawn in first person, and the
  grazer is a static prop anchored per seed with no collision or AI.
- Survival: one food item (apple, +25 hunger) from leaf drops and the starter
  kit; hunger drains at 1 point a minute at rest and 8 a minute sprinting, so a
  run is long. Starvation costs 1 health per 4 s and feeding heals 1 per 5 s
  above 70 hunger. Lava costs 4 health per half second, cactus spines 1 per half
  second and deep water 1 per second after 12 s of breath (D26). Death discards
  the inventory and the respawn carries one apple. Fall damage is 1 per block
  past twelve. Creative mode skips hunger and every hazard, takes no fall
  damage and is saved with the world (D27); it has no spawn or platform tools.
