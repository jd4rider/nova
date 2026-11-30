# NovaCraft roadmap

Milestones follow the owner directive. A milestone is a bundle of small slices,
not one session. Statuses: TODO, READY, IN_PROGRESS, PARTIAL, VERIFIED,
BLOCKED, DEFERRED.

| ID | Deliverable | Status | Evidence |
|---|---|---|---|
| NC-00 | Audit compiler/engine/assets | VERIFIED | `EVIDENCE.md#nc-00`: compiler build, Metal host API inventory, dependency graph, gaps |
| NC-01 | Native project and input | VERIFIED | App builds and launches a window; resize, keyboard, mouse drag and pause handled; installed `.app` |
| NC-02 | Voxel core | VERIFIED | Signed coords, 30-block registry, palette sections, hash chunk store, 16 tests |
| NC-03 | Terrain vertical slice | VERIFIED | Seeded terrain, 25 chunks, 470k vertices, culled faces only, on-screen capture |
| NC-04 | Streaming | PARTIAL | 5×5 chunk ring generated and meshed; unload/reload and border edits verified in tests, traversal not yet automated |
| NC-05 | Player physics | PARTIAL | AABB collision, step-up, jump, gravity, fall damage; crouch/sprint exist as speed states, no swim or knockback |
| NC-06 | Mining and building | PARTIAL | DDA raycast, break/place, neighbour remesh, hotbar; no crack progress, no reach/among-inventory rules beyond basics |
| NC-07 | Blender pipeline | PARTIAL | NC-07.01.01 verified: a hand rig and a rigged grazer authored in Blender, GLB imported into `nova-mesh 1` and both drawn in game (viewmodel and a world prop); bind pose only, clips not played |
| NC-08 | Lighting and atmosphere | PARTIAL | Per-vertex torch falloff, ambient occlusion, day/night sky and distance fog done; fog and the sky-colour fix verified in NC-08.02.01; sideways sky light under overhangs verified in NC-08.01.03; no shadows |
| NC-09 | World generation expansion | PARTIAL | Biomes, caves, ores, trees, plants; no structures, rivers or biome blending |
| NC-10 | Save/load | PARTIAL | Versioned manifest, atomic temp+rename, edited chunks and inventory round-trip; interrupted-write recovery and temp cleanup verified in NC-10.02.01; untouched chunks still regenerate from the seed |
| NC-11 | Inventory and crafting | PARTIAL | Stacks, hotbar, pick-up/put logic, recipe table and tests; no crafting UI |
| NC-12 | Survival loop | PARTIAL | Hunger drains by effort, apples feed and are renewable from leaves, starvation/regen and death/respawn verified in NC-12.01.01; lava, cactus and drowning damage plus the inventory cost of death verified in NC-12.02.01; no creatures, combat or farming |
| NC-13 | Creatures and combat | TODO | Depends on NC-07 (import done, skinning pending) and NC-12 |
| NC-14 | Fluids and farming | TODO | |
| NC-15 | Creative mode | PARTIAL | NC-15.01.01 verified: creative cannot starve, burn, drown or fall, mines instantly, places without consuming, and owns the palette; mode persists with the world. No creative-only spawn/platform tools yet |
| NC-16 | Content and progression | TODO | 30 blocks of 100+ target |
| NC-17 | UI/audio/polish | TODO | HUD exists; menus, settings and audio do not |
| NC-18 | Automation and advanced building | TODO | |
| NC-19 | Dedicated server | TODO | Headless simulation already runs without GPU |
| NC-20 | Multiplayer | TODO | |
| NC-21 | Performance/security | TODO | Baselines measured ad hoc only |
| NC-22 | Release | PARTIAL | Installer and bundle exist; docs, licences and demo worlds pending |
| NC-23 | Expansion | DEFERRED | macOS arm64 first |

## First playable vertical slice (done)

Launch, generate terrain, walk/jump, mine/place, save, reopen. This is the
current build; everything past it is the remaining scope.
