# 2026-11-30 — trigger areas

One slice: `on contact` only knew solid bodies, so there was no way to author a
zone that notices a body without stopping it.

## Changes

- `world.nova`: the collider column gained kind 3, a trigger area. `world_set_
  collider_box` clamps kinds to 0..3; `world_tick` treats 3 like a static body
  (no integration, no sweep target, no pair pass), so an area stays where it was
  placed and a dynamic body crosses it. `world_contact_pairs` now skips any pair
  with an area in it, and the new `world_area_pairs` reports an area against any
  other body using the same scaled, fitted and offset boxes as the sweep.
  `world_area_begun`/`world_area_ended` are the enter/exit diff, sharing the
  unordered, generation-aware pair match.
- `script.nova`: `ScriptProgram.starts` gained two slots (7 area entered, 8 area
  exited). `script_area_level` reads the word after `area` with the same
  `enter`/`entered`/`began` and `exit`/`exited`/`left` spellings; the word is
  required, so `on area` and `on area being` are bad headers. `on area_entered`
  and `on area_exited` are accepted as single words. The compile loop accepts
  levels 1..8 and the error text names the new sections.
- Studio `main.nova`: `SceneState.areas` holds the last tick's area pairs (reset
  on Open and when a probe is built). `app_tick` diffs them, dispatches 7/8 only
  for an entity whose collider kind is 3 (so a zone owns its signal and a body
  needs no area code), and seeds `other` through the existing
  `contact_run_pairs`. The `NOVA_SCENE_AREA` hook builds the probe: a 4×4 static
  zone at x 20 with a script counting enters in `z` and exits in `y`, plus a
  static runner at x 15 whose `on tick` body adds 0.1 to `x`, so it crosses the
  zone once in 100 ticks. The trace line reports `areas=`.

## Acceptance

- Engine `71 passed, 0 failed`, including `area_triggers_report_bodies_without_
  blocking`: headers 7/8 plus aliases, `on area` and `on area being` rejected,
  each section writing only its own amount (10 and 100), one area pair with no
  contact pair, moving the body out giving one exit and no enter, a zone under
  gravity holding its position after 60 ticks, and a dynamic body crossing it
  (`x < -2` after one second at 4 m/s).
- `sh tests/shell.sh` exit 0. The new group requires `areas=0 contacts=0` and
  `position=20.00, 2.00, 2.00` after 100 ticks: z rose by the single enter and y
  by the single exit, the runner crossed without being blocked (a solid body
  would have stopped at x 17.5), and the pair was gone by the capture.

## Notes

- The runner is a static body moved by its own script rather than a dynamic one:
  a dynamic body would fall under the showcase's gravity and its crossing would
  depend on the 2D plane it lands on. Kind 2 still counts as a body for area
  pairs, so the probe measures the trigger, not the physics.
- Studio 0.23.0 installed and `codesign --verify --strict` clean; the installed
  binary reports `version=0.23.0 position=20.00, ... areas=0 contacts=0`.

## Limits

- Areas have no Inspector control yet; authors reach them through the World API
  and the probe. There are no layers, masks, stay events or a list of bodies
  currently inside, and an area is still a box rather than a triangle mesh
  (ENG-07.001).
