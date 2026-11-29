# 2026-11-29 — Script view caret, selection and scrolling (ENG-06.002)

Starting point: the Script view drew the selected entity's NovaScript source and
typing appended at the end of the buffer. There was no caret, no selection and
no way to read past the first screenful of a long script.

1. **State lives with the component.** `ScriptSlot` gained `caret`, `anchor`
   and `scroll`. They ride with the scene document, so switching tabs, playing
   or saving does not lose the editing position, and the caret survives a
   recompile (clamped to the new text). `app_script_select` is the only place
   caret, anchor and scroll change together: it clamps both offsets, scrolls the
   minimum amount that keeps the caret visible, and never marks the scene dirty
   for a pure move.

2. **Editing is insertion-based.** `app_script_insert` replaces the selection
   or inserts at the caret and leaves the caret after the inserted text;
   `app_script_delete` removes the selection or one character before/after.
   Enter, Tab (two spaces), ⌫ and ⌦ all go through those two functions, so
   there is no second append path left.

3. **Navigation.** ←/→ move one character, ↑/↓ move a line with the column
   preserved and clamped at the end of a shorter line, Home/End go to the line
   edge, ⇧ extends from the anchor, a plain arrow collapses an existing
   selection to the edge it moves towards, and ⌘A selects all. PageUp/PageDown
   and the wheel scroll without moving the caret; a thin scrollbar appears when
   the source is taller than the window.

4. **Mouse.** A press in the text area maps its row through the scroll offset
   and its column through the same mono cell width the text is drawn with, so
   the caret lands on the character under the pointer; ⇧-click extends.
   The click branch runs before the viewport pick, so a press in the Script view
   can never select a world entity behind it.

5. **Drawing.** Selection is a per-line rectangle clipped to the selected run,
   the caret is drawn only while its line is visible, and the status line now
   reports `line:col · N selected · top line X/Y`. The wheel routes to the
   buffer in Script and still zooms the camera in Scene; Game ignores it.

6. **Snag: the test save ran too early.** `NOVA_SCENE_MENU=5:2,0:2` is applied
   before the script hooks, so the saved file still held the template while the
   in-memory caret was correct. `NOVA_SCENE_SAVE_AFTER=1` saves after the script
   edit, which lets acceptance read the edited source back out of a scene file
   instead of trusting the buffer.

7. **Acceptance.** `sh examples/scene-gui/tests/shell.sh` exits 0. The new group
   clicks line 3 column 3, navigates `selectall,left,down,down,end` to `3:12`,
   compares identical-caret crops with and without a ⇧ selection, types `Z` at
   caret 4 and requires `# 3ZD component script:` in the saved scene, backspaces
   a one-character selection to `# 3 component script:`, and scrolls a 77-line
   buffer to line 77 (`script_line=76`) with a visible scrollbar, then requires
   ⌘A (`scroll=0`) and the wheel (`scroll=6`) to change the crop. Studio 0.16.0
   installed; `codesign --verify --strict` clean.

Limits: there is no script undo, save-as-asset, syntax colouring beyond comments
and `on` headers, horizontal scrolling for very long lines, multi-caret or
drag-select. Scripts still run only while Play is on.
