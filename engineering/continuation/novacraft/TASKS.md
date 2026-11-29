# NovaCraft tasks

Format: `ID — scope — status — acceptance — evidence`.

## READY (next)

- **NC-04.02.01** Chunk unload and reload across a walked border — READY —
  walk 96 blocks and back; edited block still present; chunk count bounded —
  no evidence yet.
- **NC-08.01.01** Skylight column pass — READY — a covered cave is dark and an
  open field is bright in a capture.
- **NC-08.01.02** Block light propagate/remove across chunk borders — READY —
  torch updates neighbours after placement and removal.
- **NC-08.02.01** Day/night sky colour and fog — READY — time-of-day changes the
  clear colour and distance fade.
- **NC-10.02.01** Interrupted write recovery — READY — kill during save, reopen,
  no partial world, temp file cleaned.
- **NC-07.01.01** Blender tool asset + `nova-mesh 1` import — READY — GLB
  imported and drawn in game.

## IN_PROGRESS

- **NC-06.02.01** Mining feedback — PARTIAL — selection outline exists; crack
  progress and material-specific timing do not.
- **NC-11.02.01** Crafting UI — PARTIAL — recipe table and tests exist; no
  screen.

## VERIFIED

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
