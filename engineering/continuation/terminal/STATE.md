# Nova Terminal checkpoint

Updated: 2026-11-29
Repository / branch: `nova` / `main`
Active milestone: TERM-07 TUI compatibility
Active task: TERM-07.001 (vim/less/top probed; tmux and a live SSH session
still missing)
Status: IN_PROGRESS — TERM-00 is VERIFIED; TERM-02.001–.003 are VERIFIED with
a byte-split corpus and bounded OSC/DCS handling; real vim (including an
edit/save), less, top and the SSH failure path run through a pty; the visible
screen reflows on resize and the find bar navigates matches. The app has a
collapsible session sidebar, extended key reporting (Shift+Enter), inline
history suggestions and pty slot generations. `term-ui.sh` 135/0.

## 2026-11-29 session — resize reflow, find navigation, vim edit probe

- `libraries/nova-term/src/term.nova`
  - Each physical row carries an auto-wrap flag. Printing, line erases,
    display erases, full-screen and region scrolls, insert/delete line and
    alternate-screen entry keep the flags in step with their cells.
  - `tm_resize` now reflows the visible main screen: rows that auto-wrapped
    are joined into logical lines, trailing default-background padding is
    dropped, every line is wrapped again at the new width, the cursor stays
    visible, and rows that no longer fit spill into the backlog as text. The
    alternate screen keeps the old bottom-row behaviour because the program
    repaints on SIGWINCH. Logical lines stop at the last content row or the
    cursor, so blank padding below the prompt is not counted as lines and
    cannot push real content into the backlog.
  - `tm_scroll_to_line` scrolls an absolute line into view for find
    navigation.
  - `tests/reflow.nova` (new, app `reflow` command): narrow→wide, wide→narrow,
    round trip, hard newlines, backlog overflow, colour attributes, alternate
    exemption, same-size no-op. The overflow case caught the blank-padding bug
    above during development.
- `examples/nova-term/src/main.nova`
  - The find bar now navigates: Enter/Shift+Enter and the arrow keys move
    through `tm_find` hits, the screen scrolls the current hit into view, and
    Escape closes. Visible matches are tinted (current hit stronger) and the
    count reads `n/m · ⏎ next · ⇧⏎ previous`.
  - Script commands: `search`, `next`, `prev`, `assert_hits`,
    `assert_hit_at`, `assert_search_visible`, `resize` and `escape` (a raw
    Escape byte to the pty, used by the vim edit probe).
- `examples/nova-term/tests/term-ui.sh`
  - New `reflow` and `find` cases. The `tui` case now edits a file in vim
    (`i`, text, raw Escape, `:wq`), then `cat`s it back and asserts the edit,
    instead of only opening and quitting.
  - Suite is `passed 135, failed 0` (was 120).

## 2026-11-29 session — full-screen TUI probes

- `examples/nova-term/tests/term-ui.sh` new `tui` case drives real programs
  through a real zsh pty and asserts the screen after each one:
  - `less 668`: alternate screen paints the file and `(END)`; `q` returns to
    the shell, the primary screen and a working prompt.
  - `vim 9.1 -u NONE` (VIM 9.1, 2024 Jan 02): alternate screen paints the
    file and the one-line status; `:q!` + CR leaves it cleanly.
  - `top -o cpu` (macOS `/usr/bin/top`): live interactive display, `q`
    returns to the shell.
  - `ssh` (OpenSSH_10.3p1): with no server listening, the failure line
    `ssh: connect to host 127.0.0.1 port 22: Connection refused` paints on
    the normal screen and the prompt returns.
- No parser or renderer defect surfaced; no library change was needed. Suite
  is `passed 120, failed 0` (112 before).
- `tmux` is not installed on this host, so TERM-07.001 remains PARTIAL; the
  SSH probe covers only the pre-session failure path because there is no
  server to log in to. Vim was driven to paint and quit, not to edit a file.

## 2026-11-29 session — chunk invariance, bounded strings

- `examples/nova-term/tests/parser_chunks.nova` (new, imported by the app's
  scripted harness as the `chunks` command)
  - Eighteen corpus entries cover SGR and colour, cursor addressing, clear,
    alternate screen, BEL- and ST-terminated OSC titles, UTF-8 and emoji,
    DSR/DA/text-area queries, mouse and cursor modes, scroll regions and
    linefeeds, kitty push/pop, bracketed paste, and DCS/APC/PM/SOS strings.
  - Each entry is parsed whole and again with a split at every byte boundary;
    entries of 28 bytes or less also get every pair of boundaries. The compare
    covers every cell (text, fg, bg, flags), cursor, alternate screen, scroll
    view, title, backlog, mouse mode/SGR, kitty and modifyOtherKeys state,
    Shift+Enter bytes and the drained reply queue.
  - Oversized/malformed cases: a 100 KB OSC title, a 200 KB unterminated OSC,
    100 KB DCS payload, APC/PM/SOS payloads, unknown private CSI split across
    reads, and a two-byte escape.
- `libraries/nova-term/src/term.nova`
  - **Fixed a glyph loss the sweep found:** a UTF-8 scalar cut after its lead
    byte plus one continuation is decoded by `chars()` as a single replacement
    glyph (two bytes), so the old char-level tail check saw `bytes.len() != 1`
    and held nothing; those bytes were painted as U+FFFD. `tm_utf8_tail` now
    scans the raw bytes of the buffer and `tm_char_index_at_byte` maps the
    held byte count back to a char index. Split 2+1 now produces the original
    glyph, matching the 1+2 case that already passed.
  - `tm_slice_join` joins raw bytes into a `List<Int>` and calls `.utf8()`
    instead of concatenating one char at a time; building the pending register
    from a 64 KB read is now linear instead of quadratic.
  - Pending partial input is capped at 64 KB *before* the next chunk is added,
    and the two-byte introducer (`ESC ]`, `ESC P`, `ESC X`, `ESC ^`, `ESC _`)
    is kept when a string never terminates, so recovery discards payload rather
    than switching to painting it as text.
  - OSC payload storage is capped at 4 KB; the terminator still closes it.
  - ESC `P`/`X`/`^`/`_` now enter a string state (payload consumed, BEL or
    `ESC \\` ends it) instead of falling back to ground state and painting the
    payload. States are mirrored in `tm_partial_start`, so a split inside a DCS
    holds it across reads.
- `examples/nova-term/src/main.nova`
  - Imports the test module and adds the `chunks` script command; the module
    prints one PASS/FAIL line per corpus entry and per malformed case.
- `examples/nova-term/tests/term-ui.sh`
  - New `chunks` case. Suite is now `passed 112, failed 0` (was 69).

## 2026-11-29 session — pty safety, Shift+Enter, sidebar, suggestions

- `runtime/gui.m` (host pty pool)
  - Each slot carries a generation counter and the reader thread remembers the
    generation it was started for. A closed tab's reader can no longer clear
    `active`/`master` or publish an exit code for a newer session that reused
    the slot; it also stops appending to that slot's buffer.
  - The reader thread now owns its master fd for its whole life. `nova_pty_close`
    only signals (SIGHUP then SIGTERM) and retires the slot; it no longer closes
    an fd the reader may still hold. Closing and immediately reopening a tab was
    the remaining crash path: the old reader could read (or double-close) a
    recycled fd number, aliasing two ptys.
  - Pending output is bounded at 4 MB, dropping the oldest bytes, and one poll
    returns at most 32 KB. A flood now costs dropped output and a short parse
    slice, not unbounded memory or a multi-second frozen frame.
  - Writes are retried across short writes/EAGAIN (a paste is no longer
    truncated) and are rejected when the slot is inactive.
- `libraries/nova-term/src/term.nova`
  - Kitty keyboard protocol: answers `CSI ? u` with `CSI ? 1 u`, honours push
    (`CSI > flags u`), set and pop, and encodes modified Enter/Tab/Escape/
    Backspace as CSI u plus modified arrows/paging in functional CSI form.
  - xterm modifyOtherKeys: honours `CSI > 4 ; Ps m`, answers `CSI ? 4 m`, and
    encodes modified Enter in `CSI 27;mod;13~` form.
  - Shift+Enter (and Ctrl+Enter) without either protocol sends LF: every chat
    TUI at hand reads LF as a newline and a shell reads it as accept-line, so a
    bare CR can no longer submit a FreeBuff-style prompt. Alt+Enter sends
    `ESC CR`. Existing plain-key bytes are unchanged.
  - Leaving the alternate screen clears key protocols as well as mouse modes;
    resize carries the protocol registers.
  - `tm_history_commands` returns prompt-marked commands newest-first from the
    rows above the cursor and then the scrollback ring;
    `tm_last_content_row` distinguishes a live prompt from output. The pending
    partial escape/UTF-8 register is capped at 64 KB.
- `examples/nova-term/src/main.nova`
  - The top tab strip is replaced by a collapsible left session rail: title,
    directory, running dot and close control per session, a New Session footer,
    and a collapse chevron. `Cmd+B`, the chevron or the collapsed chip toggle
    it; collapsed sessions get the full window width.
  - The rail reserves the traffic-light corner, and the collapsed chip starts
    at x=92 so it never sits under them.
  - Warp-style inline suggestion: the remainder of a matching command from this
    session's history is painted faint after the cursor (only at a live prompt,
    never over the alternate screen, a scrolled view or a selection). Right
    arrow accepts it by writing the remainder to the pty.
  - A slot belongs to its tab until that tab closes, even after the shell exits,
    so a dead session cannot have its pty reused by a second tab. Spawning with
    all eight slots owned says so instead of sharing slot 0.
  - A new session starts in the active session's live directory: the host
    exposes the child's cwd (`nova_pty_cwd` via `proc_pidinfo`), so `cd` in one
    session followed by New Session opens the same place without shell
    integration or prompt scraping. Session cwds also refresh every 250 ms for
    the rail and status bar. The path is the kernel's canonical one (`/tmp`
    reports as `/private/tmp` on macOS).
- `examples/nova-term/tests/term-ui.sh`
  - New cases: `keys` (protocol handshake and Shift+Enter bytes), `suggest`
    (history match and exact remainder), `slot-churn` (close and immediately
    reopen while switching sessions) and `stream` (`seq 1 50000` through the
    parser). The mouse case now drives the rail and uses cell-based clicks.
  - `passed 68, failed 0`.

## 2026-11-27 session

- `libraries/nova-term/src/term.nova`
  - Replaced `var xs = t.field` mutation (which clones under current Nova list
    semantics) with direct aggregate writes `t.field[i] = value`.
  - Replaced prompt marks with a fixed 512-slot ring plus `mcount`; no
    unbounded `push` remains in the core.
  - Replaced `\u{...}` escapes with `char_string(...)`; the lexer does not
    decode them, so ESC was arriving as literal `u{1b}`.
  - Replaced `graphemes()` with `chars()` (the codegen has no `graphemes`
    method); cells are scalar-based today.
  - Added `char_code(String) -> Int` to the language (runtime, codegen and
    sema) as the inverse of `char_string`. `tm_code_of` now uses it instead of
    hand-decoding UTF-8 bytes. BEL had decoded as 0, so `ESC]0;title BEL` never
    closed the OSC; the next `ESC[K` lost its bracket and painted a literal
    `K` after the prompt. Non-ASCII prompt glyphs were dropped for the same
    reason.
  - `tm_feed` holds a trailing incomplete UTF-8 scalar or CSI/OSC sequence in
    a pending register and parses it with the next pty read. Every feed ends
    at a clean parser boundary, so a read split or resize cannot strand
    parser state; `poll` stores the returned Term.
- `libraries/nova-codegen/src/llvm.nova`
  - `cg_index_assign` accepts a list-valued aggregate expression and writes
    through the shared list handle (`cg_aggregate_index_assign`). `push`
    still requires a mutable local, so growth is not silently lost.
- `libraries/nova-check/src/sema.nova`
  - Compares the trailing name of qualified imported types and allows an
    index write through an aggregate field without a mutable local receiver.
    `nova check` on the terminal project is now clean.
- `examples/nova-term/src/main.nova`
  - `set_term` replaces tabs by value because field assignment through a list
    index is unsupported.
  - Tab bar reserves the traffic-light corner (92 px), only the `+` button
    spawns a tab, and empty strip presses drag the window.
  - Click, double-click word, triple-click line and drag selection; ⌘C copies
    the selection when one exists, otherwise the screen.
  - Drawing is demand-driven (`needs_draw`); idle no longer repaints at the
    event-loop rate.
  - Plain keys arrive through AppKit's input context as `event_text`, not key
    codes. The app now routes that composed UTF-8 to the active pty, or to the
    palette/search field, so ordinary typing and IME commits work.
  - The event loop drains input before drawing and coalesces a burst into one
    frame. A timestamped `NOVA_GUI_TRACE` run recorded nine keys → nine pty
    writes in the same millisecond and the first frame ~14 ms later; Enter echo
    was also ~14 ms. The later ~195 ms burst is oh-my-posh rebuilding its
    prompt, not terminal input.
- `libraries/nova-term/src/term.nova`
  - Mouse modes 1000/1002/1003 and SGR 1006/X10 encoding cover left press,
    release, drag and wheel; `tm_mouse_bytes` keeps X10 bytes raw. Shift keeps
    local selection. Leaving the alternate screen clears mouse modes so a TUI
    that exits early cannot leave the shell consuming mouse reports.
  - DSR `5n`/`6n`, primary/secondary DA, and `CSI 18t` replies are queued in
    `tm_take_reply` and written to the pty by the app. Vim now paints its
    alternate screen instead of waiting on a query.
  - Alternate-screen entry resets the scroll view; `tm_clear_physical` uses the
    alternate base, so a full-screen scroll cannot erase the primary grid.
  - Cell runs now draw at fixed cell x positions, with bold/italic/underline
    styles, dim blending and a solid inverse cursor; wide glyphs fall back to
    per-cell draws so columns do not drift.
  - Scripted `dump` command; Bool comparison in `assert_alt` rewritten for the
    current comparison surface.
- `runtime/gui.m`
  - The child shell gets an explicit identity (`TERM=xterm-256color`,
    `TERM_PROGRAM=NovaTerminal`, `TERM_PROGRAM_VERSION`, `COLORTERM=truecolor`,
    UTF-8 `LANG`) and inherited Warp/iTerm/VS Code/kitty, `NOVA_TERM_*`,
    `LINES` and `COLUMNS` are dropped. The child slave also gets `TIOCSWINSZ`;
    macOS left the pty at 0x0 when only the master was set. `stty size` now
    reports 34x133 on the 1120x720 test window. `NOVA_PTY_TRACE=<path>` records
    raw pty reads.
- `examples/nova-term/install-macos.sh`, `packaging/icon.html`, `VERSION`
  - Uses the current Nova tool, renders an icon, writes a full Info.plist,
    ad-hoc signs and installs to `/Applications`. The headless Chrome render
    uses a private `--user-data-dir`, so a concurrent installer or preview
    cannot make the icon step fail.
- `examples/nova-tool/tests/codegen-list-field-write.nova`,
  `tests/codegen.sh`
  - Pin the aggregate index-write path.

## 2026-11-27 crash repair

- `libraries/nova-codegen/src/llvm.nova`
  - Locals, loop iterators, `match`/`?` temporaries and aggregate scratch slots
    now allocate in the function entry block (`cg_entry_slot`) instead of at the
    point where the declaration is reached. A `var` inside a loop had been
    leaking one stack slot per iteration; the app's main loop leaked 16 bytes
    per frame, which exhausted the 8 MB main-thread stack after ~37 minutes and
    produced the `EXC_BAD_ACCESS` crash inside `nova_gui_text_fmt`.
  - `cg_for_range`, `cg_for_array`, `cg_for_slice`, `cg_for_list`, `cg_var`,
    `cg_try` and `cg_match` updated; total alloca count is unchanged.
  - `examples/nova-tool/tests/codegen-loop-slots.nova` plus a `codegen.sh`
    assertion pin the invariant: any `alloca` after a function's first block
    label fails the suite. A hand-written late-`alloca` `.ll` checks the guard
    itself. Nova Browser was rebuilt and verified against the same repair.
- `examples/nova-term` rebuilt and reinstalled at
  `/Applications/Nova Terminal.app` with the repaired tool.
- Idle stack use is now flat at 22 KB (was +9.5 KB every 2.7 s). Full evidence
  in `EVIDENCE.md`, decision in `../DECISIONS.md` DEC-007.

## Last verified behavior

- `(cd examples/nova-term && ../../examples/nova-tool/target/nova/nova-tool build)`
  → `built …/target/nova/nova-term` after the chunk/OSC/DCS changes.
- `sh examples/nova-term/tests/term-ui.sh` → `passed 135, failed 0`; the
  `chunks` case covers 2,761 split parses and all malformed cases, `reflow`
  covers the resize cases, `find` covers match navigation, and `tui` drives
  less, vim (edit and save), top and ssh through a real zsh pty.

- `(cd examples/nova-tool && ../../bootstrap/nova build)` → built the current
  compiler tool.
- `(cd examples/nova-term && ../../examples/nova-tool/target/nova/nova-tool build)`
  → `built …/target/nova/nova-term`.
- `sh examples/nova-term/tests/term-ui.sh` → passed 47, failed 0.
  Covers ANSI colours and cells, a real zsh `pwd`, tabs, OSC title, alternate
  screen history, font discovery and struct/list behavior, tab-bar click rules,
  word/drag selection, split U+E0B0, BEL OSC, split `ESC[2K`, composed text,
  SGR/X10 mouse bytes, alternate-screen view reset, DSR/DA/size replies and
  the home-directory default.
- `stty size` in a real child → `34 133`; vim's alternate screen paints its
  banner and `~` rows after the reply queue was added.
- Live keyboard: the installed app was frontmost and System Events typed
  `touch /tmp/nova-typed-ok` plus Return; the file appeared. This exercises the
  real keyDown → input context → `event_text` → pty path that scripted tests
  bypass.
- `NOVA_GUI_TRACE` steady-state frame cost: draw 8–9 ms, present 2–3 ms. The
  first frame is 33 ms draw + 29 ms present (font/cache warmup). Nine queued
  keys produced nine pty writes in one millisecond and one frame ~14 ms later.
- Live prompt capture with `NOVA_PTY_TRACE` ends in
  `U+E0B0 ESC[0m OSC 0;nova-term BEL space ESC[K`; the parsed row ends at
  U+E0B0 with the cursor in the following cell and no stray `K`.
- `sh examples/nova-tool/tests/codegen.sh` → passed 264, failed 0, including
  the field index-write fixture (exit 9), the `char_code` round-trip in
  `codegen-builtins.nova` (exit 5) and the entry-block slot guard.
- `sh examples/nova-tool/tests/sema-ast.sh` → passed 39, failed 0.
- `sh examples/nova-tool/tests/diff-errors.sh` → 27 fixtures matched, 0
  mismatched.
- `(cd examples/nova-term && ../../examples/nova-tool/target/nova/nova-tool check)`
  → `Checked …/src/main.nova: no errors`.
- `sh examples/nova-term/install-macos.sh` → installed
  `/Applications/Nova Terminal.app`, version 0.1.0, ad-hoc signed, icon
  `NovaTerminal.icns`.
- Captured frames: `/tmp/nova-term-live.png` (startup) and
  `/tmp/nova-term-live2.png` (after `wait 1800`).
- 2026-11-27: `nova-term.ll` has 0 `alloca` in loop bodies; `NOVA_GUI_TRACE`
  idle run stays at `stack: used=22KB`; `term-ui.sh` 47/0 and `codegen.sh`
  264/0 after the codegen repair; installed bundle rebuilt and re-signed.
- 2026-11-27: Nova Browser rebuilt against the repaired tool —
  `nova-browser.ll` has 0 late allocas of 1818, `/Applications/Nova Browser.app`
  reinstalled at 0.9.11, and 15 idle `NOVA_GUI_TRACE` samples over 60 s all read
  `stack: used=23KB`.

## Known failures and limits

- The checked-in `bootstrap/nova` cannot build the app: its codegen lacks
  imported-type field support. Build with the current tool as the installer
  does. `nova check` is clean with the current tool.
- Mouse reporting is left-button only; right/middle buttons and a physical
  host-click automation fixture are not covered. No splits, multi-window, IME
  automation, settings persistence, shell-integration installer or regex
  search yet.
- Reflow covers the visible screen only. Rows spilled into the backlog by a
  shrink stay there when the window grows again and are not re-wrapped, and
  spilled rows lose colour attributes (the backlog is plain text). Prompt
  marks that pointed at a reflowed visible row are dropped, not remapped. A
  live window resize has not been captured frame-by-frame.
- Suggestions and prompt marks are a prompt-shape heuristic (`$`, `%`, `>`,
  `❯`, `#`); without shell integration a prompt in another shape offers no
  suggestion, and command history comes from this session, not the shell's
  history file.
- DCS/SOS/PM/APC payloads are consumed, not interpreted: sixel and similar
  DCS content is ignored. An unterminated OSC/DCS string loses its payload
  (title included) once it exceeds the 64 KB pending cap; only the introducer
  survives so the parser stays in the string state.
- Shift+Enter is verified byte-for-byte through the parser and the encoder, but
  no live FreeBuff/opencode session was driven to confirm its own keybinding;
  the LF fallback is the compatibility claim that was checked.
- Scripted tests cover the parser, one real shell, and now less, vim, top and
  the SSH failure path. tmux is not installed here; no live SSH session, vim
  edit/save, job control, Ctrl-C/Ctrl-Z or password prompt has been exercised.
- The installed bundle is ad-hoc signed, not Developer ID signed/notarized.
- Rendering is CoreGraphics/CoreText into a CPU bitmap; there is no Metal or
  GPU path. Steady-state frames are 8–9 ms draw + 2–3 ms present, and input
  is coalesced, but a GPU glyph atlas is future work.
- No sustained-output, memory-endurance or long-session latency numbers have
  been recorded; do not claim them.

## Next exact action

1. Extend reflow through the backlog (re-wrap on grow, keep attributes) and
   remap prompt marks across a reflow.
2. Extend TERM-07.001 with tmux where it is installed and an SSH login to a
   reachable host; try a real window resize in the installed app.
3. Add regex/case options to the find bar, and re-scan when new output
   arrives; keep growing the chunk and reflow corpora.

## Dependencies

- Compiler: current `examples/nova-tool/target/nova/nova-tool`.
- Host: `runtime/gui.m` PTY pool (8 slots), `libraries/nova-gui`.
- Unrelated working-tree changes in Browser, engine, Writer and scene-gui are
  preserved and were not edited.
