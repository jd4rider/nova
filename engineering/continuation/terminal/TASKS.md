# Nova Terminal tasks

Stable IDs. A parent is not VERIFIED until its acceptance gate passes.

## TERM-00 — Audit and baseline

- TERM-00.001 — Inventory and gap matrix: **VERIFIED**. `AUDIT.md` records the
  host PTY, `libraries/nova-term`, app shell, compiler constraints and missing
  capabilities. Sources were read, not assumed.
- TERM-00.002 — Build, package and launch: **VERIFIED**.
  `examples/nova-tool/target/nova/nova-tool` builds the app;
  `install-macos.sh` renders `packaging/icon.html`, creates
  `NovaTerminal.icns`, ad-hoc signs and installs
  `/Applications/Nova Terminal.app`; the installed binary was launched and a
  frame was captured. Evidence in `EVIDENCE.md`.
- TERM-00.003 — Repair the screen-state write path: **VERIFIED**. The compiler
  rejected writes through struct fields and every `var cells = t.cells` copy
  was discarded, so ANSI output never reached the grid. `cg_index_assign`
  now writes through aggregate list handles; the core uses direct field
  writes. Evidence: `term-ui.sh` 25/0, `codegen.sh` 264/0.
- TERM-00.005 — Sema agrees with codegen on imported types and field writes:
  **VERIFIED**. `nova check` reports no errors on the terminal project;
  sema-ast 39/0 and diff-errors 27/27 unchanged.
- TERM-00.004 — Real control bytes in the test protocol: **VERIFIED**.
  `\u{...}` is not decoded by the Nova lexer; `tm_escape`/`tm_control_text`
  now use `char_string(...)`. ANSI and OSC title fixture failures cleared.

## TERM-01 — PTY lifecycle

- TERM-01.001 — Real interactive shell: **VERIFIED** for start, input, output
  and close. `wait 1200; type pwd; enter` prints the working directory in the
  scripted run, and System Events typed a real command into the installed app
  (`touch /tmp/nova-typed-ok`) which created the file.
- TERM-01.002 — Initial size, resize and exit status: **PARTIAL**. The child
  slave now also receives `TIOCSWINSZ`; `stty size` reports `34 133` on the
  1120x720 test window. Resize with `SIGWINCH`, reaping and status storage are
  present; automated resize and status assertions are TODO.
- TERM-01.003 — Job control, Ctrl-C/Ctrl-Z, foreground groups, password
  prompts: **TODO**. No scripted evidence yet.
- TERM-01.004 — Close vs terminate policy: **TODO**. Closing a tab sends
  `SIGHUP` then `SIGTERM`; no running-job confirmation.
- TERM-01.005 — Slot ownership and reader generations: **VERIFIED**. A slot is
  owned by its tab until it closes, the reader thread owns its master fd, and
  a generation counter stops a corpse from touching a reused slot. The
  `slot-churn` case closes and immediately reopens while switching sessions.

## TERM-02 — Streaming parser

- TERM-02.001 — Chunk-invariance fixtures: **VERIFIED**. `tests/parser_chunks.nova`
  parses an eighteen-entry corpus (SGR, cursor addressing, alternate screen,
  BEL/ST OSC, UTF-8 and emoji, DSR/DA/size queries, mouse modes, scroll
  regions, indexed/truecolour, kitty push/pop, bracketed paste, DCS/APC/PM/SOS)
  whole, then again with a split at every byte boundary and at every pair of
  boundaries for the short entries. It compares cells, colours, attributes,
  cursor, alternate screen, view, title, backlog, mouse modes, keyboard
  protocol state, Shift+Enter bytes and queued replies. The sweep found a real
  loss: a scalar truncated after two bytes was decoded as one replacement
  glyph by `chars()`, so the tail check did not hold it; the detector now works
  on raw bytes.
- TERM-02.002 — Malformed and oversized input recovery: **VERIFIED**. A 100 KB
  OSC title is stored only to the 4 KB cap and never painted; a 200 KB
  unterminated OSC is discarded in bounded reads and its terminator still
  returns the parser to ground state. DCS, APC, PM and SOS payloads are consumed
  without painting, and an unknown private CSI split across reads still ends at
  its final byte. Pending bytes and stored OSC payload are both capped.
- TERM-02.003 — DCS and device replies: **VERIFIED**. DSR `5n`/`6n`, primary
  and secondary DA and `CSI 18t` text-area size are answered through a reply
  queue, and DCS/SOS/PM/APC strings are consumed with a bounded payload instead
  of being painted. DCS content (sixel and similar) is ignored, not rendered.

## TERM-03 — Screen state

- TERM-03.001 — Alternate screen preserves primary history: **VERIFIED** for
  enter/leave with `1049h`/`1049l`; the primary row survives.
- TERM-03.002 — DEC private modes: **PARTIAL**. Cursor visibility, alternate
  screen, mouse modes and bracketed-paste enable are handled; origin mode,
  autowrap toggle, application cursor/keypad and focus reporting are not.
- TERM-03.003 — Cursor style and saved cursor: **PARTIAL**. Coordinates are
  saved; attributes and style are not.

## TERM-04 — Scrollback and Unicode

- TERM-04.001 — Bounded history: **VERIFIED** for line and mark rings
  (2000 lines, 512 marks); no unbounded push remains in the core.
- TERM-04.002 — Reflow and logical lines: **PARTIAL**. Main-screen rows
  auto-wrapped by the parser are joined into logical lines on resize, trailing
  padding is dropped and every line is wrapped again at the new width; the
  cursor stays visible and overflow spills into the backlog. Eight cases in
  `tests/reflow.nova` cover narrow→wide, wide→narrow, a round trip, hard
  newlines, backlog overflow, colour attributes, the alternate-screen
  exemption and a same-size no-op. Backlog lines are not re-wrapped when the
  window grows again, and their spilled text loses colour attributes.
- TERM-04.003 — Grapheme, wide-cell and emoji policy: **PARTIAL**. BMP
  scalars now decode, store and render (U+E0B0 verified), and split UTF-8
  bytes are buffered. Wide cells, combining marks and emoji width are TODO.

## TERM-05 — Input

- TERM-05.001 — Key encoding: **PARTIAL**. Arrows, Home/End, PageUp/Down,
  Delete, F-keys, Ctrl and Option are encoded. Kitty CSI u (query, push, set,
  pop) and xterm modifyOtherKeys are negotiated, modified keys use them, and
  Shift+Enter reports distinctly from Enter (LF when no protocol is enabled).
  Application cursor/keypad modes are still ignored; no live TUI keybinding
  was driven.
- TERM-05.002 — Mouse reporting: **PARTIAL**. Modes 1000/1002/1003 and SGR
  (`1006`) plus X10 fallback cover left press, release, drag and wheel; twelve
  fixtures pin the bytes and modifiers. Right/middle buttons and a physical
  host-click fixture remain TODO.
- TERM-05.004 — Local selection and copy: **VERIFIED** for click, double-click
  word, triple-click line, drag and ⌘C; scripted assertions cover word and
  drag selection. Mouse reporting to the child is still TERM-05.002.
- TERM-05.003 — IME and composed text: **PARTIAL**. Plain keys and IME commits
  arrive as `event_text` and are written to the pty; the candidate-window and
  marked-text path exists in the host but has not been exercised with a real
  IME.

## TERM-06 — Rendering

- TERM-06.001 — Correct grid frame: **PARTIAL**. Verified by scripted cell and
  colour assertions plus captured frames. Runs draw at fixed cell positions;
  bold/italic/underline/dim and a solid inverse cursor are rendered. Input is
  drained before the frame and coalesced. No GPU path and no visual golden
  comparison yet.
- TERM-06.003 — Idle redraw: **VERIFIED** for the app loop. The frame is drawn
  only when bytes, input, resize or selection change it; the idle loop pumps
  and sleeps instead of repainting. No CPU measurement recorded yet.
- TERM-06.002 — Performance baseline: **PARTIAL**. Recorded steady-state
  draw 8–9 ms, present 2–3 ms, and ~14 ms from a nine-key burst to the first
  frame. Idle CPU, sustained output, memory endurance and long sessions remain
  unmeasured.

## TERM-07 — TUI compatibility

- TERM-07.001 — vim, less, top, tmux, SSH: **PARTIAL**. `term-ui.sh`'s `tui`
  case drives each through a real zsh pty on macOS 27.0.1 (26A434, arm64):
  `less 668` paints the file and `(END)` on the alternate screen and exits on
  `q`; VIM 9.1 paints the file and status line, enters insert mode, accepts a
  raw Escape byte, saves with `:wq`, and the edited text is read back from
  disk; macOS `/usr/bin/top` runs interactively and exits on `q`;
  OpenSSH_10.3p1's connection-refused failure paints and returns to the
  prompt. `tmux` is not installed and there is no SSH server, so the gate
  stays PARTIAL.

## TERM-08 — Tabs and splits

- TERM-08.001 — Independent sessions: **VERIFIED** for create, close, count and
  switching (scripted 1 → 2 → 1). Sessions live in a collapsible left rail with
  title, directory, running state and close control; `Cmd+B`, the chevron and
  the collapsed chip toggle it, and the mouse case clicks each control. The
  rail reserves AppKit's traffic-light corner; empty rail space drags the
  window. A new session starts in the active session's live directory
  (`nova_pty_cwd`, canonical path) and session cwds refresh for display.
- TERM-08.002 — Split panes: **TODO**.
- TERM-08.003 — Multiple windows: **BLOCKED** by the single-window GUI host.

## TERM-09 — Profiles and settings

- TERM-09.001 — Atomic persisted settings and profiles: **TODO**.

## TERM-10 — Search and navigation

- TERM-10.001 — Literal scrollback search: **PARTIAL**. `tm_find` drives a
  find bar that reports match count, tints visible matches (the current one
  stronger) and scrolls the current match into view; Enter/Shift+Enter and
  the arrows walk the hits, Escape closes. The `find` case pins a match in
  the backlog becoming visible after `next`. Regex, case options and a
  re-scan when new output arrives are TODO.
- TERM-10.003 — Inline history suggestion: **PARTIAL**. A matching command from
  the rows above the cursor or the scrollback ring is painted faint after the
  cursor and accepted with the right arrow; the `suggest` case pins the match
  and the exact remainder. Prompt detection is a shape heuristic and there is
  no shell-integration history yet.
- TERM-10.002 — OSC 8 links: **TODO**.

## TERM-11 — Shell integration

- TERM-11.001 — Opt-in reversible integration: **TODO**.

## TERM-12 — Security

- TERM-12.001 — Bounds: **PARTIAL**. Scrollback, marks, draw runs and parser
  parameter slots are bounded, as are the pending partial-sequence register
  (64 KB) and the stored OSC payload (4 KB).
- TERM-12.002 — Clipboard/OSC/hyperlink policy and fuzzing: **TODO**.

## TERM-13..18 — Later gates

Advanced protocols, accessibility, widget extraction, performance endurance,
signed release and cross-platform adapters are `TODO`/`DEFERRED` in
`ROADMAP.md`.
