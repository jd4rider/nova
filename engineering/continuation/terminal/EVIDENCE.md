# Nova Terminal evidence

All entries are from this working tree on 2026-11-26, macOS ARM64.

## Baseline audit

| Command | Result |
|---|---|
| `(cd examples/nova-term && ../../bootstrap/nova build)` | FAIL: `error: unsupported type vt.Term on field term` — the seed codegen cannot key imported struct fields |
| `(cd examples/nova-term && ../../examples/nova-tool/target/nova/nova-tool build)` | FAIL: `error: in tm_finish_osc: unsupported method graphemes` |
| `"vt.Term".split(".")` probe built with the seed | PASS: `len=2 part=vt part=Term` (split is not the cause) |
| `var xs = s.xs; xs[0] = 9` probe | PASS, prints `local=1` — the mutable binding cloned the list and the write was discarded |
| `s.xs[0] = 5` probe | FAIL before repair: `index assignment requires a mutable list variable` |
| `xs.push(4)` on a parameter | FAIL: `push requires a mutable list variable` |
| Scripted ANSI probe before repair | `TEXT[u{1b}[31mredu{1b}[0m…]` — `\u{1b}` was not a real ESC |

## Repairs

- `cg_index_assign` routes a non-local list receiver through
  `cg_aggregate_index_assign`, which stores the handle and writes with
  `nova_list_at`. Aggregate `push` is deliberately rejected (a grown header
  cannot be stored back through a read-only parameter).
- `term.nova` writes directly through `t.regs`, `t.params`, `t.cells`,
  `t.sb` and the fixed `t.marks` ring.
- `tm_escape` and `tm_control_text` use `char_string(...)`.
- Sema compares the trailing name of a qualified imported type, so
  `vt.Term`/`Term`, `gui.Theme`/`Theme` and `vt.Palette`/`Palette` agree, and
  an index write through an aggregate field no longer reports E0301 for the
  immutable receiver.

## Verified commands

| Command | Result |
|---|---|
| `(cd examples/nova-tool && ../../bootstrap/nova build)` | PASS: built `examples/nova-tool/target/nova/nova-tool` |
| `(cd examples/nova-term && ../../examples/nova-tool/target/nova/nova-tool build)` | PASS: built `target/nova/nova-term` |
| `sh examples/nova-term/tests/term-ui.sh` | PASS: `passed 47, failed 0` (mouse, replies, alt-view, default-home and earlier parser cases) |
| `sh examples/nova-tool/tests/codegen.sh` | PASS: `passed 264, failed 0` (adds `char_code` and the entry-block slot guard) |
| `sh examples/nova-tool/tests/sema-ast.sh` | PASS: `passed 39, failed 0` |
| `sh examples/nova-tool/tests/diff-errors.sh` | PASS: 27 fixtures matched, 0 mismatched |
| `(cd examples/nova-term && ../../examples/nova-tool/target/nova/nova-tool check)` | PASS: `Checked …/src/main.nova: no errors` |
| Direct build of `codegen-list-field-write.nova` | PASS: exit 9 (`buffer.cells[1]` written through the field) |
| `codegen-builtins.nova` | PASS: exit 5 with `char_code("A")` and `char_code(char_string(57520))` |
| `sh examples/nova-term/install-macos.sh` | PASS: installed `/Applications/Nova Terminal.app`, version 0.1.0, `NovaTerminal.icns`, ad-hoc signed; headless Chrome uses a private profile |
| `NOVA_TERM_SHOT=/tmp/nova-term-live.png <installed binary>` | PASS: PNG written (88,105 bytes) |
| `NOVA_TERM_SCRIPT` with `wait 1800; shot /tmp/nova-term-live2.png` | PASS: PNG written (100,335 bytes) |
| `open -a "Nova Terminal"` + `pgrep -fl` | PASS: installed app process running |
| System Events keystrokes into installed app | PASS: `touch /tmp/nova-typed-ok` + Return created the file |

## Prompt glyph and OSC repair

Raw capture (`NOVA_PTY_TRACE`) of the zsh prompt ended with:

```
… U+E0B0  ESC[0m  ESC]0;nova-term BEL  space  ESC[K  ESC[?2004h
```

There is no ASCII `K` in the pty stream. The parser produced one: `tm_code_of`
returned 0 for BEL and for every non-ASCII scalar, so the OSC never closed; the
following `ESC` entered the OSC-escape state, which swallowed `[` and then
painted `K` in the ground state. The same decoder dropped the U+E0B0 chevron.
The parsed row now ends at column 62 with `238,130,176` (U+E0B0), the cursor is
in column 64, and `cells 0` contains no `75`. A split U+E0B0 fed as `\356` then
`\202\260` lands as one cell, and a BEL-terminated title is captured without
being painted. `tm_feed` also holds incomplete CSI/OSC prefixes, so a read
split inside `ESC[K` cannot leak the final byte.

Child environment after the host change: `TERM=xterm-256color`,
`TERM_PROGRAM=NovaTerminal`, `TERM_PROGRAM_VERSION=0.1.0`,
`COLORTERM=truecolor`; inherited `WARP_*`, `NOVA_TERM_*`, iTerm/VS Code/kitty
variables are removed before `exec`.

## Input latency and frame cost

A timestamped `NOVA_GUI_TRACE` run (2026-11-26, installed binary) recorded nine
queued keys, nine `pty write` calls and the first `present` inside one
millisecond band; the next frame landed ~14 ms after the keys. Enter produced
a pty write immediately and the shell echo ~14 ms later. After the command, a
335-byte burst arrived ~195 ms later: that is oh-my-posh rebuilding the prompt,
not terminal input latency.

Steady-state frame cost: `draw` 8–9 ms, `present` 2–3 ms. The first frame is
33 ms draw + 29 ms present (font/line-cache warmup). The renderer is
CoreGraphics/CoreText into a CPU bitmap; no GPU/Metal path exists yet.

## Keyboard path

`NovaGuiView keyDown:` sends non-command keys through `interpretKeyEvents`;
AppKit answers with `insertText:`, which queues `NOVA_GUI_TEXT` (kind 11). The
app loop originally handled only `NOVA_GUI_KEY`, so shortcuts worked and plain
letters vanished. The loop now consumes `event_text()` and writes the composed
UTF-8 to the active pty (or the palette/search field). Verified in the installed
app by typing `touch /tmp/nova-typed-ok` and Return with System Events: the
file was created.

## Pty size, replies and mouse

- The child saw `stty size` = `0 0` when only the master received `TIOCSWINSZ`.
  Setting the size on the opened slave too makes it report `34 133` on the
  1120x720 window; `LINES`/`COLUMNS` are dropped from the inherited child
  environment. This is the layout failure that made full-screen programs spill
  or leave the bottom blank.
- `CSI 6n`/`?6n`, `CSI 5n`, primary/secondary DA and `CSI 18t` are queued and
  written back to the pty. `vim -u NONE` now paints `VIM - Vi IMproved` and its
  `~` rows instead of leaving a blank alternate screen.
- Mouse modes 1000/1002/1003 and SGR 1006/X10 encoding have twelve assertions:
  left press/release, drag, wheel, shift/control modifiers, mode shutdown, and
  no bare-motion reports in mode 1000. Entering/leaving the alternate screen
  resets the view and mouse modes.

## Scripted UI coverage (47 assertions)

- ANSI: `31m` red cell, `92m` bright green cell, `2;1H` cursor address,
  `38;5;196` indexed colour.
- Mouse: SGR press/release/drag/wheel, X10 bytes, modifiers and mode shutdown.
- Replies: cursor-position DSR, status DSR, primary/secondary DA and `CSI 18t`.
- Alternate screen: view reset on entry and mouse-mode reset on leave.
- Default home: without `NOVA_TERM_ROOT`, the first tab starts in `$HOME`;
  the installed app's `pwd` returned `/Users/jonathanforrider`.
- Shell: real zsh prints the working directory after `pwd`.
- Tabs: 1 → 2 → 1 after new/close.
- Title: OSC `0;my-shell` captured from a real ESC/ST sequence.
- Alternate screen: `1049h`/`1049l` restores the primary row and text.
- Font discovery contains a Nerd Font family.
- Struct literals, list push and tab cwd/title behavior.
- Mouse: pressing empty tab strip and the right side does not create a tab;
  the `+` control does; double-click selects a word and click-drag selects a
  range (asserted through the copy text).
- Chunks/Unicode: U+E0B0 split across two feeds becomes one cell; a
  BEL-terminated OSC is captured and not painted; a split `ESC[2K` erases the
  line instead of printing `2K`.
- Text events: the composed-text handler sends a whole command to a real pty
  and the shell prints it.

UI slice (2026-11-26):

- `install-macos.sh` reinstalled `/Applications/Nova Terminal.app`; the bundle
  was quit and relaunched after the relaunch race.
- Captured frame `/tmp/nova-term-live4.png` shows the first tab starting after
  the 92 px traffic-light inset, a separate `+`, and a correctly aligned zsh
  prompt; the PNG is the Nova framebuffer, so AppKit's window buttons are not
  in it.
- The app no longer repaints on every idle event-loop tick; `needs_draw` is
  set by pty bytes, input, resize and selection.

## Stack-exhaustion crash (2026-11-27)

Report `nova-term-2026-11-27-005927.ips`: `EXC_BAD_ACCESS` / `SIGSEGV`,
`KERN_PROTECTION_FAILURE` at `0x16b037fe0`, 32 bytes below the bottom of the
main thread's 8 MB stack, while CoreText drew glyphs for `nova_gui_text_fmt`.
The fault was the first write after the stack pointer had already walked out of
its region, not a bad text argument.

Cause: `libraries/nova-codegen/src/llvm.nova` emitted `alloca` at the current
insertion point. `var handled = 0` / `var running = true` in the app's main
loop, and parser locals in `tm_feed`'s byte switch, therefore allocated a fresh
slot on every iteration. Nothing reclaimed them, so an idle terminal lost stack
continuously and died during a later draw.

| Measurement (`NOVA_GUI_TRACE`, idle) | Before | After |
|---|---|---|
| stack used over 16–20 s | 31 → 87 KB, +9.5 KB per 2.7 s | 22 KB, flat |
| projected life of 8176 KB | ~37 min (crash report: launch 00:15, death 00:59) | unbounded |
| `alloca` inside loop bodies in `nova-term.ll` | 74 in 17 functions | 0 |

Repair: all slots use `cg_entry_slot` (entry block); `cg_for_range`,
`cg_for_array`, `cg_for_slice`, `cg_for_list`, `cg_var`, `cg_try` and
`cg_match` no longer emit an `alloca` where they are reached. Total alloca
count is unchanged (683), only their placement moved.

### Regression guard

`examples/nova-tool/tests/codegen-loop-slots.nova` declares slots in every shape
that leaked: `var` in `while`, `var` in an `if` inside a loop, `var` and `match`
in `for`, and a list temporary in a loop. `codegen.sh` then fails if any
`alloca` appears after a function's first block label — the entry block is the
only unlabelled block — and a hand-written `.ll` containing a late `alloca`
proves the check fires instead of passing vacuously.

| Command | Result |
|---|---|
| `(cd examples/nova-tool && ../../bootstrap/nova build)` | PASS: built the current tool with the repair |
| `(cd examples/nova-term && ../../examples/nova-tool/target/nova/nova-tool build)` | PASS: built `target/nova/nova-term`; `nova-term.ll` has 0 loop-body allocas |
| idle run, `NOVA_GUI_TRACE` | PASS: `stack: used=22KB` unchanged across every sample (was +9.5 KB/2.7 s) |
| `sh examples/nova-term/tests/term-ui.sh` | PASS: `passed 47, failed 0` |
| `sh examples/nova-tool/tests/codegen.sh` | PASS: `passed 264, failed 0` (259 before the guard) |
| `sh examples/nova-term/install-macos.sh` | PASS: reinstalled `/Applications/Nova Terminal.app`, ad-hoc signed |
| installed binary, idle run with `NOVA_GUI_TRACE` | PASS: `stack: used=22KB`, flat |

### The same defect in Nova Browser

`~/Library/Logs/DiagnosticReports/nova-browser-2026-11-26-032901.ips`
("Thread stack size exceeded", fault 80 bytes below the stack) is the same bug;
see `../browser/BLOCKERS.md`. Rebuilt against the repaired tool:

| Command | Result |
|---|---|
| `(cd browser && ../examples/nova-tool/target/nova/nova-tool build)` | PASS: built `target/nova/nova-browser` |
| IR scan of `browser/target/nova/nova-browser.ll` | PASS: 0 `alloca` after a function's first block label, 1818 allocas total |
| `sh browser/scripts/install-macos.sh` | PASS: installed `/Applications/Nova Browser.app` 0.9.11, ad-hoc signed, `codesign --verify --strict` ok |
| installed binary, 60 s idle with `NOVA_GUI_TRACE` | PASS: 15 samples, all `stack: used=23KB` |
| `sh browser/tests/address.sh` | PASS: `failures=0` |

Not verified: a 40-minute-plus live session (the leak is measured as zero, not
waited out), and the full Browser suite rather than the address slice.

## Not verified

- Right/middle mouse buttons and a physical host-click automation fixture;
  protocol and app encoding are tested, but synthetic AppKit clicks were not
  delivered by accessibility automation.
- IME, splits, multi-window, reflow, search UI, settings persistence, shell
  integration, OSC 8 links and bounded DCS handling.
- less, top, tmux, SSH, job control, Ctrl-C/Ctrl-Z and password prompts.
  Vim's alternate screen is the only full-screen TUI checked through the
  scripted cell dump.
- Performance, idle CPU, sustained output and memory endurance.
- Developer ID signing and notarization.

## 2026-11-29 session — pty safety, key protocols, sidebar, suggestions

| Command | Result |
|---|---|
| `(cd examples/nova-term && ../../examples/nova-tool/target/nova/nova-tool check)` | PASS: no errors |
| `(cd examples/nova-term && ../../examples/nova-tool/target/nova/nova-tool build)` | PASS: built `target/nova/nova-term` |
| `sh examples/nova-term/tests/term-ui.sh` | PASS: `passed 69, failed 0` |
| `keys` case | PASS: `13/0 → 0d`, `13/2 → 0a` with no protocol; `CSI ? u → ESC[?1u`; with kitty pushed, Shift+Enter `1b5b31333b3275`, Ctrl+Enter `1b5b31333b3575`, Shift+Tab `1b5b393b3275`; after pop, LF again; modifyOtherKeys `>4;2m` → `ESC[27;2;13~`, query answered `ESC[>4;2m` |
| `suggest` case | PASS: history `echo zzcomplete` + typed `echo zzcomp` yields that suggestion; remainder `lete` |
| `slot-churn` case | PASS: close/reopen across session switches keeps two live sessions |
| `new-session-cwd` case | PASS: `cd /private/tmp` then New Session starts there (`proc_pidinfo` cwd) |
| `stream` case | PASS: `seq 1 50000` fully reaches the screen through 32 KB poll slices |
| `mouse` case | PASS: rail collapse/reopen clicks, New Session footer click, row switch, cell-based word/drag selection |
| `NOVA_TERM_SCRIPT` frame run | `FRAME draw=8 present=3` at 1120x720, 13pt, with the rail open |
| `NOVA_GUI_TRACE` idle | no late-`alloca` crash; the compiler invariant is unchanged and `term-ui.sh` covers the churn path |

Not verified: a live FreeBuff/opencode session driven with Shift+Enter (encoder
bytes are pinned, but the client's own binding was not exercised), a session
left idle for hours after the pty generation change, and RSS under a sustained
flood above the 4 MB pending cap.

## 2026-11-29 session — chunk invariance and bounded control strings

| Command | Result |
|---|---|
| `(cd examples/nova-term && ../../examples/nova-tool/target/nova/nova-tool check)` | PASS: no errors |
| `(cd examples/nova-term && ../../examples/nova-tool/target/nova/nova-tool build)` | PASS: built `target/nova/nova-term` |
| `sh examples/nova-term/tests/term-ui.sh` | PASS: `passed 112, failed 0` (69 before this session) |
| `chunks` case | PASS: 18 corpus entries, every single split point and every pair of split points for entries ≤ 28 bytes; 2,761 split parses compared cell-for-cell |
| split 2+1 of U+E0B0 (before repair) | FAIL: cell held `238,130,` (painted early); split 1+2 passed, which is why the old fixtures missed it |
| split 2+1 of U+E0B0 (after repair) | PASS: one cell holding `238,130,176`, cursor advanced once |
| `oversized-osc` case | PASS: 100 KB `ESC ]0;` title stored to the 4 KB cap, no cell painted, following text at 0,0 |
| `unterminated-osc` case | PASS: 200 KB payload in 20 KB reads, no cell painted, BEL terminator leaves parser in ground state |
| `dcs`/`apc`/`pm`/`sos` cases | PASS: payload consumed, following text lands at column 0 (`tm_cell_at(0,0).ch == "o"`) |
| `dcs-oversized` case | PASS: 100 KB DCS payload consumed without painting |
| `malformed` case | PASS: unknown private CSI split across two reads ends at its final byte; `ESC c` consumes the letter |

### The bug the split sweep found

`libraries/nova-term/src/term.nova`'s tail check was char-based. `chars()` uses
`nova_utf8_decode`, which for a sequence truncated after a lead byte plus one
continuation returns one U+FFFD char covering both bytes (`next = len`). The
check saw a multi-byte char, returned 0, and `tm_feed` painted the incomplete
bytes; the next read then painted the remaining byte separately. Splitting
`U+E0B0` as 1+2 happened to leave a one-byte char, so the existing fixture
passed. `tm_utf8_tail` now scans `data.bytes()` and
`tm_char_index_at_byte` converts the held byte count back to a char index.
`tm_slice_join` builds a `List<Int>` and calls `.utf8()`, so rebuilding the
pending register from a 64 KB buffer is linear instead of quadratic.

### Bounds

- Pending partial input: checked against 64 KB before the next chunk is added;
  an unterminated `ESC ]`/`ESC P`/`ESC X`/`ESC ^`/`ESC _` keeps only its
  two-byte introducer when trimmed, so following payload is discarded as a
  string instead of painted.
- Stored OSC payload: 4 KB (`tm_osc_cap`), independent of the pending cap.
- The 100 KB and 200 KB cases above exercise both caps; the `chunks` case runs
  in under a second (`real 0m0.964s` for the whole app script including parse
  of every split).

Not verified: DCS content is not interpreted (no sixel), and the OSC/DCS caps
were exercised through the parser directly, not with a hostile live pty.

## 2026-11-29 session — full-screen TUI probes (TERM-07.001)

Host: macOS 27.0.1 (build 26A434), arm64. The app's script harness typed each
command into a real zsh child on a real pty, waited, and dumped the parsed
screen. The new permanent case is `tui` in `examples/nova-term/tests/term-ui.sh`.

| Program | Observed |
|---|---|
| `less 668 (POSIX regular expressions)` | alternate screen shows `lessprobe` and `/tmp/… (END)`; `q` returns to the primary screen and the next `echo` runs |
| `VIM - Vi IMproved 9.1 (2024 Jan 02)` with `-u NONE` | alternate screen shows `lessprobe`, `~` rows and `"/tmp/…" 1 line, 10 bytes`; `:q!` + CR returns cleanly |
| macOS `/usr/bin/top` (`top -o cpu`, no version flag) | live interactive table with `Processes:` header; `q` returns cleanly |
| `OpenSSH_10.3p1, LibreSSL 3.3.6` | no server on port 22: `ssh: connect to host 127.0.0.1 port 22: Connection refused` paints on the normal screen and the prompt returns |
| `tmux` | not installed on this host; not probed |

| Command | Result |
|---|---|
| `sh examples/nova-term/tests/term-ui.sh` | PASS: `passed 120, failed 0` (112 before) |
| `tui` case | PASS: 8 assertions covering less open/quit, vim open/quit, top live/quit, ssh failure and prompt return |
| `less /tmp/nvt-less.txt` (probe) | `TEXT[ … lessprobe / (END) ]`, then primary `echo after-less` → `after-less` |
| `vim -u NONE /tmp/nvt-less.txt` (probe) | `TEXT[ lessprobe ~ … ]`, then `echo after-vim` → `after-vim` |
| `top -l 1 -n 5` (probe) | header `Processes: 563 total …`, process rows, prompt returns |
| `top -o cpu` (probe) | live rows, `q` returns, `echo after-top` → `after-top` |
| `ssh -o BatchMode=yes -o ConnectTimeout=3 127.0.0.1 true` | `Connection refused` on the normal screen, prompt returns |

No parser or renderer change was needed for these programs. The probe covers
painting, query/reply handling, pty size, alternate-screen enter/leave and a
plain text key reaching a full-screen child.

## 2026-11-29 session — resize reflow, find bar, vim edit (TERM-04.002, TERM-10.001)

| Command | Result |
|---|---|
| `(cd examples/nova-term && ../../examples/nova-tool/target/nova/nova-tool check)` | PASS: no errors |
| `(cd examples/nova-term && ../../examples/nova-tool/target/nova/nova-tool build)` | PASS: built `target/nova/nova-term` |
| `sh examples/nova-term/tests/term-ui.sh` | PASS: `passed 135, failed 0` (120 before) |
| `reflow` case | PASS: 9 lines — narrow→wide, wide→narrow, round trip, hard newlines, backlog overflow, colours, alternate exemption, same-size, summary |
| `find` case | PASS: 1 hit in the backlog, `view 0` before navigation, visible after `next`/Enter |
| `tui` case, vim | PASS: `i` + text + raw ESC + `:wq`, then `cat` shows `editedlessprobe` |

### Reflow behaviour

- 8 columns, `abcdefghij` → resize to 12: one row `abcdefghij`, cursor (10,0),
  backlog 0 (before the change this stayed two rows).
- 10 columns, `abcdefghijk` (the 11th character sets the wrap) → resize to 5:
  `abcde` / `fghij` / `k`, cursor (1,2).
- Narrow to 5 then widen to 10 restores `abcdefghij` / `k` and cursor (1,1).
- 20 characters on 10×2 → resize to 5×2: backlog 2 (`abcde`, `fghij`), screen
  `klmno` / `pqrst`, cursor (4,1).
- `ESC[31m` red text keeps `fg == 1` after the rewrap.
- Alternate screen: rows are kept bottom-aligned and are not rejoined.

### Bug the reflow cases caught

Blank rows below the cursor were counted as logical lines, so every resize
rebuilt 4 padding rows as content, inflated the row count and pushed the real
first line into the backlog. The debug dump for `one\ntwo` at 4×4 showed
`scount=1` with screen rows `   t` / `wo`. Logical-line gathering now stops at
`max(cursor row, last content row)`; the same case keeps both lines on screen.

### Find bar

`search needle-xyz` on 60 fed lines reports 1 hit; the hit is in the backlog,
so `assert_search_visible` fails before navigation and passes after `next`
(the view is scrolled with `tm_scroll_to_line`). Enter and Shift+Enter call the
same navigation; the overlay shows `n/m · ⏎ next · ⇧⏎ previous` and tints the
visible match rows.

Not verified: a live window resize frame-by-frame; backlog lines are not
re-wrapped when the window grows again and spilled text loses attributes.
