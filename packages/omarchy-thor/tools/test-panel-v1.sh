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
bash -n "$SRC/usr/bin/omarchy-thor-sync" && ok "omarchy-thor-sync bash -n" || bad "omarchy-thor-sync bash -n"
bash -n "$SRC/usr/bin/thor-button-guide" && ok "thor-button-guide bash -n" || bad "thor-button-guide bash -n"
bash -n "$SRC/usr/bin/thor-osk" && ok "thor-osk bash -n" || bad "thor-osk bash -n"
bash -n "$SRC/usr/bin/thor-selftest" && ok "thor-selftest bash -n" || bad "thor-selftest bash -n"
bash -n "$SRC/usr/bin/thor-dp-diag" && ok "thor-dp-diag bash -n" || bad "thor-dp-diag bash -n"
python3 -m py_compile "$SRC/usr/bin/thor-panel-ui" && ok "thor-panel-ui py_compile" || bad "thor-panel-ui py_compile"
python3 -m py_compile "$SRC/usr/lib/thor/notif-top-only" && ok "notif-top-only py_compile" || bad "notif-top-only py_compile"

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

echo "=== persistent toggle (process stays; status is visible) ==="
OLD_XDG=${XDG_RUNTIME_DIR:-}
RT=$(mktemp -d)
export XDG_RUNTIME_DIR=$RT
out=$(thor-panel status 2>/dev/null || true)
[[ $out == off ]] && ok "empty runtime: status off" || bad "empty runtime status: $out"
DUMMY=$RT/thor-panel-ui
cat >"$DUMMY" <<'PY'
#!/usr/bin/env python3
import os, signal, time
from pathlib import Path
d = Path(os.environ.get("XDG_RUNTIME_DIR", "/tmp")) / f"thor-panel-{os.getuid()}"
d.mkdir(parents=True, exist_ok=True)
(d / "ui.pid").write_text(str(os.getpid()), encoding="utf-8")
(d / "ready").write_text("1", encoding="utf-8")

def hide(_s, _f):
    try:
        (d / "ready").unlink()
    except OSError:
        pass

def show(_s, _f):
    (d / "ready").write_text("1", encoding="utf-8")

signal.signal(signal.SIGUSR1, hide)
signal.signal(signal.SIGUSR2, show)
signal.signal(signal.SIGTERM, lambda *_: os._exit(0))
while True:
    time.sleep(1)
PY
chmod +x "$DUMMY"
"$DUMMY" &
DPID=$!
for _ in $(seq 1 50); do
  [[ -f $RT/thor-panel-$(id -u)/ready ]] && break
  sleep 0.02
done
if [[ -f $RT/thor-panel-$(id -u)/ready ]]; then
  out=$(thor-panel status 2>/dev/null || true)
  [[ $out == on ]] && ok "mapped dummy: status on" || bad "mapped dummy status: $out"
  thor-panel is on && ok "mapped dummy: is on" || bad "mapped dummy is on"
  if thor-panel is off; then bad "mapped dummy is off unexpectedly"; else ok "mapped dummy: is off is false"; fi
  thor-panel hide
  sleep 0.1
  if kill -0 "$DPID" 2>/dev/null; then
    ok "hide does not kill thor-panel-ui"
  else
    bad "hide killed the UI process"
  fi
  out=$(thor-panel status 2>/dev/null || true)
  [[ $out == off ]] && ok "hidden dummy: status off (process still alive)" || bad "hidden dummy status: $out"
  thor-panel is off && ok "hidden dummy: is off" || bad "hidden dummy is off"
  if thor-panel is on; then bad "hidden dummy is on unexpectedly"; else ok "hidden dummy: is on is false"; fi
  [[ -f $RT/thor-panel-$(id -u)/ui.pid ]] && ok "hide keeps ui.pid" || bad "hide removed ui.pid"
  [[ ! -f $RT/thor-panel-$(id -u)/ready ]] && ok "hide removes ready (visible flag)" || bad "hide left ready"
  thor-panel show
  sleep 0.1
  if ! kill -0 "$DPID" 2>/dev/null; then
    bad "show after hide lost the UI process"
  elif [[ $(tr -d '[:space:]' <"$RT/thor-panel-$(id -u)/ui.pid") != "$DPID" ]]; then
    bad "show after hide respawned (pid changed)"
  else
    ok "show after hide remaps the same process"
  fi
  out=$(thor-panel status 2>/dev/null || true)
  [[ $out == on ]] && ok "remap: status on" || bad "remap status: $out"
  thor-panel hide
  thor-panel toggle
  sleep 0.1
  out=$(thor-panel status 2>/dev/null || true)
  [[ $out == on ]] && ok "toggle from hidden → on" || bad "toggle from hidden: $out"
  thor-panel toggle
  sleep 0.1
  out=$(thor-panel status 2>/dev/null || true)
  [[ $out == off ]] && ok "toggle from visible → off" || bad "toggle from visible: $out"
  if kill -0 "$DPID" 2>/dev/null; then
    ok "toggles keep the UI process"
  else
    bad "toggle killed the UI process"
  fi
else
  bad "dummy UI did not write ready"
fi
kill "$DPID" 2>/dev/null || true
wait "$DPID" 2>/dev/null || true
rm -rf "$RT"
if [[ -n $OLD_XDG ]]; then export XDG_RUNTIME_DIR=$OLD_XDG; else unset XDG_RUNTIME_DIR; fi

echo "=== sensors (live + fake sysroot) ==="
stats=$(python3 "$SRC/usr/bin/thor-panel-ui" --dump-stats)
python3 - "$stats" <<'PY' && ok "dump-stats JSON has expected keys" || bad "dump-stats JSON"
import json, sys
s = json.loads(sys.argv[1])
need = {"cpu_pct","cpu_temp","gpu_pct","gpu_temp","ram_total","ram_used",
        "battery_pct","battery_status","battery_watts","battery_wh","battery_eta_s",
        "network","bluetooth","fan","rgb","power_profile",
        "brightness_top","brightness_bottom"}
miss = sorted(need - set(s))
if miss:
    print("missing", miss, file=sys.stderr); sys.exit(1)
if not isinstance(s["network"], dict) or not isinstance(s["fan"], dict):
    sys.exit(1)
if not isinstance(s["bluetooth"], dict) or not isinstance(s["rgb"], dict):
    sys.exit(1)
PY

FAKE=$(mktemp -d)
NFIX=$(mktemp -d)
trap 'rm -rf "$FAKE" "$NFIX"' EXIT
mkdir -p "$FAKE/proc/net" "$FAKE/sys/class/thermal/thermal_zone0" \
  "$FAKE/sys/class/thermal/thermal_zone1" \
  "$FAKE/sys/class/power_supply/BAT0" \
  "$FAKE/sys/class/hwmon/hwmon0" \
  "$FAKE/sys/class/backlight/ae96000.dsi.0" \
  "$FAKE/sys/class/backlight/ae94000.dsi.0" \
  "$FAKE/sys/class/net/wlan0/phy80211" \
  "$FAKE/sys/class/rfkill/rfkill0" \
  "$FAKE/var/lib/thor-fan" \
  "$FAKE/etc/thor"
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
echo 3500000 >"$FAKE/sys/class/power_supply/BAT0/power_now"
echo 4000000 >"$FAKE/sys/class/power_supply/BAT0/voltage_now"
echo 2000000 >"$FAKE/sys/class/power_supply/BAT0/charge_counter"
echo bluetooth >"$FAKE/sys/class/rfkill/rfkill0/type"
echo 1 >"$FAKE/sys/class/rfkill/rfkill0/state"
printf '%s\n' 'THOR_POWER_PROFILE=balanced' 'THORCH_RGB_MODE=static' \
  'THORCH_RGB_STATIC_R=255' 'THORCH_RGB_STATIC_G=0' 'THORCH_RGB_STATIC_B=0' \
  'THORCH_RGB_BRIGHTNESS=128' >"$FAKE/etc/thor/hardware.conf"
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
assert abs(s["battery_watts"] - 3.5) < 0.01, s["battery_watts"]
assert abs(s["battery_wh"] - 8.0) < 0.01, s["battery_wh"]
assert s["battery_eta_s"] is None, s["battery_eta_s"]  # charging, no time_to_full_avg
assert s["fan"]["present"] is True
assert s["fan"]["pwm_pct"] == 50, s["fan"]
assert s["brightness_top"] == 31, s["brightness_top"]
assert s["brightness_bottom"] == 16, s["brightness_bottom"]
assert s["network"]["iface"] == "wlan0", s["network"]
assert s["network"]["wireless"] == "1", s["network"]
assert s["network"]["label"] == "Not connected", s["network"]  # SYSROOT skips iw
assert s["network"]["sub"] == "tap to connect", s["network"]
assert s["bluetooth"]["label"] == "on", s["bluetooth"]
assert s["rgb"]["mode"] == "static" and s["rgb"]["r"] == 255, s["rgb"]
assert s["power_profile"] == "balanced", s["power_profile"]
assert s["ram_total"] == 8192000 * 1024, s["ram_total"]
print("cpu_temp", s["cpu_temp"], "fan", s["fan"]["pwm_pct"], "brt", s["brightness_top"], s["brightness_bottom"])
PY

# Owner's Thor uses /sys/class/power_supply/battery (not BAT0) and time_to_empty_avg.
mkdir -p "$FAKE/sys/class/power_supply/battery"
echo Battery >"$FAKE/sys/class/power_supply/battery/type"
echo 42 >"$FAKE/sys/class/power_supply/battery/capacity"
echo Discharging >"$FAKE/sys/class/power_supply/battery/status"
echo 4200000 >"$FAKE/sys/class/power_supply/battery/power_now"
echo 4000000 >"$FAKE/sys/class/power_supply/battery/voltage_now"
echo 3200000 >"$FAKE/sys/class/power_supply/battery/charge_counter"
echo 7380 >"$FAKE/sys/class/power_supply/battery/time_to_empty_avg"
echo manual 25 >"$FAKE/var/lib/thor-fan/mode"
own=$(THOR_PANEL_SYSROOT=$FAKE python3 "$SRC/usr/bin/thor-panel-ui" --dump-stats)
python3 - "$own" <<'PY' && ok "named battery supply %/W/Wh/ETA + fan pwm" || bad "named battery / fan pwm"
import json, sys
s = json.loads(sys.argv[1])
assert s["battery_pct"] == 42, s["battery_pct"]
assert s["battery_status"] == "Discharging", s["battery_status"]
assert abs(s["battery_watts"] - 4.2) < 0.01, s["battery_watts"]
assert abs(s["battery_wh"] - 12.8) < 0.01, s["battery_wh"]
assert s["battery_eta_s"] == 7380, s["battery_eta_s"]
assert s["battery_path"].endswith("/sys/class/power_supply/battery"), s["battery_path"]
assert s["fan"]["mode"] == "manual" and s["fan"]["speed"] == "25", s["fan"]
assert s["fan"]["pwm_pct"] == 50, s["fan"]  # live pwm1, not the requested 25
print("bat", s["battery_pct"], s["battery_watts"], s["battery_wh"], s["battery_eta_s"], "fan", s["fan"])
PY

# power_now missing → |current_now| * voltage_now / 1e12
rm -f "$FAKE/sys/class/power_supply/battery/power_now"
echo 1050000 >"$FAKE/sys/class/power_supply/battery/current_now"
cur=$(THOR_PANEL_SYSROOT=$FAKE python3 "$SRC/usr/bin/thor-panel-ui" --dump-stats)
python3 - "$cur" <<'PY' && ok "battery watts from current_now × voltage_now" || bad "current_now fallback"
import json, sys
s = json.loads(sys.argv[1])
assert abs(s["battery_watts"] - 4.2) < 0.01, s["battery_watts"]
PY

echo "=== fan PWM apply (fake sysfs; thor-fancontrol once) ==="
FFAN=$(mktemp -d)
mkdir -p "$FFAN/sys/devices/virtual/thermal/thermal_zone0" \
  "$FFAN/sys/class/hwmon/hwmon0" "$FFAN/var/lib/thor-fan"
echo cpu-0-0-usr >"$FFAN/sys/devices/virtual/thermal/thermal_zone0/type"
echo 45000 >"$FFAN/sys/devices/virtual/thermal/thermal_zone0/temp"
echo pwmfan >"$FFAN/sys/class/hwmon/hwmon0/name"
echo 255 >"$FFAN/sys/class/hwmon/hwmon0/pwm1"
echo 1 >"$FFAN/sys/class/hwmon/hwmon0/pwm1_enable"
echo "manual 25" >"$FFAN/var/lib/thor-fan/mode"
printf '%s\n' 'THORCH_FAN_PROFILE=moderate' 'THORCH_FAN_SENSORS=cpu-gpu' >"$FFAN/fan.conf"
if THORCH_FAN_SYSFS_ROOT="$FFAN/sys" THOR_FAN_MODE_FILE="$FFAN/var/lib/thor-fan/mode" \
   THORCH_FAN_CONFIG="$FFAN/fan.conf" THORCH_FAN_KICK_SECONDS=0 THORCH_FAN_SKIP_SYSTEMD=1 \
   THORCH_FAN_POLL_SECONDS=1 \
   "$SRC/usr/bin/thor-fancontrol" once; then
  pwm=$(cat "$FFAN/sys/class/hwmon/hwmon0/pwm1")
  # 25% * 255 / 100 = 63
  if [[ $pwm == 63 ]]; then
    ok "thor-fancontrol once writes pwm1=63 for manual 25"
  else
    bad "thor-fancontrol once pwm1=$pwm (want 63)"
  fi
else
  bad "thor-fancontrol once failed on fake sysfs"
fi
echo auto >"$FFAN/var/lib/thor-fan/mode"
if THORCH_FAN_SYSFS_ROOT="$FFAN/sys" THOR_FAN_MODE_FILE="$FFAN/var/lib/thor-fan/mode" \
   THORCH_FAN_CONFIG="$FFAN/fan.conf" THORCH_FAN_KICK_SECONDS=0 \
   "$SRC/usr/bin/thor-fancontrol" once; then
  pwm=$(cat "$FFAN/sys/class/hwmon/hwmon0/pwm1")
  # 45 C is below T1 (55 C) → curve speed 0
  if [[ $pwm == 0 ]]; then
    ok "thor-fancontrol once writes pwm1=0 on auto below T1"
  else
    bad "thor-fancontrol once auto pwm1=$pwm (want 0)"
  fi
else
  bad "thor-fancontrol once auto failed"
fi
# Kernel cooling-maps: a zone cdev typed pwm-fan means thermal owns the fan.
mkdir -p "$FFAN/sys/class/thermal/thermal_zone0/cdev0"
echo pwm-fan >"$FFAN/sys/class/thermal/thermal_zone0/cdev0/type"
echo 99 >"$FFAN/sys/class/hwmon/hwmon0/pwm1"
if THORCH_FAN_SYSFS_ROOT="$FFAN/sys" THOR_FAN_MODE_FILE="$FFAN/var/lib/thor-fan/mode" \
   THORCH_FAN_CONFIG="$FFAN/fan.conf" \
   "$SRC/usr/bin/thor-fancontrol" kernel-owned; then
  ok "thor-fancontrol kernel-owned is true when a zone cdev is pwm-fan"
else
  bad "thor-fancontrol kernel-owned missed pwm-fan cdev"
fi
if THORCH_FAN_SYSFS_ROOT="$FFAN/sys" THOR_FAN_MODE_FILE="$FFAN/var/lib/thor-fan/mode" \
   THORCH_FAN_CONFIG="$FFAN/fan.conf" THORCH_FAN_KICK_SECONDS=0 \
   "$SRC/usr/bin/thor-fancontrol" once; then
  pwm=$(cat "$FFAN/sys/class/hwmon/hwmon0/pwm1")
  if [[ $pwm == 99 ]]; then
    ok "thor-fancontrol once leaves pwm1=99 when kernel thermal owns the fan"
  else
    bad "thor-fancontrol once wrote pwm1=$pwm under kernel thermal (want 99)"
  fi
else
  bad "thor-fancontrol once failed while gated"
fi
if THORCH_FAN_SYSFS_ROOT="$FFAN/sys" THOR_FAN_MODE_FILE="$FFAN/var/lib/thor-fan/mode" \
   THORCH_FAN_CONFIG="$FFAN/fan.conf" THORCH_FAN_KICK_SECONDS=0 \
   THOR_FAN_FORCE_USERSPACE=1 \
   "$SRC/usr/bin/thor-fancontrol" once; then
  pwm=$(cat "$FFAN/sys/class/hwmon/hwmon0/pwm1")
  if [[ $pwm == 0 ]]; then
    ok "THOR_FAN_FORCE_USERSPACE=1 still writes pwm1=0 on auto below T1"
  else
    bad "FORCE_USERSPACE pwm1=$pwm (want 0)"
  fi
else
  bad "thor-fancontrol once FORCE_USERSPACE failed"
fi
rm -rf "$FFAN"

echo "=== Wi-Fi tile copy + brightness absolute path ==="
python3 - "$SRC/usr/bin/thor-panel-ui" "$FAKE" <<'PY' && ok "wifi_tile_text / iw parse / wireless iface / set_brightness N%" || bad "wifi/brightness helpers"
import importlib.machinery, importlib.util, os, sys
from pathlib import Path

ui, fake = sys.argv[1], sys.argv[2]
os.environ["THOR_PANEL_SYSROOT"] = fake
loader = importlib.machinery.SourceFileLoader("thor_panel_ui_wifi", ui)
spec = importlib.util.spec_from_loader(loader.name, loader)
m = importlib.util.module_from_spec(spec)
loader.exec_module(m)

# Pure copy — no sysfs / no iw.
assert m.wifi_tile_text(False, "down", "") == ("Off", "no Wi-Fi")
assert m.wifi_tile_text(True, "down", "") == ("Off", "tap to connect")
assert m.wifi_tile_text(True, "up", "", disabled=True) == ("Off", "tap to connect")
assert m.wifi_tile_text(True, "up", "") == ("Not connected", "tap to connect")
assert m.wifi_tile_text(True, "up", "Cafe Guest", -52) == ("Cafe Guest", "strong")
assert m.wifi_tile_text(True, "up", "Cafe Guest", -70) == ("Cafe Guest", "ok")
assert m.wifi_tile_text(True, "up", "Cafe Guest", -88) == ("Cafe Guest", "weak")
assert m.wifi_tile_text(True, "up", "Cafe Guest", None) == ("Cafe Guest", "connected")
assert m.signal_quality(-60) == "strong"
assert m.signal_quality(-75) == "ok"
assert m.signal_quality(-76) == "weak"
assert m.signal_quality(None) == ""

iw = """Connected to aa:bb:cc:dd:ee:ff (on wlan0)
	SSID: Cafe Guest
	freq: 5180.0
	RX: 1234 bytes (10 packets)
	TX: 567 bytes (4 packets)
	signal: -52 dBm
	rx bitrate: 400.0 MBit/s
"""
assert m.parse_iw_link(iw) == ("Cafe Guest", -52)
assert m.parse_iw_link("Not connected.\n") == ("", None)
# Same iw blob feeds both fields — no second spawn on the hot path.
ssid, dbm = m.parse_iw_link(iw)
assert m.wifi_tile_text(True, "up", ssid, dbm) == ("Cafe Guest", "strong")

# Default-route eth0 must not become the Wi-Fi tile.
net = Path(fake) / "sys/class/net"
eth = net / "eth0"
eth.mkdir(parents=True, exist_ok=True)
(eth / "operstate").write_text("up\n")
(Path(fake) / "proc/net/route").write_text(
    "Iface Destination Gateway Flags\n"
    "eth0 00000000 00000000 0003 0 0 0 0 0 0 0\n"
)
(net / "wlan0/operstate").write_text("down\n")
info = m.network_info()
assert info["iface"] == "wlan0", info
assert info["wireless"] == "1", info
assert info["label"] == "Off", info
assert info["sub"] == "tap to connect", info
assert "wlan0" not in info["label"]

# No wireless NIC at all.
import shutil
shutil.rmtree(net / "wlan0")
info = m.network_info()
assert info["iface"] == "", info
assert info["wireless"] == "", info
assert info["label"] == "Off", info
assert info["sub"] == "no Wi-Fi", info

# Wireless up, rfkill blocked → Off (not "wlan0 up").
(net / "wlan0/phy80211").mkdir(parents=True)
(net / "wlan0/operstate").write_text("up\n")
rk = Path(fake) / "sys/class/rfkill/rfkill1"
rk.mkdir(parents=True, exist_ok=True)
(rk / "type").write_text("wlan\n")
(rk / "state").write_text("0\n")
info = m.network_info()
assert info["iface"] == "wlan0", info
assert info["label"] == "Off", info
assert info["sub"] == "tap to connect", info
(rk / "state").write_text("1\n")
info = m.network_info()
assert info["label"] == "Not connected", info  # SYSROOT: no iw SSID
assert info["sub"] == "tap to connect", info

# Absolute N% through thor-brightness (mocked _run).
calls = []
m._run = lambda argv, timeout=4: (calls.append(list(argv)), True)[1]
m.set_brightness("top", 42)
m.set_brightness("bottom", 7)
m.set_brightness("top", 0)
m.set_brightness("bottom", 150)
assert calls[0] == ["thor-brightness", "--no-osd", "--screen", "top", "42%"], calls
assert calls[1] == ["thor-brightness", "--no-osd", "--screen", "bottom", "7%"], calls
assert calls[2] == ["thor-brightness", "--no-osd", "--screen", "top", "1%"], calls
assert calls[3] == ["thor-brightness", "--no-osd", "--screen", "bottom", "100%"], calls
assert m.BRIGHTNESS_DEBOUNCE_MS == 180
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
assert s["tiles"] == ["cpu", "gpu", "ram", "bat", "wifi", "bt", "fan", "led"], s["tiles"]
assert s["battery_sysfs"] == "/sys/class/power_supply/battery", s["battery_sysfs"]
assert ["omarchy-launch-wifi"] in s["wifi_launchers"], s["wifi_launchers"]
assert ["omarchy-launch-bluetooth"] in s["bt_launchers"], s["bt_launchers"]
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
assert m._p("sys", "class", "power_supply", "battery").as_posix() == "/sys/class/power_supply/battery"
assert m.fmt_eta(7380) == "2h 03m", m.fmt_eta(7380)
assert m.fmt_eta(None) == ""
assert m.fmt_eta(0) == ""
assert m.fmt_watts(4.2) == "4.2W"
assert m.fmt_wh(12.8) == "12.8Wh"
PY

echo "=== refresh worker / no tick-path pgrep ==="
python3 - "$SRC/usr/bin/thor-panel-ui" "$FAKE" <<'PY' && ok "collect_stats/osk_running spawn no pgrep/subprocess" || bad "tick path still forks"
import importlib.machinery, importlib.util, os, subprocess, sys, tempfile, time, threading
from pathlib import Path

ui, fake = sys.argv[1], sys.argv[2]
os.environ["THOR_PANEL_SYSROOT"] = fake
# Isolated runtime so a host wvkbd pidfile cannot leak into the check.
rt = tempfile.mkdtemp()
os.environ["XDG_RUNTIME_DIR"] = rt
loader = importlib.machinery.SourceFileLoader("thor_panel_ui_refresh", ui)
spec = importlib.util.spec_from_loader(loader.name, loader)
m = importlib.util.module_from_spec(spec)
loader.exec_module(m)

calls = []
orig = {
    "run": subprocess.run,
    "Popen": subprocess.Popen,
    "check_output": subprocess.check_output,
}

def boom(name):
    def _fn(*a, **k):
        calls.append((name, a))
        raise AssertionError(f"subprocess.{name} {a}")
    return _fn

subprocess.run = boom("run")
subprocess.Popen = boom("Popen")
subprocess.check_output = boom("check_output")
try:
    m.invalidate_sensor_caches()
    walks = {"n": 0}
    real_zones = m._thermal_zones_uncached

    def counted_zones():
        walks["n"] += 1
        return real_zones()

    m._thermal_zones_uncached = counted_zones
    m._thermal_zones()
    m._thermal_zones()
    m._hottest_cpu()
    m._temp_matching(("gpu", "gpuss", "adreno"))
    assert walks["n"] == 1, walks
    st = m.collect_stats()
    assert isinstance(st["fan"], dict), st["fan"]
    assert m.osk_running() is False
    # Fake a wvkbd comm under SYSROOT /proc — must be visible without pgrep.
    proc = Path(fake) / "proc" / "4242"
    proc.mkdir(parents=True, exist_ok=True)
    (proc / "comm").write_text("wvkbd-mobintl\n")
    m._osk_pid = None
    m._osk_neg_until = 0.0
    assert m.osk_running() is True, "osk_running should see /proc/4242/comm"
    # Cached pid path
    assert m.osk_running() is True
    # Pidfile path (comm gone → pidfile)
    m._osk_pid = None
    m._osk_neg_until = 0.0
    (proc / "comm").write_text("not-osk\n")
    pidfile = Path(rt) / f"thor-osk-{os.getuid()}.pid"
    pidfile.write_text("4242")
    # comm mismatch: not OSK
    assert m.osk_running() is False
    (proc / "comm").write_text("wvkbd-mobintl\n")
    m._osk_pid = None
    m._osk_neg_until = 0.0
    assert m.osk_running() is True
    # Worker delivers collect_stats from thor-panel-stats, not the caller thread.
    names = []
    applied = []
    real_collect = m.collect_stats

    def wrapped():
        names.append(threading.current_thread().name)
        return real_collect()

    m.collect_stats = wrapped

    def idle_add(fn, *a):
        fn(*a)
        return 0

    def apply(st2):
        applied.append(st2)

    pump = m.StatsPump(idle_add, apply)
    pump.request()
    deadline = time.monotonic() + 2.0
    while not applied and time.monotonic() < deadline:
        time.sleep(0.02)
    assert names == ["thor-panel-stats"], names
    assert applied and "cpu_pct" in applied[0] and "osk" in applied[0]
    assert not calls, calls
finally:
    subprocess.run = orig["run"]
    subprocess.Popen = orig["Popen"]
    subprocess.check_output = orig["check_output"]
    import shutil
    shutil.rmtree(rt, ignore_errors=True)
PY

# Source-level: refresh must only wake the worker; apply_stats mutates labels.
python3 - "$SRC/usr/bin/thor-panel-ui" <<'PY' && ok "refresh() does not collect_stats or set_text" || bad "refresh still blocks/mutates"
import ast, sys
src = open(sys.argv[1], encoding="utf-8").read()
mod = ast.parse(src)

def nested(fn_name):
    for node in ast.walk(mod):
        if isinstance(node, ast.FunctionDef) and node.name == fn_name:
            return node
    raise SystemExit(f"missing {fn_name}")

def calls_named(fn, name):
    return any(isinstance(n, ast.Call) and isinstance(n.func, ast.Name) and n.func.id == name
               for n in ast.walk(fn))

refresh = nested("refresh")
apply = nested("apply_stats")
osk = next(n for n in ast.walk(mod) if isinstance(n, ast.FunctionDef) and n.name == "osk_running")
assert not calls_named(refresh, "collect_stats"), "refresh must not call collect_stats"
assert not calls_named(refresh, "osk_running"), "refresh must not call osk_running"
assert not calls_named(refresh, "set_pair"), "refresh must not mutate labels"
assert not calls_named(apply, "collect_stats"), "apply_stats must not collect"
assert calls_named(apply, "set_pair"), "apply_stats should update labels"
assert not any(isinstance(n, ast.Call) and isinstance(n.func, ast.Name) and n.func.id == "pgrep"
               for n in ast.walk(osk))
# osk_running body must not reference subprocess
assert "subprocess" not in ast.unparse(osk)
PY

if grep -nE '\["pgrep"|'"'"'pgrep'"'"'|[^[:alnum:]_]pgrep[[:space:]-]' "$SRC/usr/bin/thor-panel-ui"; then
  bad "thor-panel-ui still spawns pgrep"
else
  ok "thor-panel-ui does not spawn pgrep"
fi
if grep -n 'timeout_add(400, lambda' "$SRC/usr/bin/thor-panel-ui"; then
  bad "duplicate OSK timer still on the main loop"
else
  ok "no duplicate OSK pgrep timer"
fi
grep -q 'class StatsPump' "$SRC/usr/bin/thor-panel-ui" && ok "StatsPump worker present" || bad "no StatsPump"
grep -q 'GLib.idle_add' "$SRC/usr/bin/thor-panel-ui" && ok "GLib.idle_add used for label apply" || bad "no idle_add"
grep -q 'thor-osk-\$UID.pid' "$SRC/usr/bin/thor-osk" && ok "thor-osk writes a pidfile" || bad "thor-osk has no pidfile"
grep -q 'class VisibilityIpc' "$SRC/usr/bin/thor-panel-ui" && ok "VisibilityIpc present" || bad "no VisibilityIpc"
grep -q 'SIGUSR1' "$SRC/usr/bin/thor-panel-ui" && ok "UI handles SIGUSR1 hide" || bad "UI missing SIGUSR1"
grep -q 'SIGUSR2' "$SRC/usr/bin/thor-panel-ui" && ok "UI handles SIGUSR2 show" || bad "UI missing SIGUSR2"
grep -q 'self.enabled' "$SRC/usr/bin/thor-panel-ui" && ok "WindowGuard has enabled flag" || bad "WindowGuard has no enabled flag"
if grep -nE 'pkill|kill -9|kill -KILL' "$SRC/usr/bin/thor-panel"; then
  bad "thor-panel still kills the UI on hide"
else
  ok "thor-panel hide does not pkill/SIGKILL the UI"
fi
grep -q 'USR1' "$SRC/usr/bin/thor-panel" && ok "thor-panel hide sends USR1" || bad "thor-panel hide has no USR1"
grep -q 'USR2' "$SRC/usr/bin/thor-panel" && ok "thor-panel show sends USR2" || bad "thor-panel show has no USR2"
if grep -n 'if running; then hide' "$SRC/usr/bin/thor-panel"; then
  bad "toggle still keys off process-exists"
else
  ok "toggle keys off visible/mapped state"
fi

python3 - "$SRC/usr/bin/thor-panel-ui" <<'PY' && ok "WindowGuard.sweep no-ops when disabled" || bad "guard still moves when disabled"
import importlib.machinery, importlib.util, os, sys, tempfile
from pathlib import Path

ui = sys.argv[1]
rt = tempfile.mkdtemp()
os.environ["XDG_RUNTIME_DIR"] = rt
loader = importlib.machinery.SourceFileLoader("thor_panel_ui_guard", ui)
spec = importlib.util.spec_from_loader(loader.name, loader)
m = importlib.util.module_from_spec(spec)
loader.exec_module(m)

def fake_hypr(cmd, *a):
    if cmd == "clients":
        return [{"monitor": "DSI-1", "class": "kitty", "address": "0x1", "title": "term"}]
    return None

m._hypr_j = fake_hypr
moved = []
g = m.WindowGuard()
g._move = lambda addr: (moved.append(addr), True)[1]
assert g.enabled is False
assert g.sweep() == 0 and moved == []
g.enabled = True
assert g.sweep() == 1 and moved == ["0x1"]
g.enabled = False
moved.clear()
assert g.sweep() == 0 and moved == []

m.mark_mapped()
assert m.mapped_flag()
assert (Path(rt) / f"thor-panel-{os.getuid()}" / "ready").is_file()
assert (Path(rt) / f"thor-panel-{os.getuid()}" / "ui.pid").read_text().strip() == str(os.getpid())
m.mark_unmapped()
assert not m.mapped_flag()
assert (Path(rt) / f"thor-panel-{os.getuid()}" / "ui.pid").is_file()
vis = m.VisibilityIpc()
seen = []
vis.bind(lambda want: seen.append(want))
vis.request(False)
vis.request(True)
assert seen == [False, True], seen
import shutil
shutil.rmtree(rt, ignore_errors=True)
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
grep -q 'setup.thor.diagnostics.dp' /tmp/thor-menu-test.jsonc && ok "gen-menu emits DP / Type-C diag" || bad "gen-menu dp"
grep -q 'setup.thor.panel' "$SRC/usr/share/omarchy-thor/menu.jsonc" && ok "shipped menu has panel" || bad "shipped menu"
grep -q 'setup.thor.diagnostics.dp' "$SRC/usr/share/omarchy-thor/menu.jsonc" && ok "shipped menu has DP diag" || bad "shipped menu dp"
export PATH="$SRC/usr/bin:$PATH"
export PYTHONPATH="$SRC/usr/lib/omarchy-thor${PYTHONPATH:+:$PYTHONPATH}"
"$SRC/usr/bin/thor-button-guide" --l1-show | grep -qi 'control panel' && ok "L1 legend: panel" || bad "L1 legend panel"
"$SRC/usr/bin/thor-button-guide" --l1-show | grep -qi 'fullscreen' && ok "L1 legend: Home fullscreen" || bad "L1 legend Home"
"$SRC/usr/bin/thor-button-guide" --text | grep -qi 'control panel' && ok "full guide: panel" || bad "full guide panel"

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
grep -q 'def set_brightness' "$SRC/usr/bin/thor-panel-ui" && ok "brightness writes absolute N%" || bad "no set_brightness"
if grep -nE 'bump_brightness|else "Bot"' "$SRC/usr/bin/thor-panel-ui"; then
  bad "old −/+ Top/Bot brightness rows still present"
else
  ok "old −/+ Top/Bot brightness rows gone"
fi
grep -q '"Main"' "$SRC/usr/bin/thor-panel-ui" && grep -q '"Bottom"' "$SRC/usr/bin/thor-panel-ui" \
  && ok "brightness labels are Main / Bottom" || bad "brightness labels not Main/Bottom"
grep -q 'BRIGHTNESS_DEBOUNCE_MS' "$SRC/usr/bin/thor-panel-ui" && ok "brightness scale debounce constant" || bad "no brightness debounce"
grep -q 'handler_block_by_func' "$SRC/usr/bin/thor-panel-ui" && ok "scale sync blocks handlers" || bad "no handler_block"
grep -q 'def wifi_tile_text' "$SRC/usr/bin/thor-panel-ui" && ok "wifi_tile_text helper" || bad "no wifi_tile_text"
grep -q 'def _wireless_iface' "$SRC/usr/bin/thor-panel-ui" && ok "Wi-Fi tile uses wireless iface" || bad "no _wireless_iface"
if grep -n 'f"{iface} up"' "$SRC/usr/bin/thor-panel-ui"; then
  bad "Wi-Fi tile still headlines raw iface up"
else
  ok "no raw wlan0-up Wi-Fi headline"
fi
if grep -n 'net.get("iface")' "$SRC/usr/bin/thor-panel-ui"; then
  bad "Wi-Fi subtitle still dumps the iface name"
else
  ok "Wi-Fi subtitle is not the iface name"
fi
grep -q 'thor-ctl' "$SRC/usr/bin/thor-panel-ui" && ok "fan/profile/LED via thor-ctl" || bad "no thor-ctl"
grep -q 'omarchy-launch-wifi' "$SRC/usr/bin/thor-panel-ui" && ok "Wi-Fi opens omarchy-launch-wifi" || bad "no omarchy-launch-wifi"
grep -q 'omarchy-launch-bluetooth' "$SRC/usr/bin/thor-panel-ui" && ok "BT opens omarchy-launch-bluetooth" || bad "no omarchy-launch-bluetooth"
if grep -nE 'nmtui|nm-connection-editor|nmcli +dev +wifi|nmcli +connect' "$SRC/usr/bin/thor-panel-ui"; then
  bad "panel invents a NetworkManager UI"
else
  ok "no invented NM Wi-Fi UI"
fi
grep -q 'power_now' "$SRC/usr/bin/thor-panel-ui" && ok "battery reads power_now" || bad "no power_now"
grep -q 'charge_counter' "$SRC/usr/bin/thor-panel-ui" && ok "battery reads charge_counter" || bad "no charge_counter"
grep -q 'time_to_empty_avg' "$SRC/usr/bin/thor-panel-ui" && ok "battery reads time_to_empty_avg" || bad "no time_to_empty_avg"
grep -q 'time_to_full_avg' "$SRC/usr/bin/thor-panel-ui" && ok "battery reads time_to_full_avg" || bad "no time_to_full_avg"
if grep -q '_ctl_get("fan-mode")' "$SRC/usr/bin/thor-panel-ui"; then
  bad "refresh still spawns thor-ctl get fan-mode"
else
  ok "fan status is the mode file + pwm1 (no thor-ctl on tick)"
fi
grep -q 'fan_apply_now' "$SRC/usr/bin/thor-ctl" && ok "thor-ctl fan-mode applies PWM now" || bad "thor-ctl fan-mode has no PWM apply"
grep -q "trap 'apply_current_pwm 1' USR1" "$SRC/usr/bin/thor-fancontrol" && ok "thor-fancontrol USR1 applies PWM" || bad "no USR1 apply in thor-fancontrol"
grep -q 'GLib.timeout_add(REFRESH_MS, refresh)' "$SRC/usr/bin/thor-panel-ui" && ok "refresh uses REFRESH_MS" || bad "refresh still hardcoded 1000ms"
if grep -n 'timeout_add(1000, refresh)' "$SRC/usr/bin/thor-panel-ui"; then
  bad "refresh still 1000ms"
else
  ok "no 1000ms helper-tick refresh"
fi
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
grep -q 'hl.layer_rule' "$SRC/usr/share/omarchy-thor/hypr/thor.lua" \
  && grep -q 'namespace = "^wvkbd$"' "$SRC/usr/share/omarchy-thor/hypr/thor.lua" \
  && grep -q 'above_lock = 2' "$SRC/usr/share/omarchy-thor/hypr/thor.lua" \
  && ok "thor.lua wvkbd layer_rule above_lock = 2" \
  || bad "thor.lua missing wvkbd above_lock layer rule"
if grep -q 'transform = 1' "$SRC/usr/share/omarchy-thor/hypr/thor.lua"; then
  bad "thor.lua still sets touch transform = 1"
else
  ok "no leftover touch transform = 1"
fi
grep -q 'monitor = "DSI-1"' "$SRC/usr/share/omarchy-thor/hypr/thor-panel.lua" && ok "fallback window rule pins DSI-1" || bad "no DSI-1 window rule"
grep -q 'size = {496, 432}' "$SRC/usr/share/omarchy-thor/hypr/thor-panel.lua" && ok "fallback window size is 496x432" || bad "fallback size not 496x432"

echo "=== notification route (stability C) ==="
NOTIF=$SRC/usr/lib/thor/notif-top-only
[[ -x $NOTIF ]] && ok "notif-top-only is executable" || bad "notif-top-only not executable"
[[ -f $SRC/usr/share/libalpm/hooks/thor-notif-top-only.hook ]] && ok "notif hook present" || bad "no notif hook"
grep -q 'Service.qml' "$SRC/usr/share/libalpm/hooks/thor-notif-top-only.hook" && ok "notif hook watches Service.qml" || bad "notif hook target"
# toast() stays the Omarchy sender — no new notification stack
grep -q 'omarchy-notification-send' "$SRC/usr/bin/thor-panel-ui" && ok "panel toast still uses omarchy-notification-send" || bad "toast() no longer uses omarchy-notification-send"
if grep -nE 'dunst|mako|swaync' "$SRC/usr/bin/thor-panel-ui" "$SRC/usr/bin/thor-panel" "$SRC/usr/lib/thor/notif-top-only"; then
  bad "invented a second notification stack"
else
  ok "no dunst/mako/swaync stack"
fi
# PR-A / PR-B must not regress
grep -q 'class StatsPump' "$SRC/usr/bin/thor-panel-ui" && ok "PR-A StatsPump still present" || bad "PR-A StatsPump gone"
grep -q 'class VisibilityIpc' "$SRC/usr/bin/thor-panel-ui" && ok "PR-B VisibilityIpc still present" || bad "PR-B VisibilityIpc gone"

# 4.5 Service.qml snippets the patcher must rewrite
cat >"$NFIX/Service.qml" <<'QML'
Item {
  function awayFrom(name) { return fullscreenAway && fullscreenOn(name) }
  function routeAround(name) {
    if (!awayFrom(name)) return name
    return ""
  }
  Variants {
    id: surfaceVariants
    model: Quickshell.screens

    PanelWindow {
      id: surface
      screen: modelData
    }
  }
}
QML
python3 - "$NOTIF" "$NFIX/Service.qml" <<'PY' && ok "notif-top-only patches 4.5 awayFrom + surfaceVariants" || bad "4.5 Service.qml patch"
import pathlib, subprocess, sys
src, qml = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
assert "function awayFrom(name) { return fullscreenAway && fullscreenOn(name) }" in qml.read_text()
code = src.read_text().replace(
    'p = "/usr/share/omarchy/shell/plugins/notifications/Service.qml"',
    f"p = {str(qml)!r}",
)
modp = qml.parent / "run_patch.py"
modp.write_text(code)
r = subprocess.run([sys.executable, str(modp)], capture_output=True, text=True)
assert r.returncode == 0, (r.stdout, r.stderr)
out = qml.read_text()
assert 'name === "DSI-1"' in out, out
assert 'Quickshell.screens.filter(s => s.name !== "DSI-1")' in out, out
assert "surfaceVariants" in out
r2 = subprocess.run([sys.executable, str(modp)], capture_output=True, text=True)
assert r2.returncode == 0 and "already applied" in r2.stdout, r2.stdout
print(r.stdout.strip())
PY

cat >"$NFIX/legacy.qml" <<'QML'
  Variants {
    model: Quickshell.screens

    PanelWindow {
      id: popupWindow
      visible: popupModel.count > 0
    }
  }
QML
python3 - "$NOTIF" "$NFIX/legacy.qml" <<'PY' && ok "notif-top-only patches legacy popupWindow Variants" || bad "legacy popupWindow patch"
import pathlib, subprocess, sys
src, qml = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
code = src.read_text().replace(
    'p = "/usr/share/omarchy/shell/plugins/notifications/Service.qml"',
    f"p = {str(qml)!r}",
)
modp = qml.parent / "run_legacy.py"
modp.write_text(code)
r = subprocess.run([sys.executable, str(modp)], capture_output=True, text=True)
assert r.returncode == 0, r.stderr
out = qml.read_text()
assert 'Quickshell.screens.filter(s => s.name !== "DSI-1")' in out, out
assert "popupWindow" in out
PY

python3 - "$NOTIF" <<'PY' && ok "notif-top-only skips a missing Service.qml" || bad "missing Service.qml is not skipped"
import pathlib, subprocess, sys, tempfile
src = pathlib.Path(sys.argv[1])
code = src.read_text().replace(
    'p = "/usr/share/omarchy/shell/plugins/notifications/Service.qml"',
    'p = "/tmp/omarchy-thor-missing-Service.qml"',
)
modp = pathlib.Path(tempfile.mkdtemp()) / "run_missing.py"
modp.write_text(code)
r = subprocess.run([sys.executable, str(modp)], capture_output=True, text=True)
assert r.returncode == 0, r.stderr
assert "skip" in r.stderr, r.stderr
PY

# shell.json seed: default → specific/DSI-2; custom left alone; remove only ours
SPEC=$SRC/usr/share/omarchy-thor/notifications.json
python3 - "$SPEC" <<'PY' && ok "notifications.json seeds specific + DSI-2" || bad "notifications.json"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["displayMode"] == "specific" and d["displayName"] == "DSI-2", d
PY

jq --slurpfile d "$SPEC" --argjson remove 0 '
  (.notifications // {}) as $cur
  | ($cur.displayMode // "active") as $mode
  | ($cur.displayName // "") as $name
  | def ours: $mode == $d[0].displayMode and $name == $d[0].displayName;
  def unset: ($mode == "active" or $mode == "" or $mode == null) and ($name == "");
  if unset or ours then
    .notifications = ($cur + {displayMode: $d[0].displayMode, displayName: $d[0].displayName})
  else . end
' <<<"{\"bar\":{}}" >"$NFIX/seeded.json"
python3 - "$NFIX/seeded.json" <<'PY' && ok "sync seeds default shell.json to DSI-2" || bad "default seed"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["notifications"]["displayMode"] == "specific", d
assert d["notifications"]["displayName"] == "DSI-2", d
PY

jq --slurpfile d "$SPEC" --argjson remove 0 '
  (.notifications // {}) as $cur
  | ($cur.displayMode // "active") as $mode
  | ($cur.displayName // "") as $name
  | def ours: $mode == $d[0].displayMode and $name == $d[0].displayName;
  def unset: ($mode == "active" or $mode == "" or $mode == null) and ($name == "");
  if unset or ours then
    .notifications = ($cur + {displayMode: $d[0].displayMode, displayName: $d[0].displayName})
  else . end
' <<<"{\"notifications\":{\"displayMode\":\"all\",\"historyHours\":24}}" >"$NFIX/custom.json"
python3 - "$NFIX/custom.json" <<'PY' && ok "sync leaves a custom displayMode alone" || bad "custom displayMode overwritten"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["notifications"]["displayMode"] == "all", d
assert "displayName" not in d["notifications"], d
assert d["notifications"]["historyHours"] == 24, d
PY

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
