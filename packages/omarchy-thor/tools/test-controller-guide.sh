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

echo "=== screen geometry (thor.lua scale 2.5; hyprctl is unrotated m_pixelSize) ==="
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

python3 - <<'PY' && ok "odd transform swaps unrotated hyprctl mode before scale" || bad "transform swap"
from screens import logical_size_from_monitor, resolve_surface_size
# Hyprland 0.56 JSON width/height = m_pixelSize (unrotated mode).
assert logical_size_from_monitor({"width": 1080, "height": 1920, "transform": 3, "scale": 2.5}) == (768, 432)
assert logical_size_from_monitor({"width": 1080, "height": 1240, "transform": 3, "scale": 2.5}) == (496, 432)
# The bug: divide first, skip the swap → portrait 432×768 / 432×496.
assert logical_size_from_monitor({"width": 1080, "height": 1920, "transform": 3, "scale": 2.5}) != (432, 768)
assert logical_size_from_monitor({"width": 1080, "height": 1240, "transform": 3, "scale": 2.5}) != (432, 496)
# Already-logical, including a portrait leftover that must be swapped.
assert logical_size_from_monitor({"width": 768, "height": 432, "transform": 3, "scale": 2.5}) == (768, 432)
assert logical_size_from_monitor({"width": 432, "height": 768, "transform": 3, "scale": 2.5}) == (768, 432)
assert logical_size_from_monitor({"width": 496, "height": 432, "transform": 3, "scale": 2.5}) == (496, 432)
assert logical_size_from_monitor({"width": 432, "height": 496, "transform": 3, "scale": 2.5}) == (496, 432)
# thorch-display-setup scale 2.
assert logical_size_from_monitor({"width": 1080, "height": 1920, "transform": 3, "scale": 2}) == (960, 540)
assert logical_size_from_monitor({"width": 1080, "height": 1240, "transform": 3, "scale": 2}) == (620, 540)
# External, transform 0.
assert logical_size_from_monitor({"width": 1920, "height": 1080, "transform": 0, "scale": 1}) == (1920, 1080)
# GdkMonitor reports the same pair swapped: keep compositor orientation.
assert resolve_surface_size((768, 432), (432, 768)) == (768, 432)
assert resolve_surface_size((496, 432), (432, 496)) == (496, 432)
# Taller GDK box is clamped so the surface cannot spill onto the other panel.
assert resolve_surface_size((768, 432), (768, 800)) == (768, 432)
print("         unrotated 1080x1920 @2.5 t=3 -> 768x432 (not 432x768)")
PY

echo "=== placement policy ==="
python3 - <<'PY' && ok "guide prefers DSI-2/DSI-1; remap follows focused including DSI-1" || bad "placement"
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
# Remap follows the focused/launch screen, including narrow DSI-1 (own layout).
assert pick_app_output(both, focused="DP-1") == "DP-1"
assert pick_app_output(both, focused="DSI-1") == "DSI-1"
assert pick_app_output(both, focused="DSI-2") == "DSI-2"
assert pick_app_output(both, focused="DSI-1", forced="DSI-2") == "DSI-2"
assert MIN_APP_LOGICAL_W == 0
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
grep -q 'namespace = "^thor-guide"' "$SRC/usr/share/omarchy-thor/hypr/thor.lua" \
  && ok "thor.lua layer_rule for thor-guide" || bad "missing thor-guide layer_rule"
grep -q 'set_monitor' "$BIN/thor-guide" && ok "thor-guide binds gtk_layer_set_monitor" \
  || bad "thor-guide missing set_monitor"
grep -q 'Edge.BOTTOM, False' "$BIN/thor-guide" && ok "unbound surface does not stretch top+bottom" \
  || bad "thor-guide still anchors all four edges before bind"
grep -q 'paint(cr, k, theme, size=' "$BIN/thor-guide" && ok "overlay paints at the output size" \
  || bad "overlay still paints a hardcoded 768x432"
grep -q 'cr.clip()' "$BIN/thor-guide" && ok "overlay cairo-clips to the output" \
  || bad "overlay missing clip"
grep -q 'attach_output_bind' "$BIN/thor-guide" && grep -q 'attach_output_bind' "$BIN/thor-controls" \
  && ok "guide and remap retry bind via attach_output_bind" \
  || bad "missing attach_output_bind"
grep -q 'monitor-bind.log' "$LIB/screens.py" && grep -q 'THOR_MONITOR_DEBUG' "$LIB/screens.py" \
  && ok "bind log under omarchy-thor/monitor-bind.log" || bad "missing bind log"
grep -q 'refusing-focused-fallback' "$LIB/screens.py" \
  && ok "never falls back to the focused output" || bad "missing focused-fallback refusal"
grep -q 'items-changed' "$LIB/screens.py" && ok "watches Gdk ListModel items-changed" \
  || bad "missing items-changed"
grep -q 'ORIGIN_X_SLACK = 180' "$LIB/screens.py" && ok "origin x slack covers DSI-1 x=136" \
  || bad "origin slack still ±16"

echo "=== GDK monitor match never uses focused/first ==="
python3 - <<'PY' && ok "None connector, x=0 vs 136, physical 1240x1080, late empty list" || bad "gdk match"
import os
from pathlib import Path
os.environ["XDG_CACHE_HOME"] = "/tmp/omarchy-thor-bind-test"
from screens import find_gdk_monitor, ORIGIN_X_SLACK, bind_log_path

class Fake:
    def __init__(self, connector, description, x, y, w, h, scale=1.0, name=""):
        self._c, self._d = connector, description
        self.x, self.y, self.w, self.h, self.scale = x, y, w, h, scale
        self.name = name or description or connector or "anon"
    def get_connector(self):
        return self._c
    def get_description(self):
        return self._d
    def get_geometry(self):
        g = type("G", (), {})()
        g.x, g.y, g.width, g.height = self.x, self.y, self.w, self.h
        return g
    def get_scale_factor(self):
        return self.scale

top = Fake(None, "ICNA3520", 0, 0, 768, 432, name="top")
bot_layout = Fake(None, "CH13726A", 136, 432, 496, 432, name="bot-layout")
bot_local = Fake(None, "CH13726A", 0, 432, 496, 432, name="bot-local-x0")
bot_phys = Fake(None, "Unknown", 0, 0, 1240, 1080, 1.0, name="bot-physical")
bot_phys_s = Fake(None, "Unknown", 136, 432, 1240, 1080, 2.5, name="bot-phys-scale")
top_phys = Fake(None, "Unknown", 0, 0, 1920, 1080, 2.5, name="top-phys")

# Empty / late list: None, never the focused first monitor.
assert find_gdk_monitor("DSI-1", (496, 432), (136, 432), monitors=[]) is None
assert find_gdk_monitor("DSI-1", (496, 432), (136, 432), monitors=[top]) is None

# Connector None, origin at thor.lua 136x432 (old ±16 missed this).
got = find_gdk_monitor("DSI-1", (496, 432), (136, 432), monitors=[top, bot_layout])
assert got is bot_layout, got
assert ORIGIN_X_SLACK >= 136

# GDK x=0 (output-local) vs hypr 136 (layout): still the 496-wide / lower panel.
got = find_gdk_monitor("DSI-1", (496, 432), (136, 432), monitors=[top, bot_local])
assert got is bot_local, got

# Physical 1240×1080 with scale 1, both at 0,0: unique logical 496×432.
got = find_gdk_monitor("DSI-1", (496, 432), (136, 432), monitors=[top, bot_phys])
assert got is bot_phys, got
got = find_gdk_monitor("DSI-1", (496, 432), (136, 432), monitors=[top_phys, bot_phys_s])
assert got is bot_phys_s, got

# Asking for the top panel must not return the bottom one.
got = find_gdk_monitor("DSI-2", (768, 432), (0, 0), monitors=[top, bot_layout])
assert got is top, got

# Connector exact still wins when present.
named = Fake("DSI-1", "panel", 0, 0, 10, 10, name="named")
got = find_gdk_monitor("DSI-1", (496, 432), (136, 432), monitors=[top, named])
assert got is named, got

# Bind log was written.
log = bind_log_path()
assert log.is_file() and "DSI-1" in log.read_text(encoding="utf-8"), log
print("         match cases ok; log", log)
PY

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
grep -q 'l1-focus remap' "$L1" && grep -q 'l1-open-remap' "$L1" \
  && ok "legend D-pad focuses Remap; A opens remap only when focused" \
  || bad "missing legend-local Remap toggle"
grep -q 'thor-controls", "--output"' "$BIN/thor-guide" \
  && ok "l1-open-remap / tap spawn thor-controls --output" || bad "remap spawn missing --output"
python3 - <<'PY' && ok "Remap tile hint is tap or D-pad + A; Power is not NEW" || bad "legend tile copy"
from controls_table import L1_TILES, REMAP_TILE
assert "D-pad" in REMAP_TILE["hint"] and "tap" in REMAP_TILE["hint"]
power = next(t for t in L1_TILES if t["title"] == "Power menu")
assert not power.get("new"), power
assert REMAP_TILE.get("new")
PY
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
printf '%s\n' "$out" | grep -q 'browser / files' && ok "--text lists Back as browser/files" || bad "--text Back"
printf '%s\n' "$out" | grep -q 'InputPlumber remap only' && ok "--text IP remap wording" || bad "--text IP"
printf '%s\n' "$out" | grep -q 'AYN key' && ok "--text AYN key" || bad "--text AYN"
printf '%s\n' "$out" | grep -qi 'control panel' && ok "--text control panel" || bad "--text panel"
l1=$("$BIN/thor-guide" --l1-show)
printf '%s\n' "$l1" | grep -qi 'fullscreen' && ok "--l1-show fullscreen" || bad "--l1-show fullscreen"
printf '%s\n' "$l1" | grep -qi 'close window' && ok "--l1-show close window" || bad "--l1-show close"
printf '%s\n' "$l1" | grep -qi 'remap buttons' && ok "--l1-show remap buttons" || bad "--l1-show remap"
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

echo "=== layouts fill their output (not a narrow column, not taller than the output) ==="
python3 - <<'PY' && ok "each layout fills its canvas width and stays inside the height" || bad "column/spill"
import cairo
from guide_draw import paint
from screens import VERIFY_LAYOUTS
for spec in VERIFY_LAYOUTS:
    W, H = spec["logical"]
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, W, H)
    info = paint(cairo.Context(surf), spec["kind"], size=(W, H))
    rec = info["recorder"]
    page = next(b for b in rec.boxes if b[0] == "page")
    assert (page[3], page[4]) == (W, H), (spec["name"], page)
    others = [b for b in rec.boxes if b[0] != "page"]
    left = min(b[1] for b in others)
    right = max(b[1] + b[3] for b in others)
    top = min(b[2] for b in others)
    bottom = max(b[2] + b[4] for b in others)
    assert left <= W * 0.05, (spec["name"], "left", left, W)
    assert right >= W * 0.95, (spec["name"], "right", right, W)
    assert top >= -0.6, (spec["name"], "top", top)
    assert bottom <= H + 0.6, (spec["name"], "bottom", bottom, H)
    print(f"         {spec['name']} {W}x{H} content x={left:.0f}..{right:.0f} y={top:.0f}..{bottom:.0f}")
PY

echo "=== overflow + screenshots at runtime geometries ==="
shot=$(mktemp -d)
if "$BIN/thor-guide" --check-overflow; then
  ok "no overflow on runtime / scale-2 / external layouts"
else
  bad "overflow"
fi
if "$BIN/thor-guide" --screenshot "$shot"; then
  python3 - "$shot" <<'PY' && ok "PNG pixel sizes match runtime geometries" || bad "PNG size"
import struct, sys
from pathlib import Path
def png_size(p):
    data = Path(p).read_bytes()
    assert data[:8] == b"\x89PNG\r\n\x1a\n"
    assert data[12:16] == b"IHDR"
    w, h = struct.unpack(">II", data[16:24])
    return w, h
want = {
    "legend-top.png": (1920, 1080),
    "legend-bottom.png": (1240, 1080),
    "legend-external-1920x1080.png": (1920, 1080),
    "legend-top-scale2.png": (1920, 1080),
    "legend-bottom-scale2.png": (1240, 1080),
}
base = Path(sys.argv[1])
for name, size in want.items():
    got = png_size(base / name)
    print(f"         {name} {got[0]}x{got[1]}")
    assert got == size, (name, got, size)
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
