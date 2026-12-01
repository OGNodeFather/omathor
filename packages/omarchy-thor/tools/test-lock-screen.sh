#!/usr/bin/env bash
# Offline lock-screen / power-hold checks (no Thor, no Hyprland session).
# Syntax + packaging only. Hardware (pwrkey -> logind, wvkbd above the Quickshell
# lock, X at the lock screen) is untested.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
SRC=$ROOT/src
LID=$SRC/etc/systemd/logind.conf.d/30-thor-lid.conf
PWR=$SRC/etc/systemd/logind.conf.d/31-thor-power.conf
LUA=$SRC/usr/share/omarchy-thor/hypr/thor.lua
SYNC=$SRC/usr/bin/omarchy-thor-sync
OSK=$SRC/usr/bin/thor-osk
GUARD=$SRC/usr/lib/thor/placeholder-guard
fail=0
ok() { echo "  [OK]   $*"; }
bad() { echo "  [FAIL] $*"; fail=1; }

echo "=== logind drop-ins ==="
[[ -f $LID ]] && ok "30-thor-lid.conf present" || bad "30-thor-lid.conf missing"
[[ -f $PWR ]] && ok "31-thor-power.conf present" || bad "31-thor-power.conf missing"
if [[ -f $LID ]]; then
  grep -q '^HandleLidSwitch=ignore' "$LID" && ok "lid HandleLidSwitch=ignore" || bad "lid HandleLidSwitch"
  if grep -qE '^HandlePowerKey' "$LID"; then
    bad "30-thor-lid.conf must not set HandlePowerKey* (short press stays Omarchy ignore)"
  else
    ok "30-thor-lid.conf does not touch HandlePowerKey"
  fi
fi
if [[ -f $PWR ]]; then
  grep -q '^\[Login]$' "$PWR" && ok "31-thor-power.conf has [Login]" || bad "31-thor-power.conf section"
  grep -q '^HandlePowerKeyLongPress=poweroff' "$PWR" && ok "HandlePowerKeyLongPress=poweroff" \
    || bad "HandlePowerKeyLongPress"
  grep -q '^PowerKeyIgnoreInhibited=yes' "$PWR" && ok "PowerKeyIgnoreInhibited=yes" \
    || bad "PowerKeyIgnoreInhibited"
  if grep -qE '^HandlePowerKey=' "$PWR"; then
    bad "31-thor-power.conf must not set HandlePowerKey= (short press stays ignore)"
  else
    ok "31-thor-power.conf does not override HandlePowerKey"
  fi
  if grep -qE '^HandleLidSwitch' "$PWR"; then
    bad "31-thor-power.conf must not touch lid handling"
  else
    ok "31-thor-power.conf does not touch lid"
  fi
fi

echo "=== systemd-analyze cat-config (fake root) ==="
if command -v systemd-analyze >/dev/null 2>&1; then
  fake=$(mktemp -d)
  mkdir -p "$fake/etc/systemd/logind.conf.d" "$fake/usr/lib/systemd"
  printf '# stub\n[Login]\n' >"$fake/etc/systemd/logind.conf"
  cp "$LID" "$PWR" "$fake/etc/systemd/logind.conf.d/"
  if out=$(systemd-analyze --root="$fake" cat-config systemd/logind.conf 2>&1); then
    printf '%s\n' "$out" | grep -q 'HandlePowerKeyLongPress=poweroff' \
      && ok "cat-config merges HandlePowerKeyLongPress=poweroff" \
      || bad "cat-config missing HandlePowerKeyLongPress"
    printf '%s\n' "$out" | grep -q 'PowerKeyIgnoreInhibited=yes' \
      && ok "cat-config merges PowerKeyIgnoreInhibited=yes" \
      || bad "cat-config missing PowerKeyIgnoreInhibited"
    printf '%s\n' "$out" | grep -q 'HandleLidSwitch=ignore' \
      && ok "cat-config still has HandleLidSwitch=ignore" \
      || bad "cat-config lost lid ignore"
  else
    # Older systemd-analyze may reject --root for cat-config; fall back to a
    # local concatenate that matches drop-in lex order.
    echo "         systemd-analyze --root cat-config unavailable: $out"
    cat "$fake/etc/systemd/logind.conf" "$fake/etc/systemd/logind.conf.d/"*.conf >/tmp/thor-logind-merged.conf
    grep -q 'HandlePowerKeyLongPress=poweroff' /tmp/thor-logind-merged.conf \
      && ok "concatenated drop-ins have HandlePowerKeyLongPress" \
      || bad "concatenated drop-ins missing long-press"
  fi
  rm -rf "$fake"
else
  echo "         systemd-analyze not installed; skipped cat-config"
fi

echo "=== Hyprland Lua (syntax + lock OSK rule) ==="
grep -q 'hl.layer_rule({ match = { namespace = "^wvkbd$" }, above_lock = 2 })' "$LUA" \
  && ok "thor.lua wvkbd above_lock = 2" || bad "thor.lua layer_rule"
grep -q 'hl.layer_rule({ match = { namespace = "^thor-guide" }, above_lock = 2 })' "$LUA" \
  && ok "thor.lua thor-guide above_lock = 2" || bad "thor.lua missing thor-guide layer_rule"
# Compile-only: hl.* is provided by Hyprland at runtime.
if command -v luac >/dev/null 2>&1; then
  luac -p "$LUA" && ok "luac -p thor.lua" || bad "luac -p thor.lua"
  luac -p "$SRC/usr/share/omarchy-thor/hypr/thor-l1.lua" && ok "luac -p thor-l1.lua" || bad "luac -p thor-l1.lua"
elif command -v lua >/dev/null 2>&1; then
  lua -e "assert(loadfile('$LUA'))" && ok "lua loadfile thor.lua" || bad "lua loadfile thor.lua"
  lua -e "assert(loadfile('$SRC/usr/share/omarchy-thor/hypr/thor-l1.lua'))" \
    && ok "lua loadfile thor-l1.lua" || bad "lua loadfile thor-l1.lua"
else
  python3 - "$LUA" "$SRC/usr/share/omarchy-thor/hypr/thor-l1.lua" <<'PY' && ok "Lua files parse as balanced Lua (python fallback)" || bad "Lua parse fallback"
import pathlib, re, sys
# Cheap compile check: balanced quotes/brackets and no obvious syntax bombs.
# Not a Lua parser; luac/lua is preferred when installed.
for path in sys.argv[1:]:
    t = pathlib.Path(path).read_text(encoding="utf-8")
    if t.count("{") != t.count("}"):
        print(f"unbalanced {{}} in {path}", file=sys.stderr); sys.exit(1)
    if t.count("(") != t.count(")"):
        print(f"unbalanced () in {path}", file=sys.stderr); sys.exit(1)
    if "--[[" in t and "]]" not in t:
        print(f"unclosed long comment in {path}", file=sys.stderr); sys.exit(1)
PY
fi

echo "=== binds / commands (repo copies) ==="
bash -n "$SYNC" && ok "bash -n omarchy-thor-sync" || bad "bash -n omarchy-thor-sync"
bash -n "$OSK" && ok "bash -n thor-osk" || bad "bash -n thor-osk"
grep -q 'o.bind("XF86Launch9"' "$SYNC" \
  && grep -q 'thor-osk toggle' "$SYNC" \
  && grep -q '{ locked = true }' "$SYNC" \
  && ok "XF86Launch9 -> thor-osk toggle bindl (locked and unlocked)" \
  || bad "OSK bind"
grep -q 'o.bind("switch:on:gpio-keys-lid", nil, "omarchy-system-lid-close"' "$SYNC" \
  && ok "lid-close bind unchanged" || bad "lid-close bind changed"
grep -q 'show|start|on)' "$OSK" && ok "thor-osk implements show" || bad "thor-osk has no show"
grep -q 'namespace? == "wvkbd"' "$OSK" && ok "thor-osk waits for namespace wvkbd" || bad "thor-osk namespace"
# Desktop-mode Y (left / West) is KEY_F18 / XF86Launch9
grep -q 'keyboard: KeyF18' "$SRC/usr/share/thor/inputplumber/profiles/thor-desktop.yaml" \
  && ok "thor-desktop.yaml Y (West) -> KeyF18" || bad "desktop Y mapping"

echo "=== do-not-touch (idle / autologin / placeholder-guard) ==="
if grep -nE 'idle\.lock|lock-on-lid|require-login' "$SYNC" "$GUARD" 2>/dev/null | grep -q .; then
  bad "sync/placeholder-guard unexpectedly mentions idle/autologin lock policy"
else
  ok "no idle-lock / autologin policy edits in sync or placeholder-guard"
fi
grep -q 'rm -f "$dropin"' "$GUARD" && ok "placeholder-guard still removes autologin after password change" \
  || bad "placeholder-guard autologin removal missing"

echo "=== ROCKNIX #3636 audio sleep hook (lid lock unchanged) ==="
HOOK=$SRC/usr/lib/systemd/system-sleep/thor-audio-sleep
[[ -x $HOOK ]] && ok "thor-audio-sleep is executable" || bad "thor-audio-sleep missing/not executable"
if [[ -f $HOOK ]]; then
  grep -q 'SPDX-License-Identifier: GPL-2.0' "$HOOK" && ok "sleep hook SPDX GPL-2.0" || bad "sleep hook license"
  grep -q 'ROCKNIX/distribution/pull/3636' "$HOOK" && ok "sleep hook credits ROCKNIX #3636" || bad "sleep hook attribution"
  grep -q 'sleep.d/pre/003-audio' "$HOOK" && ok "sleep hook names ROCKNIX source path" || bad "sleep hook source path"
  if grep -vE '^\s*#' "$HOOK" | grep -qE 'HandleLidSwitch|autologin|HandlePowerKey=suspend'; then
    bad "sleep hook must not change lid/autologin/power-key policy"
  else
    ok "sleep hook does not touch lid/autologin/power-key"
  fi
  bash -n "$HOOK" && ok "bash -n thor-audio-sleep" || bad "bash -n thor-audio-sleep"
fi
DTS3=$(cd "$ROOT/../.." && pwd)/kernel/dts-patches/0003-arm64-dts-qcom-qcs8550-ayn-thor-wake-on-lid-open-only.patch
if [[ -f $DTS3 ]]; then
  grep -q 'wakeup-event-action = <EV_ACT_DEASSERTED>' "$DTS3" \
    && ok "dts-patches/0003 wakes on lid open only" || bad "dts-patches/0003 missing EV_ACT_DEASSERTED"
else
  bad "dts-patches/0003 missing"
fi

echo "=== packaging picks up 31-thor-power.conf ==="
# PKGBUILD copies src/ wholesale; the source tarball is src renamed.
grep -q 'cp -a --no-preserve=ownership \. "\$pkgdir/"' "$ROOT/PKGBUILD" \
  && ok "PKGBUILD still copies the whole src tree" || bad "PKGBUILD copy changed"
if [[ -x $ROOT/make-source.sh ]]; then
  (cd "$ROOT" && ./make-source.sh >/tmp/thor-make-source.out)
  tar=omarchy-thor-$(sed -n 's/^pkgver=//p' "$ROOT/PKGBUILD").tar.gz
  list=$(tar -tzf "$ROOT/$tar")
  grep -F 'etc/systemd/logind.conf.d/31-thor-power.conf' <<<"$list" >/dev/null \
    && ok "source tarball contains 31-thor-power.conf" \
    || bad "source tarball missing 31-thor-power.conf"
  grep -F 'usr/share/omarchy-thor/hypr/thor.lua' <<<"$list" >/dev/null \
    && ok "source tarball contains thor.lua" \
    || bad "source tarball missing thor.lua"
  grep -F 'usr/lib/systemd/system-sleep/thor-audio-sleep' <<<"$list" >/dev/null \
    && ok "source tarball contains thor-audio-sleep" \
    || bad "source tarball missing thor-audio-sleep"
else
  bad "make-source.sh missing"
fi

echo
if (( fail )); then echo "FAILED"; exit 1; fi
echo "all lock-screen offline checks passed"
