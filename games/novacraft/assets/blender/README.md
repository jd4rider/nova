# Blender asset sources

Blender is the authoring app for NovaCraft's non-cube art: tools, the
first-person hand rigs, creatures and props. Terrain stays procedural in Nova
because a rule-shaped world cannot ship as baked meshes.

## Conventions

- One world unit = one voxel block. Apply scale and rotation before export.
- +Z up in Blender, exported to glTF's +Y up; Nova converts on import.
- Texture density: 16 px per block face, nearest filtering, no baked lighting.
- Pivot at the grip for tools, at the feet for creatures.
- Export glTF 2.0 binary (`.glb`) with animation clips named `idle`, `walk`,
  `run`, `attack`, `hurt`, `death`.
- Keep the editable `.blend` next to the `.glb`; both are tracked.

## First assets

1. `hand_arm_right.blend` — blocky forearm in a blue sleeve with a stone pick,
   one `swing` clip. Replaces the procedural 2D arm in `src/main.nova`.
2. `creature_grazer.blend` — a four-legged passive grazer with idle/walk/hurt.
3. `prop_workbench.blend`, `prop_furnace.blend` — workstation models that can
   later replace the cube forms.

## Status

The first two assets are authored and tracked: `hand_arm_right` (forearm, fist
and stone pick, 96 triangles) and `creature_grazer` (a four-legged grazer skinned
to seven bones with `idle`, `walk` and `hurt` actions, 216 triangles). Both are
the source of truth as `.blend` plus `.glb`; `tools/model` (pure Nova) bakes the
bind-pose geometry into `assets/models/*.novamesh` (`nova-mesh 1`) and the game
loads that. The hand is the first-person viewmodel; the grazer stands on the
first flat dry column near the origin.

To rebuild: run Blender headless from `games/novacraft` with
`blender --background --python assets/blender/author_assets.py -- assets/blender`,
then `./tools/model/target/nova/novacraft-model`. `install-macos.sh` does the
second step before building the game.

The rigs' clips are exported but not played yet (NC-07.02.01); models carry
tint groups rather than textures, so a new material needs a name in
author_assets.py and a colour in `model_tint`.
