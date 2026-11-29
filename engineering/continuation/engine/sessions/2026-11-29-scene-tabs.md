# 2026-11-29 — Scene tabs and NovaScript (ENG-03.003, ENG-04.009, ENG-06.001)

## Goal

The owner asked to lean all the way into the Godot model: scenes are
everything, each scene is a tab across the top of the editor, and each scene
has an editor view, a game view and a script view with real NovaScript. The
scene-identity work left half-finished by the previous session had to be closed
first, because its format change (`nova-scene 4`) was not covered by the
acceptance test.

## Decisions

- **A scene document is a tab, not a replacement.** `SceneDoc` holds one
  document's World, selection, editor camera (`ToolState`), undo history,
  history cursor and scene state. The live `App` fields mirror the active tab;
  switching stashes the live fields back into the strip. New, Open, New 2D and
  Create Tilemap Scene all open a new tab, so none of them can destroy authored
  work and none of them need a discard prompt. Only closing the active dirty
  tab prompts.
- **The script is a scene component, not a World column.** The text is authored
  data: it lives in the document, is keyed by the entity's stable id and is
  written to the scene file as a `script <uid> begin … script end` block
  (`nova-scene 5`). The World stays free of text blobs, and a script can only
  touch components through the existing `world_set_*` mutators.
- **NovaScript is compiled, not interpreted from a tree.** The compiler emits a
  flat instruction list with integer jump targets; the VM is a `pc`/stack loop
  with a 20,000-instruction budget. A `while` loop that never exits is a
  diagnostic, not a hang.
- **Lifecycle follows Godot.** `on _ready` runs once, `on _process` /
  `on _physics_process(delta)` run on the fixed tick, and `on start` / `on tick`
  are the short spellings. `delta` is a read-only binding equal to `dt`; the
  other read-only bindings are `time`, `step` and `gravity`.
- **Templates match the scene kind.** Attach Script picks the 3D bounce, the 2D
  wander or the tilemap body template from the active workspace and the
  presence of 2D colliders, the same idea as Godot's node-specific script
  templates. Every template compiles and runs on the first Play.

## What changed

- New `libraries/nova-engine/src/script.nova` (~980 lines): lexer, Pratt
  expression compiler, block compiler, VM, `self.x/y/z`, `self.vx/vy/vz`,
  `self.sx/sy/sz` bindings, IO-free `ScriptProgram`/`ScriptState`/`ScriptRun`
  and four templates.
- `world.nova`: `world_find_uid`.
- `scene_file.nova`: `nova-scene 5`, `SceneScript`, script blocks in
  `scene_write`/`scene_read`, strict ownership and duplicate checks; version 1-4
  files still load.
- Studio `0.14.0`: scene tab strip, per-document state, Script view, script
  editing with recompile on every keystroke, script ticking inside `app_tick`,
  Component > Attach Script / Remove Script (`⌘K`), File > Close Scene (`⌘W`),
  script block save/open, and per-tab scene names in the strip.
- `engine_test.nova`: 4 NovaScript tests plus script blocks in the scene-file
  round trip and rejection tests (39 passed).
- `tests/shell.sh`: version 5 / 21 columns, scene-tab group, close-prompt group,
  NovaScript attach/compile/play/edit group and script save/reopen group.

## Acceptance

- `sh examples/scene-gui/tests/shell.sh` → exit 0, including
  `docs=3 active=2` vs `docs=3 active=0` for two tabs with different Worlds,
  Cancel/Discard on a dirty tab, `tab=script script=attached script_ok=1`,
  60 ticks moving the Player to `1.97` through the script, a compile error from
  typed text, and a reopened scene with its script component.
- `cd examples/engine-lab && ../../bootstrap/nova test` → 39 passed, 0 failed
  for `engine_test.nova`; 14 unrelated `effects_test.nova` build failures from
  the untracked `audio.nova` remain (present before this session).
- Installed `/Applications/Nova Engine Studio.app` 0.14.0, signature verified.

## Limits left

- The script editor appends at the end of the buffer: there is no caret
  movement, selection, syntax highlighting beyond comments/sections, undo, or
  save-as-script-asset.
- NovaScript has numbers and booleans only: no strings, functions, arrays,
  `break`/`continue`, or built-in maths beyond `+ - * / %` and comparisons.
- Scripts run only while Play is on; there is no per-script enable flag, no
  signal/event hook other than the tick, and no script on a prefab.
- Tabs cannot be reordered or dragged, and the strip does not scroll.
