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

## Session 2 — menus, capture, world types, lighting v1

Tools changed in the engine for this slice:

```
runtime/gui.m      nova_gui_set_key_events, nova_gui_set_mouse_captured,
                   nova_gui_mouse_captured, nova_gui_is_fullscreen,
                   nova_gui_toggle_fullscreen, NOVA_GUI_MOUSE_LOOK (12)
libraries/nova-gui/src/gui.nova  wrappers + stroke_rect
```

The raw-key opt-in is the fix for "WASD does nothing": printable keys reached
the app only as composed text, so a held `w` was never a key event.

```
$ NOVACRAFT_FRAMES=120 /Applications/NovaCraft.app/Contents/MacOS/NovaCraft
novacraft: atlas=…/Application Support/NovaCraft/worlds/blocks.png texture=1 light=1 scale=2
novacraft: first-frame composited=false render=0     # title screen, no 3D yet
```

Screens captured through the same compositor:

```
$ NOVACRAFT_CAPTURE=/tmp/nc-title.png NOVACRAFT_CAPTURE_SCREEN=title …
novacraft: screen=title saved=true
$ NOVACRAFT_CAPTURE=/tmp/nc-create.png NOVACRAFT_CAPTURE_SCREEN=create …
novacraft: screen=create saved=true
$ NOVACRAFT_CAPTURE=/tmp/nc-settings.png NOVACRAFT_CAPTURE_SCREEN=settings …
novacraft: screen=settings saved=true
$ NOVACRAFT_CAPTURE=/tmp/nc-inv.png NOVACRAFT_CAPTURE_SCREEN=inventory …
novacraft: screen=inventory saved=true
```

Procedural world from the create path (not a saved file), flat preset:

```
$ NOVACRAFT_CAPTURE=/tmp/nc-flat.png NOVACRAFT_AUTOPLAY=flat-test NOVACRAFT_PRESET=1 …
novacraft: ready chunks=25 vertices=209280 world_seed=1262355947
$ NOVACRAFT_AUTOPLAY=meadow-7 …            # normal preset
novacraft: ready chunks=25 vertices=416760 world_seed=1547668030
```

Movement and streaming, scripted:

```
$ NOVACRAFT_AUTOWALK=300 NOVACRAFT_PRESET=1 NOVACRAFT_WORLD=/tmp/ncwalk.world …
novacraft: autowalk start x=-12 z=-12 chunks=25
novacraft: walk t=101 x=-12 y=51 z=-33 grounded=true water=false
novacraft: autowalk end x=-12 z=-33 chunks=44 meshed=44 ticks=101
```

4.3 blocks/s on flat ground, matching the 281805 Q16.16 speed at 20 Hz. The
same run on normal terrain crossed into water and stalled on the sea floor,
which is why swimming and shore spawn are on the task list.
