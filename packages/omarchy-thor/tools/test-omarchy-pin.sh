#!/usr/bin/env bash
# Offline checks for the Omarchy 4.5.0-3 stable pin (no Thor, no rootfs build).
# Hook dry-runs against 4.5.0-3 QML excerpts taken from the live aarch64
# package (sha256 verified 2026-11-11). Hardware remains untested.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
REPO=$(cd "$ROOT/../.." && pwd)
SRC=$ROOT/src
ENVF=$REPO/manifest/upstream.env
BOOT=$REPO/scripts/bootstrap-rootfs.sh
fail=0
ok() { echo "  [OK]   $*"; }
bad() { echo "  [FAIL] $*"; fail=1; }

echo "=== manifest pin ==="
# shellcheck disable=SC1090
source "$ENVF"
[[ $OMARCHY_CHANNEL == stable ]] && ok "OMARCHY_CHANNEL=stable" || bad "OMARCHY_CHANNEL=$OMARCHY_CHANNEL"
[[ $OMARCHY_PKG_SERVER == 'https://pkgs.omarchy.org/stable/$arch' ]] \
  && ok "OMARCHY_PKG_SERVER is stable" || bad "OMARCHY_PKG_SERVER=$OMARCHY_PKG_SERVER"
[[ $OMARCHY_VERSION == 4.5.0-3 ]] && ok "OMARCHY_VERSION=4.5.0-3" || bad "OMARCHY_VERSION=$OMARCHY_VERSION"
[[ $OMARCHY_PKG_SHA256 == d367067c1e35d6e99f7cd921e0a55ec6e46cb0d2bc681b1a4b39254c8c0416e7 ]] \
  && ok "OMARCHY_PKG_SHA256 matches live stable aarch64 tarball" || bad "OMARCHY_PKG_SHA256"
[[ $OMARCHY_SETTINGS_SHA256 == 2a81decbaeb873a354f2b9728cd0dfc8b633af101eed98e3945e2b6bf55c8c58 ]] \
  && ok "OMARCHY_SETTINGS_SHA256 matches live stable aarch64 tarball" || bad "OMARCHY_SETTINGS_SHA256"
[[ $OMARCHY_SOURCE_REPO == https://github.com/omacom/omarchy ]] \
  && ok "OMARCHY_SOURCE_REPO=omacom/omarchy" || bad "OMARCHY_SOURCE_REPO=$OMARCHY_SOURCE_REPO"
[[ $OMARCHY_SOURCE_TAG == v4.5.0 ]] && ok "OMARCHY_SOURCE_TAG=v4.5.0" || bad "tag"
[[ $OMARCHY_SOURCE_COMMIT == ac2690cd7be4f47e4a255f5e2e78d904d436b068 ]] \
  && ok "OMARCHY_SOURCE_COMMIT=v4.5.0 tip" || bad "commit"

echo "=== bootstrap fails the build on a version mismatch ==="
grep -q 'FATAL: omarchy' "$BOOT" && grep -q 'exit 1' "$BOOT" \
  && ok "bootstrap-rootfs.sh exits 1 when omarchy != pin" \
  || bad "bootstrap still only NOTE-s a version mismatch"
grep -q 'pkgs.omarchy.org/stable/' "$BOOT" \
  && ok "bootstrap checks the stable server string" || bad "bootstrap has no stable-server check"
grep -q 'OMARCHY_MIRROR=${OMARCHY_CHANNEL:-stable}' "$REPO/scripts/finalize-rootfs.sh" \
  && ok "finalize-rootfs.sh applies the stable channel template" \
  || bad "finalize-rootfs.sh still uses OMARCHY_MIRROR=rc"

echo "=== package list includes 4.5.0-3 hard depends ==="
for p in omarchy-speedtest omarchy-themes-intros omarchy-settings omarchy; do
  grep -qx "$p" "$REPO/manifest/omarchy-packages.txt" && ok "omarchy-packages.txt has $p" \
    || bad "omarchy-packages.txt missing $p"
done
grep -q 'omarchy-security-functions is provided by omarchy-settings' "$REPO/manifest/omarchy-packages.txt" \
  && ok "omarchy-packages.txt notes omarchy-security-functions provider" \
  || bad "missing security-functions note"

echo "=== IgnorePkg list ==="
IGN=$SRC/usr/share/omarchy-thor/pacman-ignorepkg
for p in linux-omarchy linux-omarchy-headers linux-omarchy-dtbs linux-omarchy-nvidia-open \
         linux-aarch64 linux-aarch64-headers linux-aurora linux-aurora-headers; do
  grep -qx "$p" "$IGN" && ok "IgnorePkg lists $p" || bad "IgnorePkg missing $p"
done
# Hyprland is a series hold, not IgnorePkg (0.56.x pkgrel from stable still applies).
if grep -qx hyprland "$IGN"; then
  bad "hyprland is in IgnorePkg (should be the 0.56 series hook)"
else
  ok "hyprland is held by thor-hold-hyprland, not IgnorePkg"
fi

echo "=== pacman-pins rewrites a template (survives omarchy-refresh-pacman) ==="
pins=$SRC/usr/lib/thor/pacman-pins
bash -n "$pins" && ok "bash -n pacman-pins" || bad "bash -n pacman-pins"
tmp=$(mktemp)
cat >"$tmp" <<'EOF'
[options]
HoldPkg = pacman glibc
Architecture = auto
[omarchy]
Server = https://pkgs.omarchy.org/stable/$arch
EOF
THOR_IGNOREPKG_FILE=$IGN bash "$pins" "$tmp"
grep -q '^IgnorePkg = .*linux-omarchy' "$tmp" && ok "pins insert IgnorePkg after [options]" || bad "pins IgnorePkg"
grep -q '^DisableSandboxFilesystem' "$tmp" && ok "pins insert DisableSandboxFilesystem" || bad "pins sandbox"
grep -q '^HoldPkg = pacman glibc' "$tmp" && ok "pins keep HoldPkg = pacman glibc" || bad "pins ate HoldPkg"
# Second run is idempotent and does not duplicate.
THOR_IGNOREPKG_FILE=$IGN bash "$pins" "$tmp"
n=$(grep -c '^IgnorePkg' "$tmp")
(( n == 1 )) && ok "pins IgnorePkg is a single line" || bad "IgnorePkg lines: $n"
# After a refresh-style wipe, pins come back.
cat >"$tmp" <<'EOF'
[options]
HoldPkg = pacman glibc
[omarchy]
Server = https://pkgs.omarchy.org/stable/$arch
EOF
THOR_IGNOREPKG_FILE=$IGN bash "$pins" "$tmp"
grep -q linux-omarchy "$tmp" && ok "pins restore IgnorePkg after a template overwrite" || bad "pins did not restore"
rm -f "$tmp"

echo "=== alpm hooks ==="
grep -q 'AbortOnFail = true' "$SRC/usr/share/libalpm/hooks/thor-hold-hyprland.hook" \
  && grep -q 'Target = hyprland' "$SRC/usr/share/libalpm/hooks/thor-hold-hyprland.hook" \
  && ok "thor-hold-hyprland PreTransaction AbortOnFail" || bad "hyprland hold hook"
grep -q 'Target = linux-omarchy' "$SRC/usr/share/libalpm/hooks/thor-refuse-stock-kernel.hook" \
  && grep -q 'AbortOnFail = true' "$SRC/usr/share/libalpm/hooks/thor-refuse-stock-kernel.hook" \
  && ok "thor-refuse-stock-kernel PreTransaction AbortOnFail" || bad "stock-kernel hook"
grep -q 'ExecStart=/usr/lib/thor/pacman-pins' "$SRC/usr/lib/systemd/system/thor-pacman-sandbox.service" \
  && ok "boot service runs pacman-pins" || bad "boot service"
grep -q 'thor-ctl pacman-sandbox' "$SRC/usr/share/omarchy-thor/hooks/pre-refresh-pacman.d/50-omarchy-thor" \
  && ok "pre-refresh-pacman hook still calls thor-ctl pacman-sandbox" || bad "pre-refresh hook"
grep -q '/usr/lib/thor/pacman-pins' "$SRC/usr/bin/thor-ctl" \
  && ok "thor-ctl pacman-sandbox execs pacman-pins" || bad "thor-ctl"

echo "=== Update > Kernel stub ==="
grep -q 'thor-kernel-notice' "$SRC/usr/share/omarchy-thor/menu.jsonc" \
  && grep -q '"update.kernel"' "$SRC/usr/share/omarchy-thor/menu.jsonc" \
  && grep -q '"provider":""' "$SRC/usr/share/omarchy-thor/menu.jsonc" \
  && ok "menu.jsonc stubs update.kernel (clears kernels provider)" || bad "menu kernel stub"
bash -n "$SRC/usr/bin/thor-kernel-notice" && ok "bash -n thor-kernel-notice" || bad "thor-kernel-notice"
bash -n "$SRC/usr/local/bin/omarchy-kernel" && ok "bash -n /usr/local/bin/omarchy-kernel wrapper" || bad "wrapper"
[[ $($SRC/usr/local/bin/omarchy-kernel list) == linux-thor-omarchy ]] \
  && ok "wrapper list reports linux-thor-omarchy" || bad "wrapper list"
if "$SRC/usr/local/bin/omarchy-kernel" set linux-omarchy >/tmp/thor-kset.out 2>/tmp/thor-kset.err; then
  bad "wrapper set linux-omarchy succeeded"
else
  grep -qE 'SM8550|refusing to switch kernels' /tmp/thor-kset.out /tmp/thor-kset.err \
    && ok "wrapper set prints the SM8550 / refuse notice" || bad "wrapper set message"
fi

echo "=== Hyprland series hold ==="
fakebin=$(mktemp -d)
cat >"$fakebin/pacman" <<'EOF'
#!/bin/bash
# hold-hyprland queries: pacman -Sp --print-format '%v' hyprland
case " $* " in
  *" -Sp "*) printf '%s\n' "${FAKE_HYPRLAND_VER:-0.57.1-2}"; exit 0 ;;
esac
exit 1
EOF
chmod +x "$fakebin/pacman"
if echo hyprland | PATH="$fakebin:$PATH" bash "$SRC/usr/lib/thor/hold-hyprland" >/tmp/thor-hold.out 2>/tmp/thor-hold.err; then
  bad "hold-hyprland allowed Hyprland 0.57"
else
  grep -q '0.56' /tmp/thor-hold.err && ok "hold-hyprland refuses Hyprland 0.57" || bad "hold-hyprland failed without a 0.56 message"
fi
if echo hyprland | FAKE_HYPRLAND_VER=0.56.2-7 PATH="$fakebin:$PATH" bash "$SRC/usr/lib/thor/hold-hyprland" >/dev/null 2>/tmp/thor-hold56.err; then
  ok "hold-hyprland allows Hyprland 0.56.2-7"
else
  bad "hold-hyprland refused a 0.56.x pkgrel"
fi
if bash "$SRC/usr/lib/thor/refuse-stock-kernel" >/tmp/thor-refuse.out 2>/tmp/thor-refuse.err; then
  bad "refuse-stock-kernel exited 0"
else
  grep -q SM8550 /tmp/thor-refuse.err && ok "refuse-stock-kernel exits 1 with SM8550 notice" \
    || bad "refuse-stock-kernel message"
fi
rm -rf "$fakebin"

echo "=== Bar.qml / Service.qml dry-run (4.5.0-3 excerpts) ==="
BAR=$SRC/usr/lib/thor/bar-top-only
NOTIF=$SRC/usr/lib/thor/notif-top-only
NFIX=$(mktemp -d)
# Exact Variants blocks from omarchy-4.5.0-3 Bar.qml (verified 2026-11-11).
cat >"$NFIX/Bar.qml" <<'QML'
  Variants {
    model: Quickshell.screens

    delegate: Component {
      BarPanel {
        required property var modelData
        screen: modelData
      }
    }
  }

  Variants {
    model: Quickshell.screens

    delegate: Component {
      DragGhostPanel {
        required property var modelData
        screen: modelData
      }
    }
  }

  Variants {
    model: Quickshell.screens

    delegate: Component {
      BarMoveGhostPanel {
        required property var modelData
        screen: modelData
      }
    }
  }
QML
if out=$(THOR_BAR_QML="$NFIX/Bar.qml" python3 "$BAR") \
   && [[ $out == *applied* ]] \
   && grep -c 'Quickshell.screens.filter' "$NFIX/Bar.qml" | grep -qx 3; then
  THOR_BAR_QML="$NFIX/Bar.qml" python3 "$BAR" | grep -q 'already applied' \
    && ok "bar-top-only patches 4.5.0-3 BarPanel + both ghosts" \
    || bad "bar-top-only not idempotent"
else
  bad "bar-top-only vs 4.5.0-3 Bar.qml"
fi
echo 'Item { }' >"$NFIX/Bar.bad.qml"
if THOR_BAR_QML="$NFIX/Bar.bad.qml" python3 "$BAR" >/dev/null 2>"$NFIX/bar.err"; then
  bad "bar-top-only silent on layout change"
else
  grep -q 'NOT patched' "$NFIX/bar.err" && ok "bar-top-only fails loudly on layout change" \
    || bad "bar-top-only failed without a log"
fi

cat >"$NFIX/Service.qml" <<'QML'
  readonly property var displayNames: Quickshell.screens.map(function(screen) { return screen.name })
  Variants {
    id: surfaceVariants
    model: Quickshell.screens

    PanelWindow {
      id: surface
    }
  }
QML
if THOR_NOTIF_QML="$NFIX/Service.qml" python3 "$NOTIF" >/dev/null \
   && grep -q 'filter(function(name) { return name !== "DSI-1" })' "$NFIX/Service.qml" \
   && grep -q 'Quickshell.screens.filter' "$NFIX/Service.qml"; then
  ok "notif-top-only patches 4.5.0-3 displayNames + surfaceVariants"
else
  bad "notif-top-only vs 4.5.0-3 Service.qml"
fi

echo "=== omarchy-* command audit (4.5.0-3 ship list) ==="
# Dropped in 4.5.0-3 (panel launchers retargeted to omarchy.network / omarchy.bluetooth).
# Ignore comment-only mentions.
if grep -E '^[[:space:]]*[^#[:space:]].*omarchy-launch-wifi' "$SRC/usr/bin/thor-panel-ui"; then
  bad "thor-panel-ui still calls removed omarchy-launch-wifi"
else
  ok "thor-panel-ui no longer calls removed omarchy-launch-wifi"
fi
if grep -E '^[[:space:]]*[^#[:space:]].*omarchy-launch-bluetooth' "$SRC/usr/bin/thor-panel-ui"; then
  bad "thor-panel-ui still calls removed omarchy-launch-bluetooth"
else
  ok "thor-panel-ui no longer calls removed omarchy-launch-bluetooth"
fi
grep -q 'omarchy.network' "$SRC/usr/bin/thor-panel-ui" \
  && ok "Wi-Fi tile summons omarchy.network (4.5.0-3 panel)" || bad "no omarchy.network"
grep -q 'omarchy.bluetooth' "$SRC/usr/bin/thor-panel-ui" \
  && ok "BT tile summons omarchy.bluetooth (4.5.0-3 panel)" || bad "no omarchy.bluetooth"
# Lock OSK is bindl thor-osk toggle (PR #44). omarchy-hyprland-session-locked
# still exists in 4.5.0-3 but is not the gate.
grep -q 'o.bind("XF86Launch9"' "$SRC/usr/bin/omarchy-thor-sync" \
  && grep -q 'thor-osk toggle' "$SRC/usr/bin/omarchy-thor-sync" \
  && grep -q '{ locked = true }' "$SRC/usr/bin/omarchy-thor-sync" \
  && ok "lock OSK is XF86Launch9 bindl thor-osk toggle (not session-locked gate)" \
  || bad "lock OSK bind"
grep -q 'omarchy-system-lid-close' "$SRC/usr/bin/omarchy-thor-sync" \
  && ok "lid bind still uses omarchy-system-lid-close" || bad "lid command"
grep -q 'omarchy-hyprland-monitor-clamshell' "$SRC/usr/bin/omarchy-thor-sync" \
  && ok "lid-open bind still uses omarchy-hyprland-monitor-clamshell" || bad "clamshell command"
grep -q 'omarchy-hw-match-device-tree' "$SRC/usr/share/omarchy-thor/menu.jsonc" \
  && ok "menu still guards on omarchy-hw-match-device-tree" || bad "menu device-tree guard"

echo "=== lock plugin vs above_lock (4.5.0-3, source comments) ==="
grep -q 'WlSessionLock' "$SRC/usr/share/omarchy-thor/hypr/thor.lua" \
  && grep -q 'above_lock = 2' "$SRC/usr/share/omarchy-thor/hypr/thor.lua" \
  && ok "thor.lua notes 4.5.0-3 WlSessionLock and keeps above_lock = 2" \
  || bad "thor.lua lock comment / rule"

echo "=== Hyprland 0.56 library pins (ALARM extra has 0.57 sonames) ==="
HG=$REPO/packages/thor-hypr56/hyprgraphics/PKGBUILD
HT=$REPO/packages/thor-hypr56/hyprtoolkit/PKGBUILD
[[ ${HYPRGRAPHICS_VERSION:-} == 0.5.1 ]] && ok "HYPRGRAPHICS_VERSION=0.5.1 (libhyprgraphics.so=4)" || bad "HYPRGRAPHICS_VERSION=${HYPRGRAPHICS_VERSION:-unset}"
[[ ${HYPRGRAPHICS_COMMIT:-} == 482d4b7ec36ffdaf3573086aa586b178fd5404be ]] && ok "HYPRGRAPHICS_COMMIT=v0.5.1" || bad "HYPRGRAPHICS_COMMIT"
[[ ${HYPRGRAPHICS_SHA256:-} == a9c00932ff4d682b2d161a58f0c4320f610ccae4aafbc3a766d33fe5e8adfc60 ]] && ok "HYPRGRAPHICS_SHA256" || bad "HYPRGRAPHICS_SHA256"
[[ ${HYPRTOOLKIT_VERSION:-} == 0.6.0 ]] && ok "HYPRTOOLKIT_VERSION=0.6.0 (libhyprtoolkit.so=6)" || bad "HYPRTOOLKIT_VERSION=${HYPRTOOLKIT_VERSION:-unset}"
[[ ${HYPRTOOLKIT_COMMIT:-} == f8cbaf42e1f7fdc9c7565d7be3e935f6d56c7a39 ]] && ok "HYPRTOOLKIT_COMMIT=v0.6.0" || bad "HYPRTOOLKIT_COMMIT"
[[ ${HYPRTOOLKIT_SHA256:-} == 76a586e8f34223505509b87bfaba22f2164ad9a9f0f1cc3f4fad251052761a1e ]] && ok "HYPRTOOLKIT_SHA256" || bad "HYPRTOOLKIT_SHA256"
for spec in "hyprgraphics $HG ${HYPRGRAPHICS_VERSION:-x} ${HYPRGRAPHICS_COMMIT:-x} ${HYPRGRAPHICS_SHA256:-x} libhyprgraphics.so=4-64" \
            "hyprtoolkit $HT ${HYPRTOOLKIT_VERSION:-x} ${HYPRTOOLKIT_COMMIT:-x} ${HYPRTOOLKIT_SHA256:-x} libhyprtoolkit.so=6-64"; do
  set -- $spec
  grep -q "^pkgver=$3" "$2" && grep -q "^_commit=$4" "$2" && grep -q "'$5'" "$2" && grep -q "'$6'" "$2" \
    && ok "$1 PKGBUILD matches manifest pin + soname provides" || bad "$1 PKGBUILD pin/provides"
done
grep -q 'libaquamarine.so' "$HT" && ok "hyprtoolkit PKGBUILD depends on libaquamarine.so (0.56 soname)" || bad "hyprtoolkit aquamarine dep"
for p in aquamarine hyprgraphics hyprtoolkit; do
  grep -qx "$p" "$IGN" && ok "IgnorePkg lists $p (0.56 library hold)" || bad "IgnorePkg missing $p"
done
grep -q 'HYPRGRAPHICS_FILE' "$REPO/scripts/fetch-inputs.sh" && grep -q 'HYPRTOOLKIT_FILE' "$REPO/scripts/fetch-inputs.sh" \
  && ok "fetch-inputs.sh downloads both pinned tarballs" || bad "fetch-inputs hypr libs"
grep -q 'omarchy/aquamarine' "$BOOT" && grep -q 'thor-hypr56' "$BOOT" && grep -q 'FATAL: hypr' "$BOOT" \
  && ok "bootstrap builds thor-hypr56 before -Syu and fails on a pin mismatch" || bad "bootstrap hypr56 block"
grep -q -- '--ignore aquamarine,hyprgraphics,hyprtoolkit' "$REPO/scripts/finalize-rootfs-3.sh" \
  && ok "finalize-rootfs-3 -Syu ignores the 0.56 libs" || bad "finalize-3 ignore"

echo "=== PKGBUILD pin ==="
grep -q '^pkgrel=46' "$ROOT/PKGBUILD" && ok "pkgrel=46 (experimental s2idle-test)" || bad "pkgrel"
grep -q 'linux-omarchy-dtbs' "$ROOT/PKGBUILD" && grep -q 'linux-aurora' "$ROOT/PKGBUILD" \
  && ok "PKGBUILD conflicts include linux-omarchy-dtbs and linux-aurora" || bad "conflicts"

rm -rf "$NFIX"
echo
if (( fail )); then echo "FAILED"; exit 1; fi
echo "all omarchy 4.5.0-3 pin offline checks passed"
