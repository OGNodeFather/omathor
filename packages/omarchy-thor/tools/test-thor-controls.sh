#!/usr/bin/env bash
# Offline checks for the GTK4 remap app (no Thor, no Wayland).
# Renders at each output's real logical size × scale and fails if ink leaves
# the canvas or close/actions/footer drop below 48 dp.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
SRC=$ROOT/src
LIB=$SRC/usr/lib/omarchy-thor
BIN=$SRC/usr/bin
export PYTHONPATH=$LIB
fail=0
ok() { echo "  [OK]   $*"; }
bad() { echo "  [FAIL] $*"; fail=1; }

echo "=== syntax ==="
python3 -m py_compile "$LIB/controls_draw.py" && ok "py_compile controls_draw" || bad "draw"
python3 -m py_compile "$BIN/thor-controls" && ok "py_compile thor-controls" || bad "app"
grep -q 'pick_app_output' "$BIN/thor-controls" && ok "opens via pick_app_output" || bad "placement"
grep -q -- '--output' "$BIN/thor-controls" && ok "accepts --output" || bad "missing --output"
python3 -m py_compile "$LIB/controls_capture.py" && ok "py_compile controls_capture" || bad "capture"
grep -q 'thor-controls' "$SRC/usr/share/omarchy-thor/menu.jsonc" \
  && ok "menu Remap buttons launches thor-controls" || bad "menu"

echo "=== overlay binds one output (same lesson as thor-guide) ==="
grep -q 'set_monitor' "$BIN/thor-controls" && ok "thor-controls binds gtk_layer_set_monitor" \
  || bad "thor-controls missing set_monitor"
grep -q 'attach_output_bind' "$BIN/thor-controls" && ok "thor-controls retries bind, never focused fallback" \
  || bad "thor-controls missing attach_output_bind"
grep -q 'Edge.BOTTOM, False' "$BIN/thor-controls" && ok "unbound surface does not stretch top+bottom" \
  || bad "thor-controls still anchors all four edges before bind"
grep -q 'size=(cw, ch)' "$BIN/thor-controls" && ok "overlay paints at the output size" \
  || bad "overlay still paints a hardcoded 768x432"
grep -q 'cr.clip()' "$BIN/thor-controls" && ok "overlay cairo-clips to the output" \
  || bad "overlay missing clip"
grep -q 'namespace = "^thor-controls"' "$SRC/usr/share/omarchy-thor/hypr/thor.lua" \
  && ok "thor.lua layer_rule for thor-controls" || bad "missing thor-controls layer_rule"
if grep -q 'max(logical' "$BIN/thor-controls" || grep -q 'max(.*768' "$BIN/thor-controls"; then
  bad "overlay still max()s size up to 768 (would spill on DSI-1)"
else
  ok "overlay does not max() size up to 768"
fi

echo "=== Nintendo face-button letters (A right, B bottom, X top, Y left) ==="
python3 - <<'PY' && ok "LEFT_ROWS letters match Nintendo printing" || bad "Xbox letters"
from controls_draw import LEFT_ROWS
want = {"South": "B", "East": "A", "North": "X", "West": "Y"}
got = {}
for row in LEFT_ROWS:
    for g in row["glyph"]:
        if g.get("k") == "face":
            got[row["id"]] = g.get("letter")
assert got == want, got
PY

echo "=== 48dp scrolling left list + four tabs + editor views ==="
python3 - <<'PY' && ok "top-screen rows and tabs are >= 48dp with scrolling leftover rows" || bad "48dp rows"
import cairo
from controls_draw import LEFT_ROWS, TABS, overflow_report, paint_app
from controls_table import TOP, TOP_TAP_48DP
from guide_draw import load_theme
theme = load_theme()
W, H = TOP["logical"]
surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, W, H)
info = paint_app(cairo.Context(surf), theme, size=(W, H), ui={"tab": "desktop", "view": "main"})
rec = info["recorder"]
rows = [t for t in rec.taps if t[0].startswith("row-")]
tabs = [t for t in rec.taps if t[0].startswith("tab-")]
assert len(rows) >= 1 and len(rows) < len(LEFT_ROWS), (len(rows), len(LEFT_ROWS))
assert len(tabs) == len(TABS), tabs
floor = TOP_TAP_48DP - 0.5
for name, w, h in rows + tabs:
    assert min(w, h) >= floor, (name, w, h, floor)
bad = overflow_report(theme, logical=TOP["logical"], scale=2.5, dpi=TOP["dpi"])
assert not bad, bad
print(f"         visible rows {len(rows)}/{len(LEFT_ROWS)} min_h={min(t[2] for t in rows):.1f} floor={floor:.1f}")
PY
python3 - <<'PY' && ok "capture / keys / omarchy / command / try views paint at both Thor sizes" || bad "views"
import cairo
from controls_draw import SCREENSHOT_VIEWS, paint_app
from controls_table import BOTTOM, TOP
from guide_draw import load_theme
theme = load_theme()
for logical in (TOP["logical"], BOTTOM["logical"]):
    for view, extra in SCREENSHOT_VIEWS:
        ui = {"tab": "desktop", "view": "main", **extra}
        W, H = logical
        surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, W, H)
        info = paint_app(cairo.Context(surf), theme, size=(W, H), ui=ui)
        names = {b[0] for b in info["recorder"].boxes}
        assert "close" in names and "page" in names, (view, logical, names)
print("         views ok")
PY

echo "=== layouts fill their output and stay inside the height ==="
python3 - <<'PY' && ok "each remap layout fills its canvas width and stays inside the height" || bad "column/spill"
import cairo
from controls_draw import paint_app
from guide_draw import load_theme
from screens import REMAP_VERIFY
theme = load_theme()
for spec in REMAP_VERIFY:
    W, H = spec["logical"]
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, W, H)
    info = paint_app(cairo.Context(surf), theme, size=(W, H))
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
if python3 "$BIN/thor-controls" --check-overflow; then
  ok "no overflow"
else
  bad "overflow"
fi
shot=$(mktemp -d)
if python3 "$BIN/thor-controls" --screenshot "$shot"; then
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
    "remap-top.png": (1920, 1080),
    "remap-bottom.png": (1240, 1080),
    "remap-external-1920x1080.png": (1920, 1080),
    "remap-top-scale2.png": (1920, 1080),
    "remap-bottom-scale2.png": (1240, 1080),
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

echo
if (( fail )); then echo "FAILED"; exit 1; fi
echo "all thor-controls offline checks passed"
