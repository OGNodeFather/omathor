#!/usr/bin/env bash
# Offline DisplayPort / Type-C diagnostics (no Thor, no DRM card required).
# Covers shipped files, SKIP-with-reason when no sink, and a fake connected sysroot.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
SRC=$ROOT/src
REPO=$(cd "$ROOT/../.." && pwd)
DIAG=$SRC/usr/bin/thor-dp-diag
SELF=$SRC/usr/bin/thor-selftest
HIFI=$SRC/usr/share/alsa/ucm2/AYN/Thor/HiFi.conf
LUA=$SRC/usr/share/omarchy-thor/hypr/thor.lua
KCFG=$REPO/kernel/config-7.2.0-thor-omarchy+
fail=0
ok() { echo "  [OK]   $*"; }
bad() { echo "  [FAIL] $*"; fail=1; }

echo "=== syntax / inventory ==="
bash -n "$DIAG" && ok "thor-dp-diag bash -n" || bad "thor-dp-diag bash -n"
bash -n "$SELF" && ok "thor-selftest bash -n" || bad "thor-selftest bash -n"
grep -q 'output = "DP-1"' "$LUA" && ok "thor.lua has DP-1 preferred/auto-right" || bad "thor.lua missing DP-1"
grep -q 'SectionDevice."DisplayPort"' "$HIFI" && ok "HiFi.conf has DisplayPort" || bad "HiFi.conf DisplayPort"
grep -q 'JackControl "DP0 Jack"' "$HIFI" && ok "HiFi.conf DP0 Jack" || bad "HiFi.conf DP0 Jack"
grep -q 'DISPLAY_PORT_RX_0' "$HIFI" && ok "HiFi.conf DISPLAY_PORT_RX_0" || bad "HiFi.conf DISPLAY_PORT_RX_0"
if [[ -f $KCFG ]]; then
  for s in CONFIG_DRM_MSM_DP=y CONFIG_TYPEC_DP_ALTMODE=y CONFIG_UCSI_PMIC_GLINK=y \
           CONFIG_TYPEC_QCOM_PMIC=y CONFIG_QCOM_PMIC_GLINK=y CONFIG_TYPEC=y; do
    grep -q "^$s" "$KCFG" && ok "kernel config $s" || bad "kernel config missing $s"
  done
else
  info() { echo "         $*"; }
  info "kernel config not in tree ($KCFG)"
fi
grep -q 'setup.thor.diagnostics.dp' "$SRC/usr/share/omarchy-thor/menu.jsonc" \
  && ok "menu has DP / Type-C diag" || bad "menu missing diagnostics.dp"
grep -q 'thor-dp-diag' "$ROOT/tools/gen-menu.py" && ok "gen-menu.py emits DP diag" || bad "gen-menu.py"

run_diag() {
  THOR_SELFTEST_ROOT=$1 "$DIAG" 2>&1 || true
}

echo "=== package src (no /sys) — expected SKIP, no FAIL ==="
out=$(run_diag "$SRC")
printf '%s\n' "$out" | sed 's/^/         /'
echo "$out" | grep -q '\[OK\].*UCM DisplayPort device shipped' && ok "src: UCM DisplayPort" || bad "src: UCM DisplayPort"
echo "$out" | grep -q '\[OK\].*Hyprland stanza for DP-1' && ok "src: Hyprland DP-1" || bad "src: Hyprland DP-1"
echo "$out" | grep -q '\[OK\].*ADSP blacklist guard' && ok "src: ADSP guard" || bad "src: ADSP guard"
echo "$out" | grep -q '\[SKIP\].*no /.*/sys/class/drm' && ok "src: SKIP DRM (no sysfs)" || bad "src: expected DRM SKIP"
echo "$out" | grep -q '\[SKIP\].*typec class missing' && ok "src: SKIP typec (no sysfs)" || bad "src: expected typec SKIP"
echo "$out" | grep -q '\[SKIP\].*DP audio' && ok "src: SKIP DP audio (no sink)" || bad "src: expected DP audio SKIP"
echo "$out" | grep -qiE 'DP (video|audio) works|DisplayPort works' && bad "src: invented a 'DP works' claim" \
  || ok "src: does not claim DP works"
if echo "$out" | grep -q '\[FAIL\]'; then
  bad "src: unexpected FAIL off-device"
else
  ok "src: no FAIL off-device"
fi

echo "=== selftest DP-only against package src ==="
out=$(THOR_SELFTEST_ROOT=$SRC THOR_SELFTEST_DP_ONLY=1 "$SELF" 2>&1 || true)
echo "$out" | grep -q '\[OK\].*UCM DisplayPort' && ok "selftest DP-only sees UCM" || bad "selftest DP-only UCM"
echo "$out" | grep -q '\[SKIP\].*DP audio' && ok "selftest DP-only SKIP audio" || bad "selftest DP-only audio skip"
echo "$out" | grep -q '\[FAIL\]' && bad "selftest DP-only FAIL off-device" || ok "selftest DP-only no FAIL"

# Fake sysroot: disconnected DP-1, typec port with no partner (the usual no-cable case).
FAKE=$(mktemp -d)
cleanup() { rm -rf "$FAKE"; }
trap cleanup EXIT
mkdir -p "$FAKE/usr/share/alsa/ucm2/AYN/Thor"
mkdir -p "$FAKE/usr/share/omarchy-thor/hypr"
mkdir -p "$FAKE/usr/lib/tmpfiles.d"
cp "$HIFI" "$FAKE/usr/share/alsa/ucm2/AYN/Thor/HiFi.conf"
cp "$LUA" "$FAKE/usr/share/omarchy-thor/hypr/thor.lua"
cp "$SRC/usr/lib/tmpfiles.d/thor-adsp.conf" "$FAKE/usr/lib/tmpfiles.d/thor-adsp.conf"

mkdir -p "$FAKE/sys/class/drm/card0-DSI-1" "$FAKE/sys/class/drm/card0-DSI-2" \
         "$FAKE/sys/class/drm/card0-DP-1" "$FAKE/sys/class/typec/port0"
echo connected >"$FAKE/sys/class/drm/card0-DSI-1/status"
echo connected >"$FAKE/sys/class/drm/card0-DSI-2/status"
printf '1080x1240\n' >"$FAKE/sys/class/drm/card0-DSI-1/modes"
printf '1080x1920\n' >"$FAKE/sys/class/drm/card0-DSI-2/modes"
echo enabled >"$FAKE/sys/class/drm/card0-DSI-1/enabled"
echo enabled >"$FAKE/sys/class/drm/card0-DSI-2/enabled"
echo On >"$FAKE/sys/class/drm/card0-DSI-1/dpms"
echo On >"$FAKE/sys/class/drm/card0-DSI-2/dpms"
echo disconnected >"$FAKE/sys/class/drm/card0-DP-1/status"
echo disabled >"$FAKE/sys/class/drm/card0-DP-1/enabled"
echo Off >"$FAKE/sys/class/drm/card0-DP-1/dpms"
: >"$FAKE/sys/class/drm/card0-DP-1/modes"
: >"$FAKE/sys/class/drm/card0-DP-1/edid"
echo '[device] host' >"$FAKE/sys/class/typec/port0/data_role"
echo 'sink [source]' >"$FAKE/sys/class/typec/port0/power_role"
echo dual >"$FAKE/sys/class/typec/port0/port_type"
echo 1.2 >"$FAKE/sys/class/typec/port0/usb_typec_revision"
mkdir -p "$FAKE/sys/class/typec/port0/port0.0"
echo ff01 >"$FAKE/sys/class/typec/port0/port0.0/svid"
echo DisplayPort >"$FAKE/sys/class/typec/port0/port0.0/description"
echo no >"$FAKE/sys/class/typec/port0/port0.0/active"

echo "=== fake sysroot: no cable / no modes ==="
out=$(run_diag "$FAKE")
printf '%s\n' "$out" | sed 's/^/         /'
echo "$out" | grep -q 'card0-DP-1' && echo "$out" | grep -q 'disconnected' \
  && ok "fake: reports DP-1 disconnected" || bad "fake: DP-1 status"
echo "$out" | grep -q '\[SKIP\].*no cable / no sink' && ok "fake: SKIP no cable/no modes" \
  || bad "fake: expected no-cable SKIP"
echo "$out" | grep -q '\[OK\].*USB-C typec port' && ok "fake: typec port readable" \
  || bad "fake: typec port"
echo "$out" | grep -q '\[SKIP\].*no Type-C partner' && ok "fake: SKIP no partner" \
  || bad "fake: expected no-partner SKIP"
echo "$out" | grep -q 'SVID 0xff01' && ok "fake: port lists DP SVID" || bad "fake: DP SVID"
echo "$out" | grep -q '\[SKIP\].*DP audio' && ok "fake: SKIP DP audio" || bad "fake: DP audio skip"
echo "$out" | grep -qiE 'DP (video|audio) works|DisplayPort works' && bad "fake: invented DP works" \
  || ok "fake: no 'DP works' claim"
echo "$out" | grep -q '\[FAIL\]' && bad "fake disconnected: unexpected FAIL" || ok "fake disconnected: no FAIL"

# Connected + modes + partner DP alt-mode active (still must not claim "works").
echo connected >"$FAKE/sys/class/drm/card0-DP-1/status"
echo enabled >"$FAKE/sys/class/drm/card0-DP-1/enabled"
echo On >"$FAKE/sys/class/drm/card0-DP-1/dpms"
printf '1920x1080\n3840x2160\n' >"$FAKE/sys/class/drm/card0-DP-1/modes"
dd if=/dev/zero of="$FAKE/sys/class/drm/card0-DP-1/edid" bs=128 count=1 status=none
mkdir -p "$FAKE/sys/class/typec/port0/port0-partner/mode0"
echo partner >"$FAKE/sys/class/typec/port0/port0-partner/type"
echo 1 >"$FAKE/sys/class/typec/port0/port0-partner/number_of_alternate_modes"
echo none >"$FAKE/sys/class/typec/port0/port0-partner/accessory_mode"
echo ff01 >"$FAKE/sys/class/typec/port0/port0-partner/mode0/svid"
echo 1 >"$FAKE/sys/class/typec/port0/port0-partner/mode0/mode"
echo yes >"$FAKE/sys/class/typec/port0/port0-partner/mode0/active"
echo DisplayPort >"$FAKE/sys/class/typec/port0/port0-partner/mode0/description"

echo "=== fake sysroot: connected + modes (still unverified) ==="
out=$(run_diag "$FAKE")
printf '%s\n' "$out" | sed 's/^/         /'
echo "$out" | grep -q 'status=connected' && echo "$out" | grep -q 'modes=2' \
  && ok "connected: DP-1 connected with 2 modes" || bad "connected: modes/status"
echo "$out" | grep -q 'hardware-unverified' && ok "connected: still says hardware-unverified" \
  || bad "connected: missing unverified wording"
echo "$out" | grep -q 'DP alt mode is \*active\*' && ok "connected: DP alt-mode active" \
  || bad "connected: alt-mode"
echo "$out" | grep -qiE 'DP (video|audio) works|DisplayPort works' && bad "connected: invented DP works" \
  || ok "connected: no 'DP works' claim"
echo "$out" | grep -q 'Do not treat this tool as evidence that DP works' \
  && ok "connected: disclaimer present" || bad "connected: disclaimer"

echo "=== connected but no modes ==="
: >"$FAKE/sys/class/drm/card0-DP-1/modes"
out=$(run_diag "$FAKE")
echo "$out" | grep -q '\[SKIP\].*connected but no modes' && ok "HPD without modes is SKIP" \
  || bad "expected connected-but-no-modes SKIP"

echo
if (( fail )); then echo "FAILED"; exit 1; fi
echo "all DP / Type-C offline checks passed"
