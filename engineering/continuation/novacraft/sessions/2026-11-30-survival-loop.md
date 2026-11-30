# Session 8 — hunger, food and respawn

## Problem

`Player` has carried `health` and `hunger` since the first slice, the HUD draws
both bars, and fall damage already reduces health — but hunger never moved, no
item could be eaten, and health could reach zero with nothing happening. NC-12
is the survival loop, and its first slice is the one that makes those two bars
mean something.

## Change

- **`libraries/nova-voxel/src/survival.nova`** (new) owns the rules:
  - `survival_effort` returns rest 17, walk 50, sprint 133, mine 167 (thousandths
    of a hunger point per second), with mining outranking sprint.
  - `survival_tick` spends hunger, loses 1 health every 4 s at an empty bar and
    regains 1 every 5 s at 70+ hunger. Fractions live in `hunger_units` as
    `effort × milliseconds` so the 50 ms step does not round the resting rate to
    zero.
  - `survival_eat` prefers the selected stack and otherwise finds the first food
    in the bag; a full player refuses instead of wasting it.
  - `survival_respawn` restores both bars at the column
    `world_spawn_search` picks.
- **Food is an item on the block id space.** `item_apple() == 30`,
  `block_food` 25, `block_item` marks it non-placeable, `block_tile` 36 samples
  a new red apple tile from the Nova atlas generator, and the starter kit carries
  two. Leaves drop one when `floor_mod(x*31 + y*17 + z*13, 3) == 0`, which makes
  food renewable without a new drop table.
- **Placement and mining:** `place_block` refuses any `block_item`; `break_block`
  computes the leaf drop from the block's own coordinates.
- **Spawn search extracted.** The 25×25 openness scan plus the outward ring
  fallback moved out of `world_new` into `world_spawn_search` so respawn and a
  new world cannot drift apart.
- **App:** the fixed step calls `survival_tick` when not in creative mode and
  passes walking/sprinting/mining effort; right-click with food in hand eats
  instead of building; zero health opens a dedicated death screen whose Respawn
  button rebuilds the spawn neighbourhood and remeshes; hunger at zero and low
  health show a word beside the bars. The HUD hint now says "RMB place or eat".
- Version 0.3.6.

## Verification

```
$ ../../examples/nova-tool/target/nova/nova-tool test
… hunger_drains_slower_at_rest_than_sprinting ... ok
… an_empty_hunger_bar_costs_health ... ok
… a_fed_player_heals_slowly ... ok
… eating_an_apple_restores_hunger_and_uses_one ... ok
… a_respawned_player_is_whole_and_on_land ... ok
… leaves_drop_an_apple_sometimes ... ok
… a_food_item_cannot_be_placed ... ok
40 passed, 0 failed
```

Concrete numbers: 120 s at rest 100 → 98, sprinting 100 → 85; 12 s starving
costs 3 health; 20 s fed heals 4; an apple goes 40 → 65 and 2 → 1; respawn has
100/100 at y=41 and settles grounded; the qualifying leaf drops an apple and its
neighbour does not; food cannot be placed.

Captures:

```
$ NOVACRAFT_CAPTURE=/tmp/nc-survival.png NOVACRAFT_WORLD=/tmp/nc-survival.world ./target/nova/novacraft
novacraft: ready chunks=25 vertices=457290 world_seed=1059657057
novacraft: headless=done seed=1059657057 chunks=25
$ NOVACRAFT_CAPTURE=/tmp/nc-dead.png NOVACRAFT_CAPTURE_SCREEN=dead NOVACRAFT_WORLD=/tmp/nc-survival.world ./target/nova/novacraft
novacraft: screen=dead saved=true
```

The play capture was inspected: both bars full, apple x2 in slot 8 with a red
icon. The death capture was inspected: red overlay, "You died", subtitle and a
readable Respawn button.

```
$ ./install-macos.sh
installed /Applications/NovaCraft.app (0.3.6)
$ NOVACRAFT_FRAMES=60 /Applications/NovaCraft.app/Contents/MacOS/NovaCraft
novacraft: loaded world name=World_437 seed=437579 chunks=25
novacraft: quit saved=true frames=60 ticks=0 seed=437579
```

## Limits

- The only damage sources are falling and starvation; cactus, lava and drowning
  are still unimplemented, and death leaves the inventory where it was.
- One food item. It restores 25 hunger with no eating animation or sound.
- Hunger is intentionally slow: roughly 12 minutes of sprinting to empty, then
  about 6.7 minutes to starve from full health.
- Eating and respawn are unit-tested, and the death screen was rendered, but
  neither button was clicked in a live window this session.
