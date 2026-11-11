#!/usr/bin/env bash
# Offline checks for the per-screen controller guide (no Thor, no Wayland).
# Renders at each panel's real pixel size (1920×1080 and 1240×1080, scale 2.5)
# and fails if any ink leaves the canvas.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
SRC=$ROOT/src
LIB=$SRC/usr/lib/omarchy-thor
BIN=$SRC/usr/bin
L1=$SRC/usr/share/omarchy-thor/hypr/thor-l1.lua
SYNC=$SRC/usr/bin/omarchy-thor-sync
MENU=$SRC/usr/share/omarchy-thor/menu.jsonc
export PYTHONPATH=$LIB
export PATH="$BIN:$PATH"
fail=0
ok() { echo "  [OK]   $*"; }
bad() { echo "  [FAIL] $*"; fail=1; }

echo "=== syntax ==="
python3 -m py_compile "$LIB/controls_table.py" "$LIB/guide_draw.py" "$LIB/screens.py" \
  && ok "py_compile controls_table/guide_draw/screens" || bad "py_compile lib"
python3 -m py_compile "$BIN/thor-guide" && ok "py_compile thor-guide" || bad "py_compile thor-guide"
python3 -m py_compile "$SRC/usr/bin/thor-panel-ui" && ok "py_compile thor-panel-ui" || bad "thor-panel-ui"
bash -n "$BIN/thor-button-guide" && ok "bash -n thor-button-guide" || bad "thor-button-guide"
bash -n "$BIN/thor-l1-legend" && ok "bash -n thor-l1-legend" || bad "thor-l1-legend"
bash -n "$BIN/thor-guide-hint" && ok "bash -n thor-guide-hint" || bad "thor-guide-hint"
if command -v lua >/dev/null 2>&1; then
  lua -e "assert(loadfile('$L1'))" && ok "lua loadfile thor-l1.lua" || bad "lua loadfile thor-l1.lua"
elif command -v luac >/dev/null 2>&1; then
  luac -p "$L1" && ok "luac -p thor-l1.lua" || bad "luac -p thor-l1.lua"
fi

echo "=== screen geometry (thor.lua scale 2.5) ==="
python3 - <<'PY' && ok "logical sizes 768x432 / 496x432 and 48dp floors" || bad "geometry"
from controls_table import TOP, BOTTOM, SCALE, TOP_TAP_48DP, BOTTOM_TAP_48DP, TOP_TAP_9MM, BOTTOM_TAP_9MM
assert SCALE == 2.5
assert TOP["px"] == (1920, 1080) and TOP["logical"] == (768, 432)
assert BOTTOM["px"] == (1240, 1080) and BOTTOM["logical"] == (496, 432)
assert TOP["px"][0] / SCALE == TOP["logical"][0]
assert BOTTOM["px"][0] / SCALE == BOTTOM["logical"][0]
assert 43 <= TOP_TAP_48DP <= 46, TOP_TAP_48DP
assert 49 <= BOTTOM_TAP_48DP <= 52, BOTTOM_TAP_48DP
assert TOP_TAP_9MM > TOP_TAP_48DP
assert BOTTOM_TAP_9MM > BOTTOM_TAP_48DP
print(f"         48dp logical top={TOP_TAP_48DP:.1f} bottom={BOTTOM_TAP_48DP:.1f}")
print(f"         9mm logical top={TOP_TAP_9MM:.1f} bottom={BOTTOM_TAP_9MM:.1f}")
PY

echo "=== placement policy ==="
python3 - <<'PY' && ok "guide prefers DSI-2/DSI-1; remap prefers focused if wide" || bad "placement"
from screens import pick_guide_outputs, pick_app_output, MIN_APP_LOGICAL_W
both = [
    {"name": "DSI-2", "logical_w": 768, "logical_h": 432, "focused": True, "disabled": False},
    {"name": "DSI-1", "logical_w": 496, "logical_h": 432, "focused": False, "disabled": False},
    {"name": "DP-1", "logical_w": 1920, "logical_h": 1080, "focused": False, "disabled": False},
]
top, bot = pick_guide_outputs(both)
assert (top, bot) == ("DSI-2", "DSI-1"), (top, bot)
# External focused: guide still stays on Thor panels.
both[0]["focused"] = False
both[2]["focused"] = True
top, bot = pick_guide_outputs(both)
assert (top, bot) == ("DSI-2", "DSI-1"), (top, bot)
# Remap launched from DP-1 (wide) stays there; from DSI-1 (narrow) goes to DSI-2.
assert pick_app_output(both, focused="DP-1") == "DP-1"
assert pick_app_output(both, focused="DSI-1") == "DSI-2"
assert pick_app_output(both, focused="DSI-2") == "DSI-2"
assert MIN_APP_LOGICAL_W == 768
# Lid closed, only DP-1: both UIs move there.
ext = [{"name": "DP-1", "logical_w": 1920, "logical_h": 1080, "focused": True, "disabled": False}]
top, bot = pick_guide_outputs(ext)
assert top == "DP-1" and bot == "DP-1"
assert pick_app_output(ext, focused="DP-1") == "DP-1"
PY

echo "=== overlay does not steal focus ==="
grep -q 'focusmonitor' "$BIN/thor-l1-legend" && bad "thor-l1-legend still focuses a monitor" \
  || ok "thor-l1-legend does not focusmonitor"
grep -q 'KeyboardMode.NONE' "$BIN/thor-guide" && ok "thor-guide keyboard mode none" \
  || bad "thor-guide missing KeyboardMode.NONE"
grep -q 'thor-guide show-l1' "$BIN/thor-l1-legend" && ok "L1 legend calls thor-guide show-l1" \
  || bad "L1 legend not wired to overlay"
grep -q 'namespace = "^thor-guide$"' "$SRC/usr/share/omarchy-thor/hypr/thor.lua" \
  && ok "thor.lua layer_rule for thor-guide" || bad "missing thor-guide layer_rule"

echo "=== Home / Y / L1 swaps match the table ==="
grep -q 'o.bind("XF86Launch8"' "$SYNC" && grep -q 'thor-guide toggle' "$SYNC" \
  && grep -q 'locked = true' "$SYNC" \
  && ok "Home XF86Launch8 -> thor-guide toggle bindl" || bad "Home bind"
grep -q 'o.bind("XF86Launch9"' "$SYNC" && grep -q 'thor-osk toggle' "$SYNC" \
  && grep -q '{ locked = true }' "$SYNC" \
  && ok "Y XF86Launch9 -> thor-osk toggle bindl (locked+unlocked)" || bad "Y OSK bind"
if grep -q 'omarchy-hyprland-session-locked && thor-osk show' "$SYNC"; then
  bad "Y still gated on session-locked (should be one unlocked+locked toggle)"
else
  ok "Y is a single toggle, not lock-only"
fi
if grep -q '"Select", "close window"' "$L1"; then ok "L1+Select = close window"; else bad "L1+Select not close"; fi
if grep -q '"A",      "toggle floating"' "$L1"; then ok "L1+A / L1+L2 = toggle floating"; else bad "L1+A not float"; fi
if grep -q '"Start",  "power menu"' "$L1"; then ok "L1+Start = power menu"; else bad "L1+Start not power"; fi
python3 - "$L1" <<'PY' && ok "every L1_BINDS key+action appears in thor-l1.lua LAYER" || bad "LAYER vs table drift"
from pathlib import Path
import sys
from controls_table import L1_BINDS, DESKTOP_BINDS
lua = Path(sys.argv[1]).read_text(encoding="utf-8")
missing = []
for key, action in L1_BINDS:
    if key not in lua or action not in lua:
        missing.append(f"{key} / {action}")
if missing:
    raise SystemExit("missing: " + "; ".join(missing))
print(f"         {len(L1_BINDS)} L1 binds, {len(DESKTOP_BINDS)} desktop binds")
PY

echo "=== text guide is generated from the same table ==="
out=$("$BIN/thor-guide" --text)
printf '%s\n' "$out" | grep -q 'on-screen keyboard' && ok "--text lists OSK" || bad "--text OSK"
printf '%s\n' "$out" | grep -q 'InputPlumber remap only' && ok "--text IP remap wording" || bad "--text IP"
printf '%s\n' "$out" | grep -q 'AYN key' && ok "--text AYN key" || bad "--text AYN"
printf '%s\n' "$out" | grep -qi 'control panel' && ok "--text control panel" || bad "--text panel"
l1=$("$BIN/thor-guide" --l1-show)
printf '%s\n' "$l1" | grep -qi 'fullscreen' && ok "--l1-show fullscreen" || bad "--l1-show fullscreen"
printf '%s\n' "$l1" | grep -qi 'close window' && ok "--l1-show close window" || bad "--l1-show close"
printf '%s\n' "$l1" | grep -qi 'power menu' && ok "--l1-show power menu" || bad "--l1-show power"
printf '%s\n' "$l1" | grep -qi 'float window' && ok "--l1-show float" || bad "--l1-show float"
"$BIN/thor-button-guide" --text | grep -q 'Home' && ok "wrapper --text works" || bad "wrapper --text"

echo "=== menu / panel / hint ==="
grep -q '"controller-guide"' "$MENU" && grep -q 'Controller guide' "$MENU" \
  && ok "top-level Controller guide menu entry" || bad "menu top-level guide"
grep -q 'thor-guide toggle' "$MENU" && ok "menu action is thor-guide toggle" || bad "menu action"
grep -q '("Guide", on_guide)' "$SRC/usr/bin/thor-panel-ui" && ok "panel shortcut strip has Guide" \
  || bad "panel missing Guide"
grep -q 'thor-guide-hint' "$SRC/usr/share/omarchy-thor/hooks/post-boot.d/50-omarchy-thor" \
  && ok "post-boot runs thor-guide-hint" || bad "post-boot missing hint"
grep -q 'thor-guide show' "$SRC/usr/bin/thor-firstboot-password" \
  && ok "firstboot opens the guide once" || bad "firstboot missing guide"

echo "=== overflow + screenshots at actual panel pixels ==="
shot=$(mktemp -d)
if "$BIN/thor-guide" --check-overflow; then
  ok "no overflow on either layout"
else
  bad "overflow"
fi
if "$BIN/thor-guide" --screenshot "$shot"; then
  python3 - "$shot" <<'PY' && ok "PNG pixel sizes are 1920x1080 and 1240x1080" || bad "PNG size"
import struct, sys, zlib
from pathlib import Path
def png_size(p):
    data = Path(p).read_bytes()
    assert data[:8] == b"\x89PNG\r\n\x1a\n"
    # IHDR is the first chunk
    length = struct.unpack(">I", data[8:12])[0]
    assert data[12:16] == b"IHDR"
    w, h = struct.unpack(">II", data[16:24])
    return w, h
top = png_size(sys.argv[1] + "/legend-top.png")
bot = png_size(sys.argv[1] + "/legend-bottom.png")
print(f"         top {top[0]}x{top[1]}  bottom {bot[0]}x{bot[1]}")
assert top == (1920, 1080), top
assert bot == (1240, 1080), bot
PY
else
  bad "screenshot"
fi
rm -rf "$shot"

echo "=== Nintendo letters in remap wizard ==="
grep -q 'A) echo East' "$SRC/usr/bin/thor-remap-menu" \
  && grep -q 'B) echo South' "$SRC/usr/bin/thor-remap-menu" \
  && grep -q 'X) echo North' "$SRC/usr/bin/thor-remap-menu" \
  && grep -q 'Y) echo West' "$SRC/usr/bin/thor-remap-menu" \
  && ok "thor-remap-menu letters are Nintendo-style" || bad "remap menu still Xbox letters"

echo
if (( fail )); then echo "FAILED"; exit 1; fi
echo "all controller-guide offline checks passed"
