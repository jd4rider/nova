# 2026-11-29 — NovaScript v2 and Script drag-select

Follow-ups after the Script view editor (ENG-06.002/003): grow the language,
make the editor select by pointer, and settle what "prefabs" means in Studio.

## Done

- **ENG-06.004 — tagged NovaScript values.** `ScriptState` now carries parallel
  number/string/array stacks: numbers stay Q16.16, strings are interned in
  `texts`, arrays are `List<List<Int>>` referenced by index. `fn name(a, b)`
  compiles bodies past `code_end` (a prescan lets calls precede declarations),
  calls run on frames with parameters and locals, `return` carries any value,
  arity is checked at compile time and recursion is cut at 32 frames. Arrays
  have literals, indexed reads/writes, `len` and `push`; strings are immutable
  with literals and escapes, `+`, `==`/`!=`, `len`, `print`, `str(number)`.
  `while` gained `break`/`continue`, and `sqrt abs min max sin cos tan floor
  round` are expressions. Two engine tests cover the happy path and twelve
  rejection cases; the suite is `57 passed, 0 failed`.
- **Drag-select.** A left press in the Script text area anchors and arms
  `tool.script_drag`; `handle_drag` re-runs the click hit test with `extend`,
  and release clears the flag. Acceptance presses at `2,2`, drags to `10,4`
  and requires `caret=141 anchor=111 selected=30` at `4:10` plus a changed
  crop, and drives ⌘Z after a typed edit until the saved scene holds
  `# 3D component script:` again.
- **Prefabs.** The concurrent Studio slice already landed scene-of-anything
  (ENG-04.011): Save Branch as Scene writes `scenes/<name>.nova`, Instance
  Scene copies it back with fresh ids. That is the copy-style prefab model and
  it is now accepted by `shell.sh`; this session verified it rather than
  adding a second mechanism. Live prefab references and overrides stay open.

## Fixed while building

- Function bodies were falling into section control flow: bodies now compile
  after `code_end`, and the VM only honours the section bound while no frame
  is active.
- `return` and `end` are both keywords; the compiler state machine accepted
  `end` at top level again after a regression broke every template.
- Arrays were indexed with raw Q16.16 numbers, so `items[1]` read index 65536.
  Indices are now converted with `script_index_int` (whole, non-negative) and
  `len`/`push` report counts through `script_fx_count`, which also fixed the
  string length path.
- `assertion failed at line N` reports merged lines that shift whenever a
  library file changes; debugging a VM test is faster with `panic(\"label\")`
  and `if !ok { panic(...) }` than with bare asserts.

## Checks

- `../../examples/nova-tool/target/nova/nova-tool test` → `57 passed, 0 failed`.
- `sh examples/scene-gui/tests/shell.sh` → exit 0, including the new
  drag-select, script-undo and scene-of-anything groups.
- Studio 0.17.0 rebuilt and installed twice (language, then drag-select);
  signature verified by the installer. The icon step logs a render failure in
  this headless shell, so the installed app uses the default icon.
