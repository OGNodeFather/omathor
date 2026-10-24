#!/usr/bin/env bash
# Print-only helper for a *future* Thor Omarchy internal-UFS install.
#
# This script NEVER writes partitions, ABL, XBL, loader, uefi_*, userdata, or
# capsules. There is no apply/flash/qdl path. SD-only remains the default.
#
# Refuse unless BOTH are set:
#   THOR_UFS_DRY_RUN=1
#   --print-plan
# Write-like flags or env ( --apply, THOR_UFS_APPLY, … ) are a hard refuse
# even when the two tokens above are present.
#
# Usage:
#   bash scripts/ufs-internal-dry-run.sh              # refuse (default)
#   bash scripts/ufs-internal-dry-run.sh --help
#   THOR_UFS_DRY_RUN=1 bash scripts/ufs-internal-dry-run.sh --print-plan
#
# See docs/INTERNAL-INSTALL.md.
set -euo pipefail

usage() {
  cat <<'EOF'
ufs-internal-dry-run.sh — print a future UFS-install plan. Never writes.

  (no args)                                              hard refuse
  --help                                                 this text
  THOR_UFS_DRY_RUN=1 … --print-plan                      inventory + plan

SD-only remains the default. This is not an installer.

Refuses: --apply --write --install --flash --qdl --commit --execute
         --yes --force --destructive, and THOR_UFS_APPLY / THOR_UFS_WRITE
         / THOR_UFS_INSTALL / THOR_INTERNAL_INSTALL / THOR_UFS_COMMIT.

Does not call dd, sfdisk, parted, sgdisk, wipefs, mkfs.*, blkdiscard,
fastboot, qdl, fwupd, or blockdev --setrw. Read-only inventory only.
EOF
}

die_refuse() {
  printf 'REFUSING: %s\n' "$*" >&2
  printf 'REFUSING: SD remains the default. This helper never writes UFS or ABL.\n' >&2
  printf 'REFUSING: To print a hypothetical plan only: THOR_UFS_DRY_RUN=1 %s --print-plan\n' "$0" >&2
  printf 'REFUSING: Do not run an internal install now. Read docs/INTERNAL-INSTALL.md.\n' >&2
  exit 2
}

# Write-like tokens: refuse even if the dry-run tokens are also present.
write_like_args=0
print_plan=0
for arg in "$@"; do
  case "$arg" in
    --help|-h)
      usage
      exit 0
      ;;
    --print-plan)
      print_plan=1
      ;;
    --apply|--write|--install|--flash|--qdl|--commit|--execute|--yes|--force|--destructive|--do-it)
      write_like_args=1
      ;;
    *)
      die_refuse "unknown argument '$arg'"
      ;;
  esac
done

if [[ $write_like_args -eq 1 ]]; then
  die_refuse "write-like flag passed; there is no apply path"
fi

for var in THOR_UFS_APPLY THOR_UFS_WRITE THOR_UFS_INSTALL THOR_INTERNAL_INSTALL \
           THOR_UFS_COMMIT THOR_UFS_FLASH THOR_UFS_QDL; do
  if [[ -n "${!var:-}" && "${!var}" != 0 && "${!var}" != false ]]; then
    die_refuse "write-like env $var=${!var}; there is no apply path"
  fi
done

if [[ "${THOR_UFS_DRY_RUN:-}" != 1 || $print_plan -ne 1 ]]; then
  die_refuse "dry-run not enabled (need THOR_UFS_DRY_RUN=1 and --print-plan)"
fi

hr() { printf '\n=== %s ===\n' "$*"; }
info() { printf '  %s\n' "$*"; }
rd() { [[ -r $1 ]] && tr -d '\0\n' <"$1" || true; }

hr "Do not run this now — SD remains the default"
info "Print-only. No partition, bootloader, qdl, or capsule writes."
info "Answers: docs/INTERNAL-INSTALL.md (undo is conditional; Android OTA OK"
info "on SD+stock ABL; replacement ABL often blocks OTA until stock ABL is restored)."

hr "Live inventory (read-only)"
if [[ -r /proc/cmdline ]]; then
  info "cmdline: $(tr -s ' ' < /proc/cmdline)"
  root_partuuid=$(sed -n 's/.*root=PARTUUID=\([^ ]*\).*/\1/p' /proc/cmdline || true)
  info "cmdline root=PARTUUID=${root_partuuid:-unset}"
else
  info "no /proc/cmdline (not Linux / no proc)"
fi

root_src=""
if command -v findmnt >/dev/null 2>&1; then
  root_src=$(findmnt -no SOURCE / 2>/dev/null || true)
  info "findmnt / = ${root_src:-unknown}"
fi

if command -v lsblk >/dev/null 2>&1; then
  info "lsblk:"
  lsblk -o NAME,TYPE,SIZE,FSTYPE,LABEL,PARTLABEL,PARTUUID,RO,MOUNTPOINT 2>/dev/null \
    | sed 's/^/    /' || info "  lsblk failed (read-only attempt)"
else
  info "lsblk not installed; skip disk table"
fi

pk=""
syspath=""
if [[ -n $root_src ]] && command -v lsblk >/dev/null 2>&1; then
  pk=$(lsblk -dno PKNAME "$root_src" 2>/dev/null || true)
  if [[ -n $pk && -e /sys/class/block/$pk ]]; then
    syspath=$(readlink -f "/sys/class/block/$pk" || true)
    info "root disk $pk syspath=$syspath"
    case "$syspath" in
      */8804000.mmc/*) info "root is on the Thor SD controller (8804000.mmc) — expected" ;;
      *ufshc*) info "WARNING: root looks like UFS — this image must not use UFS as /" ;;
      *) info "root controller is not the Thor SD path (offline, VM, or other board)" ;;
    esac
  fi
fi

ufs_found=0
if [[ -d /sys/class/block ]]; then
  for b in /sys/class/block/*; do
    [[ -e $b ]] || continue
    sp=$(readlink -f "$b" 2>/dev/null || true)
    case "$sp" in
      */1d84000.ufshc/*)
        ufs_found=1
        n=${b##*/}
        ro=$(rd "$b/ro")
        info "UFS $n ro=${ro:-?} $sp  (must stay read-only; this script will not setrw)"
        ;;
    esac
  done
  if [[ $ufs_found -eq 0 ]]; then
    info "no 1d84000.ufshc block devices (offline / not a Thor / ufshcd not probed)"
  fi
fi

rule=""
for cand in \
  /usr/lib/udev/rules.d/10-thor-ufs-readonly.rules \
  "$(dirname "${BASH_SOURCE[0]}")/../overlay/usr/lib/udev/rules.d/10-thor-ufs-readonly.rules" \
  "$(dirname "${BASH_SOURCE[0]}")/../packages/omarchy-thor/src/usr/lib/udev/rules.d/10-thor-ufs-readonly.rules"
do
  if [[ -f $cand ]]; then
    rule=$cand
    break
  fi
done
if [[ -n $rule ]]; then
  info "UFS read-only rule present: $rule"
else
  info "UFS read-only rule not found on this filesystem"
fi

if [[ -e /boot/EFI/UpdateCapsule ]]; then
  info "WARNING: /boot/EFI/UpdateCapsule exists — U-Boot would flash UFS uefi_a. Delete it. This script will not."
else
  info "no /boot/EFI/UpdateCapsule (good)"
fi

if command -v fastboot >/dev/null 2>&1; then
  info "fastboot is on PATH; this script will not invoke it"
fi
if command -v qdl >/dev/null 2>&1; then
  info "qdl is on PATH; this script will not invoke it"
fi
if command -v fwupdtool >/dev/null 2>&1 || command -v fwupdmgr >/dev/null 2>&1; then
  info "fwupd is on PATH; this script will not invoke it (capsules are forbidden)"
fi

hr "Hypothetical future plan (NOT executed)"
cat <<'EOF'
  1. Keep booting from SD through stock Switch boot mode → AYN U-Boot → UKI.
     Do not flash ROCKNIX-ABL or OpenABL. Do not run qdl.
  2. Confirm Android still boots (switch mode / pull card) and note the
     firmware version. Confirm thor-selftest UFS lock is green.
  3. Save the AYN Thor flat firmware + qdl on a recovery PC.
     A GPT dump of UFS belongs on the SD card or off-device — this helper
     will not take one (wrong-disk risk).
  4. A future installer (not in this repo) would have to: find the unique
     Android userdata GPT partition on 1d84000.ufshc; shrink/recreate it
     (this wipes Android apps/saves); create an ESP + Linux root in the
     freed space; copy EFI/BOOT/BOOTAA64.EFI with root=PARTUUID of the new
     UFS root. It must not touch abl_*/xbl*/loader/uefi_*/Android slots.
  5. That installer does not exist here. ROCKNIX installtointernal and
     Thorch thorch-install-internal are the wrong boot contract (they want
     /KERNEL on a FAT labelled ROCKNIX). Stock ABL never reads /KERNEL.
  6. Test with the SD card still inserted (U-Boot prefers removable
     media). Then, only if that is solid, test with the card out.
     UNVERIFIED on Thor + stock U-Boot.

Undo (conditional; this script does not do any of these):
  * Today (nothing written): pull the card or switch boot mode.
  * After a userdata shrink, stock ABL kept: restore GPT / recreate
    userdata, or qdl the flat build (wipes the device).
  * After ROCKNIX-ABL: restore_backup.sh / restore_abl.sh if you ran
    backup_abl.sh; else fastboot flash stock abl.elf; else qdl.
    ROCKNIX-ABL "Uninstall ROCKNIX" only exists on that ABL.
  * OpenABL "Uninstall CFW" only exists after flashing OpenABL.

Android firmware updates:
  * SD + stock ABL (now): Android/UFS untouched → OTA / official package OK.
  * Replacement ABL: OTA often fails until stock ABL is restored
    (mitanyan98 2026-04-18; Retro Game Corps restore_backup.sh).
  * After a future userdata shrink with stock ABL: slot OTAs may still
    apply; Thor-specific result UNVERIFIED.

Sources: docs/INTERNAL-INSTALL.md
EOF

hr "End of print-only plan"
info "No writes were issued. SD remains the default."
exit 0
