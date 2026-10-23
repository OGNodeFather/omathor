#!/bin/bash
# Part 4 (2026-10-23, image "b"): on-screen keyboard for touch-only use.
# wvkbd 0.20-1 from AUR (aur.archlinux.org/wvkbd.git @97e855769a8f37f743c4854faf180b261a79c420),
# built as an unprivileged user exactly like brave-bin in finalize-rootfs-3.sh; makepkg verifies
# the source sha512 1c5204dc...f5e8f41895f682371 (wvkbd-0.20.tar.gz from git.sr.ht/~proycon/wvkbd).
# Run as root after finalize-rootfs-3.sh. qemu-user chroot -> pacman --disable-sandbox.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/env.sh"; R=$B/rootfs
[[ $EUID -eq 0 ]] || { echo "run as root"; exit 1; }
rootfs_private_ns; rootfs_bind_self "$R"   # pacman CheckSpace needs a mount point (lib/env.sh)
C() { arch-chroot "$R" "$@"; }
AUR_COMMIT=97e855769a8f37f743c4854faf180b261a79c420

# 1. Temporary pacman keyring (finalize-3 removed it; first boot recreates it), only to
#    install the build-time dependency scdoc (man page generator) from ALARM extra.
C pacman-key --init
C pacman-key --populate archlinuxarm omarchy
C pacman --disable-sandbox --noconfirm -S --needed --asdeps scdoc

# 2. Build as non-root, install
C useradd -r -m -d /var/tmp/thorbuild thorbuild
rm -rf "$R/var/tmp/wvkbd"; cp -a $B/aur/wvkbd "$R/var/tmp/wvkbd"; C chown -R thorbuild /var/tmp/wvkbd
C runuser -u thorbuild -- bash -c "cd /var/tmp/wvkbd && git checkout -q $AUR_COMMIT && makepkg -f --noconfirm"
C bash -c 'pacman --disable-sandbox --noconfirm -U /var/tmp/wvkbd/wvkbd-0.20-1-aarch64.pkg.tar.*'
# License texts + corresponding source (GPL-3.0); the AUR PKGBUILD installs no license files
src=$(ls "$R"/var/tmp/wvkbd/src/wvkbd-v0.20/LICENSE >/dev/null && echo "$R/var/tmp/wvkbd/src/wvkbd-v0.20")
install -Dm644 -t "$R/usr/share/licenses/wvkbd" "$src/LICENSE" "$src/COPYING" "$src/COPYING_WESTON"
install -Dm644 "$R/var/tmp/wvkbd/wvkbd-0.20.tar.gz" "$R/usr/share/doc/thor-omarchy/sources/wvkbd-0.20.tar.gz"
C pacman --disable-sandbox --noconfirm -Rns scdoc

# 3. Thor integration files from the overlay
install -Dm755 $OVERLAY/usr/local/bin/thor-osk "$R/usr/local/bin/thor-osk"
install -Dm755 $OVERLAY/usr/local/bin/thor-firstboot-password "$R/usr/local/bin/thor-firstboot-password"
install -Dm755 $OVERLAY/usr/local/bin/thor-selftest "$R/usr/local/bin/thor-selftest"
install -Dm644 $OVERLAY/usr/share/applications/thor-osk.desktop "$R/usr/share/applications/thor-osk.desktop"
install -Dm644 $OVERLAY/usr/share/doc/thor-omarchy/NOTICE "$R/usr/share/doc/thor-omarchy/NOTICE"

# 4. Hyprland keybind (user bindings file, as Omarchy intends) + top-bar keyboard button
for H in "$R/etc/skel" "$R/home/omarchy"; do
  f=$H/.config/hypr/bindings.lua
  grep -q thor-osk "$f" || printf '\n-- AYN Thor image: on-screen keyboard (wvkbd) on the bottom screen\no.bind("SUPER + SHIFT + K", "On-screen keyboard", "thor-osk toggle")\n' >>"$f"
done
python3 - "$R/home/omarchy/.config/omarchy/shell.json" "$R/etc/skel/.config/omarchy/shell.json" <<'PY'
import json, sys, os
mod = {"id": "thor.osk", "type": "command", "exec": "/usr/local/bin/thor-osk bar",
       "interval": 2, "tooltip": "On-screen keyboard (tap to show/hide)", "onClick": "/usr/local/bin/thor-osk toggle"}
for p in sys.argv[1:]:
    if not os.path.exists(p): print("skip", p); continue
    d = json.load(open(p)); right = d["bar"]["layout"].setdefault("right", [])
    if not any(m.get("id") == "thor.osk" for m in right):
        ids = [m.get("id") for m in right]
        right.insert(ids.index("thor.thermal") if "thor.thermal" in ids else 0, mod)
    json.dump(d, open(p, "w"), indent=2); print("bar module ->", p)
PY
C chown -R 1000:1000 /home/omarchy

# 5. Cleanup for imaging (same as finalize-rootfs-3.sh step 6)
C userdel -r thorbuild || true
rm -rf "$R/var/tmp/wvkbd"
rm -rf "$R"/var/cache/pacman/pkg/* "$R/etc/pacman.d/gnupg"
: > "$R/etc/machine-id"; rm -f "$R/var/lib/systemd/random-seed" "$R"/etc/ssh/ssh_host_*
rm -rf "$R"/var/log/journal/* "$R"/tmp/*
C pacman -Q wvkbd
echo FINALIZE-4 OK
