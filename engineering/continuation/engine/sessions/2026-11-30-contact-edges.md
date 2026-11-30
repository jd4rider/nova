# 2026-11-30 — contact enter/exit edges

One slice: `on contact` was the only contact section, so a script could not tell
a body that had just arrived from one that had been resting there for a minute.

## Changes

- `script.nova`: `ScriptProgram.starts` gained two slots (5 enter, 6 exit).
  `script_contact_level` reads the word after `contact`, so `on contact begin`,
  `entered` and `began` are enters and `end`, `exited` and `left` are exits; the
  `collision` spelling works the same way and plain `on contact` stays 4. An
  unknown word there is now a bad header (`unknown section on line N`), so a
  typo cannot quietly turn an edge handler into a per-tick one. The compile
  loop accepts levels 1..6.
- `world.nova`: `world_contact_pair_at` (unordered, generation-aware),
  `world_contact_begun(before, now)` and `world_contact_ended(before, now)`.
  Both read the pair lists `world_contact_pairs` already produces, so an edge
  measures the same scaled, fitted and offset boxes as the sweep.
- Studio `main.nova`: `SceneState.contacts` holds the last tick's pairs (reset
  when a scene opens and when a probe scene is built), `contact_run_pairs` runs
  one contact section over a pair list with `other` seeded by name, and
  `app_tick` dispatches 4 (every overlapping tick), 5 (begun) and 6 (ended).
  The `NOVA_SCENE_CONTACT` hook takes a mode: 1 is the existing per-tick probe,
  2 uses the edge script.

## Acceptance

- Engine `70 passed, 0 failed`, including `contact_edges_fire_once_per_pair`:
  headers 4/5/6 plus aliases, a typo rejected, each section writing only its
  own amount (1, 10, 100), one overlap giving one enter and no exit while it
  stays overlapped, moving out giving one exit, and a pair listed in the
  opposite order still being the same pair.
- `sh tests/shell.sh` exit 0. The new group runs the fitted showcase player
  with a probe whose script counts its enter in `z`, moves itself out on
  `time > 0.05` and counts its exit in `y`, and requires
  `position=30.00, 1.86, 1.00 contacts=0` after eight ticks — one enter, one
  exit, pair gone.

## Notes

- The first attempt guarded the move with `step > 3`; script literals are
  Q16.16, so `3` reads as `3.00` and a raw `step` never compares greater. The
  guard is `time > 0.05` (steps 4 and up), which the acceptance now covers.
- Studio 0.22.0 installed and `codesign --verify --strict` clean; the installed
  binary reports the same position with the same hooks.

## Limits

- The edge is between consecutive ticks: a pair that is already overlapping
  when a scene opens reports no enter. Contacts have no layers or masks, and a
  fitted collider is still a box rather than a triangle mesh (ENG-07.001).
