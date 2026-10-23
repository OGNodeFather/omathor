#!/bin/bash
# Assemble the AYN Thor Omarchy microSD image from build/rootfs.
# Layout follows Thorch scripts/build-image.sh (thorch-os/thorch @82e7472e,
# lines 129-135 and 709-771), which in turn matches ROCKNIX's ABL-boot layout:
#   p1: FAT32 label ROCKNIX, GPT type EBD0A0A2-B9E5-4433-87C0-68B6B72699C7
#       ("Microsoft basic data"), name "system", attr LegacyBIOSBootable,
#       first LBA 32768 (16 MiB), 512 MiB, holds /boot incl. /KERNEL
#   p2: ext4 root, name "storage", Linux root (ARM64) type
#       b921b045-1df0-41c3-af44-4c6f280d3fae (Thorch uses generic "linux";
#       the discoverable-partitions type is a harmless refinement)
# The stock ABL Linux mode loads /KERNEL (Android boot image v0) from that FAT.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/env.sh"
R=$B/rootfs
W=${W:-$B/img-work}   # image "b" was assembled with W=$B/img-work-b NAME=thor-omarchy-20261023b
OUT=$OMATHOR_OUT
NAME=${NAME:-thor-omarchy-$(date +%Y%m%d)}
# Fixed identifiers (recorded in BUILD.md) so the image is reproducible.
P1_UUID=6a7d6b2e-5f0c-4d8e-9b3a-2c1f0e9d8a71
P2_UUID=3f9c2d84-7b1e-4a65-8c0d-5e2f1a7b9c46
DISK_GUID=c4e1a7d2-0b3f-4e58-9a6c-7d8e2f1b0a35
ROOT_FS_UUID=8e5b1c3a-2d4f-4a6e-b7c9-0f1e2d3c4b5a
FAT_ID=7E0A2026
CMDLINE="panic=30 audit=0 quiet rw rootwait rootdelay=15 allow_mismatched_32bit_el0 fw_devlink.strict=1 pcie_ports=compat irqaffinity=0-2 cgroup.memory=nokmem,nosocket nosoftlockup usbcore.interrupt_interval_override=045e:028e:2 mem_sleep_default=s2idle ufshcd_core.uic_cmd_timeout=3000 console=tty0 console=ttyMSM0,115200n8 fbcon=rotate:1 root=PARTUUID=${P2_UUID} rootfstype=ext4"

[[ $EUID -eq 0 ]] || { echo "run as root"; exit 1; }
rm -rf "$W"; mkdir -p "$W/boot" "$OUT"

echo "== cmdline + fstab"
install -d -m755 "$R/etc/thor"
printf '%s\n' "$CMDLINE" > "$R/etc/thor/kernel-cmdline"
cat > "$R/etc/fstab" <<FSTAB
# <file system> <dir> <type> <options> <dump> <pass>
# AYN Thor Omarchy microSD (thor-omarchy). p1 = FAT "ROCKNIX" (/boot, holds the
# stock-ABL /KERNEL), p2 = ext4 root. Internal UFS is never mounted.
PARTUUID=${P2_UUID}  /      ext4  rw,noatime  0 1
PARTUUID=${P1_UUID}  /boot  vfat  rw,noatime,fmask=0022,dmask=0022,codepage=437,iocharset=ascii,shortname=mixed,utf8,errors=remount-ro  0 2
FSTAB

echo "== /boot/KERNEL"
/usr/bin/python3 "$R/usr/local/lib/thor/mkabl-kernel" --image "$R/boot/Image" \
  --initramfs "$R/boot/initramfs-thor.img" --dtb-dir "$R/boot/dtbs/qcom" \
  --cmdline-file "$R/etc/thor/kernel-cmdline" --output "$R/boot/KERNEL" \
  --patch-level "$(date +%Y-%m)"
rm -f "$R/boot/KERNEL.previous"

echo "== FAT boot image"
truncate -s 512M "$W/boot.img"
mkfs.vfat -F 32 -n ROCKNIX -i "$FAT_ID" "$W/boot.img" >/dev/null
mcopy -s -o -i "$W/boot.img" "$R"/boot/* ::/
mdir -i "$W/boot.img" ::/

echo "== ext4 root image (boot contents moved aside so /boot is an empty mountpoint)"
mkdir -p "$W/boot-stash"
mv "$R"/boot/* "$W/boot-stash/"
trap 'mv "$W"/boot-stash/* "$R/boot/" 2>/dev/null || true' EXIT
used=$(du -sxb "$R" | cut -f1)
# 15% + 768 MiB headroom for ext4 metadata/journal; growroot extends to the card on first boot
root_bytes=$(( (used * 115 / 100 + 768*1024*1024) / 1048576 * 1048576 ))
truncate -s "$root_bytes" "$W/root.img"
mkfs.ext4 -F -q -L omarchy-root -U "$ROOT_FS_UUID" -E root_owner=0:0 -d "$R" "$W/root.img"
mv "$W"/boot-stash/* "$R/boot/"; trap - EXIT
e2fsck -fn "$W/root.img"

echo "== GPT image"
first=32768; bsec=$((512*1024*1024/512)); rstart=$((first+bsec)); rsec=$((root_bytes/512))
total=$(( (rstart + rsec + 34) * 512 ))
IMG="$W/$NAME.img"
truncate -s "$total" "$IMG"
sfdisk "$IMG" <<SF
label: gpt
label-id: ${DISK_GUID}
unit: sectors
first-lba: 34
start=${first}, size=${bsec}, type=EBD0A0A2-B9E5-4433-87C0-68B6B72699C7, uuid=${P1_UUID}, name=system, attrs=LegacyBIOSBootable
start=${rstart}, size=${rsec}, type=b921b045-1df0-41c3-af44-4c6f280d3fae, uuid=${P2_UUID}, name=storage
SF
dd if="$W/boot.img" of="$IMG" bs=512 seek=$first conv=notrunc,sparse status=none
dd if="$W/root.img" of="$IMG" bs=512 seek=$rstart conv=notrunc,sparse status=none
sync
sfdisk -d "$IMG"
echo "IMG=$IMG"
