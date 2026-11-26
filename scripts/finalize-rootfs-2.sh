#!/usr/bin/env bash
# Part 2 (after omarchy-apply-system): Thor-specific user/session/services setup.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/env.sh"; R=$B/rootfs; CH="arch-chroot $R"
[[ $EUID -eq 0 ]] || { echo "run as root"; exit 1; }
rootfs_private_ns; rootfs_bind_self "$R"   # pacman CheckSpace needs a mount point (lib/env.sh)

# Overlay again (adds fan/firewall/growroot units written after part 1)
tar -C $OVERLAY --owner=0 --group=0 -c . | tar -C "$R" -x --no-overwrite-dir  # root-owned; keep existing dir metadata
rm -rf "$R/etc/repart.d" "$R/usr/local/lib/thor/thor-fand" "$R/etc/systemd/system/thor-fand.service" \
  "$R/etc/systemd/system/multi-user.target.wants/thor-fand.service" "$R/etc/tmpfiles.d/thor-cpuidle.conf"

# GPcal (MIT) from https://github.com/cdeletre/GPcal @2077e7af, installed the way Thorch's
# thorch-gamepadcalibration PKGBUILD does (retroid -> rsinput sysfs path), minus its
# "systemctl restart inputplumber" insertion (InputPlumber *is* used: this script
# enables inputplumber + thor-inputplumber-guard; GPcal install must not bounce it),
# and with the save path moved from ~/.config/autostart/GPcal.sh (never run on Omarchy)
# to /etc/thor/gpcal.sh, applied at boot by thor-gpcal-apply.service.
G=$(mktemp -d); tar -xzf $B/dl/GPcal-2077e7af.tar.gz -C "$G"
rm -rf "$R/usr/share/gpcal"; tar --no-same-owner -xzf "$G"/GPcal-*/rocknix/gpcal-python-3.13.tgz -C "$R/usr/share"
sed -i 's|/sys/module/retroid/parameters|/sys/module/rsinput/parameters|g' "$R/usr/share/gpcal/Klib/RPocket.py"
python3 $SCRIPTS/patch-gpcal-savepath.py "$R/usr/share/gpcal/GPcal.py"
install -Dm644 "$G"/GPcal-*/LICENSE "$R/usr/share/licenses/gpcal/LICENSE"
ln -sfn thor-start-gpcal "$R/usr/bin/gpcal"
chown -R root:root "$R/usr/share/gpcal"; rm -rf "$G"
mkdir -p "$R/usr/share/licenses/thor-omarchy"
ln -sfn /usr/share/doc/thor-omarchy/NOTICE "$R/usr/share/licenses/thor-omarchy/NOTICE"
$CH systemd-sysusers
$CH systemd-tmpfiles --create /etc/tmpfiles.d/thor-fan.conf
$CH gpasswd -a omarchy thorfan

# Omarchy's deferred qualcomm leaves are laptop (X1/Limine/UKI/firmware-extract) steps.
sed -i '\#^install/hardware/qualcomm/#d' "$R/var/lib/omarchy/image/deferred-steps"
# Pre-seed Omarchy fix-fkeys.sh (cbd44ba1) so first-boot provisioning sees no initramfs input change
# and does not run mkinitcpio -P (which would rewrite the validated UKI via the thor-uki hook).
[[ -f $R/etc/modprobe.d/hid_apple.conf ]] || printf 'options hid_apple fnmode=2\n' >"$R/etc/modprobe.d/hid_apple.conf"

# Hyprland: Thor monitors/touch + first-login password prompt, in skel and home
for H in "$R/etc/skel" "$R/home/omarchy"; do
  f=$H/.config/hypr
  install -m644 "$OVERLAY/etc/skel/.config/hypr/thor.lua" "$f/thor.lua"
  grep -q 'require("hypr.thor")' "$f/monitors.lua" || printf '\n-- AYN Thor panels, touch mapping, USB-C DP (see thor.lua)\nrequire("hypr.thor")\n' >>"$f/monitors.lua"
  grep -q thor-firstboot-password "$f/autostart.lua" || printf '\n-- AYN Thor image: ask to replace the placeholder password until it is changed\no.launch_on_start("/usr/local/bin/thor-firstboot-password")\n' >>"$f/autostart.lua"
done
# Omarchy bar (Quickshell; Omarchy 4.5 has no Waybar): CPU temp + fan % command module
python3 - "$R/home/omarchy/.config/omarchy/shell.json" "$R/etc/skel/.config/omarchy/shell.json" <<'PY'
import json, sys, os
mod = {"id": "thor.thermal", "type": "command", "exec": "/usr/local/bin/thor-fan bar",
       "interval": 5, "tooltip": "CPU temperature / fan", "onClick": "xdg-terminal-exec -- bash -c 'thor-fan; read'"}
for p in sys.argv[1:]:
    if not os.path.exists(p): print("skip", p); continue
    d = json.load(open(p)); right = d["bar"]["layout"].setdefault("right", [])
    if not any(m.get("id") == "thor.thermal" for m in right):
        ids = [m.get("id") for m in right]
        right.insert(ids.index("omarchy.bluetooth") if "omarchy.bluetooth" in ids else 0, mod)
    json.dump(d, open(p, "w"), indent=2); print("bar module ->", p)
PY
chown -R 1000:1000 "$R/home/omarchy"

# First-boot autologin until the placeholder password is changed (README.md:
# user omarchy / placeholder omarchy; autologin is removed after the change)
mkdir -p "$R/etc/sddm.conf.d" "$R/var/lib/thor"
printf '[Autologin]\nUser=omarchy\nSession=omarchy.desktop\n' >"$R/etc/sddm.conf.d/thor-autologin.conf"
$CH bash -c 'getent shadow omarchy | cut -d: -f2 > /var/lib/thor/placeholder.shadow; chmod 600 /var/lib/thor/placeholder.shadow'

# Services
$CH systemctl enable NetworkManager bluetooth sddm ufw thor-fancontrol thor-hw-defaults thor-rgb thor-rgb-battery thor-rgb-poweroff thor-debug-report thor-gpcal-apply inputplumber thor-inputplumber-guard thor-growroot thor-firewall-firstboot thor-placeholder-guard
$CH systemctl disable sshd systemd-networkd systemd-networkd.socket systemd-networkd-wait-online 2>/dev/null || true
# Omarchy 4.5 uses NetworkManager (wpa_supplicant backend). iwd is a leftover
# ALARM package; mask it so it can never fight NM for the radio.
$CH systemctl disable iwd.service 2>/dev/null || true
$CH systemctl mask iwd.service

# Initramfs for our kernel. zz-thor.conf lists the thorlog hook, but that hook
# ships in omarchy-thor, which finalize-rootfs-5.sh installs later. Put the
# files on disk for this run. Part 5 deletes these unowned copies and the
# package installs the owned ones before assemble-image.sh rebuilds the UKI.
install -Dm644 "$OMATHOR_REPO/packages/omarchy-thor/src/usr/lib/initcpio/install/thorlog" \
  "$R/usr/lib/initcpio/install/thorlog"
install -Dm644 "$OMATHOR_REPO/packages/omarchy-thor/src/usr/lib/initcpio/hooks/thorlog" \
  "$R/usr/lib/initcpio/hooks/thorlog"
$CH mkinitcpio -p thor
