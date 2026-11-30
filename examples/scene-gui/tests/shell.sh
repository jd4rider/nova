#!/bin/sh
# ENG-03.001 / ENG-03.002 / ENG-04.002 / ENG-04.003 / ENG-04.004 /
# ENG-04.005 / ENG-04.007 / ENG-04.008 / ENG-05.001 / ENG-05.002 / ENG-05.003 /
# ENG-11.003 acceptance:
# capture the Unity-first shell from real World state, with the Metal viewport
# composited into the same bitmap. Asserts the shell regions, selected hierarchy
# row, traffic-light clearance, distinct Scene/Game tabs, a real lit Metal
# frame, editable inspector history, working toolbar/menu commands, viewport
# drag transforms, gizmo handles, local/world space, multi-select with grouped
# undo, camera focus/presets/keyboard fly, the 2D workspace, persisted panel
# layout, scene save/open, the camera component, the tilemap scene with 2D
# collision, PNG sprite-sheet import into atlas cells, plus a clean live loop.
# Leaves target/engine-*.png for review.
set -eu

HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../../.." && pwd)
if [ -n "${NOVA_BIN:-}" ]; then
    NOVA="$NOVA_BIN"
elif [ -x "$ROOT/examples/nova-tool/target/nova/nova-tool" ]; then
    NOVA="$ROOT/examples/nova-tool/target/nova/nova-tool"
else
    NOVA="$ROOT/bootstrap/nova"
fi

cd "$HERE/.."
"$NOVA" build >/tmp/scene-gui-build.log 2>&1
mkdir -p target
SHOT=target/engine-shell.png
BASE="$SHOT"
GAME=target/engine-game.png
GAME_CAM=target/engine-game-camera.png
EDIT=target/engine-edit.png
UNDO=target/engine-undo.png
REDO=target/engine-redo.png
PLAY=target/editor-play.png
STEP=target/editor-step.png
MOVE=target/editor-move.png
MOVE_UNDO=target/editor-move-undo.png
ROTATE=target/editor-rotate.png
SCALE=target/editor-scale.png
ADD=target/editor-add.png
DUPLICATE=target/editor-duplicate.png
DELETE=target/editor-delete.png
SNAP=target/editor-snap.png
GRID_OFF=target/editor-grid-off.png
MENU_CUBE=target/editor-menu-cube.png
MENU_WINDOW=target/editor-menu-window.png
CAM_ORBIT=target/editor-camera-orbit.png
CAM_PAN=target/editor-camera-pan.png
CAM_ZOOM=target/editor-camera-zoom.png
CAM_MMB=target/editor-camera-mmb.png
CAM_RMB=target/editor-camera-rmb.png
CAM_GAME=target/editor-camera-game.png
CAM_FOCUS=target/editor-camera-focus.png
CAM_FRONT=target/editor-camera-front.png
CAM_TOP=target/editor-camera-top.png
CAM_RIGHT=target/editor-camera-right.png
CAM_PERSPECTIVE=target/editor-camera-perspective.png
CAM_KEY=target/editor-camera-key.png
CAM_2D_KEY=target/editor-2d-key.png
CAM_2D_FOCUS=target/editor-2d-focus.png
CAM_GAME_KEY=target/editor-camera-game-key.png
GIZMO_X=target/editor-gizmo-x.png
GIZMO_Y=target/editor-gizmo-y.png
GIZMO_LOCAL=target/editor-gizmo-local.png
GROUP=target/editor-group.png
GROUP_UNDO=target/editor-group-undo.png
TWO_D=target/editor-2d.png
TWO_D_MOVE=target/editor-2d-move.png
VIEW_2D=target/editor-3d-in-2d.png
TILEMAP=target/editor-tilemap.png
TILEMAP_TICK=target/editor-tilemap-tick.png
TILEMAP_BUILTIN=target/editor-tilemap-builtin.png
TILEMAP_SAVE=target/editor-tilemap-save.png
TILEMAP_OPEN=target/editor-tilemap-open.png
TILEMAP_SCENE=target/tilemap-scene.nova
LAYOUT_CHANGE=target/engine-layout-change.png
LAYOUT_RESTORED=target/engine-layout-restored.png
TRACE=target/shell-traffic.log
LAYOUT=target/layout.txt
LAYOUT_PERSIST=target/layout-persist.txt
CAM_LAYOUT=target/camera-layout.txt
# The Window-menu check hides the inspector in $LAYOUT, so the gizmo blocks
# that type into the inspector start from a fresh full-panel layout.
GIZMO_LAYOUT=target/gizmo-layout.txt
rm -f "$TRACE" "$LAYOUT" "$LAYOUT_PERSIST" "$CAM_LAYOUT" "$GIZMO_LAYOUT"
OUT=$(NOVA_SCENE_LAYOUT="$LAYOUT" NOVA_GUI_TRACE="$TRACE" NOVA_SCENE_SHOT="$SHOT" ./target/nova/scene-gui)
echo "$OUT"
echo "$OUT" | grep -q "shell=captured saved=true entities=7 selected=3:1 tab=scene viewport=metal"
echo "$OUT" | grep -q "version=0.26.0"
echo "$OUT" | grep -q "docs=1 active=0"
echo "$OUT" | grep -q "cameras=1 colliders=0 sprites=0 atlas=sprites.png"
echo "$OUT" | grep -q "scene=Demo Scene scene_id= dirty=1"
echo "$OUT" | grep -q "layout=252,304,196 h=1 i=1 d=1"
grep -q "traffic center_y=14 placed=14" "$TRACE" || { echo "shell: traffic lights not placed at y=14" >&2; exit 1; }
echo "shell: traffic lights placed at y=14"

GAME_OUT=$(NOVA_SCENE_LAYOUT="$LAYOUT" NOVA_SCENE_CLICK=game NOVA_SCENE_SHOT="$GAME" ./target/nova/scene-gui)
echo "$GAME_OUT"
echo "$GAME_OUT" | grep -q "shell=captured saved=true entities=7 selected=3:1 tab=game viewport=metal"

# gui.save_png owns parent-directory creation; do not mkdir this path here.
NESTED=target/nested/capture/shell.png
rm -rf target/nested
NESTED_OUT=$(NOVA_SCENE_LAYOUT="$LAYOUT" NOVA_SCENE_SHOT="$NESTED" ./target/nova/scene-gui)
echo "$NESTED_OUT"
echo "$NESTED_OUT" | grep -q "shell=captured saved=true"
echo "$NESTED_OUT" | grep -q "viewport=metal"
[ -f "$NESTED" ] || { echo "shell: save_png did not create $NESTED" >&2; exit 1; }
echo "shell: save_png created nested capture without mkdir"
rm -rf target/nested

# The window is 1440x900 points; the PNG is that times the display backing
# scale. A Retina panel captures at 2x and a 1x panel at 1x, so the physical
# probes and crops below are derived instead of assuming 2880x1800.
BACKING=$(echo "$OUT" | sed -n 's/.* backing=\([0-9][0-9]*\).*/\1/p')
[ -n "$BACKING" ] || BACKING=1
WIDTH=$(sips -g pixelWidth "$SHOT" | awk '/pixelWidth/ {print $2}')
HEIGHT=$(sips -g pixelHeight "$SHOT" | awk '/pixelHeight/ {print $2}')
WANT_W=$((1440 * BACKING))
WANT_H=$((900 * BACKING))
[ "$WIDTH" = "$WANT_W" ] || { echo "shell: expected width $WANT_W, got $WIDTH" >&2; exit 1; }
[ "$HEIGHT" = "$WANT_H" ] || { echo "shell: expected height $WANT_H, got $HEIGHT" >&2; exit 1; }
echo "shell: capture ${WIDTH}x${HEIGHT} at ${BACKING}x"

# The probes below are authored in 2x design pixels. Convert them to physical
# pixels at the display's real backing scale, so the same numbers hold on a
# Retina capture (2x) and on a 1x panel.
pixel() {
    pixel_in "$SHOT" "$1" "$2"
}

# A probe against a capture other than the base shell, e.g. a showcase scene.
pixel_in() {
    file=$1
    x=$(($2 * BACKING / 2))
    y=$(($3 * BACKING / 2))
    one="target/shell-pixel-$$.png"
    sips -c 1 1 --cropOffset "$y" "$x" "$file" --out "$one" >/dev/null
    sips -s format bmp "$one" --out "$one.bmp" >/dev/null
    offset=$(od -An -tu4 -j10 -N4 "$one.bmp" | tr -d ' ')
    od -An -tu1 -j"$offset" -N3 "$one.bmp" | awk '{print $3, $2, $1}'
    rm -f "$one" "$one.bmp"
}

# expect_pixel X Y R G B LABEL; ±12 per channel, like the Metal probes. The
# colour may land within two logical pixels of the probe: hairlines and text
# antialias differently at 1x and 2x, but a region that lost its colour still
# fails because nothing nearby matches either.
expect_pixel() {
    expect_pixel_in "$SHOT" "$1" "$2" "$3" "$4" "$5" "$6"
}

expect_pixel_in() {
    file=$1
    x=$2
    y=$3
    want_r=$4
    want_g=$5
    want_b=$6
    label=$7
    last="none"
    for dy in 0 -1 1 -2 2; do
        for dx in 0 -1 1 -2 2; do
            got=$(pixel_in "$file" $((x + dx)) $((y + dy)))
            if echo "$got" | awk -v r="$want_r" -v g="$want_g" -v b="$want_b" '
                {
                    dr = $1 - r; if (dr < 0) dr = -dr;
                    dg = $2 - g; if (dg < 0) dg = -dg;
                    db = $3 - b; if (db < 0) db = -db;
                    exit (dr <= 12 && dg <= 12 && db <= 12) ? 0 : 1;
                }'; then
                return 0
            fi
            last="$got"
        done
    done
    echo "shell: $label expected $want_r,$want_g,$want_b got $last" >&2
    return 1
}

# A 1 px overlay line lands on a pixel centre at 2x but blends between two
# pixels at 1x, so it is dimmer there. Assert that the line is brighter than
# the empty viewport sky instead of pinning an absolute shade.
expect_brighter() {
    a=$(pixel "$1" "$2")
    b=$(pixel "$3" "$4")
    label=$5
    if echo "$a $b" | awk '{ if ($1 + $2 + $3 > $4 + $5 + $6 + 8) exit 0; exit 1 }'; then
        return 0
    fi
    echo "shell: $label is not brighter than the viewport background ($a vs $b)" >&2
    return 1
}

# Physical coordinates at 2x. Menu chrome, hierarchy surface, selected Player
# row, Metal clear colour, grid overlay, textured ground, inspector and drawer.
expect_pixel 1000 20 51 51 51 "menu-bar"
expect_pixel 100 1100 37 37 38 "hierarchy-panel"
expect_pixel 300 420 4 57 94 "selected-row"
expect_pixel 700 350 13 15 20 "metal-scene-background"
expect_brighter 590 290 700 350 "scene-grid-line"
# The 3D pass now draws materials instead of the debug checker: stone under
# the scene, blue plastic on the Player cube.
expect_pixel 1000 900 102 102 96 "metal-stone-ground"
expect_pixel 1300 1000 100 100 93 "metal-stone-ground-far"
# The Player is a blocky person now: pale head over a blue torso.
expect_pixel 1280 680 114 117 119 "metal-player-head"
expect_pixel 1300 700 30 87 144 "metal-player-torso"
expect_pixel 2600 1100 37 37 38 "inspector-panel"
expect_pixel 1000 1700 51 51 51 "drawer"

# Active tab is theme.bg with an accent underline; the other is panel. Probe
# blank padding at the left of Scene and right of Game so text cannot skew it.
expect_pixel 532 150 30 30 30 "scene-tab-active"
expect_pixel 820 150 37 37 38 "game-tab-inactive"
SHOT="$GAME"
expect_pixel 532 150 37 37 38 "scene-tab-inactive-game"
expect_pixel 820 150 30 30 30 "game-tab-active"

# Inspector editing goes through the same row hit test and text handler as a
# real click and keystrokes. Each run starts from the demo world, applies one
# Position edit, then optionally undoes and redoes it.
EDIT_OUT=$(NOVA_SCENE_LAYOUT="$LAYOUT" NOVA_SCENE_EDIT=position NOVA_SCENE_TEXT="2.5, 1.4, 1" NOVA_SCENE_SHOT="$EDIT" ./target/nova/scene-gui)
echo "$EDIT_OUT"
echo "$EDIT_OUT" | grep -q "history=1/1 position=2.50, 1.40, 1.00"
UNDO_OUT=$(NOVA_SCENE_LAYOUT="$LAYOUT" NOVA_SCENE_EDIT=position NOVA_SCENE_TEXT="2.5, 1.4, 1" NOVA_SCENE_UNDO=1 NOVA_SCENE_SHOT="$UNDO" ./target/nova/scene-gui)
echo "$UNDO_OUT"
echo "$UNDO_OUT" | grep -q "history=0/1 position=0.00, 1.40, 1.00"
REDO_OUT=$(NOVA_SCENE_LAYOUT="$LAYOUT" NOVA_SCENE_EDIT=position NOVA_SCENE_TEXT="2.5, 1.4, 1" NOVA_SCENE_UNDO=1 NOVA_SCENE_REDO=1 NOVA_SCENE_SHOT="$REDO" ./target/nova/scene-gui)
echo "$REDO_OUT"
echo "$REDO_OUT" | grep -q "history=1/1 position=2.50, 1.40, 1.00"

# Game is a real camera view, not Scene with a new label: moving the selected
# Game Camera through the inspector must change only the Game viewport. The
# camera entity itself is hidden from the Game render.
GAME_CAM_OUT=$(NOVA_SCENE_LAYOUT="$LAYOUT" NOVA_SCENE_CLICK=game NOVA_SCENE_SELECT=camera NOVA_SCENE_EDIT=position NOVA_SCENE_TEXT="0, 2.2, 4" NOVA_SCENE_SHOT="$GAME_CAM" ./target/nova/scene-gui)
echo "$GAME_CAM_OUT"
echo "$GAME_CAM_OUT" | grep -q "entities=7 selected=6:1 tab=game viewport=metal"
echo "$GAME_CAM_OUT" | grep -q "history=1/1 position=0.00, 2.20, 4.00"

# Compare only the viewport crop so the inspector's Undo/Redo buttons or the
# Game Camera selection cannot mask whether the World actually changed. Scene
# and Game must differ, moving the camera must differ, undo must restore the
# base viewport, and redo must restore the edit exactly.
crop_view() {
    sips -c $((578 * BACKING)) $((884 * BACKING)) \
        --cropOffset $((126 * BACKING)) $((252 * BACKING)) "$1" --out "$2.png" >/dev/null
    sips -s format bmp "$2.png" --out "$2.bmp" >/dev/null
}
crop_view "$BASE" target/base-view
crop_view "$GAME" target/game-view
crop_view "$GAME_CAM" target/game-cam-view
crop_view "$EDIT" target/edit-view
crop_view "$UNDO" target/undo-view
crop_view "$REDO" target/redo-view
if cmp -s target/base-view.bmp target/game-view.bmp; then echo "shell: Game did not use the camera view" >&2; exit 1; fi
if cmp -s target/game-view.bmp target/game-cam-view.bmp; then echo "shell: moving the Game Camera did not change the view" >&2; exit 1; fi
cmp -s target/base-view.bmp target/undo-view.bmp || { echo "shell: undo did not restore the base viewport" >&2; exit 1; }
if cmp -s target/base-view.bmp target/edit-view.bmp; then echo "shell: edit did not change the viewport" >&2; exit 1; fi
cmp -s target/edit-view.bmp target/redo-view.bmp || { echo "shell: redo did not restore the edited viewport" >&2; exit 1; }
echo "shell: Game camera and edit/undo/redo viewport checks passed"

# The toolbar and menu are clicked through handle_mouse_down. A painted button
# that lost its hit test, or a command that only changes a label, fails here.
PLAY_OUT=$(NOVA_SCENE_LAYOUT="$LAYOUT" NOVA_SCENE_ACTION=play NOVA_SCENE_SHOT="$PLAY" ./target/nova/scene-gui)
echo "$PLAY_OUT"
echo "$PLAY_OUT" | grep -q "playing=1"
STEP_OUT=$(NOVA_SCENE_LAYOUT="$LAYOUT" NOVA_SCENE_ACTION=step NOVA_SCENE_SHOT="$STEP" ./target/nova/scene-gui)
echo "$STEP_OUT"
echo "$STEP_OUT" | grep -q "step=1"

MOVE_OUT=$(NOVA_SCENE_LAYOUT="$LAYOUT" NOVA_SCENE_ACTION=move NOVA_SCENE_DRAG="80,-20" NOVA_SCENE_SHOT="$MOVE" ./target/nova/scene-gui)
echo "$MOVE_OUT"
echo "$MOVE_OUT" | grep -q "history=1/1 position=4.00, 1.40, 0.00"
echo "$MOVE_OUT" | grep -q "tool=MOVE"
MOVE_UNDO_OUT=$(NOVA_SCENE_LAYOUT="$LAYOUT" NOVA_SCENE_ACTION=move NOVA_SCENE_DRAG="80,-20" NOVA_SCENE_UNDO_AFTER=1 NOVA_SCENE_SHOT="$MOVE_UNDO" ./target/nova/scene-gui)
echo "$MOVE_UNDO_OUT"
echo "$MOVE_UNDO_OUT" | grep -q "history=0/1 position=0.00, 1.40, 1.00"

ROTATE_OUT=$(NOVA_SCENE_LAYOUT="$LAYOUT" NOVA_SCENE_ACTION=rotate NOVA_SCENE_DRAG="45,0" NOVA_SCENE_SHOT="$ROTATE" ./target/nova/scene-gui)
echo "$ROTATE_OUT"
echo "$ROTATE_OUT" | grep -q "history=1/1 position=0.00, 1.40, 1.00 rotation=0.71, 0.00, 0.71, 0.00"
SCALE_OUT=$(NOVA_SCENE_LAYOUT="$LAYOUT" NOVA_SCENE_ACTION=scale NOVA_SCENE_DRAG="60,0" NOVA_SCENE_SHOT="$SCALE" ./target/nova/scene-gui)
echo "$SCALE_OUT"
echo "$SCALE_OUT" | grep -q "scale=1.20, 2.60, 1.20"
echo "$SCALE_OUT" | grep -q "tool=SCALE"

ADD_OUT=$(NOVA_SCENE_LAYOUT="$LAYOUT" NOVA_SCENE_ACTION=add NOVA_SCENE_SHOT="$ADD" ./target/nova/scene-gui)
echo "$ADD_OUT"
echo "$ADD_OUT" | grep -q "entities=8 selected=7:1 tab=scene"
echo "$ADD_OUT" | grep -q "position=0.00, 0.50, 0.00"
echo "$ADD_OUT" | grep -q "tool=MOVE"
DUPLICATE_OUT=$(NOVA_SCENE_LAYOUT="$LAYOUT" NOVA_SCENE_ACTION=duplicate NOVA_SCENE_SHOT="$DUPLICATE" ./target/nova/scene-gui)
echo "$DUPLICATE_OUT"
echo "$DUPLICATE_OUT" | grep -q "entities=8 selected=7:1 tab=scene"
echo "$DUPLICATE_OUT" | grep -q "position=0.60, 1.40, 1.00"
DELETE_OUT=$(NOVA_SCENE_LAYOUT="$LAYOUT" NOVA_SCENE_ACTION=delete NOVA_SCENE_SHOT="$DELETE" ./target/nova/scene-gui)
echo "$DELETE_OUT"
echo "$DELETE_OUT" | grep -q "entities=6 selected=0:1 tab=scene"
echo "$DELETE_OUT" | grep -q "tool=SELECT"

SNAP_OUT=$(NOVA_SCENE_LAYOUT="$LAYOUT" NOVA_SCENE_ACTION=snap NOVA_SCENE_SHOT="$SNAP" ./target/nova/scene-gui)
echo "$SNAP_OUT"
echo "$SNAP_OUT" | grep -q "snap=0"
GRID_OUT=$(NOVA_SCENE_LAYOUT="$LAYOUT" NOVA_SCENE_ACTION=grid NOVA_SCENE_SHOT="$GRID_OFF" ./target/nova/scene-gui)
echo "$GRID_OUT"
echo "$GRID_OUT" | grep -q "grid=0"

MENU_CUBE_OUT=$(NOVA_SCENE_LAYOUT="$LAYOUT" NOVA_SCENE_MENU="3:0" NOVA_SCENE_SHOT="$MENU_CUBE" ./target/nova/scene-gui)
echo "$MENU_CUBE_OUT"
echo "$MENU_CUBE_OUT" | grep -q "entities=8 selected=7:1 tab=scene"
echo "$MENU_CUBE_OUT" | grep -q "tool=MOVE"
MENU_WINDOW_OUT=$(NOVA_SCENE_LAYOUT="$LAYOUT" NOVA_SCENE_MENU="6:1" NOVA_SCENE_SHOT="$MENU_WINDOW" ./target/nova/scene-gui)
echo "$MENU_WINDOW_OUT"
echo "$MENU_WINDOW_OUT" | grep -q "layout=252,304,196 h=1 i=0 d=1"

crop_view "$GRID_OFF" target/grid-off-view
if cmp -s target/base-view.bmp target/grid-off-view.bmp; then echo "shell: Grid toggle did not change the viewport" >&2; exit 1; fi
echo "shell: toolbar, menu, drag and grid checks passed"

# Scene camera controls use the right-button path. Orbit and pan synthesize a
# press, drag and release through the same handlers as a live window; zoom uses
# the scroll handler. Game must ignore all three because it renders through its
# own World camera entity.
ORBIT_OUT=$(NOVA_SCENE_LAYOUT="$CAM_LAYOUT" NOVA_SCENE_CAMERA="orbit:80,-20" NOVA_SCENE_SHOT="$CAM_ORBIT" ./target/nova/scene-gui)
echo "$ORBIT_OUT"
echo "$ORBIT_OUT" | grep -q "camera=8.90, 2.99, 5.19"
PAN_OUT=$(NOVA_SCENE_LAYOUT="$CAM_LAYOUT" NOVA_SCENE_CAMERA="pan:40,10" NOVA_SCENE_SHOT="$CAM_PAN" ./target/nova/scene-gui)
echo "$PAN_OUT"
echo "$PAN_OUT" | grep -q "target=0.18, 0.45, -0.11"
# A middle drag is a pan too, and it arrives through the live event path: the
# button number rides in the delta slot, so the target must match the
# shift-right-drag pan exactly.
# A right press through the live event path must orbit, not select: the button
# number is decoded from the event, never assumed.
RMB_OUT=$(NOVA_SCENE_LAYOUT="$CAM_LAYOUT" NOVA_SCENE_CAMERA="rmb:80,-20" NOVA_SCENE_SHOT="$CAM_RMB" ./target/nova/scene-gui)
echo "$RMB_OUT"
echo "$RMB_OUT" | grep -q "camera=8.90, 2.99, 5.19"
MMB_OUT=$(NOVA_SCENE_LAYOUT="$CAM_LAYOUT" NOVA_SCENE_CAMERA="mmb:40,10" NOVA_SCENE_SHOT="$CAM_MMB" ./target/nova/scene-gui)
echo "$MMB_OUT"
echo "$MMB_OUT" | grep -q "target=0.18, 0.45, -0.11"
ZOOM_OUT=$(NOVA_SCENE_LAYOUT="$CAM_LAYOUT" NOVA_SCENE_CAMERA="zoom:120" NOVA_SCENE_SHOT="$CAM_ZOOM" ./target/nova/scene-gui)
echo "$ZOOM_OUT"
echo "$ZOOM_OUT" | grep -q "camera_distance=9.96"

crop_view "$CAM_ORBIT" target/camera-orbit-view
crop_view "$CAM_PAN" target/camera-pan-view
crop_view "$CAM_MMB" target/camera-mmb-view
cmp -s target/camera-mmb-view.bmp target/camera-pan-view.bmp || { echo "shell: middle-drag pan did not match the right-drag pan" >&2; exit 1; }
crop_view "$CAM_RMB" target/camera-rmb-view
cmp -s target/camera-rmb-view.bmp target/camera-orbit-view.bmp || { echo "shell: a live right press did not match the right-drag orbit" >&2; exit 1; }
crop_view "$CAM_ZOOM" target/camera-zoom-view
if cmp -s target/base-view.bmp target/camera-orbit-view.bmp; then echo "shell: orbit did not change the Scene view" >&2; exit 1; fi
if cmp -s target/base-view.bmp target/camera-pan-view.bmp; then echo "shell: pan did not change the Scene view" >&2; exit 1; fi
if cmp -s target/base-view.bmp target/camera-zoom-view.bmp; then echo "shell: zoom did not change the Scene view" >&2; exit 1; fi

GAME_CAMERA_OUT=$(NOVA_SCENE_LAYOUT="$CAM_LAYOUT" NOVA_SCENE_CLICK=game NOVA_SCENE_CAMERA="orbit:80,-20" NOVA_SCENE_SHOT="$CAM_GAME" ./target/nova/scene-gui)
echo "$GAME_CAMERA_OUT"
echo "$GAME_CAMERA_OUT" | grep -q "camera=6.00, 4.00, 8.00"
crop_view "$CAM_GAME" target/camera-game-view
cmp -s target/game-view.bmp target/camera-game-view.bmp || { echo "shell: Scene camera input changed the Game view" >&2; exit 1; }
GAME_KEY_OUT=$(NOVA_SCENE_LAYOUT="$CAM_LAYOUT" NOVA_SCENE_CLICK=game NOVA_SCENE_KEYS="right,pageup" NOVA_SCENE_SHOT="$CAM_GAME_KEY" ./target/nova/scene-gui)
echo "$GAME_KEY_OUT"
echo "$GAME_KEY_OUT" | grep -q "camera=6.00, 4.00, 8.00 target=0.00, 0.50, 0.00"
crop_view "$CAM_GAME_KEY" target/camera-game-key-view
cmp -s target/game-view.bmp target/camera-game-key-view.bmp || { echo "shell: camera keys changed the Game view" >&2; exit 1; }
echo "shell: Scene orbit/pan/zoom changed framing; Game ignored camera input"

# Focus-selected retargets the camera without changing the 10.59 m distance;
# the View menu swaps direction only. F is sent through handle_key, and each
# preset is clicked in the real dropdown. Arrow keys fly one 48 px step in the
# camera plane, PageUp dollies, and the Game tab must ignore all of it.
FOCUS_OUT=$(NOVA_SCENE_LAYOUT="$CAM_LAYOUT" NOVA_SCENE_KEYS="f" NOVA_SCENE_SHOT="$CAM_FOCUS" ./target/nova/scene-gui)
echo "$FOCUS_OUT"
echo "$FOCUS_OUT" | grep -q "camera=6.00, 4.90, 9.00 target=0.00, 1.40, 1.00 camera_distance=10.59"
FRONT_OUT=$(NOVA_SCENE_LAYOUT="$CAM_LAYOUT" NOVA_SCENE_MENU="4:1" NOVA_SCENE_SHOT="$CAM_FRONT" ./target/nova/scene-gui)
echo "$FRONT_OUT"
echo "$FRONT_OUT" | grep -q "camera=0.00, 0.50, 10.59 target=0.00, 0.50, 0.00"
TOP_OUT=$(NOVA_SCENE_LAYOUT="$CAM_LAYOUT" NOVA_SCENE_MENU="4:2" NOVA_SCENE_SHOT="$CAM_TOP" ./target/nova/scene-gui)
echo "$TOP_OUT"
echo "$TOP_OUT" | grep -q "camera=0.00, 11.09, 0.00 target=0.00, 0.50, 0.00"
RIGHT_OUT=$(NOVA_SCENE_LAYOUT="$CAM_LAYOUT" NOVA_SCENE_MENU="4:3" NOVA_SCENE_SHOT="$CAM_RIGHT" ./target/nova/scene-gui)
echo "$RIGHT_OUT"
echo "$RIGHT_OUT" | grep -q "camera=10.59, 0.50, 0.00 target=0.00, 0.50, 0.00"
PERSPECTIVE_OUT=$(NOVA_SCENE_LAYOUT="$CAM_LAYOUT" NOVA_SCENE_MENU="4:4" NOVA_SCENE_SHOT="$CAM_PERSPECTIVE" ./target/nova/scene-gui)
echo "$PERSPECTIVE_OUT"
echo "$PERSPECTIVE_OUT" | grep -q "camera=6.00, 4.00, 8.00 target=0.00, 0.50, 0.00"
KEY_OUT=$(NOVA_SCENE_LAYOUT="$CAM_LAYOUT" NOVA_SCENE_KEYS="right,pageup" NOVA_SCENE_SHOT="$CAM_KEY" ./target/nova/scene-gui)
echo "$KEY_OUT"
echo "$KEY_OUT" | grep -q "camera=5.84, 3.79, 7.37 target=0.20, 0.50, -0.15"
echo "$KEY_OUT" | grep -q "camera_distance=9.96"
echo "$KEY_OUT" | grep -q "position=0.00, 1.40, 1.00"

crop_view "$CAM_FOCUS" target/camera-focus-view
crop_view "$CAM_FRONT" target/camera-front-view
crop_view "$CAM_TOP" target/camera-top-view
crop_view "$CAM_RIGHT" target/camera-right-view
crop_view "$CAM_PERSPECTIVE" target/camera-perspective-view
crop_view "$CAM_KEY" target/camera-key-view
cmp -s target/base-view.bmp target/camera-focus-view.bmp && { echo "shell: focus did not reframe the Scene" >&2; exit 1; }
cmp -s target/camera-focus-view.bmp target/camera-front-view.bmp && { echo "shell: focus and Front rendered the same view" >&2; exit 1; }
for pair in "front top" "front right" "top right"; do
    set -- $pair
    cmp -s "target/camera-$1-view.bmp" "target/camera-$2-view.bmp" && { echo "shell: $1 and $2 presets rendered the same view" >&2; exit 1; }
done
cmp -s target/base-view.bmp target/camera-key-view.bmp && { echo "shell: arrow keys did not move the Scene camera" >&2; exit 1; }
cmp -s target/camera-front-view.bmp target/camera-perspective-view.bmp && { echo "shell: Perspective rendered the Front preset" >&2; exit 1; }
echo "shell: focus, View presets and keyboard fly changed only the editor framing"

# Gizmo handles. Pressing the X handle constrains Move to X: the same 80,40
# delta on the entity body also moves Z, so an unchanged Z proves the axis.
# The X axis projects diagonally, so the drag covers 4.5 m of its ~88 px.
GIZMO_X_OUT=$(NOVA_SCENE_LAYOUT="$GIZMO_LAYOUT" NOVA_SCENE_ACTION=move NOVA_SCENE_GIZMO="x:80,40" NOVA_SCENE_SHOT="$GIZMO_X" ./target/nova/scene-gui)
echo "$GIZMO_X_OUT"
echo "$GIZMO_X_OUT" | grep -q "history=1/1 position=4.50, 1.40, 1.00"
echo "$GIZMO_X_OUT" | grep -q "tool=MOVE"
GIZMO_Y_OUT=$(NOVA_SCENE_LAYOUT="$GIZMO_LAYOUT" NOVA_SCENE_ACTION=move NOVA_SCENE_GIZMO="y:0,-60" NOVA_SCENE_SHOT="$GIZMO_Y" ./target/nova/scene-gui)
echo "$GIZMO_Y_OUT"
echo "$GIZMO_Y_OUT" | grep -q "history=1/1 position=0.00, 4.40, 1.00"
echo "shell: X and Y handles constrained the drag to one axis"

# Local space: Rotation is typed as 90 degrees about Y, then the local X handle
# is dragged along its own projected axis. Z must change and X must not, which
# only happens when the handle follows the rotation.
LOCAL_OUT=$(NOVA_SCENE_LAYOUT="$GIZMO_LAYOUT" NOVA_SCENE_SPACE=local NOVA_SCENE_EDIT=rotation NOVA_SCENE_TEXT="0.71, 0, 0.71, 0" NOVA_SCENE_ACTION=move NOVA_SCENE_GIZMO="x:along,80" NOVA_SCENE_SHOT="$GIZMO_LOCAL" ./target/nova/scene-gui)
echo "$LOCAL_OUT"
echo "$LOCAL_OUT" | grep -q "space=local"
echo "$LOCAL_OUT" | grep -q "history=2/2"
echo "$LOCAL_OUT" | grep -q "position=-0.04, 1.40, -3.54"
if echo "$LOCAL_OUT" | grep -q "position=0.00, 1.40, 1.00"; then echo "shell: local X handle did not follow the rotation" >&2; exit 1; fi
# Rotate rings: the ring is the handle, and a drag on its tangent turns the
# entity about that axis (60 degrees -> quaternion w .87, y .50).
RING_OUT=$(NOVA_SCENE_LAYOUT="$GIZMO_LAYOUT" NOVA_SCENE_ACTION=rotate NOVA_SCENE_GIZMO="ringy:0,60" NOVA_SCENE_SHOT=target/editor-ring.png ./target/nova/scene-gui)
echo "$RING_OUT"
echo "$RING_OUT" | grep -q "tool=ROTATE"
echo "$RING_OUT" | grep -q "history=1/1"
echo "$RING_OUT" | grep -q "rotation=0.87, 0.00, 0.50, 0.00"
RING_CROP=target/editor-ring-crop
crop_view target/editor-ring.png "$RING_CROP"
SELECT_CROP=target/editor-select-crop
SELECT_OUT=$(NOVA_SCENE_LAYOUT="$GIZMO_LAYOUT" NOVA_SCENE_SHOT=target/editor-select.png ./target/nova/scene-gui)
echo "$SELECT_OUT"
crop_view target/editor-select.png "$SELECT_CROP"
if cmp -s "$SELECT_CROP.bmp" "$RING_CROP.bmp"; then echo "shell: rotate mode drew no rings" >&2; exit 1; fi
echo "shell: the rotate ring turned the entity about its axis"

# Materials: the 3D pass samples the host's material sheet instead of the debug
# checker, so turning materials off must change the viewport.
MAT_OFF_OUT=$(NOVA_SCENE_LAYOUT="$GIZMO_LAYOUT" NOVA_SCENE_MATERIALS=0 NOVA_SCENE_SHOT=target/editor-mat-off.png ./target/nova/scene-gui)
echo "$MAT_OFF_OUT"
crop_view target/editor-mat-off.png target/editor-mat-off-crop
if cmp -s "$SELECT_CROP.bmp" target/editor-mat-off-crop.bmp; then echo "shell: the material pass changed nothing" >&2; exit 1; fi
echo "shell: 3D objects drew their materials, not the checker"
echo "shell: local-space X handle moved along the rotated axis"

# Multi-select and grouped undo. Shift-click row 4 through the hierarchy hit
# test, then one body drag must move both entities and record exactly one
# undo step that restores both.
GROUP_OUT=$(NOVA_SCENE_LAYOUT="$GIZMO_LAYOUT" NOVA_SCENE_MULTI="4" NOVA_SCENE_ACTION=move NOVA_SCENE_DRAG="80,-20" NOVA_SCENE_SHOT="$GROUP" ./target/nova/scene-gui)
echo "$GROUP_OUT"
echo "$GROUP_OUT" | grep -q "selected_count=2"
echo "$GROUP_OUT" | grep -q "group=3:4.00,1.40,0.00|4:6.40,2.60,-2.40|"
echo "$GROUP_OUT" | grep -q "history=1/1"
GROUP_UNDO_OUT=$(NOVA_SCENE_LAYOUT="$GIZMO_LAYOUT" NOVA_SCENE_MULTI="4" NOVA_SCENE_ACTION=move NOVA_SCENE_DRAG="80,-20" NOVA_SCENE_UNDO_AFTER=1 NOVA_SCENE_SHOT="$GROUP_UNDO" ./target/nova/scene-gui)
echo "$GROUP_UNDO_OUT"
echo "$GROUP_UNDO_OUT" | grep -q "group=3:0.00,1.40,1.00|4:2.40,2.60,-1.40|"
echo "$GROUP_UNDO_OUT" | grep -q "history=0/1"
echo "shell: one drag moved the group and one undo restored it"

# 2D workspace. File > New 2D Scene builds a real eight-entity World — paddle,
# ball and six bricks — and switches the viewport to the orthographic XY camera.
# The same Move tool then drags X/Y.
TWO_D_OUT=$(NOVA_SCENE_LAYOUT="$GIZMO_LAYOUT" NOVA_SCENE_MENU="0:1" NOVA_SCENE_SHOT="$TWO_D" ./target/nova/scene-gui)
echo "$TWO_D_OUT"
echo "$TWO_D_OUT" | grep -q "dim=2d"
echo "$TWO_D_OUT" | grep -q "entities=8"
echo "$TWO_D_OUT" | grep -q "selected=0:1"
echo "$TWO_D_OUT" | grep -q "sprites=8 atlas=sprites.png"
echo "$TWO_D_OUT" | grep -q "tool=MOVE"
TWO_D_MOVE_OUT=$(NOVA_SCENE_LAYOUT="$GIZMO_LAYOUT" NOVA_SCENE_MENU="0:1" NOVA_SCENE_DRAG="60,-40" NOVA_SCENE_SHOT="$TWO_D_MOVE" ./target/nova/scene-gui)
echo "$TWO_D_MOVE_OUT"
echo "$TWO_D_MOVE_OUT" | grep -q "dim=2d"
echo "$TWO_D_MOVE_OUT" | grep -q "history=1/1 position=3.00, -1.00, 0.00"
TWO_D_KEY_OUT=$(NOVA_SCENE_LAYOUT="$GIZMO_LAYOUT" NOVA_SCENE_MENU="0:1" NOVA_SCENE_KEYS="right" NOVA_SCENE_SHOT="$CAM_2D_KEY" ./target/nova/scene-gui)
echo "$TWO_D_KEY_OUT"
echo "$TWO_D_KEY_OUT" | grep -q "camera=0.66, 0.00, 10.00 target=0.66, 0.00, 0.00"
TWO_D_FOCUS_OUT=$(NOVA_SCENE_LAYOUT="$GIZMO_LAYOUT" NOVA_SCENE_MENU="0:1" NOVA_SCENE_KEYS="f" NOVA_SCENE_SHOT="$CAM_2D_FOCUS" ./target/nova/scene-gui)
echo "$TWO_D_FOCUS_OUT"
echo "$TWO_D_FOCUS_OUT" | grep -q "camera=0.00, -3.20, 10.00 target=0.00, -3.20, 0.00"
crop_view "$TWO_D" target/2d-base-view
crop_view "$CAM_2D_KEY" target/2d-key-view
crop_view "$CAM_2D_FOCUS" target/2d-focus-view
cmp -s target/2d-base-view.bmp target/2d-key-view.bmp && { echo "shell: 2D arrow keys did not pan the view" >&2; exit 1; }
cmp -s target/2d-base-view.bmp target/2d-focus-view.bmp && { echo "shell: 2D focus did not centre on the paddle" >&2; exit 1; }
echo "shell: 2D arrow pan and focus-selected verified"

TWO_D_GIZMO_OUT=$(NOVA_SCENE_LAYOUT="$GIZMO_LAYOUT" NOVA_SCENE_MENU="0:1" NOVA_SCENE_GIZMO="y:0,-80" NOVA_SCENE_SHOT=target/editor-2d-gizmo.png ./target/nova/scene-gui)
echo "$TWO_D_GIZMO_OUT"
echo "$TWO_D_GIZMO_OUT" | grep -q "history=1/1 position=0.00, 0.80, 0.00"
echo "shell: 2D scene, XY free drag and Y handle verified"

crop_view "$TWO_D" target/2d-view
crop_view "$TWO_D_MOVE" target/2d-move-view
if cmp -s target/2d-view.bmp target/2d-move-view.bmp; then echo "shell: 2D drag did not change the viewport" >&2; exit 1; fi
if cmp -s target/base-view.bmp target/2d-view.bmp; then echo "shell: 2D scene rendered like the 3D demo" >&2; exit 1; fi

echo "shell: gizmo, local space, group undo and 2D viewport checks passed"

# Tilemap scene and 2D collision (ENG-05.002). Assets > Create Tilemap Scene
# builds 39 real entities from the `nova-tiles 1` asset: 38 static solid tiles
# and one dynamic ball. The second process ticks the real World 120 times before
# its capture; the ball must move and the viewport must change, which proves
# Play drives the same collision path the engine tests check.
TILEMAP_LAYOUT=target/tilemap-layout.txt
rm -f "$TILEMAP_LAYOUT"
TILEMAP_OUT=$(NOVA_SCENE_LAYOUT="$TILEMAP_LAYOUT" NOVA_SCENE_MENU="2:0" NOVA_SCENE_SHOT="$TILEMAP" ./target/nova/scene-gui)
echo "$TILEMAP_OUT"
echo "$TILEMAP_OUT" | grep -q "entities=39 selected=27:1"
echo "$TILEMAP_OUT" | grep -q "colliders=39 sprites=39 atlas=sprites.png"
echo "$TILEMAP_OUT" | grep -q "dim=2d"
echo "$TILEMAP_OUT" | grep -q "scene=Tilemap Scene"
echo "$TILEMAP_OUT" | grep -q "ball=-0.38,-1.50,0.00"
TILEMAP_TICK_OUT=$(NOVA_SCENE_LAYOUT="$TILEMAP_LAYOUT" NOVA_SCENE_MENU="2:0" NOVA_SCENE_TICKS=120 NOVA_SCENE_SHOT="$TILEMAP_TICK" ./target/nova/scene-gui)
echo "$TILEMAP_TICK_OUT"
echo "$TILEMAP_TICK_OUT" | grep -q "step=120"
echo "$TILEMAP_TICK_OUT" | grep -q "ball=-0.22,-1.35,0.00"
crop_view "$TILEMAP" target/tilemap-base-view
crop_view "$TILEMAP_TICK" target/tilemap-tick-view
if cmp -s target/tilemap-base-view.bmp target/tilemap-tick-view.bmp; then echo "shell: Play did not move the ball in the tilemap scene" >&2; exit 1; fi
echo "shell: tilemap scene built 39 colliders and Play moved the ball"

# Sprite sheet import (ENG-05.003). The default run loads assets/sprites.nova
# and its PNG; NOVA_SPRITES=builtin forces the host's synthesized sheet. Both
# bind the same 4x1 grid, but the two PNGs use different colours, so a PNG that
# failed to decode or a cell rect that sampled the whole sheet changes the
# viewport crop. The sprite column must also survive a save and reopen.
BUILTIN_OUT=$(NOVA_SPRITES=builtin NOVA_SCENE_LAYOUT="$TILEMAP_LAYOUT" NOVA_SCENE_MENU="2:0" NOVA_SCENE_SHOT="$TILEMAP_BUILTIN" ./target/nova/scene-gui)
echo "$BUILTIN_OUT"
echo "$BUILTIN_OUT" | grep -q "sprites=39 atlas=builtin"
crop_view "$TILEMAP_BUILTIN" target/tilemap-builtin-view
if cmp -s target/tilemap-base-view.bmp target/tilemap-builtin-view.bmp; then echo "shell: PNG sprite sheet import did not change the viewport" >&2; exit 1; fi
echo "shell: PNG sprite sheet imported into per-cell atlas drawing"

rm -f "$TILEMAP_SCENE"
TILEMAP_SAVE_OUT=$(NOVA_SCENE_FILE="$TILEMAP_SCENE" NOVA_SCENE_LAYOUT="$TILEMAP_LAYOUT" NOVA_SCENE_MENU="2:0,0:3" NOVA_SCENE_SHOT="$TILEMAP_SAVE" ./target/nova/scene-gui)
echo "$TILEMAP_SAVE_OUT"
echo "$TILEMAP_SAVE_OUT" | grep -q "sprites=39"
grep -q "^nova-scene 9$" "$TILEMAP_SCENE" || { echo "shell: sprite scene file has no version 9 header" >&2; exit 1; }
TILEMAP_COLUMNS=$(grep "^entity " "$TILEMAP_SCENE" | head -1 | awk '{print NF}')
[ "$TILEMAP_COLUMNS" = "27" ] || { echo "shell: sprite scene entity has $TILEMAP_COLUMNS fields, expected 27" >&2; exit 1; }
# Open in the same session as the build so the selection is the same ball;
# scene_read rebuilds the World from the file, including the sprite column.
TILEMAP_OPEN_OUT=$(NOVA_SCENE_FILE="$TILEMAP_SCENE" NOVA_SCENE_LAYOUT="$TILEMAP_LAYOUT" NOVA_SCENE_MENU="2:0,0:4" NOVA_SCENE_SHOT="$TILEMAP_OPEN" ./target/nova/scene-gui)
echo "$TILEMAP_OPEN_OUT"
echo "$TILEMAP_OPEN_OUT" | grep -q "entities=39"
echo "$TILEMAP_OPEN_OUT" | grep -q "dim=2d"
echo "$TILEMAP_OPEN_OUT" | grep -q "colliders=39 sprites=39 atlas=sprites.png"
crop_view "$TILEMAP_SAVE" target/tilemap-save-view
crop_view "$TILEMAP_OPEN" target/tilemap-open-view
cmp -s target/tilemap-save-view.bmp target/tilemap-open-view.bmp || { echo "shell: reopened sprite scene does not match the saved viewport" >&2; exit 1; }
echo "shell: sprite component survived save and reopen"

# Layout changes use the real splitter hit test and visibility chips, then a
# second process loads the same file. The full capture must match, proving the
# panels, sizes and World data all survived the restart.
LAYOUT_OUT=$(NOVA_SCENE_LAYOUT="$LAYOUT_PERSIST" NOVA_SCENE_LAYOUT_DRAG="left:320,right:260,drawer:150" NOVA_SCENE_LAYOUT_HIDE="inspector,drawer" NOVA_SCENE_SHOT="$LAYOUT_CHANGE" ./target/nova/scene-gui)
echo "$LAYOUT_OUT"
echo "$LAYOUT_OUT" | grep -q "entities=7 selected=3:1"
echo "$LAYOUT_OUT" | grep -q "layout=320,260,150 h=1 i=0 d=0"
RESTORED_OUT=$(NOVA_SCENE_LAYOUT="$LAYOUT_PERSIST" NOVA_SCENE_SHOT="$LAYOUT_RESTORED" ./target/nova/scene-gui)
echo "$RESTORED_OUT"
echo "$RESTORED_OUT" | grep -q "entities=7 selected=3:1"
echo "$RESTORED_OUT" | grep -q "layout=320,260,150 h=1 i=0 d=0"
sips -s format bmp "$LAYOUT_CHANGE" --out target/layout-change.bmp >/dev/null
sips -s format bmp "$LAYOUT_RESTORED" --out target/layout-restored.bmp >/dev/null
cmp -s target/layout-change.bmp target/layout-restored.bmp || { echo "shell: restart did not restore the layout and live data" >&2; exit 1; }
echo "shell: layout restart restored panels and live data"

# Scene save/load (ENG-03.001). File > Save Scene writes the engine text
# format; a second process opens it through File > Open Scene. The viewport
# crop must match the saved one, proving the file — not the demo constructor —
# is the source. A typed edit is then saved and reopened: the value must come
# back and the crop must differ from the untouched scene.
SCENE=target/scene-file.nova
SCENE_LAYOUT=target/scene-layout.txt
SCENE_SAVE=target/scene-save.png
SCENE_OPEN=target/scene-open.png
SCENE_EDIT=target/scene-edit.png
SCENE_EDIT_OPEN=target/scene-edit-open.png
rm -f "$SCENE" "$SCENE_LAYOUT" "$SCENE_SAVE" "$SCENE_OPEN" "$SCENE_EDIT" "$SCENE_EDIT_OPEN"
SAVE_OUT=$(NOVA_SCENE_FILE="$SCENE" NOVA_SCENE_LAYOUT="$SCENE_LAYOUT" NOVA_SCENE_MENU="0:3" NOVA_SCENE_SHOT="$SCENE_SAVE" ./target/nova/scene-gui)
echo "$SAVE_OUT"
echo "$SAVE_OUT" | grep -q "entities=7 selected=3:1"
echo "$SAVE_OUT" | grep -q "cameras=1 colliders=0"
echo "$SAVE_OUT" | grep -q "scene=scene-file.nova scene_id="
echo "$SAVE_OUT" | grep -q "dirty=0"
[ -f "$SCENE" ] || { echo "shell: Save Scene did not write $SCENE" >&2; exit 1; }
grep -q "^nova-scene 9$" "$SCENE" || { echo "shell: scene file has no header" >&2; exit 1; }
# Version 5 writes tag + 15 transforms + camera + fov + collider + bounce +
# sprite + stable entity id, and script blocks after the entities.
SCENE_COLUMNS=$(grep "^entity " "$SCENE" | head -1 | awk '{print NF}')
[ "$SCENE_COLUMNS" = "27" ] || { echo "shell: scene entity has $SCENE_COLUMNS fields, expected 27" >&2; exit 1; }
SCENE_ENTITIES=$(grep -c "^entity " "$SCENE")
[ "$SCENE_ENTITIES" = "7" ] || { echo "shell: scene file holds $SCENE_ENTITIES entities" >&2; exit 1; }
echo "shell: Save Scene wrote 7 entities and their cameras"

OPEN_OUT=$(NOVA_SCENE_FILE="$SCENE" NOVA_SCENE_LAYOUT="$SCENE_LAYOUT" NOVA_SCENE_MENU="0:4" NOVA_SCENE_SHOT="$SCENE_OPEN" ./target/nova/scene-gui)
echo "$OPEN_OUT"
echo "$OPEN_OUT" | grep -q "entities=7 selected=3:1"
echo "$OPEN_OUT" | grep -q "position=0.00, 1.40, 1.00"
echo "$OPEN_OUT" | grep -q "cameras=1 colliders=0"
echo "$OPEN_OUT" | grep -q "scene=scene-file.nova scene_id="
echo "$OPEN_OUT" | grep -q "dirty=0"
crop_view "$SCENE_SAVE" target/scene-save-view
crop_view "$SCENE_OPEN" target/scene-open-view
cmp -s target/scene-save-view.bmp target/scene-open-view.bmp || { echo "shell: Open Scene did not restore the saved viewport" >&2; exit 1; }
echo "shell: Open Scene restored the saved viewport"

EDIT_SAVE_OUT=$(NOVA_SCENE_FILE="$SCENE" NOVA_SCENE_LAYOUT="$SCENE_LAYOUT" NOVA_SCENE_EDIT=position NOVA_SCENE_TEXT="2.5, 1.4, 1" NOVA_SCENE_MENU="0:3" NOVA_SCENE_SHOT="$SCENE_EDIT" ./target/nova/scene-gui)
echo "$EDIT_SAVE_OUT"
echo "$EDIT_SAVE_OUT" | grep -q "history=1/1 position=2.50, 1.40, 1.00"
echo "$EDIT_SAVE_OUT" | grep -q "dirty=0"
# 2.5 * 65536 = 163840 on the tag-3 Player line: the file carries the edit.
grep -q "^entity 3 163840 " "$SCENE" || { echo "shell: saved scene does not hold the edited position" >&2; exit 1; }
EDIT_OPEN_OUT=$(NOVA_SCENE_FILE="$SCENE" NOVA_SCENE_LAYOUT="$SCENE_LAYOUT" NOVA_SCENE_MENU="0:4" NOVA_SCENE_SHOT="$SCENE_EDIT_OPEN" ./target/nova/scene-gui)
echo "$EDIT_OPEN_OUT"
echo "$EDIT_OPEN_OUT" | grep -q "position=2.50, 1.40, 1.00"
echo "$EDIT_OPEN_OUT" | grep -q "history=0/0"
crop_view "$SCENE_EDIT" target/scene-edit-view
crop_view "$SCENE_EDIT_OPEN" target/scene-edit-open-view
cmp -s target/scene-edit-view.bmp target/scene-edit-open-view.bmp || { echo "shell: reopened edit does not match the saved viewport" >&2; exit 1; }
cmp -s target/scene-save-view.bmp target/scene-edit-view.bmp && { echo "shell: the edit did not change the scene" >&2; exit 1; }
echo "shell: edited scene reopened at 2.50 and matched the saved viewport"

# The camera is a component column, not the tag-6 naming convention (ENG-03.002).
# Removing it falls back to the editor camera; replacing it at 60 instead of the
# demo's 50 degrees reframes Game at the same transform, which only the field of
# view can do; adding one to the Player makes that entity the active camera by
# slot order.
CAM_BASE=target/scene-camera-base.png
CAM_OFF=target/scene-camera-off.png
CAM_FOV=target/scene-camera-fov.png
CAM_MOVE=target/scene-camera-move.png
CAM_BASE_OUT=$(NOVA_SCENE_LAYOUT="$SCENE_LAYOUT" NOVA_SCENE_CLICK=game NOVA_SCENE_SHOT="$CAM_BASE" ./target/nova/scene-gui)
echo "$CAM_BASE_OUT"
echo "$CAM_BASE_OUT" | grep -q "cameras=1"
CAM_OFF_OUT=$(NOVA_SCENE_LAYOUT="$SCENE_LAYOUT" NOVA_SCENE_SELECT=camera NOVA_SCENE_MENU="5:1" NOVA_SCENE_CLICK=game NOVA_SCENE_SHOT="$CAM_OFF" ./target/nova/scene-gui)
echo "$CAM_OFF_OUT"
echo "$CAM_OFF_OUT" | grep -q "cameras=0"
CAM_FOV_OUT=$(NOVA_SCENE_LAYOUT="$SCENE_LAYOUT" NOVA_SCENE_SELECT=camera NOVA_SCENE_MENU="5:1,5:0" NOVA_SCENE_CLICK=game NOVA_SCENE_SHOT="$CAM_FOV" ./target/nova/scene-gui)
echo "$CAM_FOV_OUT"
echo "$CAM_FOV_OUT" | grep -q "cameras=1"
CAM_MOVE_OUT=$(NOVA_SCENE_LAYOUT="$SCENE_LAYOUT" NOVA_SCENE_SELECT=player NOVA_SCENE_MENU="5:0" NOVA_SCENE_CLICK=game NOVA_SCENE_SHOT="$CAM_MOVE" ./target/nova/scene-gui)
echo "$CAM_MOVE_OUT"
echo "$CAM_MOVE_OUT" | grep -q "cameras=2"
crop_view "$CAM_BASE" target/scene-camera-base-view
crop_view "$CAM_OFF" target/scene-camera-off-view
crop_view "$CAM_FOV" target/scene-camera-fov-view
crop_view "$CAM_MOVE" target/scene-camera-move-view
cmp -s target/scene-camera-base-view.bmp target/scene-camera-off-view.bmp && { echo "shell: removing the camera component did not change the Game view" >&2; exit 1; }
cmp -s target/scene-camera-base-view.bmp target/scene-camera-fov-view.bmp && { echo "shell: the field of view did not reach the Game view" >&2; exit 1; }
cmp -s target/scene-camera-base-view.bmp target/scene-camera-move-view.bmp && { echo "shell: adding a camera to the Player did not drive Game" >&2; exit 1; }
cmp -s target/scene-camera-off-view.bmp target/scene-camera-fov-view.bmp && { echo "shell: missing and 60 degree cameras rendered the same view" >&2; exit 1; }
echo "shell: camera component drives the Game view (remove, 60 degree, other entity)"

# Scene tabs (ENG-04.009). File > New Scene and File > New 2D Scene each open
# their own document tab. Switching back to the first tab restores its World,
# its workspace and its identity, which only per-document state can do.
TABS=target/tabs-2d.png
TABS_BACK=target/tabs-3d.png
TAB_LAYOUT=target/tabs-layout.txt
rm -f "$TAB_LAYOUT"
TABS_OUT=$(NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="0:0,0:1" NOVA_SCENE_SHOT="$TABS" ./target/nova/scene-gui)
echo "$TABS_OUT"
echo "$TABS_OUT" | grep -q "docs=3 active=2"
echo "$TABS_OUT" | grep -q "entities=8"
echo "$TABS_OUT" | grep -q "dim=2d"
BACK_OUT=$(NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="0:0,0:1" NOVA_SCENE_DOC=0 NOVA_SCENE_SHOT="$TABS_BACK" ./target/nova/scene-gui)
echo "$BACK_OUT"
echo "$BACK_OUT" | grep -q "docs=3 active=0"
echo "$BACK_OUT" | grep -q "entities=7"
echo "$BACK_OUT" | grep -q "dim=3d"
crop_view "$TABS" target/tabs-2d-view
crop_view "$TABS_BACK" target/tabs-3d-view
if cmp -s target/tabs-2d-view.bmp target/tabs-3d-view.bmp; then echo "shell: two tabs shared one viewport" >&2; exit 1; fi
echo "shell: scene tabs kept separate worlds (8 entities 2D vs 7 entities 3D)"

# Closing the active dirty tab stops at the prompt: Cancel keeps three tabs,
# Discard closes the one the modal names.
CLOSE_CANCEL=$(NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="0:0,0:1" NOVA_SCENE_CLOSE_DOC=2 NOVA_SCENE_CONFIRM=cancel NOVA_SCENE_SHOT=target/tabs-cancel.png ./target/nova/scene-gui)
echo "$CLOSE_CANCEL"
echo "$CLOSE_CANCEL" | grep -q "docs=3"
echo "$CLOSE_CANCEL" | grep -q "confirm=0"
CLOSE_OUT=$(NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="0:0,0:1" NOVA_SCENE_CLOSE_DOC=2 NOVA_SCENE_CONFIRM=discard NOVA_SCENE_SHOT=target/tabs-close.png ./target/nova/scene-gui)
echo "$CLOSE_OUT"
echo "$CLOSE_OUT" | grep -q "docs=2"
echo "$CLOSE_OUT" | grep -q "confirm=0"
echo "$CLOSE_OUT" | grep -q "active=1"
echo "shell: closing a dirty tab was guarded by the save prompt"

# NovaScript (ENG-06.001). Component > Attach Script adds a template matched
# to the scene kind and opens the Script view. The template compiles, Play runs
# it on the fixed tick (60 ticks of self.vx = 2 move the Player off x = 0), and
# typing into the view recompiles the real source.
SCRIPT_VIEW=target/script-view.png
SCRIPT_OUT=$(NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="5:2" NOVA_SCENE_SHOT="$SCRIPT_VIEW" ./target/nova/scene-gui)
echo "$SCRIPT_OUT"
echo "$SCRIPT_OUT" | grep -q "tab=script"
echo "$SCRIPT_OUT" | grep -q "script=attached script_ok=1"
crop_view "$SCRIPT_VIEW" target/script-view-crop
if cmp -s target/base-view.bmp target/script-view-crop.bmp; then echo "shell: the Script view did not replace the viewport" >&2; exit 1; fi
SCRIPT_PLAY=$(NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="5:2" NOVA_SCENE_TICKS=60 NOVA_SCENE_SHOT=target/script-play.png ./target/nova/scene-gui)
echo "$SCRIPT_PLAY"
echo "$SCRIPT_PLAY" | grep -q "step=60"
echo "$SCRIPT_PLAY" | grep -q "position=1.97, 1.40, 1.00"
echo "$SCRIPT_PLAY" | grep -q "script=attached script_ok=1"
echo "$SCRIPT_PLAY" | grep -q "playing=0"
SCRIPT_ERR=$(NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="5:2" NOVA_SCENE_SCRIPT="nonsense" NOVA_SCENE_SHOT=target/script-error.png ./target/nova/scene-gui)
echo "$SCRIPT_ERR"
echo "$SCRIPT_ERR" | grep -q "script_ok=0 script_error=unknown statement"
# The template follows the scene kind: a 2D plate scene gets the 2D script and
# a tilemap scene gets the arena script, both compiled.
SCRIPT_2D=$(NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="0:1,5:2" NOVA_SCENE_SHOT=target/script-2d.png ./target/nova/scene-gui)
echo "$SCRIPT_2D"
echo "$SCRIPT_2D" | grep -q "scene_kind=1 script=attached script_ok=1"
SCRIPT_TILE=$(NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="2:0,5:2" NOVA_SCENE_SHOT=target/script-tilemap.png ./target/nova/scene-gui)
echo "$SCRIPT_TILE"
echo "$SCRIPT_TILE" | grep -q "scene_kind=2 script=attached script_ok=1"
SCRIPT_OFF=$(NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="5:2,5:3" NOVA_SCENE_SHOT=target/script-off.png ./target/nova/scene-gui)
echo "$SCRIPT_OFF"
echo "$SCRIPT_OFF" | grep -q "script=none"
echo "shell: NovaScript attached, compiled, ran on Play and recompiled on edit"

# The Script view is a real text editor (ENG-06.002): a click lands on the
# character under the pointer, arrows/Home/End move a caret with ⇧ selecting,
# typing inserts at the caret instead of appending, and a long source scrolls.
SCRIPT_CLICK=$(NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="5:2" NOVA_SCENE_SCRIPT_CLICK="2,2" NOVA_SCENE_SHOT=target/script-click.png ./target/nova/scene-gui)
echo "$SCRIPT_CLICK"
echo "$SCRIPT_CLICK" | grep -q "script_selected=0"
echo "$SCRIPT_CLICK" | grep -q "script_line=2 script_col=2"
echo "$SCRIPT_CLICK" | grep -q "script_ok=1"
SCRIPT_NAV=$(NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="5:2" NOVA_SCENE_SCRIPT_KEYS="selectall,left,down,down,end" NOVA_SCENE_SHOT=target/script-nav.png ./target/nova/scene-gui)
echo "$SCRIPT_NAV"
echo "$SCRIPT_NAV" | grep -q "script_selected=0"
echo "$SCRIPT_NAV" | grep -q "script_line=2 script_col=11"
# Same caret position with and without a selection: only the highlight changes.
SCRIPT_NOSEL=$(NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="5:2" NOVA_SCENE_SCRIPT_KEYS="selectall,left,right,right,right,right" NOVA_SCENE_SHOT=target/script-nosel.png ./target/nova/scene-gui)
echo "$SCRIPT_NOSEL"
echo "$SCRIPT_NOSEL" | grep -q "script_caret=4 script_anchor=4 script_selected=0"
SCRIPT_SELECT=$(NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="5:2" NOVA_SCENE_SCRIPT_KEYS="selectall,left,right,right,shift-right,shift-right" NOVA_SCENE_SHOT=target/script-select.png ./target/nova/scene-gui)
echo "$SCRIPT_SELECT"
echo "$SCRIPT_SELECT" | grep -q "script_caret=4 script_anchor=2 script_selected=2"
echo "$SCRIPT_SELECT" | grep -q "script_ok=1"
crop_view target/script-nosel.png target/script-nosel-crop
crop_view target/script-select.png target/script-select-crop
if cmp -s target/script-nosel-crop.bmp target/script-select-crop.bmp; then echo "shell: the Script view drew no selection highlight" >&2; exit 1; fi
# Typing goes in at the caret: save and read the real source back.
SCRIPT_CARET_FILE=target/script-caret.nova
rm -f "$SCRIPT_CARET_FILE"
SCRIPT_INSERT=$(NOVA_SCENE_FILE="$SCRIPT_CARET_FILE" NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="5:2" NOVA_SCENE_SCRIPT_KEYS="selectall,left,right,right,right" NOVA_SCENE_SCRIPT_TYPE="Z" NOVA_SCENE_SAVE_AFTER=1 NOVA_SCENE_SHOT=target/script-insert.png ./target/nova/scene-gui)
echo "$SCRIPT_INSERT"
echo "$SCRIPT_INSERT" | grep -q "script_caret=4 script_anchor=4 script_selected=0"
grep -q "^# 3ZD component script:" "$SCRIPT_CARET_FILE" || { echo "shell: typing did not insert at the caret" >&2; exit 1; }
SCRIPT_DELETE_FILE=target/script-delete.nova
rm -f "$SCRIPT_DELETE_FILE"
SCRIPT_DELETED=$(NOVA_SCENE_FILE="$SCRIPT_DELETE_FILE" NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="5:2" NOVA_SCENE_SCRIPT_KEYS="selectall,left,right,right,right,right,shift-left,backspace" NOVA_SCENE_SAVE_AFTER=1 NOVA_SCENE_SHOT=target/script-deleted.png ./target/nova/scene-gui)
echo "$SCRIPT_DELETED"
echo "$SCRIPT_DELETED" | grep -q "script_caret=3 script_anchor=3 script_selected=0"
echo "$SCRIPT_DELETED" | grep -q "script_ok=1"
grep -q "^# 3 component script:" "$SCRIPT_DELETE_FILE" || { echo "shell: backspace did not delete the selection" >&2; exit 1; }
# A source taller than the window follows the caret, and Home/PageUp, the wheel
# and ⌘A move the viewport without losing the caret.
LONG=$(printf 'let n = 0\n'; i=1; while [ $i -le 60 ]; do printf '# filler %d\n' "$i"; i=$((i+1)); done)
SCRIPT_LONG=$(NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="5:2" NOVA_SCENE_SCRIPT="$LONG" NOVA_SCENE_SHOT=target/script-long.png ./target/nova/scene-gui)
echo "$SCRIPT_LONG"
echo "$SCRIPT_LONG" | grep -q "script_lines=77 script_line=76 script_col=11"
if echo "$SCRIPT_LONG" | grep -q "script_scroll=0"; then echo "shell: a long script did not scroll to the caret" >&2; exit 1; fi
SCRIPT_TOP=$(NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="5:2" NOVA_SCENE_SCRIPT="$LONG" NOVA_SCENE_SCRIPT_KEYS="selectall,left" NOVA_SCENE_SHOT=target/script-top.png ./target/nova/scene-gui)
echo "$SCRIPT_TOP"
echo "$SCRIPT_TOP" | grep -q "script_caret=0 script_anchor=0"
echo "$SCRIPT_TOP" | grep -q "script_scroll=0 script_lines=77"
echo "$SCRIPT_TOP" | grep -q "script_line=0 script_col=0"
crop_view target/script-long.png target/script-long-crop
crop_view target/script-top.png target/script-top-crop
if cmp -s target/script-long-crop.bmp target/script-top-crop.bmp; then echo "shell: the scrolled Script view drew the same top line" >&2; exit 1; fi
SCRIPT_WHEEL=$(NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="5:2" NOVA_SCENE_SCRIPT="$LONG" NOVA_SCENE_SCRIPT_KEYS="selectall,left" NOVA_SCENE_SCRIPT_WHEEL=-120 NOVA_SCENE_SHOT=target/script-wheel.png ./target/nova/scene-gui)
echo "$SCRIPT_WHEEL"
echo "$SCRIPT_WHEEL" | grep -q "script_caret=0 script_anchor=0"
echo "$SCRIPT_WHEEL" | grep -q "script_scroll=6 script_lines=77"
crop_view target/script-wheel.png target/script-wheel-crop
if cmp -s target/script-top-crop.bmp target/script-wheel-crop.bmp; then echo "shell: the wheel did not scroll the Script view" >&2; exit 1; fi
# A press-drag-release in the text area selects from the press to the release
# through the same handlers a live window uses.
SCRIPT_DRAG=$(NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="5:2" NOVA_SCENE_SCRIPT_DRAG="2,2,10,4" NOVA_SCENE_SHOT=target/script-drag.png ./target/nova/scene-gui)
echo "$SCRIPT_DRAG"
echo "$SCRIPT_DRAG" | grep -q "script_caret=141 script_anchor=111 script_selected=30"
echo "$SCRIPT_DRAG" | grep -q "script_line=4 script_col=10"
echo "$SCRIPT_DRAG" | grep -q "script_ok=1"
crop_view target/script-drag.png target/script-drag-crop
if cmp -s target/script-nosel-crop.bmp target/script-drag-crop.bmp; then echo "shell: a pointer drag drew no selection" >&2; exit 1; fi
# Script undo is the script's own history, not the scene's: ⌘Z restores the
# text that was there before the edit, and saving proves the buffer changed
# back rather than only the caret moving.
SCRIPT_UNDO_FILE=target/script-undo.nova
rm -f "$SCRIPT_UNDO_FILE"
SCRIPT_UNDO=$(NOVA_SCENE_FILE="$SCRIPT_UNDO_FILE" NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="5:2" NOVA_SCENE_SCRIPT_KEYS="selectall,left,right,right,right" NOVA_SCENE_SCRIPT_TYPE="Z" NOVA_SCENE_SCRIPT_KEYS_AFTER="undo" NOVA_SCENE_SAVE_AFTER=1 NOVA_SCENE_SHOT=target/script-undo.png ./target/nova/scene-gui)
echo "$SCRIPT_UNDO"
echo "$SCRIPT_UNDO" | grep -q "script_caret=4 script_anchor=4 script_selected=0"
grep -q "^# 3D component script:" "$SCRIPT_UNDO_FILE" || { echo "shell: script undo did not restore the source" >&2; exit 1; }
if grep -q "^# 3ZD" "$SCRIPT_UNDO_FILE"; then echo "shell: script undo left the typed edit in place" >&2; exit 1; fi
# The Script view belongs to the open scene, not to the selected asset: two
# scripts in one document both appear in the header, the hierarchy selection
# does not replace the edited file, and a pill switches it (Godot's editor).
SCENE_SCRIPTS=$(NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="5:2" NOVA_SCENE_ATTACH="Crate 1" NOVA_SCENE_ENTITY="Player" NOVA_SCENE_SHOT=target/script-scene.png ./target/nova/scene-gui)
echo "$SCENE_SCRIPTS"
echo "$SCENE_SCRIPTS" | grep -q "script_at=1 script_pills=2"
echo "$SCENE_SCRIPTS" | grep -q "script_lines=17"
echo "$SCENE_SCRIPTS" | grep -q "tab=script"
# Picking the first pill edits the Player's script; its `on timer(0.25)` moves
# the Player one metre four times in one second of Play, while the Crate keeps
# its own template.
TIMER_SRC=$(printf 'on timer(0.25)\n  set self.x = self.x + 1\nend')
SCRIPT_TIMER=$(NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="5:2" NOVA_SCENE_ATTACH="Crate 1" NOVA_SCENE_ENTITY="Player" NOVA_SCENE_SCRIPT_PICK=0 NOVA_SCENE_SCRIPT_SRC="$TIMER_SRC" NOVA_SCENE_TICKS=60 NOVA_SCENE_SHOT=target/script-timer.png ./target/nova/scene-gui)
echo "$SCRIPT_TIMER"
echo "$SCRIPT_TIMER" | grep -q "step=60"
echo "$SCRIPT_TIMER" | grep -q "position=4.00, 1.40, 1.00"
echo "$SCRIPT_TIMER" | grep -q "script_at=0"
echo "$SCRIPT_TIMER" | grep -q "script_lines=3"
echo "$SCRIPT_TIMER" | grep -q "script_ok=1"
echo "shell: Script view caret, selection, drag and undo behaved"
echo "shell: the Script view belonged to the scene and ran a timer signal"

# Syntax highlighting, completion and Vim mode (ENG-06.003). The same source is
# captured with colouring off and on, `se` shows a completion list that Tab
# completes into a compiling statement, and Vim NORMAL drives gg/x/dd/u.
SYNTAX_PLAIN=target/script-syntax-off.png
SYNTAX_COLOUR=target/script-syntax-on.png
NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="5:2" NOVA_SCENE_SYNTAX=0 NOVA_SCENE_SHOT="$SYNTAX_PLAIN" ./target/nova/scene-gui >/dev/null
NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="5:2" NOVA_SCENE_SHOT="$SYNTAX_COLOUR" ./target/nova/scene-gui >/dev/null
crop_view "$SYNTAX_PLAIN" target/script-syntax-off
crop_view "$SYNTAX_COLOUR" target/script-syntax-on
if cmp -s target/script-syntax-off.bmp target/script-syntax-on.bmp; then echo "shell: syntax highlighting drew the same pixels as plain text" >&2; exit 1; fi
SUGGEST_OUT=$(NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="5:2" NOVA_SCENE_SCRIPT="se" NOVA_SCENE_SHOT=target/script-suggest.png ./target/nova/scene-gui)
echo "$SUGGEST_OUT"
echo "$SUGGEST_OUT" | grep -q "script_ok=0"
echo "$SUGGEST_OUT" | grep -q "script_suggest=se"
SUGGEST_ACCEPT=$(NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="5:2" NOVA_SCENE_SCRIPT="se" NOVA_SCENE_VIM_KEYS="tab" NOVA_SCENE_SCRIPT_TYPE="speed = 1" NOVA_SCENE_SHOT=target/script-accept.png ./target/nova/scene-gui)
echo "$SUGGEST_ACCEPT"
echo "$SUGGEST_ACCEPT" | grep -q "script_ok=1"
echo "$SUGGEST_ACCEPT" | grep -q "script_line=16 script_col=13"
VIM_GG=$(NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="5:2" NOVA_SCENE_VIM=1 NOVA_SCENE_VIM_KEYS="g,g" NOVA_SCENE_SHOT=target/script-vim.png ./target/nova/scene-gui)
echo "$VIM_GG"
echo "$VIM_GG" | grep -q "script_vim=normal"
echo "$VIM_GG" | grep -q "script_line=0 script_col=0"
VIM_X=$(NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="5:2" NOVA_SCENE_VIM=1 NOVA_SCENE_VIM_KEYS="g,g,x" NOVA_SCENE_SHOT=target/script-vim-x.png ./target/nova/scene-gui)
echo "$VIM_X"
echo "$VIM_X" | grep -q "script_ok=0"
echo "$VIM_X" | grep -q "script_undo=1/1"
VIM_U=$(NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="5:2" NOVA_SCENE_VIM=1 NOVA_SCENE_VIM_KEYS="g,g,x,u" NOVA_SCENE_SHOT=target/script-vim-u.png ./target/nova/scene-gui)
echo "$VIM_U"
echo "$VIM_U" | grep -q "script_ok=1"
echo "$VIM_U" | grep -q "script_undo=0/1"
VIM_DD=$(NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="5:2" NOVA_SCENE_VIM=1 NOVA_SCENE_VIM_KEYS="g,g,d,d" NOVA_SCENE_SHOT=target/script-vim-dd.png ./target/nova/scene-gui)
echo "$VIM_DD"
echo "$VIM_DD" | grep -q "script_lines=16"
VIM_INSERT=$(NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="5:2" NOVA_SCENE_VIM=1 NOVA_SCENE_VIM_KEYS="g,g,i,#Z,esc" NOVA_SCENE_SHOT=target/script-vim-insert.png ./target/nova/scene-gui)
echo "$VIM_INSERT"
echo "$VIM_INSERT" | grep -q "script_vim=normal"
echo "$VIM_INSERT" | grep -q "script_ok=0"
echo "shell: syntax highlighting, completion and Vim mode behaved"

# Scenes are everything (ENG-04.011). Double-click (or right-click > Open
# Scene) opens any hierarchy row as its own scene tab with its components,
# Save Branch as Scene writes it through the same nova-scene format, and
# Instance Scene imports that file back into the current scene.
rm -rf scenes
OPEN_OUT=$(NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_DOUBLE=Player NOVA_SCENE_SHOT=target/scene-open-player.png ./target/nova/scene-gui)
echo "$OPEN_OUT"
echo "$OPEN_OUT" | grep -q "docs=2 active=1"
echo "$OPEN_OUT" | grep -q "scene=Player"
echo "$OPEN_OUT" | grep -q "scene_path=scenes/Player.nova"
echo "$OPEN_OUT" | grep -q "entities=1"
CTX_OUT=$(NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_CTX="Crate 1,0" NOVA_SCENE_SHOT=target/scene-ctx-open.png ./target/nova/scene-gui)
echo "$CTX_OUT"
echo "$CTX_OUT" | grep -q "docs=2 active=1"
echo "$CTX_OUT" | grep -q "scene=Crate 1"
BRANCH_OUT=$(NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_BRANCH=Player NOVA_SCENE_SHOT=target/scene-branch.png ./target/nova/scene-gui)
echo "$BRANCH_OUT"
[ -f scenes/Player.nova ] || { echo "shell: Save Branch as Scene wrote no file" >&2; exit 1; }
grep -q "^nova-scene 9$" scenes/Player.nova || { echo "shell: branch scene is not a nova-scene 9 file" >&2; exit 1; }
grep -q "^entity " scenes/Player.nova || { echo "shell: branch scene has no entity line" >&2; exit 1; }
INSTANCE_OUT=$(NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_INSTANCE=scenes/Player.nova NOVA_SCENE_SHOT=target/scene-instance.png ./target/nova/scene-gui)
echo "$INSTANCE_OUT"
echo "$INSTANCE_OUT" | grep -q "entities=8"
CTX_INSTANCE=$(NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_CTX="Player,2" NOVA_SCENE_SHOT=target/scene-ctx-instance.png ./target/nova/scene-gui)
echo "$CTX_INSTANCE"
echo "$CTX_INSTANCE" | grep -q "entities=8"
echo "shell: open/save/instance scene from any entity behaved"

# Prefab instances keep a live link back to the saved scene: Instance Scene
# records the copies and Update Prefabs re-reads the file. Rewriting the saved
# scale-x and refreshing must reach the instance, not just the file.
rm -rf scenes
PREFAB_OUT=$(NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_BRANCH=Player NOVA_SCENE_INSTANCE=scenes/Player.nova NOVA_SCENE_PREFAB_EDIT=131072 NOVA_SCENE_PREFAB_UPDATE=1 NOVA_SCENE_SHOT=target/scene-prefab.png ./target/nova/scene-gui)
echo "$PREFAB_OUT"
echo "$PREFAB_OUT" | grep -q "entities=8"
echo "$PREFAB_OUT" | grep -q "scale=2.00, 1.70, 0.80"
rm -rf scenes
echo "shell: a prefab file edit reached its instance"

# The link belongs to the document (ENG-04.014): reopen it in a fresh process
# and Update Prefabs still knows the prefab. The y edit on the copy is the
# override and must stay, while the untouched x follows the prefab file.
rm -rf scenes
PREFAB_SAVE=$(NOVA_SCENE_FILE=scenes/prefab.nova NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_BRANCH=Player NOVA_SCENE_INSTANCE=scenes/Player.nova NOVA_SCENE_PREFAB_OVERRIDE=196608 NOVA_SCENE_SAVE_AFTER=1 NOVA_SCENE_SHOT=target/prefab-save.png ./target/nova/scene-gui)
echo "$PREFAB_SAVE"
echo "$PREFAB_SAVE" | grep -q "entities=8"
echo "$PREFAB_SAVE" | grep -q "prefab=scenes/Player.nova"
echo "$PREFAB_SAVE" | grep -q "instance=2.00, 1.40, 1.00 scale=3.00, 3.00, 3.00"
grep -q "^nova-scene 9$" scenes/prefab.nova || { echo "shell: prefab scene file has no version 9 header" >&2; exit 1; }
grep -q "^prefab scenes/Player.nova 1 " scenes/prefab.nova || { echo "shell: saved scene kept no prefab link" >&2; exit 1; }
PREFAB_OPEN=$(NOVA_SCENE_FILE=scenes/prefab.nova NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="0:4" NOVA_SCENE_PREFAB_MOVE=65536 NOVA_SCENE_PREFAB_UPDATE=1 NOVA_SCENE_SHOT=target/prefab-open.png ./target/nova/scene-gui)
echo "$PREFAB_OPEN"
echo "$PREFAB_OPEN" | grep -q "prefabs=1"
echo "$PREFAB_OPEN" | grep -q "entities=8"
echo "$PREFAB_OPEN" | grep -q "instance=1.00, 1.40, 1.00 scale=3.00, 3.00, 3.00"
rm -rf scenes
echo "shell: prefab links and instance overrides survived save and reopen"

# A trigger area is collider kind 3 and the Inspector authors it: press the
# Collider row's Trigger chip, save, and reopen on the same entity as kind 3.
TRIGGER_SCENE=target/trigger-scene.nova
rm -f "$TRIGGER_SCENE"
TRIGGER_OUT=$(NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_SELECT=player NOVA_SCENE_COLLIDER_CLICK=3 NOVA_SCENE_SHOT=target/collider-trigger.png ./target/nova/scene-gui)
echo "$TRIGGER_OUT"
echo "$TRIGGER_OUT" | grep -q "collider_kind=3"
TRIGGER_SAVE=$(NOVA_SCENE_FILE="$TRIGGER_SCENE" NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_SELECT=player NOVA_SCENE_COLLIDER_CLICK=3 NOVA_SCENE_SAVE_AFTER=1 NOVA_SCENE_SHOT=target/collider-trigger-save.png ./target/nova/scene-gui)
echo "$TRIGGER_SAVE"
[ -f "$TRIGGER_SCENE" ] || { echo "shell: the trigger scene was not saved" >&2; exit 1; }
TRIGGER_OPEN=$(NOVA_SCENE_FILE="$TRIGGER_SCENE" NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="0:4" NOVA_SCENE_ENTITY=Player NOVA_SCENE_SHOT=target/collider-trigger-open.png ./target/nova/scene-gui)
echo "$TRIGGER_OPEN"
echo "$TRIGGER_OPEN" | grep -q "collider_kind=3"
echo "shell: the Inspector made a trigger area that survived save and reopen"

# Update Prefabs follows the saved scene beyond transforms: orientation,
# components (model, material, collider, camera) and the prefab's own scripts
# refresh, while position, velocity and scale keep per-instance edits.
rm -rf scenes
REFRESH_DOC=target/prefab-refresh.nova
rm -f "$REFRESH_DOC"
REFRESH_SEED=$(NOVA_SCENE_FILE="$REFRESH_DOC" NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_BRANCH=Player NOVA_SCENE_INSTANCE=scenes/Player.nova NOVA_SCENE_SAVE_AFTER=1 NOVA_SCENE_SHOT=target/prefab-refresh-seed.png ./target/nova/scene-gui)
echo "$REFRESH_SEED"
echo "$REFRESH_SEED" | grep -q "prefabs=1"
PREFAB_EDIT=$(NOVA_SCENE_FILE=scenes/Player.nova NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="0:4" NOVA_SCENE_ENTITY=Player NOVA_SCENE_MATERIAL=4 NOVA_SCENE_COLLIDER_CLICK=3 NOVA_SCENE_ATTACH=Player NOVA_SCENE_SAVE_AFTER=1 NOVA_SCENE_SHOT=target/prefab-refresh-edit.png ./target/nova/scene-gui)
echo "$PREFAB_EDIT"
echo "$PREFAB_EDIT" | grep -q "material=5"
echo "$PREFAB_EDIT" | grep -q "collider_kind=3"
REFRESH_OUT=$(NOVA_SCENE_FILE="$REFRESH_DOC" NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="0:4,1:4" NOVA_SCENE_SHOT=target/prefab-refresh.png ./target/nova/scene-gui)
echo "$REFRESH_OUT"
echo "$REFRESH_OUT" | grep -q "instance=0.00, 1.40, 1.00 scale=0.80, 1.70, 0.80 material=5 collider_kind=3 scripts=1"
rm -rf scenes
echo "shell: Update Prefabs refreshed components and scripts, keeping transform overrides"

# The drawer's Prefabs tab lists the document's links, Update All refreshes
# them and Unlink drops a link without deleting the entities it copied.
rm -rf scenes
PANEL_DOC=target/prefab-panel.nova
rm -f "$PANEL_DOC"
PANEL_SEED=$(NOVA_SCENE_FILE="$PANEL_DOC" NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_BRANCH=Player NOVA_SCENE_INSTANCE=scenes/Player.nova NOVA_SCENE_SAVE_AFTER=1 NOVA_SCENE_SHOT=target/prefab-panel-seed.png ./target/nova/scene-gui)
echo "$PANEL_SEED"
echo "$PANEL_SEED" | grep -q "prefabs=1"
PANEL_OUT=$(NOVA_SCENE_FILE="$PANEL_DOC" NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="0:4" NOVA_SCENE_PREFAB_PANEL=unlink:0 NOVA_SCENE_SAVE_AFTER=1 NOVA_SCENE_SHOT=target/prefab-panel.png ./target/nova/scene-gui)
echo "$PANEL_OUT"
echo "$PANEL_OUT" | grep -q "prefabs=0"
echo "$PANEL_OUT" | grep -q "entities=8"
if grep -q "^prefab " "$PANEL_DOC"; then echo "shell: unlink left a prefab line in the document" >&2; exit 1; fi
PANEL_OPEN=$(NOVA_SCENE_FILE="$PANEL_DOC" NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="0:4" NOVA_SCENE_SHOT=target/prefab-panel-open.png ./target/nova/scene-gui)
echo "$PANEL_OPEN"
echo "$PANEL_OPEN" | grep -q "prefabs=0"
rm -rf scenes
echo "shell: the Prefabs panel unlinked a link without deleting its entities"

# The object explorer over the viewport lists the scene's objects, and a click
# selects that row independently of the hierarchy.
EXPLORER_OUT=$(NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_SELECT=player NOVA_SCENE_EXPLORER=1 NOVA_SCENE_SHOT=target/explorer.png ./target/nova/scene-gui)
echo "$EXPLORER_OUT"
echo "$EXPLORER_OUT" | grep -q "selected=1:1"
echo "shell: the object explorer selected by row"

# Tile painting: B arms the brush in the 2D workspace. The palette's Crate chip
# is a real hit test, and a painted cell is a 1 m collider tile with that
# sprite, saved as ordinary entities.
PAINT_OUT=$(NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="0:1" NOVA_SCENE_PAINT="paint;palette=1;0,0;1,0" NOVA_SCENE_SHOT=target/paint.png ./target/nova/scene-gui)
echo "$PAINT_OUT"
echo "$PAINT_OUT" | grep -q "entities=10"
echo "$PAINT_OUT" | grep -q "colliders=10"
echo "$PAINT_OUT" | grep -q "sprites=10"
echo "$PAINT_OUT" | grep -q "dim=2d"
echo "$PAINT_OUT" | grep -q "paint=1"
echo "$PAINT_OUT" | grep -q "brush=crate tiles=2 tile_sprite=4"
echo "shell: the tile palette painted crate tiles into the 2D grid"
# The Erase chip is the fourth palette entry: after two crate tiles it deletes
# only the cell under the pointer and leaves the other tile standing.
PAINT_ERASE=$(NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="0:1" NOVA_SCENE_PAINT="paint;palette=1;0,0;1,0;palette=3;0,0" NOVA_SCENE_SHOT=target/paint-erase.png ./target/nova/scene-gui)
echo "$PAINT_ERASE"
echo "$PAINT_ERASE" | grep -q "brush=erase tiles=1"
echo "$PAINT_ERASE" | grep -q "entities=9"
echo "$PAINT_ERASE" | grep -q "colliders=9"
echo "shell: the erase brush removed one tile and kept the other"
rm -rf scenes

# The script component is scene data: Save writes a version 6 script block and
# Open rebuilds an attached, compiled component on the same entity.
SCRIPT_SCENE=target/script-scene.nova
rm -f "$SCRIPT_SCENE"
SCRIPT_SAVE=$(NOVA_SCENE_FILE="$SCRIPT_SCENE" NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="5:2,0:3" NOVA_SCENE_SHOT=target/script-save.png ./target/nova/scene-gui)
echo "$SCRIPT_SAVE"
[ -f "$SCRIPT_SCENE" ] || { echo "shell: Save did not write $SCRIPT_SCENE" >&2; exit 1; }
grep -q "^nova-scene 9$" "$SCRIPT_SCENE" || { echo "shell: script scene has no version 9 header" >&2; exit 1; }
grep -q "^script .* begin$" "$SCRIPT_SCENE" || { echo "shell: script scene has no script block" >&2; exit 1; }
grep -q "on _physics_process(delta)" "$SCRIPT_SCENE" || { echo "shell: script block lost its lifecycle header" >&2; exit 1; }
grep -q "^script end$" "$SCRIPT_SCENE" || { echo "shell: script block is not terminated" >&2; exit 1; }
SCRIPT_OPEN=$(NOVA_SCENE_FILE="$SCRIPT_SCENE" NOVA_SCENE_LAYOUT="$TAB_LAYOUT" NOVA_SCENE_MENU="0:4" NOVA_SCENE_SHOT=target/script-open.png ./target/nova/scene-gui)
echo "$SCRIPT_OPEN"
echo "$SCRIPT_OPEN" | grep -q "script=attached script_ok=1"
echo "$SCRIPT_OPEN" | grep -q "entities=7"
echo "shell: NovaScript component survived save and reopen"

# A Blender pipeline starts with modelled objects: the showcase scene draws
# three imported OBJ models with authored materials, not the built-in boxes and
# composed shapes.
SHOWCASE_LAYOUT=target/showcase-layout.txt
printf 'version=1\nleft=252\nright=304\ndrawer=196\nhierarchy=1\ninspector=1\ndrawer_open=1\n' > "$SHOWCASE_LAYOUT"
SHOWCASE_SHOT=target/showcase.png
SHOWCASE_OUT=$(NOVA_SCENE_SHOWCASE=1 NOVA_SCENE_LAYOUT="$SHOWCASE_LAYOUT" NOVA_SCENE_SHOT="$SHOWCASE_SHOT" ./target/nova/scene-gui)
echo "$SHOWCASE_OUT"
echo "$SHOWCASE_OUT" | grep -q "meshes=3 mesh_assets=3 model=builtin:player.obj material=0"
echo "$SHOWCASE_OUT" | grep -q "scene=Blender Showcase"
# The imported player carries its OBJ part colours with material 0 (auto): the
# blue shirt and the wood boots come from `usemtl blue` / `usemtl wood` in the
# model, not from the entity. The crate beside it is the built-in shape.
expect_pixel_in "$SHOWCASE_SHOT" 1360 740 14 40 67 "showcase-player-shirt"
expect_pixel_in "$SHOWCASE_SHOT" 1360 890 42 27 13 "showcase-player-boots"
expect_pixel_in "$SHOWCASE_SHOT" 1560 1010 90 58 27 "showcase-crate-wood"
echo "shell: the showcase drew three imported OBJ models with per-part colours"

# The Inspector material swatches retexture the imported model: the same torso
# pixel turns red when the red swatch is pressed.
SHOWCASE_RED=target/showcase-red.png
RED_OUT=$(NOVA_SCENE_SHOWCASE=1 NOVA_SCENE_MATERIAL_CLICK=4 NOVA_SCENE_LAYOUT="$SHOWCASE_LAYOUT" NOVA_SCENE_SHOT="$SHOWCASE_RED" ./target/nova/scene-gui)
echo "$RED_OUT"
echo "$RED_OUT" | grep -q "material=5"
expect_pixel_in "$SHOWCASE_RED" 1360 740 58 17 13 "showcase-player-red"
# An authored material overrides every part, boots included.
expect_pixel_in "$SHOWCASE_RED" 1360 890 58 17 13 "showcase-player-red-boots"
echo "shell: the Inspector material swatch retextured the model"

# The Model row takes a path, the loader parses it and the scene file keeps the
# path and the material, so Open rebuilds the same object.
MODEL_SCENE=target/model-scene.nova
rm -f "$MODEL_SCENE" assets/models/camera.obj.novamesh
MODEL_OUT=$(NOVA_SCENE_FILE="$MODEL_SCENE" NOVA_SCENE_LAYOUT="$SHOWCASE_LAYOUT" NOVA_SCENE_ENTITY=Player NOVA_SCENE_EDIT=model NOVA_SCENE_TEXT="assets/models/camera.obj" NOVA_SCENE_MATERIAL_CLICK=3 NOVA_SCENE_SAVE_AFTER=1 NOVA_SCENE_SHOT=target/model-import.png ./target/nova/scene-gui)
echo "$MODEL_OUT"
echo "$MODEL_OUT" | grep -q "mesh_assets=1 model=assets/models/camera.obj"
echo "$MODEL_OUT" | grep -q "material=4"
grep -q "^nova-scene 9$" "$MODEL_SCENE"
awk '$1 == "entity" { print $21, $22 }' "$MODEL_SCENE" | grep -q "4 assets/models/camera.obj"
# The first parse wrote a `nova-mesh 1` cache beside the OBJ, with the bounds
# and per-corner normals the renderer uses.
CAM_BYTES=$(wc -c < assets/models/camera.obj | tr -d ' ')
[ -f assets/models/camera.obj.novamesh ] || { echo "shell: OBJ import wrote no mesh cache" >&2; exit 1; }
grep -q "^nova-mesh 1$" assets/models/camera.obj.novamesh
grep -q "^bounds " assets/models/camera.obj.novamesh
MODEL_OPEN=$(NOVA_SCENE_FILE="$MODEL_SCENE" NOVA_SCENE_LAYOUT="$SHOWCASE_LAYOUT" NOVA_SCENE_ENTITY=Player NOVA_SCENE_MENU="0:4" NOVA_SCENE_SHOT=target/model-open.png ./target/nova/scene-gui)
echo "$MODEL_OPEN"
echo "$MODEL_OPEN" | grep -q "mesh_assets=1 model=assets/models/camera.obj material=4"
# A cached mesh reports the source file's byte length; a fresh OBJ parse
# reports 0, so this proves the reopen used the cache.
echo "$MODEL_OPEN" | grep -q "mesh_source=$CAM_BYTES"
echo "shell: an OBJ path typed into the Model row survived save and reopen through its nova-mesh cache"

# A picked file can live under a path with spaces: the scene token stores them
# as %20, and the loader and the Inspector show the real path again.
mkdir -p target/models
cp assets/models/player.obj "target/models/player wide.obj"
SPACE_SCENE=target/space-scene.nova
rm -f "$SPACE_SCENE"
SPACE_OUT=$(NOVA_SCENE_FILE="$SPACE_SCENE" NOVA_SCENE_LAYOUT="$SHOWCASE_LAYOUT" NOVA_SCENE_ENTITY=Player NOVA_SCENE_EDIT=model NOVA_SCENE_TEXT="target/models/player wide.obj" NOVA_SCENE_SAVE_AFTER=1 NOVA_SCENE_SHOT=target/space-import.png ./target/nova/scene-gui)
echo "$SPACE_OUT"
echo "$SPACE_OUT" | grep -q "model=target/models/player wide.obj"
grep -q "target/models/player%20wide.obj" "$SPACE_SCENE"
SPACE_OPEN=$(NOVA_SCENE_FILE="$SPACE_SCENE" NOVA_SCENE_LAYOUT="$SHOWCASE_LAYOUT" NOVA_SCENE_MENU="0:4" NOVA_SCENE_SHOT=target/space-open.png ./target/nova/scene-gui)
echo "$SPACE_OPEN"
echo "$SPACE_OPEN" | grep -q "mesh_assets=1 model=target/models/player wide.obj"
echo "shell: a model path with spaces survived save and reopen"

# Assets > Import OBJ… uses the native picker. The probe answers it without a
# human, and cancel leaves the current model alone.
PICK_OUT=$(NOVA_GUI_OPEN_PANEL_PROBE=assets/models/lamp.obj NOVA_SCENE_SHOWCASE=1 NOVA_SCENE_LAYOUT="$SHOWCASE_LAYOUT" NOVA_SCENE_MENU="2:4" NOVA_SCENE_SHOT=target/pick-import.png ./target/nova/scene-gui)
echo "$PICK_OUT"
echo "$PICK_OUT" | grep -q "mesh_assets=4 model=assets/models/lamp.obj"
PICK_CANCEL=$(NOVA_GUI_OPEN_PANEL_PROBE=cancel NOVA_SCENE_SHOWCASE=1 NOVA_SCENE_LAYOUT="$SHOWCASE_LAYOUT" NOVA_SCENE_MENU="2:4" NOVA_SCENE_SHOT=target/pick-cancel.png ./target/nova/scene-gui)
echo "$PICK_CANCEL"
echo "$PICK_CANCEL" | grep -q "mesh_assets=3 model=builtin:player.obj"
echo "shell: Assets > Import OBJ used the native picker"

# Component > Fit Mesh Collider sizes a static body from the model's bounds
# (the player spans 0.80 x 1.72 x 0.47 m) instead of the entity scale, and the
# authored box is scene data.
COLLIDER_SCENE=target/collider-scene.nova
rm -f "$COLLIDER_SCENE"
COLLIDER_OUT=$(NOVA_SCENE_SHOWCASE=1 NOVA_SCENE_LAYOUT="$SHOWCASE_LAYOUT" NOVA_SCENE_MENU="5:4" NOVA_SCENE_FILE="$COLLIDER_SCENE" NOVA_SCENE_SAVE_AFTER=1 NOVA_SCENE_SHOT=target/mesh-collider.png ./target/nova/scene-gui)
echo "$COLLIDER_OUT"
echo "$COLLIDER_OUT" | grep -q "mesh_bounds=0.40, 0.86, 0.24"
echo "$COLLIDER_OUT" | grep -q "collider_box=0.40, 0.86"
# The player is modelled standing on Y 0, so its box centre is 0.86 above the
# entity origin: the body follows the geometry instead of the origin.
echo "$COLLIDER_OUT" | grep -q "collider_offset=0.00, 0.86"
grep -q "^nova-scene 9$" "$COLLIDER_SCENE"
awk '$1 == "entity" && NF == 27 && $24 > 0 && $25 > 0 && $27 > 0 { found = 1 } END { exit found ? 0 : 1 }' "$COLLIDER_SCENE"
COLLIDER_OPEN=$(NOVA_SCENE_FILE="$COLLIDER_SCENE" NOVA_SCENE_LAYOUT="$SHOWCASE_LAYOUT" NOVA_SCENE_MENU="0:4" NOVA_SCENE_ENTITY=Player NOVA_SCENE_SHOT=target/mesh-collider-open.png ./target/nova/scene-gui)
echo "$COLLIDER_OPEN"
echo "$COLLIDER_OPEN" | grep -q "collider_box=0.40, 0.86"
echo "$COLLIDER_OPEN" | grep -q "collider_offset=0.00, 0.86"
# A fitted collider on a 3D prop must not make Open switch to the 2D workspace.
echo "$COLLIDER_OPEN" | grep -q "dim=3d"
# The box is authored in the model's metres, so scaling the entity scales the
# body with the drawn model instead of leaving the fitted box behind.
COLLIDER_SCALED=$(NOVA_SCENE_SHOWCASE=1 NOVA_SCENE_LAYOUT="$SHOWCASE_LAYOUT" NOVA_SCENE_ENTITY=Player NOVA_SCENE_EDIT=scale NOVA_SCENE_TEXT="2, 2, 1" NOVA_SCENE_MENU="5:4" NOVA_SCENE_SHOT=target/mesh-collider-scaled.png ./target/nova/scene-gui)
echo "$COLLIDER_SCALED"
echo "$COLLIDER_SCALED" | grep -q "scale=2.00, 2.00, 1.00"
echo "$COLLIDER_SCALED" | grep -q "collider_box=0.40, 0.86"
echo "$COLLIDER_SCALED" | grep -q "collider_half=0.80, 1.72"
echo "shell: a scaled model kept its fitted collider fitted to the drawn size"

# `on contact` must use the same boxes as the sweep. The probe body sits at the
# fitted model's bounds centre, 0.86 m above the entity origin, which a plain
# scale-sized box around that origin never reaches: the script only runs when
# the pair is measured as physics measures it.
CONTACT_OUT=$(NOVA_SCENE_SHOWCASE=1 NOVA_SCENE_LAYOUT="$SHOWCASE_LAYOUT" NOVA_SCENE_ENTITY=Player NOVA_SCENE_MENU="5:4" NOVA_SCENE_CONTACT=1 NOVA_SCENE_TICKS=1 NOVA_SCENE_SHOT=target/contact.png ./target/nova/scene-gui)
echo "$CONTACT_OUT"
echo "$CONTACT_OUT" | grep -q "contacts=1"
echo "$CONTACT_OUT" | grep -q "collider_offset=0.00, 0.00"
echo "$CONTACT_OUT" | grep -q "position=0.00, 0.86, 9.00"
echo "shell: on contact saw the fitted collider box and ran its script"

# `on contact begin` and `on contact end` are the edges of a pair. The probe
# enters once (z 0 -> 1), a tick body moves it out at step 4, the exit fires
# once (y 0.86 -> 1.86), and the pair is gone by the capture, so a per-tick
# signal would leave a different position and no exit.
CONTACT_EDGE_OUT=$(NOVA_SCENE_SHOWCASE=1 NOVA_SCENE_LAYOUT="$SHOWCASE_LAYOUT" NOVA_SCENE_ENTITY=Player NOVA_SCENE_MENU="5:4" NOVA_SCENE_CONTACT=2 NOVA_SCENE_TICKS=8 NOVA_SCENE_SHOT=target/contact-edge.png ./target/nova/scene-gui)
echo "$CONTACT_EDGE_OUT"
echo "$CONTACT_EDGE_OUT" | grep -q "contacts=0"
echo "$CONTACT_EDGE_OUT" | grep -q "position=30.00, 1.86, 1.00"
echo "shell: on contact begin/end fired once each and the pair ended"

# An area is a trigger volume, not a body: the runner crosses it with no sweep
# response, `on area entered` fires once (z 1 -> 2) and `on area exited` once
# (y 1 -> 2), and the pair is gone by the capture. `contacts=0` proves the same
# overlap never reached a solid-contact handler.
AREA_OUT=$(NOVA_SCENE_SHOWCASE=1 NOVA_SCENE_LAYOUT="$SHOWCASE_LAYOUT" NOVA_SCENE_AREA=1 NOVA_SCENE_TICKS=100 NOVA_SCENE_SHOT=target/area.png ./target/nova/scene-gui)
echo "$AREA_OUT"
echo "$AREA_OUT" | grep -q "areas=0"
echo "$AREA_OUT" | grep -q "contacts=0"
echo "$AREA_OUT" | grep -q "position=20.00, 2.00, 2.00"
echo "shell: on area entered/exited fired once each and the area never blocked"

# The showcase's builtin models travel in the binary, so they also survive a
# save/open cycle without the asset directory.
SHOWCASE_SCENE=target/showcase-scene.nova
rm -f "$SHOWCASE_SCENE"
NOVA_SCENE_FILE="$SHOWCASE_SCENE" NOVA_SCENE_SHOWCASE=1 NOVA_SCENE_LAYOUT="$SHOWCASE_LAYOUT" NOVA_SCENE_SAVE_AFTER=1 NOVA_SCENE_SHOT=target/showcase-save.png ./target/nova/scene-gui >/dev/null
grep -q "builtin:player.obj" "$SHOWCASE_SCENE"
SHOWCASE_OPEN=$(NOVA_SCENE_FILE="$SHOWCASE_SCENE" NOVA_SCENE_LAYOUT="$SHOWCASE_LAYOUT" NOVA_SCENE_MENU="0:4" NOVA_SCENE_SHOT=target/showcase-open.png ./target/nova/scene-gui)
echo "$SHOWCASE_OPEN"
echo "$SHOWCASE_OPEN" | grep -q "meshes=3 mesh_assets=3"
echo "shell: builtin models survived save and reopen"

# The live path reuses the same frame targets for several frames; it must not
# crash or lose the viewport after the capture path returns.
LIVE=$(NOVA_SCENE_LAYOUT="$LAYOUT" NOVA_SCENE_FRAMES=5 ./target/nova/scene-gui)
echo "$LIVE"
echo "$LIVE" | grep -q "live=stopped frames=5 viewport=metal"

echo "shell: 13 panel checks, toolbar/menu/drag, Scene camera, Game camera, gizmo, group undo, 2D workspace, tilemap/collision, sprite atlas, layout, scene save/open, camera component, scene tabs, NovaScript, script-editor, syntax/completion/Vim, imported models with per-part colours and smooth normals, the nova-mesh cache, OBJ picker, mesh colliders, contact edges, trigger areas, prefab links, the collider Inspector row, component/script refresh, the Prefabs panel, the tile palette and the erase brush checks passed"
