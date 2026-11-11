#!/usr/bin/env bash
# Offline input-defaults polish (no Thor, no InputPlumber, no evdev).
# Inventory + discoverability: desktop vs gamepad is InputPlumber remap only.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
SRC=$ROOT/src
REPO=$(cd "$ROOT/../.." && pwd)
PAD=$SRC/usr/bin/thor-pad-mode
GUIDE=$SRC/usr/bin/thor-button-guide
SELF=$SRC/usr/bin/thor-selftest
SYNC=$SRC/usr/bin/omarchy-thor-sync
GUARD=$SRC/usr/lib/thor/inputplumber-guard
UDEV=$SRC/usr/lib/udev/rules.d/61-thor-gamepad-joystick.rules
MENU=$SRC/usr/share/omarchy-thor/menu.jsonc
GEN=$ROOT/tools/gen-menu.py
L1=$SRC/usr/share/omarchy-thor/hypr/thor-l1.lua
P=$SRC/usr/share/thor/inputplumber
DESK=$P/profiles/thor-desktop.yaml
GAME=$P/profiles/thor-gamepad.yaml
fail=0
ok() { echo "  [OK]   $*"; }
bad() { echo "  [FAIL] $*"; fail=1; }

echo "=== syntax / inventory ==="
for f in "$PAD" "$GUIDE" "$SELF" "$SYNC" "$GUARD" "$SRC/usr/bin/thor-ctl" \
         "$SRC/usr/bin/thor-remap-menu" "$SRC/usr/bin/thor-l1-legend" \
         "$SRC/usr/bin/thor-guide-hint"; do
  bash -n "$f" && ok "bash -n ${f#"$SRC/"}" || bad "bash -n ${f#"$SRC/"}"
done
[[ -f $DESK && -f $GAME ]] && ok "package profiles desktop+gamepad" || bad "package profiles"
[[ -f $P/ayn_mcu.yaml && -f $P/02-ayn-thor-controller.yaml ]] \
  && ok "package InputPlumber device + MCU map" || bad "package IP device/MCU"
[[ -f $UDEV ]] && ok "udev 61-thor-gamepad-joystick.rules" || bad "udev rule"
[[ -f $L1 ]] && ok "thor-l1.lua" || bad "thor-l1.lua"
[[ -f $REPO/kernel/dts-patches/0001-arm64-dts-qcom-qcs8550-ayn-thor-set-gamepad-axis-range.patch ]] \
  && ok "in-tree DTS axis-range patch (unchanged by this polish)" \
  || bad "missing DTS axis-range patch"

echo "=== overlay vs package (device/MCU maps) ==="
if diff -q "$REPO/overlay/etc/inputplumber/capability_maps.d/ayn_mcu.yaml" "$P/ayn_mcu.yaml" >/dev/null \
   && diff -q "$REPO/overlay/usr/share/thor/inputplumber/ayn_mcu.yaml" "$P/ayn_mcu.yaml" >/dev/null; then
  ok "overlay ayn_mcu.yaml matches package"
else
  bad "overlay ayn_mcu.yaml differs from package"
fi
if diff -q "$REPO/overlay/etc/inputplumber/devices.d/02-ayn-thor-controller.yaml" \
           "$P/02-ayn-thor-controller.yaml" >/dev/null \
   && diff -q "$REPO/overlay/usr/share/thor/inputplumber/02-ayn-thor-controller.yaml" \
              "$P/02-ayn-thor-controller.yaml" >/dev/null; then
  ok "overlay 02-ayn-thor-controller.yaml matches package"
else
  bad "overlay controller yaml differs from package"
fi
if [[ -e $REPO/overlay/usr/share/thor/inputplumber/profiles ]]; then
  bad "overlay unexpectedly has InputPlumber profiles (package is the source)"
else
  ok "desktop/gamepad profiles live in the package only"
fi

echo "=== defaults / bindings ==="
grep -q 'thor-pad-mode desktop' "$GUARD" && ok "boot default is desktop (inputplumber-guard)" \
  || bad "guard does not load desktop"
grep -q 'keyboard: KeyF19' "$DESK" && ok "desktop L1 -> F19" || bad "desktop L1"
grep -q 'name: RightStick' "$DESK" && ok "desktop right stick pointer" || bad "desktop pointer"
grep -q '^mapping: \[\]' "$GAME" && ok "gamepad mapping empty (pass-through)" || bad "gamepad not empty"
grep -q 'keyboard: KeyF24' "$P/ayn_mcu.yaml" && ok "AYN key -> KeyF24" || bad "AYN key F24"
grep -q 'button: QuickAccess' "$P/ayn_mcu.yaml" && ok "Back BTN_BACK -> QuickAccess" || bad "Back cap map"
grep -q 'keyboard: KeyF1' "$P/ayn_mcu.yaml" && bad "Back still KeyF1 in cap map" || ok "Back is not KeyF1"
grep -q 'button: QuickAccess' "$DESK" && grep -q 'keyboard: KeyBack' "$DESK" \
  && ok "desktop Back -> KeyBack" || bad "desktop Back"
grep -q 'XF86Back' "$L1" && ok "L1+Back screenshot on XF86Back" || bad "L1+Back keysym"
grep -q 'o.bind("F24"' "$SYNC" && grep -q 'thor-pad-mode toggle' "$SYNC" \
  && ok "Hyprland F24 bind in omarchy-thor-sync" || bad "F24 bind"
grep -q 'o.bind("XF86Launch9"' "$SYNC" \
  && grep -q 'thor-osk toggle' "$SYNC" \
  && grep -q 'locked = true' "$SYNC" \
  && ok "Hyprland XF86Launch9 OSK toggle bindl in omarchy-thor-sync" \
  || bad "XF86Launch9 OSK bind"
grep -q 'o.bind("XF86Launch8"' "$SYNC" \
  && grep -q 'thor-guide toggle' "$SYNC" \
  && ok "Hyprland XF86Launch8 controller guide bindl" \
  || bad "XF86Launch8 guide bind"
grep -q 'omarchy-system-lid-close' "$SYNC" \
  && ok "lid-close still omarchy-system-lid-close" \
  || bad "lid-close bind changed"
grep -q 'LIBINPUT_IGNORE_DEVICE' "$UDEV" && ok "raw pad ignored by libinput" || bad "udev ignore"
grep -q 'thor-l1' "$L1" && grep -q 'Gamepad mode (thor-gamepad.yaml) never sends F19' "$L1" \
  && ok "L1 layer is desktop-only (no F19 in gamepad)" || bad "L1 layer comment/scope"

echo "=== help / menu labels ==="
python3 "$GEN" /tmp/thor-input-menu.jsonc >/dev/null
grep -q 'How desktop vs gamepad works' /tmp/thor-input-menu.jsonc \
  && ok "gen-menu emits controller help" || bad "gen-menu help"
grep -q 'Desktop mode (right stick = mouse)' /tmp/thor-input-menu.jsonc \
  && ok "gen-menu desktop label" || bad "gen-menu desktop"
grep -q 'Gamepad mode (InputPlumber remap)' /tmp/thor-input-menu.jsonc \
  && ok "gen-menu gamepad label" || bad "gen-menu gamepad"
if diff -q /tmp/thor-input-menu.jsonc "$MENU" >/dev/null; then
  ok "shipped menu.jsonc matches gen-menu.py"
else
  bad "shipped menu.jsonc stale (run make-source.sh)"
fi
"$PAD" help | grep -q 'not Steam Deck' && ok "thor-pad-mode help: not Steam Deck" \
  || bad "pad-mode help"
"$PAD" help | grep -q 'not EmulationStation' && ok "thor-pad-mode help: not ES" \
  || bad "pad-mode help ES"
"$PAD" help-custom | grep -q 'thor-desktop.yaml' && ok "thor-pad-mode help-custom" \
  || bad "help-custom"
"$GUIDE" --text | grep -q 'InputPlumber remap only' && ok "button guide: IP remap only" \
  || bad "button guide wording"
"$GUIDE" --text | grep -qi 'control panel' && ok "button guide still lists panel" \
  || bad "button guide lost panel"
"$GUIDE" --l1-show | grep -qi 'fullscreen' && ok "L1 legend still lists Home fullscreen" \
  || bad "L1 legend"

echo "=== no invented frontends ==="
if grep -RE 'steamdeck|Steam Deck game mode|emulationstation|EmulationStation frontend|gamescope session' \
     "$PAD" "$GUIDE" "$SELF" "$MENU" "$DESK" "$GAME" 2>/dev/null \
     | grep -viE 'not Steam Deck|not EmulationStation|not a game launcher|not Steam Deck game mode'; then
  bad "wording claims a Steam Deck / ES frontend"
else
  ok "no Steam Deck game mode / ES frontend claim"
fi

echo "=== selftest input-only against package src ==="
out=$(THOR_SELFTEST_ROOT=$SRC THOR_SELFTEST_INPUT_ONLY=1 "$SELF" 2>&1 || true)
printf '%s\n' "$out" | sed 's/^/         /'
echo "$out" | grep -q '\[OK\].*profiles thor-desktop.yaml + thor-gamepad.yaml' \
  && ok "selftest sees profiles" || bad "selftest profiles"
echo "$out" | grep -q '\[OK\].*pass-through' && ok "selftest gamepad pass-through" \
  || bad "selftest pass-through"
echo "$out" | grep -q '\[OK\].*KeyF24' && ok "selftest AYN key F24" || bad "selftest F24"
echo "$out" | grep -q '\[OK\].*desktop mode on boot' && ok "selftest boot default" \
  || bad "selftest boot default"
echo "$out" | grep -q '\[OK\].*not Steam Deck' && ok "selftest help wording" \
  || bad "selftest help"
echo "$out" | grep -q '\[OK\].*right stick' && ok "selftest menu desktop label" \
  || bad "selftest menu desktop"
echo "$out" | grep -qiE 'Steam Deck game mode works|EmulationStation is the frontend' \
  && bad "selftest invented a frontend" || ok "selftest does not claim a frontend"
if echo "$out" | grep -q '\[FAIL\]'; then
  bad "selftest input-only reported FAIL off-device"
else
  ok "selftest input-only has no FAIL off-device"
fi

echo
if (( fail )); then echo "FAILED"; exit 1; fi
echo "all input-defaults offline checks passed"
