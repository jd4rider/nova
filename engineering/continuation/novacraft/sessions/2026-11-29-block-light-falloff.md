# Session 6 — block light with torch falloff

## Problem

Lighting was v1: a face was 100% in the open and a flat 46% below its column
surface, and any face touching a torch jumped to a fixed 118%. A torch lit its
own ring at the same brightness whether you stood beside it or three blocks
away, nothing faded with distance, and a wall between you and the flame made no
difference. `block_light` existed in the registry but only fed that rim.

## Change

- New `libraries/nova-voxel/src/light.nova`: `light_grid_build(store, cx, cz)`
  finds every emitter in the 3x3 chunk neighbourhood, seeds it at its registry
  level (torch 14, lava 15, clamped to a radius of 13), and floods six ways,
  one level per block, through every cell that is not opaque. Sources and the
  flood share one flat `List<Int>` over a box the chunk plus a 13-block margin,
  tall enough to hold the sources and one radius of falloff (capped at 96 rows).
- `mesh.nova` samples the cell in front of each face: `mesh_light_shade` maps a
  level to `40 + level*5` (105 beside the flame, 70 four blocks out, 45 at the
  rim) and the face keeps whichever is brighter, that or its sky shade. An
  emissive block's own faces stay at 130.
- Cross-chunk light needed no new plumbing: the fill already reads the 3x3
  neighbourhood, and `remesh_edit` rebuilds the neighbour a border block
  touches, so a torch at x=15 lights chunk 1 on the same click.

## What the first version cost

The first attempt scanned every section of the 3x3 neighbourhood for emitters
and derived the box from the chunk's air span. Both were wrong:

- air reaches y=255 above every surface, so the air-span box was 96 rows tall
  and centred hundreds of blocks above the player's torch;
- crystal ore emits light and regenerates through all deep stone, so every
  underground section had an emitter in its palette and was read cell by cell —
  479k cells per chunk, about 70 ms.

`debug` went from 110 ms (stale session-1 binary) to 732 ms for nine chunks.
The fix: crystal ore stops emitting (it only generates inside stone, so its
light could never reach a face), sections without a torch or lava in the palette
are skipped on one comparison, and the box is derived from the sources. The
same tree with the fill disabled measures 620 ms against 612 ms with it, so the
pass no longer shows up above the noise.

## Verification

```
$ ../../examples/nova-tool/target/nova/nova-tool test
31 passed, 0 failed
```

Four new tests. The room is stone at y=40, a torch at (8,41,8) and a ceiling at
y=44, so the floor's faces sample sky-lit-by-46% cells:

- `block_light_falls_off_with_distance` — levels 13, 12, 9, 1, 0 along +x.
- `block_light_stops_at_a_wall` — a full-height wall at x=10 leaves x=11 and
  x=12 at 0.
- `a_torch_lights_the_neighbouring_chunk` — torch at x=15 in chunk 0, levels 12
  and 11 at x=16 and x=17 in chunk 1.
- `mesh_shade_falls_off_away_from_a_torch` — through `mesh_chunk`, the floor's
  vertex colour is 65536, 55705, 45875 at one, four and seven blocks instead of
  the old single 46% step.

Runtime (Continue clicked, 240 frames): `play ready chunks=25 vertices=596208`,
two frames over 25 ms plus the known 3 s first play-ready frame. The headless
capture still shows normal terrain, sky, water and hotbar. Installed as 0.3.4.

## Limits

- Light is per face, so the falloff steps once per block. Per-corner sampling
  would interpolate inside a quad and is the natural follow-up.
- No fog, no ambient occlusion, no shadows, no day/night change to the block
  light itself.
- Crystal ore no longer glows (D22).
