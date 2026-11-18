#!/bin/bash
# Assemble the AYN Thor Omarchy microSD image from $B/rootfs (image "c" and later).
#
# Boot path: the Thor's STOCK fastboot menu boot mode "UEFI" (older firmware calls it
# "Loader"). The stock ABL starts AYN's U-Boot 2025.01 from the internal "loader"
# partition (github.com/AYNTechnologies/u-boot, branch ayn-sm8550, board/qualcomm/ayn.env:
# bootcmd = bootefi bootmgr). Its EFI boot manager auto-creates a boot option per disk,
# removable media (the microSD) first, and loads \EFI\BOOT\BOOTAA64.EFI from any FAT
# partition it finds. That file is our Unified Kernel Image (systemd-stub + Linux +
# initramfs + THOR device tree + cmdline), built by /usr/lib/thor/mkuki (omarchy-thor).
# Nothing is flashed and nothing is written to internal storage. See docs/BOOT.md.
#
# The stock ABL does NOT read /KERNEL from a FAT labelled ROCKNIX (that is ROCKNIX-ABL,
# a replacement ABL), so images a/b could not boot on a stock Thor; /KERNEL is gone.
#
# Layout:
#   p1: FAT32 label OMARCHYBOOT, GPT type EFI System (C12A7328-F81F-11D2-BA4B-00A0C93EC93B),
#       name "esp", first LBA 32768 (16 MiB), 1 GiB, mounted at /boot:
#       EFI/BOOT/BOOTAA64.EFI (UKI), Image, initramfs-thor.img, dtbs/qcom/*.dtb,
#       dtb/qcom/sm8550-ayn-{odin2,thor}.dtb (Thor DT under the names U-Boot's
#       distro-FDT lookup tries; only a fallback, the UKI installs the Thor DT itself)
#   p2: ext4 root, name "storage", type Linux root (ARM64) b921b045-1df0-41c3-af44-4c6f280d3fae
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/env.sh"
R=$B/rootfs
W=${W:-$B/img-work}
NAME=${NAME:-thor-omarchy-$(date +%Y%m%d)}
# Fixed identifiers (recorded in docs) so the image is reproducible.
P1_UUID=6a7d6b2e-5f0c-4d8e-9b3a-2c1f0e9d8a71
P2_UUID=3f9c2d84-7b1e-4a65-8c0d-5e2f1a7b9c46
DISK_GUID=c4e1a7d2-0b3f-4e58-9a6c-7d8e2f1b0a35
ROOT_FS_UUID=8e5b1c3a-2d4f-4a6e-b7c9-0f1e2d3c4b5a
FAT_ID=7E0A2026
FAT_LABEL=OMARCHYBOOT
ESP_MIB=${ESP_MIB:-1024}
# Thorch/ROCKNIX Thor cmdline + root, with these changes for the UEFI path:
#  + clk_ignore_unused pd_ignore_unused: keep the display/IO clocks and power domains
#    that firmware left on until their drivers load (Armbian ayn-odin2.csc GRUB/EFI
#    cmdline and Armbian's Thor LinuxLoader.cfg; Omarchy qualcomm/kernel-params.sh)
#  + arm64.nopauth: Armbian uses it on every SM8550 EFI/GRUB board incl. its Thor config
#    (packages/bsp/ayn-thor/LinuxLoader.cfg); Omarchy sets it for all Snapdragons
#  + efi=noruntime: no EFI runtime services, so Linux can never set U-Boot variables or
#    stage a capsule (U-Boot writes capsules to internal UFS); Armbian ayn-odin2.csc
#  - quiet: first boot through an untested path; kernel messages stay visible on screen
#  Image d, aligned with the known-good ROCKNIX 20261001 Thor KERNEL cmdline (boot image
#  header: "... quiet rootwait console=tty0 allow_mismatched_32bit_el0 ..."):
#  - console=ttyMSM0,115200n8: ROCKNIX has console=tty0 only (UART not reachable anyway)
#  - panic=30: not in ROCKNIX; a panic now stays on screen instead of a silent reboot loop
#  + log_buf_len=4M printk.devkmsg=on: whole boot fits in dmesg for /boot/thor-logs
#  Image e (fixes-6):
#  + video=efifb:off: like ROCKNIX (raw Image from ABL, no EFI screen_info), Linux never binds
#    efifb/fbcon to U-Boot's GOP over the live splash buffer; msm DRM is the first fb.
#    efifb honours it: drivers/video/fbdev/efifb.c:377 `fb_get_options("efifb", &option)`
#    returns 1 -> -ENODEV; drivers/video/fbdev/core/fb_cmdline.c:48-49 `"off"` -> enabled = false.
#  Image g (fixes-9a): image f still showed static then black with NO /thor-logs, so the
#  kernel never reached thorlog. To see where it stops:
#  + earlycon=efifb keep_bootcon: kernel messages drawn straight into U-Boot's GOP framebuffer
#    (0xb8000000, the live top-panel scanout) from the first line of setup_arch until the
#    display driver takes over; no efifb/fbcon driver involved, so video=efifb:off stays
#    (drivers/firmware/efi/earlycon.c; Documentation/admin-guide/kernel-parameters.txt
#    "earlycon= efifb"). keep_bootcon keeps it past console_init, where tty0 would drop it.
#  + loglevel=7: info and worse reach the screen, so "Machine model: AYN Thor" and the dispcc reset lines show how far a silent hang got (was 5).
#    whole 8 MB framebuffer); dmesg/thor-logs still get every level.
#  CONFIG_PANIC_TIMEOUT=0 and no panic=: a panic stays on screen.
#  + efi=debug (separate from efi=noruntime; both forms parse, each occurrence is handled):
#    the EFI stub prints its progress ("Booting Linux Kernel...", "Exiting boot services...")
#    to U-Boot's console on the top screen, splitting a hang before ExitBootServices from one
#    after it, and the kernel prints the EFI memory map to dmesg (EFI_DBG).
#    libstub/efi-stub-helper.c:103-104, drivers/firmware/efi/efi.c:109-110.
CMDLINE="audit=0 rw rootwait rootdelay=15 allow_mismatched_32bit_el0 fw_devlink.strict=1 pcie_port_pm=force irqaffinity=0-2 cgroup.memory=nokmem,nosocket nosoftlockup usbcore.interrupt_interval_override=045e:028e:2 mem_sleep_default=s2idle ufshcd_core.uic_cmd_timeout=3000 clk_ignore_unused pd_ignore_unused arm64.nopauth efi=noruntime efi=debug log_buf_len=4M printk.devkmsg=on video=efifb:off earlycon=efifb keep_bootcon loglevel=7 console=tty0 fbcon=rotate:1 root=PARTUUID=${P2_UUID} rootfstype=ext4"

[[ $EUID -eq 0 ]] || { echo "run as root"; exit 1; }
rm -rf "$W"; mkdir -p "$W" "$OMATHOR_OUT"

echo "== cmdline + fstab"
install -d -m755 "$R/etc/thor"
printf '%s\n' "$CMDLINE" > "$R/etc/thor/kernel-cmdline"
cat > "$R/etc/fstab" <<FSTAB
# <file system> <dir> <type> <options> <dump> <pass>
# AYN Thor Omarchy microSD. p1 = FAT32 EFI system partition "${FAT_LABEL}" (/boot, holds
# the UKI EFI/BOOT/BOOTAA64.EFI), p2 = ext4 root. Internal UFS is never mounted.
PARTUUID=${P2_UUID}  /      ext4  rw,noatime  0 1
PARTUUID=${P1_UUID}  /boot  vfat  rw,noatime,fmask=0022,dmask=0022,codepage=437,iocharset=ascii,shortname=mixed,utf8,errors=remount-ro  0 2
FSTAB

echo "== /boot cleanup (ABL-only leftovers) + U-Boot distro-FDT fallback copies"
rm -f "$R/boot/KERNEL" "$R/boot/KERNEL.previous" "$R/boot/KERNEL.md5"
rm -rf "$R/boot/EFI/UpdateCapsule"
install -d "$R/boot/dtb/qcom"
for n in sm8550-ayn-odin2.dtb sm8550-ayn-thor.dtb; do
  install -m644 "$R/boot/dtbs/qcom/qcs8550-ayn-thor.dtb" "$R/boot/dtb/qcom/$n"; done

echo "== UKI (/usr/lib/thor/mkuki inside the rootfs)"
arch-chroot "$R" mkinitcpio -p thor
# The display driver is a module now (PR #9); without it in the initramfs the screens never start.
arch-chroot "$R" lsinitcpio /boot/initramfs-thor.img > "$W/initramfs.list"
grep -q '/msm\.ko' "$W/initramfs.list" || { echo "initramfs lacks msm.ko"; exit 1; }
# Adreno 740 firmware: msm requests it at the first DRM open (msm_drv.c load_gpu), so the
# in-kernel fbdev client's open inside the initramfs fails ("failed to load a740_sqe.fw",
# harmless) and the first userspace open (Hyprland) loads it from the real root. ROCKNIX and
# Thorch (966d360d "fix(thor): align GPU init and power") keep it out of the initramfs on
# purpose; so do we. Fail the build if the root lacks it or the initramfs gained it.
for f in qcom/a740_sqe.fw qcom/gmu_gen70200.bin qcom/sm8550/a740_zap.mbn; do
  found=0; for x in "$R/usr/lib/firmware/$f" "$R/usr/lib/firmware/$f.zst" "$R/usr/lib/firmware/$f.xz"; do [[ -f $x ]] && found=1; done
  [[ $found == 1 ]] || { echo "rootfs lacks GPU firmware $f (linux-firmware-qcom)"; exit 1; }
done
! grep -qE 'a740_sqe|gmu_gen70200|a740_zap' "$W/initramfs.list" || { echo "GPU firmware in the initramfs (ROCKNIX/Thorch keep it root-only)"; exit 1; }
arch-chroot "$R" env THOR_UKI_BUILD=1 /usr/lib/thor/mkuki
U=$R/boot/EFI/BOOT/BOOTAA64.EFI
rm -rf "$R/boot/EFI/thor"   # no ".previous" on a fresh image
# Offline checks of the UKI with host tools (objdump/objcopy from binutils, fdtget)
${KCROSS}objdump -h "$U" | tee "$W/uki-sections.txt"
for s in .linux .initrd .dtb .cmdline .osrel .uname; do grep -q " $s " "$W/uki-sections.txt" || { echo "UKI lacks $s"; exit 1; }; done
! grep -q ' \.dtbauto ' "$W/uki-sections.txt" || { echo "UKI has .dtbauto"; exit 1; }
${KCROSS}objcopy -O binary --only-section=.dtb "$U" "$W/uki.dtb"
${KCROSS}objcopy -O binary --only-section=.cmdline "$U" "$W/uki.cmdline"
${KCROSS}objcopy -O binary --only-section=.linux "$U" "$W/uki.linux"
[[ $(fdtget "$W/uki.dtb" / model) == "AYN Thor" ]] || { echo "UKI .dtb is not AYN Thor"; exit 1; }
cmp <(head -c "$(stat -c %s "$R/boot/dtbs/qcom/qcs8550-ayn-thor.dtb")" "$W/uki.dtb") "$R/boot/dtbs/qcom/qcs8550-ayn-thor.dtb"
tr -d '\0' <"$W/uki.cmdline" | grep -q "root=PARTUUID=${P2_UUID} " || { echo "UKI cmdline root mismatch"; exit 1; }
[[ $(head -c2 "$W/uki.linux") == MZ ]] || { echo ".linux is not a PE kernel"; exit 1; }
echo "UKI ok: $(stat -c %s "$U") bytes, model $(fdtget "$W/uki.dtb" / model), cmdline: $(tr -d '\0' <"$W/uki.cmdline")"

echo "== FAT boot image"
truncate -s "${ESP_MIB}M" "$W/boot.img"
mkfs.vfat -F 32 -n "$FAT_LABEL" -i "$FAT_ID" "$W/boot.img" >/dev/null
mcopy -s -o -i "$W/boot.img" "$R"/boot/* ::/
mdir -i "$W/boot.img" ::/
mdir -i "$W/boot.img" ::/EFI/BOOT
! mdir -i "$W/boot.img" ::/EFI/UpdateCapsule >/dev/null 2>&1 || { echo "UpdateCapsule on the ESP"; exit 1; }
fsck.fat -n "$W/boot.img"

echo "== ext4 root image (boot contents moved aside so /boot is an empty mountpoint)"
mkdir -p "$W/boot-stash"
shopt -s dotglob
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
first=32768; bsec=$((ESP_MIB*1024*1024/512)); rstart=$((first+bsec)); rsec=$((root_bytes/512))
total=$(( (rstart + rsec + 34) * 512 ))
(( total < 31000000000 )) || { echo "image too big for a 32 GB card ($total bytes)"; exit 1; }
IMG="$W/$NAME.img"
truncate -s "$total" "$IMG"
sfdisk "$IMG" <<SF
label: gpt
label-id: ${DISK_GUID}
unit: sectors
first-lba: 34
start=${first}, size=${bsec}, type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B, uuid=${P1_UUID}, name=esp
start=${rstart}, size=${rsec}, type=b921b045-1df0-41c3-af44-4c6f280d3fae, uuid=${P2_UUID}, name=storage
SF
dd if="$W/boot.img" of="$IMG" bs=1M seek=$((first/2048)) conv=notrunc,sparse status=none
dd if="$W/root.img" of="$IMG" bs=1M seek=$((rstart/2048)) conv=notrunc,sparse status=none
sync
sfdisk -d "$IMG"
sgdisk -v "$IMG"
echo "IMG=$IMG"
