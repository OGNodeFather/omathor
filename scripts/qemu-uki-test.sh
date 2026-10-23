#!/usr/bin/env bash
# Offline smoke test of the UKI in QEMU (arm64 "virt" + edk2/AAVMF firmware). It proves
#   1. edk2 finds and starts the removable-media path \EFI\BOOT\BOOTAA64.EFI (the same
#      path AYN's U-Boot `bootefi bootmgr` uses), and
#   2. the UKI, byte-identical, goes systemd-stub -> Linux EFI stub -> installs the embedded
#      THOR .dtb as the EFI DT table -> ExitBootServices.
# The kernel is not expected to print anything after that in QEMU: the Thor DT does not
# match virt hardware and the Thor kernel has no PL011 driver/earlycon.
# Not a Thor test: the real firmware is AYN's U-Boot, not edk2.
#
# Why step 2 boots the UKI from the UEFI Shell: the kernel EFI stub logs its progress with
# efi_info(), which is suppressed at the default efi_loglevel (LOGLEVEL_NOTICE, see
# drivers/firmware/efi/libstub/printk.c); only "efi=debug" makes it print "EFI stub: Booting
# Linux Kernel...". Rather than modify the UKI, startup.nsh starts it with load options =
# its own embedded .cmdline + " efi=debug" (systemd-stub uses loader-supplied options
# instead of .cmdline when Secure Boot is off, which it is with AAVMF_CODE.no-secboot.fd).
#
# Usage: scripts/qemu-uki-test.sh [IMAGE.img | BOOTAA64.EFI]   (default: $B/rootfs/boot/EFI/BOOT/BOOTAA64.EFI)
# Env:   QEMU_TIMEOUT (seconds per phase, default 300), QEMU_LOG (default $B/qemu-uki-test.log)
# Needs: qemu-system-aarch64, qemu-efi-aarch64 (Debian/Ubuntu: /usr/share/AAVMF), mtools, python3.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/env.sh"
PATH=$PATH:/usr/sbin:/sbin   # sfdisk lives in /usr/sbin, which is not on a non-root PATH on Debian
in=${1:-$B/rootfs/boot/EFI/BOOT/BOOTAA64.EFI}
LOG=${QEMU_LOG:-$B/qemu-uki-test.log}; TO=${QEMU_TIMEOUT:-300}
T=$(mktemp -d); trap 'pkill -P $$ qemu-system-aarch64 2>/dev/null || true; rm -rf "$T"' EXIT
if [[ $in == *.img ]]; then
  off=$(( $(sfdisk -d "$in" | sed -n 's/.*start= *\([0-9]*\),.*name="esp".*/\1/p') * 512 ))
  mcopy -i "$in@@$off" ::/EFI/BOOT/BOOTAA64.EFI "$T/uki.efi"
else cp "$in" "$T/uki.efi"; fi
cl=$(python3 - "$T/uki.efi" <<'PY'
import struct, sys   # print the UKI's .cmdline section (PE/COFF section table)
d = open(sys.argv[1], 'rb').read(); pe = struct.unpack_from('<I', d, 0x3c)[0]
n, osz = struct.unpack_from('<H', d, pe + 6)[0], struct.unpack_from('<H', d, pe + 20)[0]
for i in range(n):
    o = pe + 24 + osz + 40 * i; name = d[o:o+8].rstrip(b'\0')
    vsz, _, rsz, roff = struct.unpack_from('<IIII', d, o + 8)
    if name == b'.cmdline': print(d[roff:roff+min(vsz, rsz)].rstrip(b'\0').decode().strip()); break
else: sys.exit('UKI has no .cmdline section')
PY
)
FW=/usr/share/AAVMF/AAVMF_CODE.no-secboot.fd; [[ -f $FW ]] || FW=/usr/share/AAVMF/AAVMF_CODE.fd
accel=(-M virt -cpu max); [[ $HOST_ARCH == aarch64 && -w /dev/kvm ]] && accel=(-M virt,accel=kvm -cpu host)
# run_phase NAME ESPDIR REGEX: boot QEMU until REGEX shows up on the serial log (or timeout)
run_phase() {
  local n=$1 esp=$2 re=$3 s="$T/$1.serial"
  cp /usr/share/AAVMF/AAVMF_VARS.fd "$T/$n.vars"; : >"$s"
  qemu-system-aarch64 "${accel[@]}" -m 4096 -smp 2 -nographic -no-reboot -nic none -monitor none \
    -drive if=pflash,format=raw,readonly=on,file="$FW" -drive if=pflash,format=raw,file="$T/$n.vars" \
    -drive if=none,id=esp,format=raw,file=fat:rw:"$esp" -device virtio-blk-pci,drive=esp \
    -device virtio-rng-pci -serial file:"$s" >"$T/$n.qemu" 2>&1 &
  local pid=$! t=0
  while kill -0 $pid 2>/dev/null && (( t < TO )); do
    tr -d '\r' <"$s" | grep -aqE "$re" && { sleep 5; break; }; sleep 2; t=$((t+2)); done
  kill $pid 2>/dev/null || true; wait $pid 2>/dev/null || true
  { echo "===== phase $n ($t s)"; cat "$T/$n.qemu"; tr -d '\r' <"$s" | sed 's/\x1b\[[0-9;=?]*[a-zA-Z]//g'; } >>"$LOG"
}
: >"$LOG"
# phase 1: removable-media boot path, no options (as U-Boot does it). systemd-stub and the
# kernel stub are silent at default log levels, so only edk2's BdsDxe lines are checked.
mkdir -p "$T/esp1/EFI/BOOT"; cp "$T/uki.efi" "$T/esp1/EFI/BOOT/BOOTAA64.EFI"
run_phase removable "$T/esp1" 'BdsDxe: (starting|failed)'
# phase 2: same UKI from the UEFI Shell with efi=debug appended (no BOOTAA64.EFI, so BDS falls
# through to the built-in shell, which runs startup.nsh)
mkdir -p "$T/esp2/EFI/test"; cp "$T/uki.efi" "$T/esp2/EFI/test/uki.efi"
printf 'fs0:\r\n\\EFI\\test\\uki.efi %s efi=debug\r\n' "$cl" >"$T/esp2/startup.nsh"
run_phase shell "$T/esp2" 'EFI stub: (Exiting boot services|Failed)|Error loading embedded devicetree'
grep -aE 'BdsDxe|EFI stub|systemd-stub|devicetree|Error|error' "$LOG" || true
rc=0
grep -aq 'BdsDxe: starting Boot.*PciRoot' "$LOG" || { echo "QEMU: edk2 did not start \\EFI\\BOOT\\BOOTAA64.EFI"; rc=1; }
grep -aq 'Error loading embedded devicetree' "$LOG" && { echo "QEMU: systemd-stub could not install the .dtb"; rc=1; }
for m in 'EFI stub: Booting Linux Kernel' 'EFI stub: Loaded initrd from LINUX_EFI_INITRD_MEDIA_GUID' \
         'EFI stub: Using DTB from configuration table' 'EFI stub: Exiting boot services'; do
  grep -aq "$m" "$LOG" || { echo "QEMU: missing '$m'"; rc=1; }; done
(( rc == 0 )) && echo "QEMU: UKI -> systemd-stub -> Linux EFI stub (Thor DT, initrd) -> ExitBootServices OK (log: $LOG)" \
              || echo "QEMU: FAILED (full log: $LOG)"
exit $rc
