# NovaCraft evidence

Actual command output, never restated from memory. Run from `games/novacraft`
unless noted.

## NC-00 — audit

- Toolchain: `examples/nova-tool/target/nova/nova-tool` (self-hosted, built
  2026-11-29). `bootstrap/nova` is stage 0 and is not used for this project.
- Available engine surfaces used: `nova-gui` windows/events/bitmap/PNG/resource
  loading, `nova-render` Metal FFI, Q16.16 math, `world`/ECS not needed for the
  voxel path.
- Gaps found and tracked: no bitwise operators (D3), no `Map` iteration (D4), no
  pointer/matrix FFI (D6 uses scalars), no texture array, no cursor lock.

## NC-02/03 — tests

```
$ ../../examples/nova-tool/target/nova/nova-tool test
...
16 passed, 0 failed
```

## NC-03 — render

```
$ NOVACRAFT_CAPTURE=/tmp/novacraft.png NOVACRAFT_WORLD=/tmp/w.world ./target/nova/novacraft
novacraft: atlas=assets/blocks.png texture=1 light=1 scale=2
novacraft: ready chunks=25 vertices=470892 world_seed=1059657057
novacraft: spawn feet=57 eye=59 yaw=0 pitch=-6864
novacraft: capture=true composited=true frame=2 verts=470892 chunks=25
novacraft: headless=done seed=1059657057 chunks=25
```

Capture is 2560×1600 (2× backing scale). Inspected: terraced hillside with grass
tops and dirt sides, sand at the shore, stone cliff, flowers, ocean plane, blue
sky, hotbar and debug overlay.

## NC-01/10 — play loop and save

```
$ NOVACRAFT_FRAMES=90 NOVACRAFT_WORLD=/tmp/novacraft-smoke.world ./target/nova/novacraft
novacraft: first-frame composited=true render=1
novacraft: quit saved=true frames=90 ticks=30 chunks=30 seed=1059657057
```

Second run with the same world file reloads the same seed and player position.

## NC-22 — install

```
$ ./install-macos.sh
installed /Applications/NovaCraft.app (0.1.0)

$ NOVACRAFT_FRAMES=60 /Applications/NovaCraft.app/Contents/MacOS/NovaCraft
novacraft: atlas=/Users/…/Library/Application Support/NovaCraft/worlds/blocks.png texture=1 light=1 scale=2
novacraft: ready chunks=25 vertices=470892 world_seed=1059657057
novacraft: quit saved=true frames=60 ticks=20 chunks=30 seed=1059657057
```

## Meshing benchmark

```
$ cd debug && ../../../../examples/nova-tool/target/nova/nova-tool build && ./target/nova/novacraft-debug
bench: generate9_ms=176 mesh9_ms=109 quads=38145 verts=228870
```

`debug/` is the tiny repeatable benchmark harness: it generates a 3x3 chunk
block and meshes it with the same seed as the game.

## Session 2 — menus, capture, world types, lighting v1

Tools changed in the engine for this slice:

```
runtime/gui.m      nova_gui_set_key_events, nova_gui_set_mouse_captured,
                   nova_gui_mouse_captured, nova_gui_is_fullscreen,
                   nova_gui_toggle_fullscreen, NOVA_GUI_MOUSE_LOOK (12)
libraries/nova-gui/src/gui.nova  wrappers + stroke_rect
```

The raw-key opt-in is the fix for "WASD does nothing": printable keys reached
the app only as composed text, so a held `w` was never a key event.

```
$ NOVACRAFT_FRAMES=120 /Applications/NovaCraft.app/Contents/MacOS/NovaCraft
novacraft: atlas=…/Application Support/NovaCraft/worlds/blocks.png texture=1 light=1 scale=2
novacraft: first-frame composited=false render=0     # title screen, no 3D yet
```

Screens captured through the same compositor:

```
$ NOVACRAFT_CAPTURE=/tmp/nc-title.png NOVACRAFT_CAPTURE_SCREEN=title …
novacraft: screen=title saved=true
$ NOVACRAFT_CAPTURE=/tmp/nc-create.png NOVACRAFT_CAPTURE_SCREEN=create …
novacraft: screen=create saved=true
$ NOVACRAFT_CAPTURE=/tmp/nc-settings.png NOVACRAFT_CAPTURE_SCREEN=settings …
novacraft: screen=settings saved=true
$ NOVACRAFT_CAPTURE=/tmp/nc-inv.png NOVACRAFT_CAPTURE_SCREEN=inventory …
novacraft: screen=inventory saved=true
```

Procedural world from the create path (not a saved file), flat preset:

```
$ NOVACRAFT_CAPTURE=/tmp/nc-flat.png NOVACRAFT_AUTOPLAY=flat-test NOVACRAFT_PRESET=1 …
novacraft: ready chunks=25 vertices=209280 world_seed=1262355947
$ NOVACRAFT_AUTOPLAY=meadow-7 …            # normal preset
novacraft: ready chunks=25 vertices=416760 world_seed=1547668030
```

Movement and streaming, scripted:

```
$ NOVACRAFT_AUTOWALK=300 NOVACRAFT_PRESET=1 NOVACRAFT_WORLD=/tmp/ncwalk.world …
novacraft: autowalk start x=-12 z=-12 chunks=25
novacraft: walk t=101 x=-12 y=51 z=-33 grounded=true water=false
novacraft: autowalk end x=-12 z=-33 chunks=44 meshed=44 ticks=101
```

4.3 blocks/s on flat ground, matching the 281805 Q16.16 speed at 20 Hz. The
same run on normal terrain crossed into water and stalled on the sea floor,
which is why swimming and shore spawn are on the task list.

## Session 3 — "none of the menu buttons work" and "just grey"

Two host/game contract bugs, both reproduced and then fixed.

### Clicks never registered

`runtime/gui.m` emits `NOVA_GUI_MOUSE_DOWN` with the button number in `delta`
(1 left, 2 right, 3 middle). The game tested `delta == 0` for a left click and
`delta == 1` for a right click, so no click was ever a left click: menus were
inert and right-click placed on left-click presses. The handler now uses 1/2/3
and `mouse_up` 1 to release.

Proof, driving the real dispatch from `NOVACRAFT_AUTOCLICK` (title → New World →
Create):

```
$ NOVACRAFT_AUTOCLICK="640,422;520,558" NOVACRAFT_FRAMES=420 … ./target/nova/novacraft
novacraft: autoclick 640,422
novacraft: screen=1 (was 0)          # create screen
novacraft: autoclick 520,558
novacraft: play ready chunks=25 vertices=465900 seed=932954
novacraft: screen=3 (was 1)          # play
novacraft: quit saved=true frames=420 ticks=130
```

Same path for Continue (`640,356`) and Settings (`640,488` → `screen=2`).

Mining through that path, with `NOVACRAFT_AUTOHOLD` pressing the button for 220
frames:

```
novacraft: mine tick=20 hit=-12,63,-13 leaves progress=72 left=true
novacraft: broke -12,63,-13 leaves
novacraft: mine tick=60 hit=-12,63,-14 leaves progress=24 left=true
```

### A created world rendered grey

`nova_metal_mesh_reset` also clears `nova_mesh_texture`, and the create path
called `mesh_reset` without rebinding the atlas, so every face sampled the
default white texture: terrain, trees and water showed as grey shapes. Captures
in the headless path looked fine because that path binds the texture after
building. `reset_arena` now resets, rebinds the atlas and restores the light
direction; both call sites (new world, quit to title) use it. The inspected
capture of a freshly created world now shows grass, snow, water and trees.

### New coverage

`place_and_break_along_the_look_ray` drives `place_block`/`break_block` with the
ray aimed along -Z at a wall two cells ahead. To make that testable the mine and
place rules moved from `main.nova` into
`libraries/nova-voxel/src/interaction.nova`; the app imports it unchanged.

```
$ ../../examples/nova-tool/target/nova/nova-tool test
21 passed, 0 failed
```


## Session 4 — movement was stepped every third frame

### The jerk

`main.nova` advanced the player with `if frames % 3 == 0 { player_tick(...) }`.
At ~60 fps that is a 20 Hz simulation drawn as three identical frames, so the
camera jumped 0.21 blocks at uneven intervals while the look stayed smooth.
Frame spacing also swung with whatever the previous frame cost (`gui.sleep(14)`
on top of the work), so the jump intervals were not even either.

### The fix

- `elapsed_ms = now_ms() - last_frame_ms` (clamped to 250 ms) feeds
  `sim_accum`; whole `sim_step_ms()` (50 ms) steps run in a `while`, at most
  five per frame so a long stall cannot fast-forward the player.
- `player_interpolated(previous, current, alpha)` in
  `libraries/nova-voxel/src/player.nova` lerps only the position; yaw and pitch
  come from `current`, so mouse look has no added latency.
- Paused or uncaptured frames reset `sim_accum` and the interpolation anchor.
- A right click is consumed by the first step it lands in, so a slow frame
  never places two blocks.
- Streaming is spread out: at most one chunk generated and one chunk meshed per
  step (was two generated and the whole ring meshed at once).
- The loop sleeps `16 - spent_ms` instead of a flat 14 ms at the end.

### Measurements

```
$ NOVACRAFT_AUTOWALK=600 NOVACRAFT_PRESET=1 NOVACRAFT_WORLD=/tmp/nc-flat.novacraft ./target/nova/novacraft
novacraft: walk t=60  x=-12 y=51 z=-25 grounded=true water=false
novacraft: walk t=120 x=-12 y=51 z=-38 grounded=true water=false
novacraft: walk t=180 x=-12 y=51 z=-51 grounded=true water=false
novacraft: walk t=240 x=-12 y=51 z=-64 grounded=true water=false
novacraft: quit saved=true frames=600 ticks=295 seed=1059657057
```

295 ticks over 600 frames is 20 Hz on the wall clock, and 52 blocks in 240
ticks is 4.3 blocks/s. `NOVA_GUI_TRACE` present timings:

```
at rest (Continue, no input):  frames=… min=15.0ms avg≈16.5ms  (≈60 fps)
walking, streaming chunks:     frames=599 min=19.0ms avg=30.3ms max=987ms
                               over25ms=21 over35ms=9
```

The 987 ms outlier is the first play-ready frame, which builds all 25 chunk
meshes; the 21 slow frames are chunk generation, and since the camera
interpolates they read as a brief slowdown rather than a positional jump.
Present itself is 2.2–2.7 ms.

### Interaction still exact

```
$ NOVACRAFT_AUTOCLICK="640,356" NOVACRAFT_AUTOHOLD=40 NOVACRAFT_AUTOPLACE=140 NOVACRAFT_FRAMES=220 …
novacraft: broke -7,93,7 sand
novacraft: placed -7,7
placed_count=1
```

### Tests

`interpolation_between_steps_keeps_the_look` checks the 0/50/100 % positions
and that yaw and pitch stay on the newest step.

```
$ ../../examples/nova-tool/target/nova/nova-tool test
22 passed, 0 failed
```

## Session 5 — swimming and shore-safe spawn (2026-11-29)

### Tests

```
$ ../../examples/nova-tool/target/nova/nova-tool test
… a_flooded_column_spawns_the_player_at_the_waterline ... ok
… a_new_world_never_starts_the_player_under_water ... ok
… swimming_rises_with_space_from_the_seabed ... ok
… an_idle_swimmer_floats_at_the_surface ... ok
… swimming_climbs_onto_a_one_block_shore ... ok
27 passed, 0 failed
```

The flooded store is stone at y=10 with water up to sea level (38).
`player_spawn` returns feet at y=39 with a clear box; an idle swimmer at 38.25
holds that height instead of sinking; Space over 20 ticks moves from 20 to
22.5; and holding forward in water next to a one-block sand ledge ends grounded
at y=40 with x past the shore.

### Normal-terrain runtime

```
$ NOVACRAFT_AUTOWALK=420 NOVACRAFT_FRAMES=420 ./target/nova/novacraft
novacraft: autowalk start x=0 z=-12 chunks=25
novacraft: play ready chunks=25 vertices=497604 seed=1059657057
novacraft: walk t=60  x=6 y=50 z=-17 grounded=true water=false
novacraft: walk t=120 x=6 y=50 z=-17 grounded=true water=false
novacraft: walk t=180 x=6 y=50 z=-17 grounded=true water=false
novacraft: quit saved=true frames=420 ticks=188 seed=1059657057
```

Ground stays under the player for the whole walk and no water is entered; the
stop is a hillside taller than the two-block step assist.

### Spawn search cost

The ring pass only runs when the 25×25 square has no land. Its first test is the
centre column surface, so an all-ocean square costs one surface scan per
candidate; the 3×3 headroom check and openness rays only run for land columns,
and the walk stops at the first ring that has any.

## Session 6 — block light with falloff (2026-11-29)

### Tests

```
$ ../../examples/nova-tool/target/nova/nova-tool test
… block_light_falls_off_with_distance ... ok
… block_light_stops_at_a_wall ... ok
… a_torch_lights_the_neighbouring_chunk ... ok
… mesh_shade_falls_off_away_from_a_torch ... ok
31 passed, 0 failed
```

The room is a stone floor at y=40, a torch at (8,41,8) and a stone ceiling at
y=44, so the floor's faces sample cells that the sky only lights to 46%.
`light_at` along +x reads 13 at the torch, 12 next door, 9 four blocks out, 1 at
the rim and 0 one block further. A full-height wall at x=10 leaves the far side
at 0. A torch at x=15 in chunk 0 gives 12 and 11 in chunk 1. Through the real
mesher, the floor's vertex colour falls 65536 → 55705 → 45875 at one, four and
seven blocks from the flame, instead of the single 46% step it used to get.

### Cost, and why crystal ore stopped emitting

The first version scanned every section of the 3x3 neighbourhood:

```
$ cd debug && ../../../examples/nova-tool/target/nova/nova-tool build && ./target/nova/novacraft-debug
bench: generate9_ms=203 mesh9_ms=732 quads=37559 verts=225354     # 9 chunks
```

against 110 ms from the session-1 binary (38145 quads, older generator), so the
scan was costing about 70 ms per chunk. Cause: crystal ore emits light and
regenerates through all deep stone, so every underground section had an emitter
in its palette and was read cell by cell (479k cells per chunk). The ore only
generates inside stone, so that light could never reach a face: it is no longer
a source (D22), and sections without a torch or lava in the palette are skipped
on one comparison.

```
$ ./target/nova/novacraft-debug      # current tree, fill enabled
bench: generate9_ms=182 mesh9_ms=612 quads=37559 verts=225354
$ ./target/nova/novacraft-debug      # same tree, light_grid_build replaced by an empty grid
bench: generate9_ms=182 mesh9_ms=620 quads=37559 verts=225354
```

The fill is inside the noise floor for generated terrain, because a chunk with
no torch has no sources at all and never allocates a grid. (The 612 vs 110 ms
difference is the current generator and mesher, not this pass: the same tree
with the pass disabled is 620 ms.)

### Runtime

```
$ NOVA_GUI_TRACE=/tmp/nc-play-trace.log NOVACRAFT_AUTOCLICK="640,356" NOVACRAFT_FRAMES=240 ./target/nova/novacraft
novacraft: autoclick 640,356
novacraft: screen=3 (was 0)
novacraft: play ready chunks=25 vertices=596208 seed=437579
novacraft: quit saved=true frames=240 ticks=77 seed=437579

present spacing: frames=239 min=6.0ms avg=29.6ms max=3039ms over25ms=2
```

The 3039 ms frame is the first play-ready frame that builds all 25 chunk meshes
(documented in session 4); apart from it the frames sit near 16 ms and only two
exceed 25 ms.

### Capture

```
$ NOVACRAFT_CAPTURE=/tmp/nc-light.png NOVACRAFT_WORLD=/tmp/nc-light2.world ./target/nova/novacraft
novacraft: ready chunks=25 vertices=457290 world_seed=1059657057
novacraft: headless=done seed=1059657057 chunks=25
```

Inspected: normal terrain, sky, water and hotbar unchanged; no tint or black
faces. The torch pool itself was verified through the mesher test above, not
eyeballed in a capture.

### Install

```
$ ./install-macos.sh
installed /Applications/NovaCraft.app (0.3.4)
$ NOVACRAFT_FRAMES=60 /Applications/NovaCraft.app/Contents/MacOS/NovaCraft
novacraft: continue available name=World_437 seed=437579
novacraft: quit saved=true frames=60 ticks=0 seed=437579
```

### Known limits

Light is sampled per face, not per vertex, so the falloff steps once per block
instead of interpolating inside a quad. Smooth lighting needs a per-corner
sample and would triple the lookup count; it is the natural follow-up if the
block steps read badly in play.

## NC-08.03.01 — per-vertex smooth light and ambient occlusion

```
$ ../../examples/nova-tool/target/nova/nova-tool test
… mesh_shade_falls_off_away_from_a_torch ... ok
… mesh_shade_varies_across_one_face ... ok
… mesh_ambient_occlusion_darkens_a_corner ... ok
33 passed, 0 failed
```

In the session-6 torch room the four corners of a single floor quad are no
longer one flat colour: at the quad whose block sits at x=12, the corner nearest
the flame is more than 1000/Q16 brighter than the far corner (the whole face
used to be 55705). On a lit plain with one stone block standing on the floor —
so sky light is a flat 100% and only occlusion can differ — the floor vertex
against the block reads darker than the open one, the open vertex is exactly
65536, and the pinched one stays above 80% instead of going black. The AO table
is asserted directly: `mesh_ao_shade` gives 100/85/72/58 for open, one solid
neighbour, a pocket, and two solid sides.

### Mesh cost, A/B on the same generator

```
$ git worktree add /tmp/nc-base HEAD        # f28e67c
$ cd /tmp/nc-base/games/novacraft/debug && ... -tool build && ./target/nova/novacraft-debug
bench: generate9_ms=188 mesh9_ms=617 quads=37559 verts=225354
bench: generate9_ms=177 mesh9_ms=625 quads=37559 verts=225354
bench: generate9_ms=184 mesh9_ms=666 quads=37559 verts=225354

$ cd games/novacraft/debug && ./target/nova/novacraft-debug
bench: generate9_ms=176 mesh9_ms=190 quads=37559 verts=225354
bench: generate9_ms=176 mesh9_ms=196 quads=37559 verts=225354
bench: generate9_ms=177 mesh9_ms=194 quads=37559 verts=225354
```

The geometry is byte-identical (`quads=37559 verts=225354` in both trees), so
this is the shading change alone: four corner samples cost less than the
per-face `store_surface_y` column scans that `mesh_sky_grid` replaces.

### Runtime

```
$ NOVA_GUI_TRACE=/tmp/nc-trace.log NOVACRAFT_AUTOCLICK="640,356" NOVACRAFT_FRAMES=240 ./target/nova/novacraft
novacraft: screen=3 (was 0)
novacraft: play ready chunks=25 vertices=596208 seed=437579
novacraft: quit saved=true frames=240 ticks=76 seed=437579

present spacing: frames=239 min=6.0ms median=17.0ms p95=21.0ms max=753ms over25ms=3
```

The 753 ms frame is the first play-ready frame that builds all 25 meshes; it was
3039 ms in session 6.

### Capture and install

```
$ NOVACRAFT_CAPTURE=/tmp/nc-smooth.png NOVACRAFT_WORLD=/tmp/nc-smooth.world ./target/nova/novacraft
novacraft: ready chunks=25 vertices=457290 world_seed=1059657057
novacraft: headless=done seed=1059657057 chunks=25
$ ./install-macos.sh
installed /Applications/NovaCraft.app (0.3.5)
```

Inspected: identical terrain, sky, water, flowers and hotbar to the session-6
capture, at the same 457290 vertices; no black, inverted or tinted faces.

### Known limits

Sky light is still yes/no per cell (100% open, 46% under a column), averaged
across four cells rather than propagated sideways, so a cave mouth is lit only
by its own column test and the torch fill. No shadows, no fog (shader exception
still unapproved), and AO is a corner effect rather than a shadow.

## NC-12.01.01 — hunger, food and respawn

```
$ ../../examples/nova-tool/target/nova/nova-tool test
… hunger_drains_slower_at_rest_than_sprinting ... ok
… an_empty_hunger_bar_costs_health ... ok
… a_fed_player_heals_slowly ... ok
… eating_an_apple_restores_hunger_and_uses_one ... ok
… a_respawned_player_is_whole_and_on_land ... ok
… leaves_drop_an_apple_sometimes ... ok
… a_food_item_cannot_be_placed ... ok
40 passed, 0 failed
```

The rates are asserted against the fixed 50 ms step, not a wall clock: 2,400
steps (120 s) take hunger from 100 to 98 at rest and to 85 sprinting; 240 steps
at zero hunger take health 100 → 97; 400 steps fed at hunger 90 take health
40 → 44. Eating an apple at hunger 40 gives 65 and consumes one of two; at
hunger 100 nothing is consumed. The flat store respawn has feet at y=41, full
bars and no box overlap, and settles grounded at exactly y=41 after 40 ticks.

Leaf drops come from `floor_mod(x*31 + y*17 + z*13, 3)`: the test searches for a
qualifying x, breaks that leaf and gets one apple, then breaks the neighbour
whose hash does not qualify and gets none. A right click with an apple selected
returns `changed=false` and leaves the stack alone, so food cannot be built.

### Captures

```
$ NOVACRAFT_CAPTURE=/tmp/nc-survival.png NOVACRAFT_WORLD=/tmp/nc-survival.world ./target/nova/novacraft
novacraft: ready chunks=25 vertices=457290 world_seed=1059657057
novacraft: capture=true composited=true frame=0 verts=457290 chunks=25
novacraft: headless=done seed=1059657057 chunks=25
```

Inspected: the health and hunger bars are both full at the lower left, and the
starter kit's apple stack (2) sits in hotbar slot 8 with a red item icon; the
terrain and the rest of the HUD are unchanged.

```
$ NOVACRAFT_CAPTURE=/tmp/nc-dead.png NOVACRAFT_CAPTURE_SCREEN=dead NOVACRAFT_WORLD=/tmp/nc-survival.world ./target/nova/novacraft
novacraft: screen=dead saved=true
```

Inspected: the world is tinted red behind a centred "You died" title, a
one-line explanation and a high-contrast Respawn button.

### Install

```
$ ./install-macos.sh
installed /Applications/NovaCraft.app (0.3.6)
$ NOVACRAFT_FRAMES=60 /Applications/NovaCraft.app/Contents/MacOS/NovaCraft
novacraft: atlas=…/Application Support/NovaCraft/worlds/blocks.png texture=1 light=1 scale=2
novacraft: loaded world name=World_437 seed=437579 chunks=25
novacraft: quit saved=true frames=60 ticks=0 seed=437579
```

### Known limits

Eating and respawning are covered by unit tests and the death screen by a
rendered capture, but no hand or scripted click has yet eaten an apple or
pressed Respawn inside a live window; the click handlers call the same tested
functions. Hunger pacing is deliberately slow (about 12 minutes of sprinting to
empty), and the only damage source besides starvation is still fall damage.

## Session 9 — hazards, distance fog, creative mode (2026-11-30)

Milestones: NC-12.02.01, NC-08.02.01, NC-15.01.01. Version 0.3.7.

### Tests

```
$ ../../examples/nova-tool/target/nova/nova-tool test
46 passed, 0 failed
```

Six new `tests/hazard_test.nova` cases: cactus contact (96 health after 2 s,
100 one step away), lava (84, and lower than the cactus result), drowning (air 0
and 92 health after 20 s under; full air after 3 s surfaced with no extra
damage), a hazard-free control, the death kit (no blocks, exactly one apple, the
source inventory untouched) and creative fall safety (both players land at y=41,
100 versus 83 health).

### Latent bugs found while wiring

- `sky_rgb` (and the first fog call) used handle 0, but `NOVA_METAL_SESSION` is
  1: neither the day/night tint nor the fog ever reached a frame. Both now take
  the real handle. A fresh world also started at time 0, which maps to midnight,
  so `world_new` starts at `world_day_start()` (3600, morning).
- Fall damage computed `fx_floor_int((drop - fx(12)) * 100 / fx(10))` on a
  Q16.16 drop, which is always below 1 and floored to 0. It is now
  `fx_floor_int(drop) - 12` (one point per block past the free twelve), and the
  landing test is the airborne-to-grounded transition instead of a y comparison
  that misses a snap exactly onto a block top.

### Fog capture

```
$ NOVACRAFT_CAPTURE=/tmp/nc-fog6.png NOVACRAFT_WORLD=/tmp/nc-fog6.world NOVACRAFT_AUTOPLAY=fog-check ./target/nova/novacraft
novacraft: ready chunks=25 vertices=422322 world_seed=1007501628
novacraft: capture=true composited=true frame=2 verts=422322 chunks=25
```

Inspected: the horizon hills on both sides fade into the sky while the ground
under the player keeps its full brightness; the clock reads "day 3m". The
earlier `/tmp/nc-fog5.png` rendered the same seed at night before the world-start
fix, so both ends of the day cycle were observed.

### Death screen

```
$ NOVACRAFT_CAPTURE=/tmp/nc-dead2.png NOVACRAFT_CAPTURE_SCREEN=dead …
novacraft: screen=dead saved=true
```

Inspected: the updated subtitle names lava, cactus spines and deep water, and the
Respawn button stays legible over the dimmed world.

### Install

```
$ ./install-macos.sh
installed /Applications/NovaCraft.app (0.3.7)
```

### Known limits

The air bar, the "ate apple · +25 hunger" toast and the hunger-bar highlight are
covered by the functions and tests they call but were not seen in a rendered
frame (the headless capture has full air and no eating). Fog is a colour fade
tuned for radius 2, not height or volumetric fog. Creative mode has no
spawn/platform tools and no menu switch for an existing world's saved mode.

## Session 10 — sideways skylight, interrupted-save recovery (2026-11-30)

Milestones: NC-08.01.03, NC-10.02.01. Version 0.3.8.

### Tests

```
$ ../../examples/nova-tool/target/nova/nova-tool test
49 passed, 0 failed
```

Three new cases. `sky_light_reaches_sideways_under_an_overhang` builds a floor
at y=30 with a ceiling at y=40 from x=4 eastwards and asserts the sky shade is
100 above the floor in the open, 74/58/48 one, two and three blocks inside the
mouth, 46 at the same height once the opening is past the reach, and 20 six
blocks under cover with no opening; it then meshes the chunk and asserts the
floor vertex beside the mouth is brighter than the same floor deep inside.
`an_interrupted_save_never_loads_a_partial_world` cuts a serialized world in
half, checks it fails to parse, then recovers the whole save from the temp
argument (edits intact) and prefers an intact main file over a damaged temp.
`two_broken_saves_are_rejected_instead_of_half_loading` checks that two cut files
load nothing, that a file ending right after `name` is rejected instead of
crashing, and that `world_temp_path("/w/nova.novacraft")` is
`/w/nova.novacraft.tmp`.

### Mesh cost (same generator as the session-7 baseline)

```
$ cd debug && ../../../examples/nova-tool/target/nova/nova-tool build && ./target/nova/novacraft-debug
bench: generate9_ms=184 mesh9_ms=176 quads=37559 verts=225354
bench: generate9_ms=180 mesh9_ms=173 quads=37559 verts=225354
bench: generate9_ms=179 mesh9_ms=179 quads=37559 verts=225354
```

Same 37,559 quads and 225,354 vertices as the session-7 baseline (190/196/194
ms), so the 26x26 sky grid and the sideways search did not cost geometry or
speed: the section-level `store_surface_y` pays for the larger grid.

### Interrupted save, end to end

```
$ GOOD=/tmp/nc-flat.novacraft            # a complete 582 B save
$ head -c 200 $GOOD > /tmp/nc-rec.world
$ cp $GOOD /tmp/nc-rec.world.tmp
$ NOVACRAFT_CAPTURE=/tmp/nc-rec.png NOVACRAFT_WORLD=/tmp/nc-rec.world ./target/nova/novacraft
novacraft: recovered interrupted save /tmp/nc-rec.world.tmp
novacraft: loaded world name=Nova_Meadow seed=1059657057 chunks=25
novacraft: ready chunks=25 vertices=297600 world_seed=1059657057
novacraft: headless=done seed=1059657057 chunks=25
$ ls /tmp/nc-rec.world*
/tmp/nc-rec.world
$ cmp /tmp/nc-rec.world $GOOD && echo identical
identical
```

The rename at recovery leaves no temp file, and the recovered world is byte for
byte the save that was interrupted. Two neighbouring cases:

```
# intact world + stale temp: the world loads, the temp is deleted
novacraft: loaded world name=Nova_Meadow seed=1059657057 chunks=25
$ ls /tmp/nc-stale.world*
/tmp/nc-stale.world

# 200 B world, no temp: nothing partial loads, the file is left alone
novacraft: world load failed: unknown line 'sl'; starting a new world
novacraft: ready chunks=25 vertices=457290 world_seed=1059657057
$ wc -c /tmp/nc-partial.world
     200
```

### Capture

```
$ NOVACRAFT_CAPTURE=/tmp/nc-lit2.png NOVACRAFT_WORLD=/tmp/nc-lit2.world NOVACRAFT_AUTOPLAY=fog-check ./target/nova/novacraft
novacraft: ready chunks=25 vertices=422322 world_seed=1007501628
```

Inspected (`/tmp/nc-lit2-small.png`): the same seed and vertex count as the
session-9 fog capture, sunlit grass, sand and trees with no dark bands, seams or
missing faces at the horizon; the sky and fog read the same as before.

### Install

```
$ ./install-macos.sh
installed /Applications/NovaCraft.app (0.3.8)
$ NOVACRAFT_FRAMES=60 /Applications/NovaCraft.app/Contents/MacOS/NovaCraft
novacraft: quit saved=true frames=60 ticks=0 seed=437579
```

### Known limits

Sky light still does not travel upward out of a hole in the ground (a shaft is
lit by its own column test, not by a fill), and the sideways step is orthogonal
only, so a diagonal opening past three blocks does not light a corner. The cave
darkness is a two-step threshold at six blocks, not a smooth curve. Recovery
trusts the rename and the `end` marker; it does not checksum the world file, so
silent bit rot inside a complete file is still a load-time parse error and a new
world. The capture above shows ordinary terrain; the cave-mouth lighting is
asserted by tests and by the mesher's own vertices, not yet observed in a
hand-dug cave in a live window.

## NC-07 — Blender hand and grazer (2026-11-30)

### Authoring

```
$ blender --background --python assets/blender/author_assets.py -- assets/blender
authored hand_arm_right -> …/assets/blender/hand_arm_right.glb (8328 bytes)
hand faces=48 verts=64
authored creature_grazer -> …/assets/blender/creature_grazer.glb (39232 bytes)
grazer faces=108 verts=144 bones=7
```

Blender 5.2.3 LTS. The GLB JSON reports materials `skin/sleeve/wood/stone` and
`fur/dark/horn`, one mesh each, and `animations: hurt, idle, walk` on the grazer.

### Baking and tests

```
$ ./tools/model/target/nova/novacraft-model
model: hand_arm_right tris=96 groups=4 bounds=-11141 -30147 -37356 12452 655 7045 anims=0 bytes=8827
model: creature_grazer tris=216 groups=3 bounds=-18514 0 -65864 18514 70451 37683 anims=3 bytes=19914
$ ../../examples/nova-tool/target/nova/nova-tool test
...
53 passed, 0 failed
```

The four new cases are `glb_floats_decode_to_fixed_point`,
`glb_reader_takes_a_triangle_out_of_the_file`,
`model_placement_puts_triangles_in_the_world` and
`shipped_blender_assets_import_and_keep_their_silhouette`; the last compares each
tracked GLB against its baked `.novamesh` (same triangle count and bounds) and
asserts the hand's sleeve/pick silhouette and the grazer's feet and height.

### In game

```
$ NOVACRAFT_CAPTURE=/tmp/nc-hand3.png NOVACRAFT_WORLD=/tmp/nc-hand3.world NOVACRAFT_AUTOPLAY=model-check ./target/nova/novacraft
novacraft: models hand=true tris=96 grazer=true tris=216
novacraft: ready chunks=25 vertices=467466 world_seed=372450714

$ NOVACRAFT_CAPTURE=/tmp/nc-grazer7.png … NOVACRAFT_CAMERA=grazer ./target/nova/novacraft
novacraft: grazer ok=true x=0 y=46 z=4
```

Inspected at 1100 px (`/tmp/nc-hand3-small.png`): the blue sleeve and tan fist
sit in the lower right, the stone pick leans up and left, and the hotbar is not
covering the fist. Inspected at 900 px (`/tmp/nc-grazer7-small.png`): the grazer
stands on the flat grass column at the snow boundary, cream body, darker eyes and
light snout, legs among the grass tufts.

### Frame pacing

```
$ NOVA_GUI_TRACE=/tmp/nc-trace.log NOVACRAFT_AUTOCLICK="640,356" NOVACRAFT_FRAMES=240 ./target/nova/novacraft
novacraft: play ready chunks=25 vertices=596208 seed=437579
novacraft: quit saved=true frames=240 ticks=76 seed=437579
# 480 present samples: min 2.0, median 2.5, p95 5.5, max 32.5 ms; 2 over 25 ms
```

### Install

```
$ ./install-macos.sh
installed /Applications/NovaCraft.app (0.3.9)
$ NOVACRAFT_FRAMES=60 /Applications/NovaCraft.app/Contents/MacOS/NovaCraft
novacraft: models hand=true tris=96 grazer=true tris=216
novacraft: quit saved=true frames=60 ticks=0 seed=437579
$ NOVACRAFT_CAPTURE=/tmp/nc-installed.png /Applications/NovaCraft.app/Contents/MacOS/NovaCraft
novacraft: models hand=true tris=96 grazer=true tris=216
novacraft: ready chunks=25 vertices=535044 world_seed=1059657057
```

The installed bundle loads both models from `Contents/Resources` and the capture
shows the hand and pick in a night scene.

### Known limits

Bind pose only: the three clips are counted but not played, and nothing skins the
armature yet. The reader supports the subset these files use (no node
transforms, skins, UVs or textures), models carry eight tint groups rather than
textures, and the grazer is a static prop with no collision or AI. The 2D arms
and the held block in first person are gone; the hotbar still shows the selected
block.
