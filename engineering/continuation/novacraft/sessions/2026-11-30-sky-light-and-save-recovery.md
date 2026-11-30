# Session 10 — sideways skylight and interrupted-save recovery

Date: 2026-11-30
Milestones: NC-08.01.03, NC-10.02.01
Version: 0.3.8 (`VERSION`, `main.nova`)

## What changed

### NC-08.01.03 — sky light reaches sideways under an overhang

`mesh_cell_light` used to answer one question per cell: is it above its column's
surface (100%) or below it (46%). A cave mouth therefore had a lit floor and
walls as dark as the middle of a mountain.

`mesh_sky_shade` now looks for an opening before falling back:

- above the column surface: 100%;
- covered, with an orthogonal column open at the same height within
  `mesh_sky_side_reach()` = 3 blocks: 74% one block in, 58% two, 48% three;
- covered with no opening in reach: 46%, or 20% once the cell is
  `mesh_sky_cave_depth()` = 6 blocks below its surface.

The search reads the chunk's cached column grid, so it is a handful of list
lookups per face corner, and `mesh_sky_open_at` treats a column outside the grid
as unknown rather than open, which stops a chunk border from borrowing daylight
from the unloaded ring. The grid grew from 18×18 to 26×26 columns to cover the
reach.

That larger grid would have cost more than the old cache, so
`store_surface_y` now scans sections from the top (`chunk_surface_y`): a uniform
solid section answers in one read, a mixed section scans 16 cells, and air or
water sections are skipped. Nine chunks mesh in 173–179 ms against 190–196 ms in
session 7, with identical geometry (`quads=37559 verts=225354`).

### NC-10.02.01 — an interrupted save is recovered, not half-loaded

Saves already went to `path.tmp` and were renamed over `path`, so the world file
itself was never partial. Two gaps remained: a crash between write and rename
left a temp file nobody looked at, and a file cut off right after a keyword
(`name`, `seed`, …) could index past the end of its line.

- `world_load_recover(main, temp)` parses the main file, and if that fails and
  the temp holds a complete save, that save wins (the write finished, the rename
  did not).
- `main.nova`'s `load_world` renames the temp into place after a recovery,
  deletes a stale temp beside a healthy world, and deletes a temp that cannot be
  used. `save_world` deletes the temp when either the write or the rename fails.
- `try_remove` clears both the world and its temp.
- `world_parse` guards every single-value line with a length check, so a
  truncated line is `short name line`, not a panic. The `end` marker is still
  what makes a cut-off world unloadable.

## Evidence

- `../../examples/nova-tool/target/nova/nova-tool test` → `49 passed, 0 failed`,
  including `sky_light_reaches_sideways_under_an_overhang`,
  `an_interrupted_save_never_loads_a_partial_world` and
  `two_broken_saves_are_rejected_instead_of_half_loading`.
- Process-level recovery: a 582 B save cut to 200 B with the whole save left as
  `/tmp/nc-rec.world.tmp` logged `recovered interrupted save`, loaded the same
  seed, removed the temp, and `cmp` matched the intact save byte for byte.
- An intact world beside a stale temp loaded and deleted the temp; a 200 B world
  with no temp was rejected (`world load failed: unknown line 'sl'; starting a
  new world`) and left untouched.
- Same-seed capture `NOVACRAFT_AUTOPLAY=fog-check` is still
  `chunks=25 vertices=422322`; inspected `/tmp/nc-lit2-small.png`: sunlit terrain,
  no dark bands or seams, sky and fog unchanged.
- `./install-macos.sh` → `/Applications/NovaCraft.app (0.3.8)`; the bundle runs
  and saves on quit.

## Decisions

- D28: three-block orthogonal sideways reach, 20% cave-dark at six blocks, a
  26×26 sky grid and the section-level column scan.
- D29: temp-file recovery governed by `world_parse`'s end marker and the
  main-file-first order.

## Not done

- No upward sky propagation out of a shaft, no diagonal fill, no shadows; cave
  darkness is a two-step threshold.
- No checksum on the world file; silent corruption inside a complete file is
  still a parse error and a new world.
- The cave-mouth lighting is proven by tests and mesher vertices, not by a
  hand-dug cave seen in a live window.
