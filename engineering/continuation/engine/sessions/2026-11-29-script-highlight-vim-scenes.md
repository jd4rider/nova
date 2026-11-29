# 2026-11-29 — Script highlighting, completion, Vim, and scenes of anything

Starting point: the Script view had a caret and selection, but drew almost all
text in one colour, offered no completion, had no undo of its own and no Vim
mode. The hierarchy was a flat list with no way to open an entity as a scene.

1. **Highlighting.** `script_draw_code` walks each line into runs — comment,
   number, name and punctuation — and draws each run at the fixed mono cell, so
   the caret, selection and click hit test still line up. Keywords are purple,
   lifecycle names yellow, `self.*`/clock bindings aqua, numbers orange,
   comments green. `script_error_line` parses `on line N` out of the compiler
   message and tints that row red, including its line number. The theme comes
   from `gui.Theme`, so a palette swap is one struct.

2. **Completion.** The prefix is the word (letters, digits, `_`, `.`) before the
   caret. Candidates are the section headers, statements and bindings; up to six
   matching rows draw under the caret with the first selected, plus an inline
   ghost of the first match. Tab accepts the first match, otherwise it inserts
   two spaces. `NOVA_SCENE_SCRIPT_TYPE` lets acceptance type before/after the
   Tab so the test proves `se` + Tab + `speed = 1` compiles as `set speed = 1`
   rather than checking only the popup.

3. **Undo.** `app_script_set_at` is the one funnel for text changes, so it
   pushes the previous source (capped at 100 snapshots) and truncates the redo
   tail on the next edit. ⌘Z / ⇧⌘Z route to the script in the Script view and to
   the scene elsewhere.

4. **Vim mode.** `ScriptSlot` gained `mode` (0 off, 1 NORMAL, 2 INSERT) and
   `pending` (`d`, `g`). ⌘E toggles it; `NOVA_SCENE_VIM` starts a slot in
   NORMAL. NORMAL maps h/j/k/l, w/b, 0/$, gg/G, i/a/I/A, o/O, x, dd and u; a
   printable key is never text there, Esc returns to NORMAL, and the caret is
   drawn as a block. Any edit clears `pending`, which is what makes `dd` then
   `j` a move instead of `dj`.

5. **Scenes of anything.** `world_copy_entity` copies every component column
   (transform, velocity, camera, collider, sprite) into a new World.
   `entity_branch` wraps one entity and its script in a `SceneDoc` pointed at
   `scenes/<name>.nova`; double-clicking a hierarchy row and right-click > Open
   Scene both open it, and Save Branch as Scene writes it through the existing
   `nova-scene 5` writer — components and assets are scenes because a branch is
   just a scene with one entity.

6. **Context menu.** `ToolState` gained `ctx`, `ctx_entity`, `ctx_x`, `ctx_y`
   and menu id 7 draws at the pointer instead of under the menu bar. Items are
   Open Scene, Save Branch as Scene, Instance Scene, Duplicate and Delete;
   `menu_item_at` and `draw_menu` share the anchored rect so the click goes
   through the same hit test a menu-bar item does.

7. **Instance Scene.** Reads `scenes/<name>.nova`, rejects a missing or invalid
   file, copies every entity with a fresh uid and a +2 m x offset, copies the
   script components keyed by the source uid, and selects the first copy. The
   source link is not persisted: instancing copies, it does not live-reference.

8. **Acceptance.** `sh examples/scene-gui/tests/shell.sh` exits 0 with two new
   groups. Highlighting: identical source captured with `NOVA_SCENE_SYNTAX=0`
   and on must differ. Completion: `se` reports `script_suggest=se`, Tab plus
   `speed = 1` compiles at `16:13`. Vim: `g,g` → `0:0`, `x` → `script_ok=0`
   with `undo=1/1`, `u` → `script_ok=1` with `undo=0/1`, `dd` → 16 lines,
   `i Z Esc` → NORMAL. Scenes: double-click `Player` gives
   `docs=2 active=1 scene=Player entities=1`, right-click `Crate 1` opens it,
   Save Branch writes a `nova-scene 5` file, and Instance Scene (hook and
   context click) reaches `entities=8`. Studio 0.17.0 installed;
   `codesign --verify --strict` clean.

Limits: no multi-caret, drag-select, horizontal scroll, snippet expansion, LSP
or live prefab link. 3D mesh/asset import and a 2D menu designer are still
open; the ledger records them as next.
