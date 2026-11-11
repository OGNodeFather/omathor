#!/usr/bin/env bash
# Offline Wi-Fi reconnect checks (no Thor, no NetworkManager daemon).
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
SRC=$ROOT/src
REPO=$(cd "$ROOT/../.." && pwd)
CONF=$SRC/etc/NetworkManager/conf.d/30-thor-wifi.conf
BOOT=$SRC/usr/lib/thor/bootlog
FIN=$REPO/scripts/finalize-rootfs-2.sh
MASK=$SRC/etc/systemd/system/iwd.service
fail=0
ok() { echo "  [OK]   $*"; }
bad() { echo "  [FAIL] $*"; fail=1; }

echo "=== NM conf ==="
[[ -f $CONF ]] && ok "30-thor-wifi.conf present" || bad "30-thor-wifi.conf missing"
grep -q '^\[main]$' "$CONF" && ok "[main] section" || bad "no [main]"
grep -q '^autoconnect-retries-default=0' "$CONF" && ok "autoconnect-retries-default=0" \
  || bad "retries default"
if grep -qE 'psk=|wifi-sec.psk' "$CONF"; then
  bad "conf file must not contain secrets"
else
  ok "no secrets in conf"
fi

echo "=== iwd masked ==="
[[ -L $MASK ]] && [[ $(readlink "$MASK") == /dev/null ]] \
  && ok "package masks iwd.service -> /dev/null" || bad "iwd.service mask"
grep -q 'systemctl disable iwd.service' "$FIN" && grep -q 'systemctl mask iwd.service' "$FIN" \
  && ok "finalize-rootfs-2.sh disables and masks iwd" || bad "finalize-rootfs-2 iwd"
grep -q 'systemctl mask iwd.service' "$ROOT/omarchy-thor.install" \
  && ok "package install/upgrade masks iwd" || bad "install hook iwd"

echo "=== bootlog wifi.txt (no secrets) ==="
grep -q 'nmcli -f NAME,UUID,TYPE,AUTOCONNECT,AUTOCONNECT-RETRIES,FILENAME con show' "$BOOT" \
  && ok "bootlog lists saved profiles without psk" || bad "bootlog nmcli con"
grep -q 'ls -l /etc/NetworkManager/system-connections' "$BOOT" \
  && ok "bootlog lists system-connections names only" || bad "bootlog ls connections"
grep -q 'systemctl is-enabled NetworkManager iwd' "$BOOT" \
  && ok "bootlog records NM/iwd enablement" || bad "bootlog is-enabled"
grep -q 'NetworkManager.state' "$BOOT" && ok "bootlog dumps NetworkManager.state" \
  || bad "bootlog NM state"
grep -q 'tail -n 150' "$BOOT" && ok "bootlog keeps 150 NM journal lines" \
  || bad "bootlog NM journal length"
if grep -nE 'psk=|wifi-sec\.psk|--show-secrets' "$BOOT"; then
  bad "bootlog must not dump Wi-Fi secrets"
else
  ok "bootlog does not request secrets"
fi

echo "=== packaging ==="
grep -q 'cp -a --no-preserve=ownership \. "\$pkgdir/"' "$ROOT/PKGBUILD" \
  && ok "PKGBUILD copies src wholesale" || bad "PKGBUILD copy"
bash -n "$BOOT" && ok "bash -n bootlog" || bad "bash -n bootlog"
bash -n "$FIN" && ok "bash -n finalize-rootfs-2.sh" || bad "bash -n finalize-rootfs-2.sh"

echo
if (( fail )); then echo "FAILED"; exit 1; fi
echo "all wifi-reconnect offline checks passed"
