#!/usr/bin/env bash
# Turn the pacman-populated ALARM rootfs into the Thor Omarchy root. Run as root.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/env.sh"; R=$B/rootfs; K=$B/kernel-out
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

# 2. ROCKNIX extra-firmware (exactly what ROCKNIX's package.mk installs for SM8550)
T=$(mktemp -d); tar -xzf $B/dl/extra-firmware-88b363e6.tar.gz -C "$T"
cp -a "$T"/extra-firmware-*/SM8550/. "$R/usr/lib/firmware/"
chown -R root:root "$R/usr/lib/firmware"
mkdir -p "$R/usr/share/licenses/thor-extra-firmware"
cat > "$R/usr/share/licenses/thor-extra-firmware/README" <<'EOF'
Files under /usr/lib/firmware/{ath12k/WCN7850/hw2.0/*.bin (plain, non-.zst),
qcom/sm8550/AYN-*-tplg.bin, qcom/sm8550/SM8550-APS-tplg.bin, qcom/sm8550/ayn/**,
qcom/sm8550/ayaneo/**, qcom/vpu/vpu30_p4.mbn, renesas_usb_fw.mem} come from
https://github.com/ROCKNIX/extra-firmware at commit
88b363e67d4f730feb2c3124724d26dfaa88ce76 (directory SM8550/), installed exactly
as ROCKNIX's projects/ROCKNIX/packages/linux-firmware/extra-firmware/package.mk
does ("cp -a SM8550/*"). ROCKNIX declares PKG_LICENSE="proprietary": these are
redistributed vendor (Qualcomm/AYN) binaries with no separate license text in
that repository. All other firmware comes from Arch Linux ARM's linux-firmware
packages, whose licenses are in /usr/share/licenses/linux-firmware*.
EOF
rm -rf "$T"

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
$CH env OMARCHY_MIRROR=rc omarchy-apply-system --install-user omarchy --first-install
