# Session 2026-11-29 (later) — menus, capture, world types, lighting v1

## Owner asks

Menu and "everything", procedural world creation, click-to-capture mouse look,
mouse buttons mining/placing, fullscreen and settings, arms, Blender models,
and the three queued follow-ups (lighting, streaming proof, crafting UI).
Mid-session: "WASD doesn't move" and "ways to create flat worlds too".

## What was wrong with WASD

The host routed printable keys through `interpretKeyEvents:`, which emits the
composed text only. The game polled key codes, so no movement key ever arrived.
Fixed with an opt-in raw-key event (`gui.set_key_events(true)`) so text still
flows to editors and games see held keys.

## Built

- Title, Create World (name, seed, Random, Normal/Flat), Settings, Pause and
  Inventory/Crafting screens, all Nova-drawn.
- Pointer capture with relative look, click-to-play, Esc to release; fullscreen
  toggle with viewport rebuild on resize; settings persisted.
- Procedural worlds from a seed plus the flat preset; preset stored in the
  generator field so saves round-trip.
- Chunk eviction with mesh release, and a two-block step assist so block stairs
  do not stop a walking player.
- Lighting v1 in the mesher: sky occlusion and emissive blocks.
- Crafting list with a workbench gate, creative palette and click-to-move
  inventory stacks (`inv_click`).
- First-person arms, held block, swing animation; 4 new tests (20 total).

## Not done

- Blender UI could not be driven from this session; no `.blend`/`.glb` is
  tracked. The asset spec and placeholders are in `games/novacraft/assets/blender/`.
- Real lighting propagation, swimming, mipmaps, creatures, server, multiplayer.

## Follow-up: "None of the menu buttons actually work" / "it's just grey"

- Root cause 1: the host puts the button number in `delta` (1 left, 2 right);
  the game tested for 0, so no click was a left click. Menus were dead and
  right-click placed blocks on left presses. Fixed, plus scripted
  `NOVACRAFT_AUTOCLICK`/`AUTOHOLD`/`SHOT` hooks that drive the real dispatch.
- Root cause 2: `mesh_reset` also clears the bound atlas, so a world created
  from the menu rendered untextured grey. `reset_arena` rebinds texture and
  light; verified in a capture of a newly created world.
- Continue now loads the saved world at startup instead of only after a click.
- Mine/place rules moved to `libraries/nova-voxel/src/interaction.nova`; new
  test `place_and_break_along_the_look_ray` (21 tests total).
- Reinstalled `/Applications/NovaCraft.app` 0.3.0.

