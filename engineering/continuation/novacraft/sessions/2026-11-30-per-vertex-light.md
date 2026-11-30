# Session 7 — per-vertex smooth light, ambient occlusion, and a 3× faster mesher

## Problem

Session 6 gave torches a real falloff, but the mesher sampled one light value
for a whole face: every vertex of a quad got the same brightness, so the falloff
stepped in 1-block shelves and a block tucked into a corner looked pasted on.
That was recorded as the known limit of NC-08.02.

There was also a hidden cost. `mesh_light_at` called `store_surface_y` once per
emitted face, and that call scans a column from y=255 down to the first solid
block. On generated terrain that is about 4,000 full column scans per chunk,
which is where most of the 612 ms per nine chunks went.

## Change

- `mesh.nova` now shades every *vertex* of a face. For each corner it averages
  the light of the four cells that share that corner (cells one block in front
  of the face, plus the same-cell offsets along the face's two in-plane axes),
  skipping opaque cells so a wall darkens through occlusion rather than by
  dragging the average to zero. The two triangles of the quad reuse corners 0
  and 2, so each quad does four samples, not six.
- Ambient occlusion: the same three cells around a corner are tested for
  opacity. Open corner 100%, one solid neighbour 85%, two 72%, two solid *sides*
  (a pinch, whatever the diagonal says) 58%. `mesh_ao_shade` is a pure function
  and is unit-tested directly.
- `mesh_sky_grid` builds the column surface heights for the chunk plus a
  one-block margin once per chunk (18×18 = 324 columns) and `mesh_surface_at`
  serves them from a flat list. A face cell is already one block outside its
  block and a corner reaches one further along the two in-plane axes, so
  [-1, 16] covers every column a corner can ask about.
- Emissive blocks keep flat 130% faces: a torch or lava cell should glow the
  same from every angle.

## Verification

```
$ ../../examples/nova-tool/target/nova/nova-tool test
… mesh_shade_varies_across_one_face ... ok
… mesh_ambient_occlusion_darkens_a_corner ... ok
33 passed, 0 failed
```

- `mesh_shade_varies_across_one_face` — with the session-6 torch room, the near
  and far corners of the floor quad at x=12 are no longer equal: the corner
  facing the flame is more than 1000/Q16 brighter (the whole face used to be
  55705).
- `mesh_ambient_occlusion_darkens_a_corner` — an open plain with one stone block
  standing on it (so sky light is a flat 100% and occlusion is the only
  difference): the floor vertex against the block is darker than the open one,
  the open one is exactly 65536 and the pinched one stays above 80% instead of
  going black. The AO table is asserted directly.
- The session-6 falloff test still passes unchanged, as do the culling counts
  (`quads`/`verts` are identical), so geometry did not change.

### Mesh cost

A/B against the committed tree, same generator, same bench:

```
$ git worktree add /tmp/nc-base HEAD          # f28e67c
$ (in /tmp/nc-base/games/novacraft/debug) ./target/nova/novacraft-debug
bench: generate9_ms=188 mesh9_ms=617 quads=37559 verts=225354
bench: generate9_ms=177 mesh9_ms=625 quads=37559 verts=225354
bench: generate9_ms=184 mesh9_ms=666 quads=37559 verts=225354

$ (current tree) ./target/nova/novacraft-debug
bench: generate9_ms=176 mesh9_ms=190 quads=37559 verts=225354
bench: generate9_ms=176 mesh9_ms=196 quads=37559 verts=225354
bench: generate9_ms=177 mesh9_ms=194 quads=37559 verts=225354
```

Nine chunks take 190–196 ms instead of 617–666 ms, with byte-identical quad and
vertex counts. Four samples per corner cost less than the column scans the
cache removes: the mesher reads 324 columns per chunk instead of one per face.

### Runtime

```
$ NOVA_GUI_TRACE=/tmp/nc-trace.log NOVACRAFT_AUTOCLICK="640,356" NOVACRAFT_FRAMES=240 ./target/nova/novacraft
novacraft: play ready chunks=25 vertices=596208 seed=437579
novacraft: quit saved=true frames=240 ticks=76 seed=437579

present spacing: frames=239 min=6.0ms median=17.0ms p95=21.0ms max=753ms over25ms=3
```

The single long frame is the first play-ready frame that builds all 25 meshes;
it is 753 ms here against 3039 ms in session 6, which is the same cache paying
off on world load.

### Capture and install

```
$ NOVACRAFT_CAPTURE=/tmp/nc-smooth.png NOVACRAFT_WORLD=/tmp/nc-smooth.world ./target/nova/novacraft
novacraft: ready chunks=25 vertices=457290 world_seed=1059657057
novacraft: headless=done seed=1059657057 chunks=25
```

Inspected: same terrain, sky, water, flowers and hotbar as session 6, same
457290 vertices, no black or inverted faces.

```
$ ./install-macos.sh
installed /Applications/NovaCraft.app (0.3.5)
```

## Limits

- Sky light is still a yes/no per cell (100% open, 46% under a column), averaged
  across four cells. It does not propagate sideways under an overhang, so a
  deep cave mouth is lit only by its own column test and the block-light fill.
- No fog (needs fragment-shader source and an approved exception, D9/NC-08.02.01)
  and no shadows.
- AO is per corner, not a global shading model: a two-block overhang darkens its
  edge but casts no shadow on the floor below.
