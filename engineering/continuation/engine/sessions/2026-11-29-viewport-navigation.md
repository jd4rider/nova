# 2026-11-29 — Right/middle-drag viewport navigation (ENG-04.010)

## Goal

The owner asked to click into the Scene viewport and move around the scene with
the mouse, "just like Godot and Unity". Orbit, shift-pan and wheel zoom were
painted and tested, but a real right-drag did nothing in the live app.

## What was wrong

`gui.m` already emitted a button number for a right press, but `code` is the
click count and `delta` is the button. The Studio read `event.code`, so a live
right press arrived as button `1` — a left click that selected whatever was
under the cursor. The acceptance test passed because it called
`handle_mouse_down_button` directly with `2`; the event decoding was never
exercised.

There was also no middle-button path at all: AppKit's `otherMouseDown:` was
never implemented, so a middle drag was dropped before Nova saw it.

## Decisions

- **Decode the button from the event, not a constant.** `handle()` now passes
  `event.delta` (the button slot) to `handle_mouse_down_button`; `code` stays
  the click count, so a double-click still reads as two.
- **Middle-drag pans, right-drag orbits.** That is the Godot/Unity split:
  right-drag turns the view, middle-drag slides it, the wheel zooms, and
  `Shift`+right-drag also pans for a trackpad. In the 2D workspace every drag
  pans because an orthographic view has nothing to orbit.
- **Test the live path.** `NOVA_SCENE_CAMERA=rmb:dx,dy` and `mmb:dx,dy` build a
  real `gui.Event` and go through `handle()` → `handle_drag` →
  `handle_mouse_up`, so the button decoding cannot regress silently again.

## Acceptance

`sh examples/scene-gui/tests/shell.sh` exit 0, including:

- `rmb:80,-20` reaches `camera=8.90, 2.99, 5.19`, identical to the direct
  right-drag orbit crop.
- `mmb:40,10` reaches `target=0.18, 0.45, -0.11`, byte-identical to the
  shift+right-drag pan crop.
- Game still ignores every editor camera input.

Studio 0.15.0, installed and signature-verified.

## Limits

- There is no cursor-centred zoom, no focus-on-hover, and no drag threshold:
  a one-pixel move already pans.
- The wheel is not remapped while a drag is in progress, and there is no
  numeric camera field in the inspector.
- The Metal lab's own view (`runtime/metal.m`) still has its separate
  orbit/pan slots and no middle-button pan; only the Studio window uses
  `gui.m`.
