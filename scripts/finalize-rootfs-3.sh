#!/bin/bash
# Part 3 of rootfs finalisation: the steps run interactively on 2026-10-23
# (04:00-04:30 CDT), written down so the build is reproducible. Run as root
# after finalize-rootfs-2.sh. qemu-user chroot; pacman needs --disable-sandbox
# inside the emulated chroot (seccomp/Landlock fail under qemu-user).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/env.sh"; R=$B/rootfs
[[ $EUID -eq 0 ]] || { echo "run as root"; exit 1; }
rootfs_private_ns; rootfs_bind_self "$R"   # pacman CheckSpace needs a mount point (lib/env.sh)
C() { arch-chroot "$R" "$@"; }
OPATH=OMARCHY_PATH=/usr/share/omarchy   # see step 3

# 1. Full upgrade (avoid partial upgrades), then terminal, emulators (repo only).
# The Hyprland 0.56 libs stay pinned (bootstrap builds local
# hyprgraphics/hyprtoolkit against Omarchy's aquamarine); pacman.conf only
# regains the IgnorePkg at step 4 below, so ignore them explicitly here too.
C pacman --disable-sandbox --noconfirm -Syu --ignore aquamarine,hyprgraphics,hyprtoolkit
C pacman --disable-sandbox --noconfirm -S --needed ghostty retroarch libretro-core-info ppsspp mgba-qt
# 2. Default terminal the Omarchy way (writes ~/.config/xdg-terminals.list)
C runuser -u omarchy -- env HOME=/home/omarchy $OPATH omarchy-install-terminal ghostty || true
# 3. Brave from AUR brave-bin @64e71813ab58b33694d0a4b4b66fa65974f79fcf (pkgver 1:1.98.60-1),
#    built as an unprivileged user; makepkg verifies the arm64 zip sha256
#    f93bd3513ff0aae174edb5523002a9cb5e4923633d66a766c10db4dc30eab7df.
C id thorbuild >/dev/null 2>&1 || C useradd -r -m -d /var/tmp/thorbuild thorbuild   # re-runnable
rm -rf "$R/var/tmp/brave-bin"; cp -a $B/aur/brave-bin "$R/var/tmp/brave-bin"; C chown -R thorbuild /var/tmp/brave-bin
C runuser -u thorbuild -- bash -c 'cd /var/tmp/brave-bin && git checkout -q 64e71813ab58b33694d0a4b4b66fa65974f79fcf && makepkg -f --noconfirm'
C bash -c 'pacman --disable-sandbox --noconfirm -U /var/tmp/brave-bin/brave-bin-*-aarch64.pkg.tar.*'
# Omarchy scripts call sudo, which does not work in the chroot -> run as root with HOME set.
# OMARCHY_PATH is normally exported by a login/session shell (env-bootstrap); a bare chroot
# command has none ("/install/helpers/browser-policy.sh: No such file"), so pass it here.
# omarchy-default-browser exits 1 at its final desktop notification (no session bus) after
# mimeapps.list is written; the brave-flags.conf check below catches a real failure.
C env HOME=/home/omarchy USER=omarchy $OPATH omarchy-install-browser brave || true
C env HOME=/home/omarchy USER=omarchy $OPATH omarchy-default-browser brave || true
grep -q '^text/html=brave-browser.desktop' "$R/home/omarchy/.config/mimeapps.list" || { echo "default browser not set"; exit 1; }
for f in xdg-terminals.list mimeapps.list brave-flags.conf; do
  install -Dm644 "$R/home/omarchy/.config/$f" "$R/etc/skel/.config/$f"; done
C chown -R 1000:1000 /home/omarchy
# 4. Overlay additions made after finalize-rootfs-2 (copied from $OVERLAY)
for f in usr/local/lib/thor/pacman-sandbox usr/local/bin/thor-selftest; do
  install -Dm755 "$OVERLAY/$f" "$R/$f"; done
install -Dm644 $OVERLAY/usr/lib/systemd/system/thor-pacman-sandbox.service "$R/usr/lib/systemd/system/thor-pacman-sandbox.service"
install -Dm644 $OVERLAY/usr/share/doc/thor-omarchy/NOTICE "$R/usr/share/doc/thor-omarchy/NOTICE"
(cd $OVERLAY/usr/share/alsa && tar --owner=0 --group=0 -cf - ucm2) | tar -C "$R/usr/share/alsa" --no-overwrite-dir -xf -
chmod -R a+rX "$R/usr/share/gpcal"
# omarchy-apply-system (finalize-rootfs.sh) copied the channel template over
# pacman.conf, wiping IgnorePkg / DisableSandboxFilesystem. Put them back.
THOR_IGNOREPKG_FILE=$OMATHOR_REPO/packages/omarchy-thor/src/usr/share/omarchy-thor/pacman-ignorepkg \
  bash "$OMATHOR_REPO/packages/omarchy-thor/src/usr/lib/thor/pacman-pins" "$R/etc/pacman.conf"
C systemctl enable thor-pacman-sandbox.service
# 5. DTBs with __symbols__ (build-kernel.sh now passes DTC_FLAGS=-@)
rm -f "$R"/boot/dtbs/qcom/*.dtb; install -m644 $B/kernel-out/arch/arm64/boot/dts/qcom/qcs8550-*.dtb "$R/boot/dtbs/qcom/"
# 6. Cleanup for imaging
C userdel -r thorbuild || true
rm -rf "$R/var/tmp/brave-bin" "$R/var/tmp/thor-shim" "$R"/root/omarchy-pkgs*.txt "$R/etc/sudoers.d/99-thor-build-tmp"
rm -rf "$R"/var/cache/pacman/pkg/* "$R/etc/pacman.d/gnupg"   # first boot recreates the keyring (var/lib/omarchy/image/pacman-keyring)
: > "$R/etc/machine-id"; rm -f "$R/var/lib/systemd/random-seed" "$R"/etc/ssh/ssh_host_*
rm -rf "$R"/var/log/journal/* "$R"/tmp/*
echo FINALIZE-3 OK
