# NovaCraft checkpoint

Updated: 2026-11-29
Branch: `main`
Working tree: NovaCraft files are new and uncommitted; unrelated website,
browser and supabase changes were present before this work and were not touched.

Active milestone: **NC-03 terrain vertical slice** (verified) moving into
**NC-04 streaming** and **NC-07 Blender pipeline**.
Status: NC-00 audit done; NC-01 launch/input done; NC-02 voxel core done;
NC-03 visible seeded chunks done; NC-05 partial (physics, no crouch/sprint
tuning yet); NC-06 partial (break/place works, no cracks/feedback);
NC-10 partial (edited world + inventory round-trip).
Everything else: TODO.

## Verified this session

| Check | Command (from `games/novacraft`) | Result |
|---|---|---|
| Unit/acceptance tests | `../../examples/nova-tool/target/nova/nova-tool test` | `16 passed, 0 failed` |
| Build | `../../examples/nova-tool/target/nova/nova-tool build` | produces `target/nova/novacraft` |
| Headless render | `NOVACRAFT_CAPTURE=/tmp/novacraft.png NOVACRAFT_WORLD=/tmp/w.world ./target/nova/novacraft` | `atlas=assets/blocks.png texture=1 light=1 scale=2`, `ready chunks=25 vertices=470892`, `headless=done seed=1059657057` |
| Frame-limited play loop | `NOVACRAFT_FRAMES=90 NOVACRAFT_WORLD=/tmp/novacraft-smoke.world ./target/nova/novacraft` | `first-frame composited=true render=1`, `quit saved=true frames=90 ticks=30 chunks=30 seed=1059657057` |
| Save round-trip | rerun with the same `NOVACRAFT_WORLD` | reloads the same seed and player, no error line |
| Installed bundle | `./install-macos.sh` | `installed /Applications/NovaCraft.app (0.1.0)` |
| Installed bundle runs | `NOVACRAFT_FRAMES=60 /Applications/NovaCraft.app/Contents/MacOS/NovaCraft` | `atlas=…/Application Support/NovaCraft/worlds/blocks.png texture=1 light=1 scale=2`, `chunks=25 vertices=470892`, `quit saved=true` |
| Atlas tool | `./tools/atlas/target/nova/novacraft-atlas` | `size=512x512 bytes=1049236 ok=1` |
| Visual check | capture `/tmp/novacraft-fp.png` (2560×1600, 2x) | terraced hillside, ocean, grass/dirt/sand/stone tiles, flowers, hotbar and debug overlay all legible |

The screenshot used on the website (`apps/website/public/images/novacraft.jpg`,
also `src/assets/novacraft.jpg`) is this capture, downscaled to 1280 px.

## Changed files

- `libraries/nova-voxel/src/{voxel,noise,worldgen,mesh,player,world,png}.nova`
- `libraries/nova-render/src/metal.nova` (mesh arena, sky, texture FFI)
- `runtime/metal.m` (mesh arena + sky host code)
- `games/novacraft/{src/main.nova,tests/*.nova,tools/atlas/*,assets/*,install-macos.sh,VERSION}`
- `apps/website/` (project carousel, NovaCraft docs page, screenshot)
- `engineering/continuation/novacraft/*`

## Exact next action

1. NC-04: walk across chunk borders and verify unload/reload keeps edits; add a
   `NOVACRAFT_SCRIPT` replay hook so traversal is testable headlessly.
2. NC-08: propagate skylight plus block light in the mesher (torch, cave
   darkness), then day/night sky colour and fog.
3. NC-07: author one Blender tool and one rigged creature, export GLB, and add a
   `nova-mesh 1` importer plus a Metal mesh draw so it renders in game.

## Known limits

- Render radius 2 chunks; one host arena of 800k vertices; greedy meshing
  deferred pending a texture-array sampling decision.
- No lighting propagation: faces are shaded by orientation only; no AO.
- Water is a static surface, no flow; no entities, creatures, crafting UI,
  farming, multiplayer or dedicated server yet.
- Only modified chunks are persisted; untouched chunks regenerate from the seed
  and the manifest carries a generator version.
- Mouse capture is window-level; look is drag-based, not locked-cursor.
