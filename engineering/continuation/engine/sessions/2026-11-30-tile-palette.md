# 2026-11-30 — Tile palette and erase brush

Studio 0.26.0. The first of the two remaining 2D authoring follow-ups.

## What changed

- **Palette.** The 2D paint mode draws four chips under the PAINT badge:
  Brick, Crate, Ball and Erase. `paint_brush_cell` maps the brush to an atlas
  cell, and `paint_tile` spawns the 1 m collider tile with that sprite instead
  of always using brick.
- **Erase.** `paint_erase_cell` deletes the painted tile under the pointer.
  Painted tiles are tag 8 (`Tile`), so the eraser never removes an authored
  crate or another entity that happens to stand on the grid. Erasing the
  selected tile clears the selection.
- **Hit test.** The painter and `paint_palette_at` share
  `paint_palette_x`/`paint_palette_y`/`paint_palette_w`, so a chip is clickable
  where it is drawn. A chip press, the `brush=` test token and the B shortcut
  all end in `paint_set_brush`.
- **Cells.** Painting and erasing round the pointer's world position, because
  a 1 m tile is centred on whole coordinates. This also fixes painting into
  negative cells, where truncation used to move the tile a cell.
- **Trace.** The capture line ends with `brush=`, `tiles=` and `tile_sprite=`.
- Studio version 0.25.0 -> 0.26.0 in `VERSION`, `nova.toml`, `app_version()`
  and the shell gate.

## Evidence

`cd examples/scene-gui && sh tests/shell.sh` exits 0 with two new groups:

- `shell: the tile palette painted crate tiles into the 2D grid`
  (`paint=1`, Crate chip, two cells: `brush=crate tiles=2 tile_sprite=4`,
  `entities=10 colliders=10 sprites=10`)
- `shell: the erase brush removed one tile and kept the other`
  (Erase chip, click 0,0: `brush=erase tiles=1`, `entities=9 colliders=9`)

`tile_sprite=4` is the crate atlas cell (3) plus one, because
`world_set_sprite` stores `cell + 1` to keep 0 for "no sprite".

The engine suite is unchanged at 72 tests because this slice is Studio-only.

## Limits left open

- The palette is the atlas's three non-empty cells (cell 0 is the empty sprite
  slot), not an editable tile set.
- No flood fill, no layers, no paint/erase undo, and the brush still spawns
  entities rather than writing a `nova-tiles 1` asset.
- The 2D menu designer (ENG-08.001) and triangle-level colliders (ENG-07.001)
  remain the next authoring work.
