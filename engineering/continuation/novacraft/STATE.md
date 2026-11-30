# NovaCraft checkpoint

Updated: 2026-11-30 (per-vertex smooth light and ambient occlusion; mesher 3x faster)
Branch: `main`
Working tree: sessions 2–6 shipped as `7a054ec`, `225a7f5`, `2eeb635`,
`a46cc00` and `f28e67c`; session 7 is committed directly on top of `f28e67c`
(see `git log -1 -- libraries/nova-voxel/src/mesh.nova`). Nothing NovaCraft is
left uncommitted (`games/novacraft/dist/` is build output). Unrelated website,
browser, engine and supabase changes were present before this work and were not
touched.

Active milestone: **NC-04 streaming** (eviction added) and **NC-08 lighting**
(sky occlusion, a block-light flood fill, per-vertex interpolation and ambient
occlusion), with NC-01 menus and NC-11 inventory done.
Status: NC-00, NC-01 (menus, capture, fullscreen, settings), NC-02, NC-03,
NC-04 (generate/mesh/evict, scripted walk), NC-05 (step-up, swimming,
shore-safe spawn),
NC-06 (mine/place, hold-to-mine), NC-10, NC-11 (inventory, crafting list,
creative palette) are working; NC-08 is PARTIAL (sky occlusion, torches with
falloff interpolated per vertex, ambient occlusion; no fog and no sideways sky
propagation); NC-07 (Blender) is READY and unstarted.

## Verified this session (7)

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

- `libraries/nova-voxel/src/mesh.nova` (`mesh_vertex_shade`, `mesh_ao_shade`,
  `mesh_sky_grid`/`mesh_surface_at`, `mesh_block_at`, `mesh_cell_light`)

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

1. NC-08.02.01: the clear colour already follows the time of day; the distance
   fade needs fragment-shader source, so record the exception and get approval
   before touching `runtime/metal.m`'s shader string.
2. NC-07: author `hand_arm_right.blend` plus one rigged creature in Blender,
   export GLB, and add the `nova-mesh 1` reader and Metal mesh draw.
3. NC-12: hunger drain, food items, respawn on death.

## Known limits

- Render radius 2 chunks; one host arena of 800k vertices; greedy meshing
  deferred pending a texture-array sampling decision.
- Lighting: sky occlusion (cells below their column surface are 46%), a
  radius-13 block-light flood fill from torches and lava, and per-vertex
  interpolation with ambient occlusion (100/85/72/58). Sky light is still
  yes/no per cell and does not propagate sideways, so a cave mouth is lit by its
  own column test and the torch fill; no shadows, no fog, and crystal ore no
  longer glows because it only generates inside stone (D22, D23).
- Water is a static surface, no flow; no entities, creatures, crafting UI,
  farming, multiplayer or dedicated server yet.
- Only modified chunks are persisted; untouched chunks regenerate from the seed
  and the manifest carries a generator version.
- Pointer capture is window-level; the cursor is hidden while playing and Esc
  releases it. Menus use ordinary clicks.
- Water is a static block: no flow or level propagation, and no oxygen or
  underwater tint. Swimming is Space up and Ctrl down; a column with no land in
  range starts at the waterline rather than being terraformed.
- Movement is stepped at 20 Hz and drawn at the display rate through
  interpolation; a frame that generates and uploads a chunk can still cost
  ~30 ms, which reads as a short slowdown, not a positional jump.
