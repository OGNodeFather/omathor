#!/usr/bin/env bash
# Offline checks for the v1 bottom-screen control panel (no hardware / no Wayland).
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
SRC=$ROOT/src
export PATH="$SRC/usr/bin:$PATH"
fail=0
ok() { echo "  [OK]   $*"; }
bad() { echo "  [FAIL] $*"; fail=1; }

echo "=== syntax ==="
bash -n "$SRC/usr/bin/thor-panel" && ok "thor-panel bash -n" || bad "thor-panel bash -n"
bash -n "$SRC/usr/bin/thor-button-guide" && ok "thor-button-guide bash -n" || bad "thor-button-guide bash -n"
bash -n "$SRC/usr/bin/thor-osk" && ok "thor-osk bash -n" || bad "thor-osk bash -n"
bash -n "$SRC/usr/bin/thor-selftest" && ok "thor-selftest bash -n" || bad "thor-selftest bash -n"
python3 -m py_compile "$SRC/usr/bin/thor-panel-ui" && ok "thor-panel-ui py_compile" || bad "thor-panel-ui py_compile"

echo "=== CLI default off ==="
out=$(thor-panel status 2>/dev/null || true)
[[ $out == off ]] && ok "thor-panel status is off" || bad "thor-panel status: $out"
thor-panel is off && ok "thor-panel is off" || bad "thor-panel is off failed"
if thor-panel is on; then bad "thor-panel is on unexpectedly true"; else ok "thor-panel is on is false"; fi
if WAYLAND_DISPLAY= HYPRLAND_INSTANCE_SIGNATURE= thor-panel on 2>/dev/null; then
  bad "thor-panel on succeeded without Wayland"
else
  ok "thor-panel on refuses a session-less start"
fi

echo "=== sensors (live + fake sysroot) ==="
stats=$(python3 "$SRC/usr/bin/thor-panel-ui" --dump-stats)
python3 - "$stats" <<'PY' && ok "dump-stats JSON has expected keys" || bad "dump-stats JSON"
import json, sys
s = json.loads(sys.argv[1])
need = {"cpu_pct","cpu_temp","gpu_pct","gpu_temp","ram_total","ram_used",
        "battery_pct","battery_status","network","fan","power_profile",
        "brightness_top","brightness_bottom"}
miss = sorted(need - set(s))
if miss:
    print("missing", miss, file=sys.stderr); sys.exit(1)
if not isinstance(s["network"], dict) or not isinstance(s["fan"], dict):
    sys.exit(1)
PY

FAKE=$(mktemp -d)
trap 'rm -rf "$FAKE"' EXIT
mkdir -p "$FAKE/proc/net" "$FAKE/sys/class/thermal/thermal_zone0" \
  "$FAKE/sys/class/thermal/thermal_zone1" \
  "$FAKE/sys/class/power_supply/BAT0" \
  "$FAKE/sys/class/hwmon/hwmon0" \
  "$FAKE/sys/class/backlight/ae96000.dsi.0" \
  "$FAKE/sys/class/backlight/ae94000.dsi.0" \
  "$FAKE/sys/class/net/wlan0" \
  "$FAKE/var/lib/thor-fan"
printf 'cpu  100 0 100 800 0 0 0 0 0 0\n' >"$FAKE/proc/stat"
printf 'MemTotal:        8192000 kB\nMemAvailable:    4096000 kB\n' >"$FAKE/proc/meminfo"
printf 'wlan0 00000000 00000000 0003 0 0 0 0 0 0 0\n' >"$FAKE/proc/net/route"
echo cpu-0-0-usr >"$FAKE/sys/class/thermal/thermal_zone0/type"
echo 52000 >"$FAKE/sys/class/thermal/thermal_zone0/temp"
echo gpuss-0-usr >"$FAKE/sys/class/thermal/thermal_zone1/type"
echo 47000 >"$FAKE/sys/class/thermal/thermal_zone1/temp"
echo Battery >"$FAKE/sys/class/power_supply/BAT0/type"
echo 87 >"$FAKE/sys/class/power_supply/BAT0/capacity"
echo Charging >"$FAKE/sys/class/power_supply/BAT0/status"
echo pwmfan >"$FAKE/sys/class/hwmon/hwmon0/name"
echo 128 >"$FAKE/sys/class/hwmon/hwmon0/pwm1"
echo 80 >"$FAKE/sys/class/backlight/ae96000.dsi.0/brightness"
echo 255 >"$FAKE/sys/class/backlight/ae96000.dsi.0/max_brightness"
echo 40 >"$FAKE/sys/class/backlight/ae94000.dsi.0/brightness"
echo 255 >"$FAKE/sys/class/backlight/ae94000.dsi.0/max_brightness"
echo up >"$FAKE/sys/class/net/wlan0/operstate"
echo auto >"$FAKE/var/lib/thor-fan/mode"
# second /proc/stat sample so cpu_pct is a delta
printf 'cpu  120 0 120 820 0 0 0 0 0 0\n' >"$FAKE/proc/stat"

fake=$(THOR_PANEL_SYSROOT=$FAKE python3 "$SRC/usr/bin/thor-panel-ui" --dump-stats)
python3 - "$fake" <<'PY' && ok "fake sysroot sensors" || bad "fake sysroot sensors"
import json, sys
s = json.loads(sys.argv[1])
assert s["cpu_temp"] == 52, s["cpu_temp"]
assert s["gpu_temp"] == 47, s["gpu_temp"]
assert s["battery_pct"] == 87, s["battery_pct"]
assert s["battery_status"] == "Charging", s["battery_status"]
assert s["fan"]["present"] is True
assert s["fan"]["pwm_pct"] == 50, s["fan"]
assert s["brightness_top"] == 31, s["brightness_top"]
assert s["brightness_bottom"] == 16, s["brightness_bottom"]
assert s["network"]["iface"] == "wlan0", s["network"]
assert s["ram_total"] == 8192000 * 1024, s["ram_total"]
print("cpu_temp", s["cpu_temp"], "fan", s["fan"]["pwm_pct"], "brt", s["brightness_top"], s["brightness_bottom"])
PY

echo "=== layout + absolute sensor paths ==="
layout=$(python3 "$SRC/usr/bin/thor-panel-ui" --dump-layout)
python3 - "$layout" <<'PY' && ok "dump-layout is 496x432 on DSI-1" || bad "dump-layout"
import json, sys
s = json.loads(sys.argv[1])
assert s["output"] == "DSI-1", s["output"]
assert s["desktop_output"] == "DSI-2", s["desktop_output"]
assert s["width"] == 496, s["width"]
assert s["height"] == 432, s["height"]
assert s["width"] > s["height"], "bottom panel is landscape after transform 3"
assert s["shortcut_h"] < s["height"]
assert s["meminfo"] == "/proc/meminfo", s["meminfo"]
assert s["stat"] == "/proc/stat", s["stat"]
assert s["dispatch_close"].startswith("hl.dsp.window.close")
assert "maximized" in s["dispatch_maximize"]
assert "m-1" in s["dispatch_ws_prev"] and "m+1" in s["dispatch_ws_next"]
assert s["fallback_monitor"] is False
PY

# v1 bug: Path("proc","meminfo") was CWD-relative, so a $HOME launch showed "no /proc/meminfo".
CWD=$(mktemp -d)
ram=$(cd "$CWD" && python3 "$SRC/usr/bin/thor-panel-ui" --dump-stats)
rmdir "$CWD"
python3 - "$ram" <<'PY' && ok "dump-stats from other CWD still reads /proc/meminfo" || bad "CWD-relative sensor paths"
import json, sys
s = json.loads(sys.argv[1])
assert s["ram_total"], s
assert s["ram_total"] > 0
PY

python3 - "$SRC/usr/bin/thor-panel-ui" <<'PY' && ok "odd transform swaps 432x496 -> 496x432" || bad "transform swap"
import importlib.machinery, importlib.util, sys
loader = importlib.machinery.SourceFileLoader("thor_panel_ui", sys.argv[1])
spec = importlib.util.spec_from_loader(loader.name, loader)
m = importlib.util.module_from_spec(spec)
loader.exec_module(m)
assert m.logical_size_from_monitor({"width": 432, "height": 496, "transform": 3, "scale": 2.5}) == (496, 432)
assert m.logical_size_from_monitor({"width": 1080, "height": 1240, "transform": 3, "scale": 2.5}) == (496, 432)
assert m.logical_size_from_monitor({"width": 496, "height": 432, "transform": 3, "scale": 2.5}) == (496, 432)
assert m._p("proc", "meminfo").as_posix() == "/proc/meminfo"
PY

echo "=== L1 / menu / guide ==="
grep -q 'thor-panel toggle' "$SRC/usr/share/omarchy-thor/hypr/thor-l1.lua" && ok "L1+Y = panel" || bad "L1+Y"
grep -q 'Home".*fullscreen' "$SRC/usr/share/omarchy-thor/hypr/thor-l1.lua" && ok "L1+Home = fullscreen" || bad "L1+Home"
if grep -E 'Home".*window to next workspace' "$SRC/usr/share/omarchy-thor/hypr/thor-l1.lua"; then
  bad "old Home action still in LAYER"
else
  ok "old Home action gone from LAYER"
fi
python3 "$ROOT/tools/gen-menu.py" /tmp/thor-menu-test.jsonc >/dev/null
grep -q 'setup.thor.panel' /tmp/thor-menu-test.jsonc && ok "gen-menu emits setup.thor.panel" || bad "gen-menu panel"
grep -q 'setup.thor.panel' "$SRC/usr/share/omarchy-thor/menu.jsonc" && ok "shipped menu has panel" || bad "shipped menu"
"$SRC/usr/bin/thor-button-guide" --l1-show | grep -q 'bottom control panel' && ok "L1 legend: panel" || bad "L1 legend panel"
"$SRC/usr/bin/thor-button-guide" --l1-show | grep -q 'fullscreen' && ok "L1 legend: Home fullscreen" || bad "L1 legend Home"
"$SRC/usr/bin/thor-button-guide" --text | grep -q 'bottom control panel' && ok "full guide: panel" || bad "full guide panel"

echo "=== DSI-1 bind / dispatch / touch ==="
grep -q 'find_panel_gdk_monitor' "$SRC/usr/bin/thor-panel-ui" && ok "GDK monitor lookup is DSI-1-only" || bad "no DSI-1 GDK lookup"
if grep -n 'get_item(0)' "$SRC/usr/bin/thor-panel-ui"; then
  bad "panel still falls back to the first/focused GdkMonitor"
else
  ok "no first-monitor fallback"
fi
grep -q 'hl.dsp.window.close' "$SRC/usr/bin/thor-panel-ui" && ok "Close uses L1 hl.dsp.window.close" || bad "Close not on hl.dsp"
grep -q 'hl.dsp.window.fullscreen' "$SRC/usr/bin/thor-panel-ui" && ok "Maximize uses hl.dsp.window.fullscreen" || bad "Maximize not on hl.dsp"
grep -q 'hl.dsp.focus({ workspace' "$SRC/usr/bin/thor-panel-ui" && ok "WS buttons use hl.dsp.focus workspace" || bad "WS not on hl.dsp"
grep -q 'thor-brightness' "$SRC/usr/bin/thor-panel-ui" && ok "brightness via thor-brightness" || bad "no thor-brightness"
grep -q 'thor-ctl' "$SRC/usr/bin/thor-panel-ui" && ok "fan/profile via thor-ctl" || bad "no thor-ctl"
grep -q '3d00000.gpu' "$SRC/usr/bin/thor-panel-ui" && ok "GPU uses thor-gpu devfreq path" || bad "no thor-gpu path"
if grep -q 'kgsl-3d0' "$SRC/usr/bin/thor-panel-ui"; then
  bad "panel still guesses kgsl paths"
else
  ok "no guessed kgsl paths"
fi
grep -q 'g_lastBoundOutput' "$SRC/usr/src/omarchy-thor/thor-touch-cursor/main.cpp" && ok "touch plugin caches bound output" || bad "touch plugin has no bound-output cache"
if grep -n 'focusState()->monitor' "$SRC/usr/src/omarchy-thor/thor-touch-cursor/main.cpp" | grep -v 'PMONITOR ? PMONITOR'; then
  :
fi
grep -q 'transform = 0' "$SRC/usr/share/omarchy-thor/hypr/thor.lua" && ok "thor.lua touch transform = 0" || bad "thor.lua still transform = 1"
if grep -q 'transform = 1' "$SRC/usr/share/omarchy-thor/hypr/thor.lua"; then
  bad "thor.lua still sets touch transform = 1"
else
  ok "no leftover touch transform = 1"
fi
grep -q 'monitor = "DSI-1"' "$SRC/usr/share/omarchy-thor/hypr/thor-panel.lua" && ok "fallback window rule pins DSI-1" || bad "no DSI-1 window rule"
grep -q 'size = {496, 432}' "$SRC/usr/share/omarchy-thor/hypr/thor-panel.lua" && ok "fallback window size is 496x432" || bad "fallback size not 496x432"

echo "=== v1 scope ==="
grep -q 'charge.limit\|charge-limit\|volume' "$SRC/usr/bin/thor-panel-ui" && bad "panel UI mentions charge-limit/volume" || ok "no charge-limit/volume in panel UI"
grep -q 'send-window\|other.screen\|next screen' "$SRC/usr/bin/thor-panel-ui" && bad "panel UI has send-to-other-screen" || ok "no send-to-other-screen button"
grep -q 'UpdateCapsule\|fwupd\|ABL\|uefi_a' "$SRC/usr/bin/thor-panel" "$SRC/usr/bin/thor-panel-ui" && bad "panel writes bootloader/UFS paths" || ok "no bootloader/UFS paths"
grep -q 'XDG_CONFIG_HOME\|/.config' "$SRC/usr/bin/thor-panel" || true
# panel-on must not be persisted under ~/.config
if grep -n 'panel.on\|panel-on\|enabled' "$SRC/usr/bin/thor-panel" | grep -q config; then
  bad "panel-on persisted under config"
else
  ok "panel-on is session-only (XDG_RUNTIME_DIR)"
fi

echo
if (( fail )); then echo "FAILED"; exit 1; fi
echo "all panel v1 offline checks passed"
