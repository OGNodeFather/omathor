#!/usr/bin/env bash
# Turn the pacman-populated ALARM rootfs into the Thor Omarchy root. Run as root.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/env.sh"; R=$B/rootfs; K=$B/kernel-out
[[ $EUID -eq 0 ]] || { echo "run as root"; exit 1; }
rootfs_private_ns; rootfs_bind_self "$R"   # pacman CheckSpace needs a mount point (lib/env.sh)
KVER=$(cat $K/KRELEASE)
CH="arch-chroot $R"

# 1. kernel modules (built by build-kernel.sh) and kernel/DTB staged in /boot
rm -rf "$R/usr/lib/modules/$KVER"
cp -a "$K/modules-stage/lib/modules/$KVER" "$R/usr/lib/modules/"
rm -f "$R/usr/lib/modules/$KVER/build" "$R/usr/lib/modules/$KVER/source"
chown -R root:root "$R/usr/lib/modules/$KVER"
$CH depmod "$KVER"
mkdir -p "$R/boot/dtbs/qcom"
install -m644 $K/arch/arm64/boot/Image "$R/boot/Image"
install -m644 $K/arch/arm64/boot/dts/qcom/qcs8550-ayn-*.dtb "$R/boot/dtbs/qcom/"
cp $K/.config "$R/boot/config-$KVER"

# 2. ROCKNIX extra-firmware: installed by the thor-extra-firmware package in
#    finalize-rootfs-5.sh (packages/omarchy-thor), which keeps Arch's linux-firmware
#    files intact and puts ROCKNIX's differing copies under /usr/lib/firmware/updates/.

# 3. overlay (configs, scripts, services)
tar -C $OVERLAY --owner=0 --group=0 -c . | tar -C "$R" -x --no-overwrite-dir  # root-owned; keep existing dir metadata
chown -R root:root "$R/etc/udev" "$R/etc/tmpfiles.d" "$R/etc/mkinitcpio.d" "$R/etc/mkinitcpio.conf.d" \
  "$R/usr/local" "$R/etc/systemd/system/thor-"*.service "$R/etc/skel/.config/hypr/thor.lua"

# 4. system identity
echo omarchy-thor > "$R/etc/hostname"
ln -sf /usr/share/zoneinfo/${THOR_TZ:-America/Chicago} "$R/etc/localtime"
sed -i 's/^#en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/' "$R/etc/locale.gen"
echo LANG=en_US.UTF-8 > "$R/etc/locale.conf"
$CH locale-gen
# ALARM ships user alarm/alarm and root/root: remove/lock both.
$CH bash -c 'id alarm >/dev/null 2>&1 && userdel -r alarm || true; passwd -l root'

# 5. user omarchy (placeholder password 'omarchy')
$CH bash -c 'id omarchy >/dev/null 2>&1 || useradd -m -u 1000 -G wheel,video,input,audio,network,rfkill,uucp -s /bin/bash omarchy'
echo 'omarchy:omarchy' | $CH chpasswd
echo '%wheel ALL=(ALL:ALL) ALL' > "$R/etc/sudoers.d/10-wheel"; chmod 440 "$R/etc/sudoers.d/10-wheel"

# 6. Omarchy system setup in image-build mode (install/helpers/image-target.sh)
install -d -m755 -o root -g root "$R/var/lib/omarchy" "$R/var/lib/omarchy/image"
printf 'format=1\nplatform=aarch64-qualcomm\n' > "$R/var/lib/omarchy/image/target"
chmod 644 "$R/var/lib/omarchy/image/target"
# Guard: Omarchy's qualcomm/firmware.sh may write this file to blacklist
# qcom_q6v5_pas (ADSP). A /dev/null symlink swallows such a write.
ln -sfn /dev/null "$R/etc/modprobe.d/qualcomm-adsp-nofw.conf"
# snapper is not installed on this image (ext4 root, no snapper package in the
# aarch64 set): pre-creating the config makes config/snapper.sh skip
# `snapper create-config /`, which otherwise fails with exit 127.
mkdir -p "$R/etc/snapper/configs"; touch "$R/etc/snapper/configs/root"
# Omarchy's install/config/firewall.sh needs live netfilter in the build host's kernel: it
# fails in a qemu-user chroot ("iptables: Failed to initialize nft: Protocol not supported"),
# and in a native chroot it would talk to the build host's own firewall. During the build it
# is replaced by the two file-only steps (ENABLED=yes, enable ufw.service); the rules
# themselves are applied once on the Thor by thor-firewall-firstboot.service (omarchy-thor).
FW=$R/usr/share/omarchy/install/config/firewall.sh
cp -p "$FW" "$B/omarchy-firewall.sh.orig"
trap 'cp -p "$B/omarchy-firewall.sh.orig" "$FW"' EXIT
printf '%s\n' '# omathor build-time stub (see scripts/finalize-rootfs.sh)' \
  "sed -i 's/^ENABLED=.*/ENABLED=yes/' /etc/ufw/ufw.conf" 'systemctl enable ufw' >"$FW"
$CH env OMARCHY_MIRROR=${OMARCHY_CHANNEL:-stable} omarchy-apply-system --install-user omarchy --first-install
cp -p "$B/omarchy-firewall.sh.orig" "$FW"; trap - EXIT
$CH pacman -Qkkq omarchy 2>/dev/null | grep -q firewall.sh && { echo "firewall.sh not restored"; exit 1; } || true
