#!/usr/bin/env bash
# Offline smoke test of the UKI in QEMU (arm64 "virt" + edk2/AAVMF firmware). It only
# proves the firmware -> \EFI\BOOT\BOOTAA64.EFI -> systemd-stub -> Linux EFI stub hand-off
# (the stub installs the THOR device tree, which does not match QEMU's virt hardware,
# so the kernel is not expected to get far after ExitBootServices). Not a Thor test:
# the real firmware is AYN's U-Boot, not edk2.
# Usage: scripts/qemu-uki-test.sh [IMAGE.img | BOOTAA64.EFI]   (default: $B/rootfs/boot/EFI/BOOT/BOOTAA64.EFI)
# Needs: qemu-system-aarch64, qemu-efi-aarch64 (Debian/Ubuntu: /usr/share/AAVMF), mtools.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/env.sh"
in=${1:-$B/rootfs/boot/EFI/BOOT/BOOTAA64.EFI}
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/esp/EFI/BOOT"
if [[ $in == *.img ]]; then
  off=$(( $(sfdisk -d "$in" | sed -n 's/.*start= *\([0-9]*\),.*name="esp".*/\1/p') * 512 ))
  mcopy -i "$in@@$off" ::/EFI/BOOT/BOOTAA64.EFI "$T/esp/EFI/BOOT/"
else cp "$in" "$T/esp/EFI/BOOT/BOOTAA64.EFI"; fi
FW=/usr/share/AAVMF/AAVMF_CODE.no-secboot.fd; [[ -f $FW ]] || FW=/usr/share/AAVMF/AAVMF_CODE.fd
cp /usr/share/AAVMF/AAVMF_VARS.fd "$T/vars.fd"
accel=(-M virt -cpu max); [[ $HOST_ARCH == aarch64 && -w /dev/kvm ]] && accel=(-M virt,accel=kvm -cpu host)
timeout "${QEMU_TIMEOUT:-180}" qemu-system-aarch64 "${accel[@]}" -m 4096 -smp 2 -nographic -no-reboot \
  -drive if=pflash,format=raw,readonly=on,file="$FW" -drive if=pflash,format=raw,file="$T/vars.fd" \
  -drive if=none,id=esp,format=raw,file=fat:rw:"$T/esp" -device virtio-blk-pci,drive=esp \
  -device virtio-rng-pci 2>&1 | tee "$T/log" | tr -d '\r' | grep -aE 'BOOTAA64|systemd-stub|stub|EFI stub|Booting Linux|Linux version|devicetree|Loaded|Exit' || true
grep -aq 'EFI stub: Booting Linux Kernel' "$T/log" && echo "QEMU: UKI -> Linux EFI stub hand-off OK" || { echo "QEMU: Linux EFI stub never reached"; exit 1; }
