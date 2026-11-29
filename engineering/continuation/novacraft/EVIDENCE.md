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
