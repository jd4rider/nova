# Session 11 — the hand rig and the grazer arrive from Blender

Date: 2026-11-30
Milestones: NC-07.01.01
Version: 0.3.9 (`VERSION`, `main.nova`)

## What changed

### NC-07.01.01 — Blender assets, GLB import and a drawn model

The last READY task was blocked on "the owner's Blender install"; Blender 5.2.3
is installed at `/Applications/Blender.app` with the CLI on `PATH`, so the
pipeline was built end to end.

**Authoring.** `assets/blender/author_assets.py` drives Blender's own Python API
headless (`blender --background --python …`) and writes two tracked pairs:

- `hand_arm_right.blend/.glb` — a blocky right forearm in a blue sleeve, fist,
  thumb and a stone pick, 96 triangles in four materials (`skin`, `sleeve`,
  `wood`, `stone`). Pivot at the grip, sleeve down `-Y`, pick forward along
  `-Z` after the exporter's +Y-up conversion.
- `creature_grazer.blend/.glb` — a four-legged grazer with ears, snout, eyes and
  hooves, 216 triangles in three materials (`fur`, `dark`, `horn`), skinned
  rigidly to a seven-bone armature (`root`, `spine`, `head`, four legs) with
  `idle`, `walk` and `hurt` actions. Feet at `y = 0`, 1.07 blocks tall.

Both are authored from axis-aligned boxes with explicit winding, so normals are
outward and the exporter writes them per corner. `.blend` and `.glb` are both
tracked; the script is the recipe, run by hand, never by the build.

**Import.** `libraries/nova-voxel/src/glb.nova` reads the GLB container without a
JSON library: it walks the raw bytes, matches keys byte for byte, accumulates
numbers by digit and rebuilds IEEE-754 singles arithmetically (Nova has no
bitwise operators). It takes one mesh, its primitives' `POSITION`/`NORMAL`
accessors, optional indices and the material name, and refuses the whole file on
the first inconsistency. `libraries/nova-voxel/src/model.nova` owns the
`nova-mesh 1` text form (the engine's format), its validated bounds, the tint
table and the placement math. A separate reader exists because the engine's
`Mesh` type would collide with the voxel mesher's.

`tools/model` is a pure-Nova baker: it reads `assets/blender/*.glb` and writes
`assets/models/*.novamesh`, printing triangles, groups, bounds, clip count and
byte size. `install-macos.sh` runs it before building the game and copies the
baked models into the bundle's `Resources`, where `gui.resource` finds them.

**Drawing.** The mesh pass has one camera and world-space vertices, so models are
placed on the CPU:

- the hand is rebuilt every frame from the eye along the camera basis, rolled 24°
  so the pick leans into the frame, scaled 0.45, lifted 0.07–0.14 blocks by the
  existing swing timer;
- the grazer is anchored once per seed on the first flat, dry, open column found
  on a ring of radius 4..20 around the origin, with headroom checked to six
  blocks so it is not buried in a hill or under a canopy.

Since the arena is already on the GPU, `nova_metal_mesh_chunk_upload(key)` was
added to copy one chunk's range after it is rewritten, instead of re-uploading
the whole 20 MB arena each frame. Tints come from eight Blender material names
mapped to tint groups, sampled from a new flat white atlas cell (63) so the
vertex colour is the whole surface; no shader change was needed.

The procedural 2D arms in `draw_arms` are gone. The hand model replaces them,
which also removes the block drawn in the 2D hand; the hotbar still names and
shows the selected block.

## Verified

| Check | Command (from `games/novacraft`) | Result |
|---|---|---|
| Unit/acceptance tests | `../../examples/nova-tool/target/nova/nova-tool test` | `53 passed, 0 failed` (four new `model_test.nova` cases) |
| Float decoding | `glb_floats_decode_to_fixed_point` | 0.5 → 32768, −1.0 → −65536, 0.075 → 4915, 0.0 → 0 |
| GLB triangle | `glb_reader_takes_a_triangle_out_of_the_file` | One triangle from a hand-built GLB: positions and computed normal exact, material `fur` → group 4, `model_write` → `model_parse` round trip, truncated and junk files rejected |
| Placement | `model_placement_puts_triangles_in_the_world` | Identity basis puts the corners at the origin and +X/+Y, skin tint on an up face, half scale halves the spread, a sideways face is darker |
| Shipped assets | `shipped_blender_assets_import_and_keep_their_silhouette` | Both GLBs parse to the same triangle count and bounds as their baked `.novamesh` (96 / 216), hand sleeve below the grip and pick forward, grazer feet at 0 and 1.07 tall, three groups, three clips |
| Baker | `./tools/model/target/nova/novacraft-model` | `hand_arm_right tris=96 groups=4 … anims=0`, `creature_grazer tris=216 groups=3 … anims=3` |
| Hand in game | `NOVACRAFT_CAPTURE=/tmp/nc-hand3.png NOVACRAFT_WORLD=/tmp/nc-hand3.world NOVACRAFT_AUTOPLAY=model-check ./target/nova/novacraft` | `models hand=true tris=96 grazer=true tris=216`, `ready chunks=25 vertices=467466` (466530 world + 936 model vertices) |
| Grazer in game | same with `NOVACRAFT_CAMERA=grazer` | `grazer ok=true x=0 y=46 z=4`; capture shows the quadruped standing on the flat column between grass and snow |
| Frame pacing | `NOVA_GUI_TRACE=/tmp/nc-trace.log NOVACRAFT_AUTOCLICK="640,356" NOVACRAFT_FRAMES=240` | 480 present samples: min 2.0, median 2.5, p95 5.5, max 32.5 ms, two over 25 ms |
| Build | `../../examples/nova-tool/target/nova/nova-tool build` | `built target/nova/novacraft` (0.3.9) |
| Installed bundle | `./install-macos.sh` and the bundle binary | `installed /Applications/NovaCraft.app (0.3.9)`; the installed app reports `models hand=true tris=96 grazer=true tris=216` from its Resources and a 60-frame run quits with `saved=true` |

## Known limits

The grazer is drawn in its bind pose; the skeleton and its three clips are in the
GLB and counted by the baker, but nothing skins or plays them yet (NC-07.02.01).
The GLB reader covers what Blender exported for these two files — one mesh,
`POSITION`/`NORMAL`, optional indices, materials by name — and ignores node
transforms, skins, UVs and textures, so a file with a transformed node would
import at its authored coordinates. Models have no textures: eight tint groups
against one white atlas cell. The grazer is a static prop anchored per seed, not
an entity; it has no collision, AI or animation. The hand is a viewmodel only, so
the held block is no longer drawn in first person.
