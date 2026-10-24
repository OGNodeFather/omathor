# Internal UFS install — prepared in docs only

> **Do not run this now. SD-only remains the default.**
>
> This note prepares a *future, optional* Thor Omarchy install onto internal UFS.
> This repository **does not ship an installer**, does **not** flash ABL / OpenABL,
> and does **not** write UFS, `loader`, or Android partitions. There is no
> `fastboot flash`, no mutating `qdl`, and no fwupd capsule path in this tree.
>
> Owner questions, short form:
>
> 1. **Can a future UFS install be undone?** Yes, but only *conditionally*:
>    uninstall / partition restore if you still have a working recovery path, or
>    a full `qdl` flat-firmware reflash that wipes the device. Details below.
> 2. **Do Android firmware updates still work afterward?** On **SD + stock ABL**
>    (today's path), yes — Android and UFS are untouched. After a **replacement
>    ABL**, OTAs are often blocked until stock ABL is restored. After a **UFS
>    userdata shrink with stock ABL kept**, slot OTAs *may* still apply; that
>    case is **UNVERIFIED** on Thor. Details and sources below.

## Read this first (on the device)

Do these **read-only** checks. Stop if any fail. None of them write UFS or ABL.

1. Confirm you booted **this** image from microSD through the stock fastboot
   menu: hold **Vol −** + Power → **Switch boot mode** until the line reads
   **UEFI** (older firmware: **Loader**) → Power to boot. See `FLASHING.md`.
2. Confirm you are **not** on ROCKNIX-ABL / OpenABL. The stock menu text is
   AYN's, not "ROCKNIX ABL". `fastboot getvar unlocked` / `fastboot oem
   device-info` are fine; **`fastboot flash` is not**.
3. Confirm Android still boots: **Switch boot mode** back to **Android**, or
   pull the card. Note the Android build / firmware version (Settings).
4. Confirm internal UFS is still the stock Android layout and is **read-only**
   from Linux: `sudo thor-selftest` (section "Internal UFS protection") must
   show UFS disks `ro=1`, `UDISKS_IGNORE=1`, not mounted, and `/` on
   `8804000.mmc` (the SD controller).
5. Do **not** run ROCKNIX `installtointernal` or Thorch
   `thorch-install-internal` on this image. Those tools write UFS and assume a
   `/KERNEL` + `ROCKNIX`-labelled FAT contract that **stock ABL never reads**
   (`BOOT.md`, `BUILD-NOTES.md`).
6. Do **not** run `qdl` unless you are recovering a brick and accept a full
   wipe. Do **not** stage `\EFI\UpdateCapsule\` (AYN U-Boot flashes capsules
   onto internal `uefi_a`).
7. Optional print-only helper (never writes): from a clone of this repo,
   `THOR_UFS_DRY_RUN=1 bash scripts/ufs-internal-dry-run.sh --print-plan`.
   Without **both** the env and the flag it refuses. There is no apply path.

If you only wanted Linux on a card: you are done. Keep the card, keep stock
ABL, keep Android OTAs.

## In-tree inventory (2026-10-24, `7736a00`, pkgrel 26)

There is **no** internal installer and **no** packaged UFS writer.

| Path | What it does |
|---|---|
| *(none)* `INTERNAL-INSTALL.md` before this file | Did not exist |
| *(none)* `*install*internal*` / `*ufs*install*` | No installer script |
| `overlay/usr/lib/udev/rules.d/10-thor-ufs-readonly.rules` (package copy under `packages/omarchy-thor/src/…`) | Marks every UFS disk/partition (`1d84000.ufshc` / `ufshcd-qcom`) read-only, hidden from udisks, not activated by systemd |
| `packages/omarchy-thor/src/usr/lib/thor/growroot` | Grows **SD** p2 only; refuses unless `/` is `mmcblk*` under `8804000.mmc` and not under `ufshc` |
| `thor-selftest` "Internal UFS protection" | Asserts UFS `ro=1` and root on the SD controller |
| `assemble-image.sh` / `mkuki` / `thor-bootlog` | Refuse capsules; bootlog mounts the card ESP only when both PARTUUIDs are on the same `mmcblk` |
| Kernel (`kernel/README.md`) | `EFI_CAPSULE_LOADER` off, `QCOM_QSEECOM_UEFISECAPP` off; cmdline `efi=noruntime`; no fwupd |
| `docs/RESEARCH.md` Phase 4 | Historical "internal install later" note — **not implemented** |
| `scripts/ufs-internal-dry-run.sh` | This PR: print-only plan + live inventory; hard-refuse by default |

## Why this is not an Odin 2-style one-liner

Odin 2 / Portal / Mini Linux installs in the wild usually flash **ROCKNIX-ABL**
(or OpenABL) and then use the `/KERNEL` Android-boot-image contract, or they
use ROCKNIX's `installtointernal` after that ABL is in place
([ROCKNIX Thor wiki](https://rocknix.org/devices/ayn/thor-sm8550/),
[ROCKNIX installtointernal](https://rocknix.org/play/installtointernal/),
[Retro Game Corps ROCKNIX guide](https://retrogamecorps.com/2025/03/03/linux-on-the-odin-2-rocknix-guide/)).
Thorch's installer is the same family: FAT labelled `ROCKNIX`, top-level
`/KERNEL`, **never flashes ABL**, optional `--create-from-userdata`
([thorch-os/thorch](https://github.com/thorch-os/thorch)).

Thor Omarchy is a **different boot contract**:

* Stock ABL **Switch boot mode** → AYN U-Boot (`bootefi bootmgr`) →
  `\EFI\BOOT\BOOTAA64.EFI` on **removable media first**, then other disks
  (`BOOT.md`; AYN `u-boot` `ayn-sm8550` `efi_bootmgr.c`).
* Stock ABL **does not** read `/KERNEL`. Images a/b do not boot on a stock
  Thor for that reason (`FLASHING.md`, `BOOT.md`).
* Nobody has published a generic distro booting from **internal UFS** through
  that stock U-Boot path. Even SD boot of this image is **designed, not yet
  hardware-proven** (`README.md` Status).
* A future UFS install would need a **new** ESP + UKI on UFS that U-Boot
  finds *after* the SD card, plus lifting this image's UFS read-only lock.
  Copying `installtointernal` / `thorch-install-internal` will not do that,
  and those tools write disks this project forbids.

So: Thor under stock U-Boot is **not** "run the Odin 2 installer." Treat any
future UFS work as a new, unverified design.

## Prerequisites (for a later day — not now)

All of these are **planning** items. Meeting them is not permission to write
UFS.

* A Thor that already boots this image from SD, with `thor-selftest` green
  on UFS protection and root-on-SD.
* Stock ABL kept. If you ever flashed ROCKNIX-ABL / OpenABL, restore stock
  ABL **first** (see Undo) before relying on this project's U-Boot path or
  on Android OTAs.
* Offline copy of the current AYN Thor **flat firmware** (community name
  "Thor 20260112 Firmware" or newer from AYN Discord) plus `qdl` on a
  recovery PC. Mirror mentioned in-tree: https://download.ods.ninja/Android/firmware/thor/
  ([r/AynThor qdl write-up](https://www.reddit.com/r/AynThor/comments/1r2xwbn/)).
* A known-good SD card you can re-flash. SD remains the recovery path.
* Willingness to lose the Android `userdata` instance (apps, saves, Play
  data) if a future shrink happens. ROCKNIX and Thorch both treat shrink as
  a factory reset of that partition.
* A GPT / `sgdisk --backup` of the UFS taken **read-only** (see dry-run
  checklist). Without that backup, undo of a shrink is "recreate userdata
  by hand or `qdl` everything."
* Acceptance that U-Boot may already write `ubootefi.var` on the first
  ESP-type partition it sees (`BOOT.md` Safety). A new UFS ESP would sit
  in that path. **UNVERIFIED.**

## Risks

* **userdata wipe.** Shrink/recreate deletes the Android instance on that
  partition ([Thorch README](https://github.com/thorch-os/thorch);
  [ROCKNIX installtointernal](https://rocknix.org/play/installtointernal/)).
* **No stock-ABL uninstall menu.** ROCKNIX's easy "Uninstall ROCKNIX" item
  exists on **ROCKNIX-ABL**, not on AYN's stock menu. OpenABL has "Uninstall
  CFW" only after you flash OpenABL ([OpenABL README](https://github.com/OpenHandheldCollective/OpenABL)).
  This project will not flash either.
* **XBL does not fall back.** A bad ABL in the active slot stays there until
  EDL/`qdl` or a working `fastboot flash abl` of stock
  ([OpenABL README](https://github.com/OpenHandheldCollective/OpenABL):
  "XBL starts the ABL in the active slot and never falls back").
* **Capsules.** AYN U-Boot applies `\EFI\UpdateCapsule\` to UFS `uefi_a`.
  This image must never grow that directory (`BOOT.md`).
* **Wrong-tool install.** Running ROCKNIX/Thorch internal installers from
  this image would write UFS under a boot contract this firmware will not
  boot, and would fight the UFS read-only udev rule.
* **Unverified UFS-ESP boot.** Removable-media-first means an internal UKI
  is only reached with the card **out** (or a broken SD ESP). That handoff
  has not been shown on a stock Thor.
* **OTA / AVB.** See the Android-update section. Replacement ABL is the
  well-reported breaker. A userdata shrink is a quieter, unverified risk.

## Dry-run checklist (read-only)

Run on the Thor from SD, or print the plan from a checkout. **No command
here writes a partition or the bootloader.**

```sh
# Identity and boot path
findmnt -no SOURCE,FSTYPE /
sed -n 's/.*root=PARTUUID=\([^ ]*\).*/\1/p' /proc/cmdline
lsblk -o NAME,TYPE,SIZE,FSTYPE,LABEL,PARTLABEL,PARTUUID,RO,MOUNTPOINT

# Must be the SD controller, never ufshc
readlink -f /sys/class/block/"$(lsblk -dno PKNAME "$(findmnt -no SOURCE /)")"

# UFS lock (expect ro=1, not mounted)
for b in /sys/class/block/*; do
  [[ $(readlink -f "$b") == */1d84000.ufshc/* ]] || continue
  echo "${b##*/} ro=$(cat "$b/ro") sys=$(readlink -f "$b")"
done
udevadm info -q property -n /dev/sda 2>/dev/null | grep -E 'THOR_INTERNAL_UFS|UDISKS_IGNORE|DEVPATH' || true

# Capsule / writer guards
ls /boot/EFI/UpdateCapsule 2>/dev/null && echo "REFUSE: UpdateCapsule present" || echo "no UpdateCapsule"
grep -n 'setro\|1d84000.ufshc' /usr/lib/udev/rules.d/10-thor-ufs-readonly.rules

# Helper: prints a plan only when both tokens are set
THOR_UFS_DRY_RUN=1 bash scripts/ufs-internal-dry-run.sh --print-plan
```

A GPT *dump* (`sgdisk --backup` to a file on the **SD card**, or
`sfdisk --dump` of a UFS disk that is already `ro=1`) is a read of the
table, not a write — but this repo still does not wrap it in a tool that
could be pointed at the wrong disk. If you take one later, store it off-device.

`thor-selftest` already covers the lock and root-on-SD checks.

## Step outline (hypothetical; never auto-run)

This is a **description**, not a script. Exact `sfdisk` / `mkfs` / copy
commands are intentionally omitted so they cannot be pasted into a root
shell from this document.

A future installer, if one is ever written and reviewed, would have to:

1. Prove SD boot and Android boot still work (Read this first).
2. Refuse unless `/` is on `8804000.mmc`, UFS is the SM8550 ufshc, and
   stock ABL is present. Refuse on ROCKNIX-ABL / OpenABL.
3. Refuse to touch `abl_a` / `abl_b`, `xbl*`, `xbl_config*`, `uefi_a` /
   `uefi_b`, `loader`, `boot` / `init_boot` / `vendor_boot`, `super` /
   `system` / `vendor`, or any A/B firmware slot.
4. Identify **one** GPT partition labelled `userdata` on that UFS. Abort if
   zero or more than one ([ROCKNIX](https://rocknix.org/play/installtointernal/)
   does the same).
5. Recreate `userdata` smaller (this **wipes** Android data) and create two
   new partitions in the freed space: an EFI System partition and a Linux
   root. Leave the rest of the Android table alone.
6. Copy the **same** UKI layout this image already uses on SD
   (`EFI/BOOT/BOOTAA64.EFI` + cmdline `root=PARTUUID=` of the **new** UFS
   root). Do not plant `/KERNEL` or a `ROCKNIX` label — stock U-Boot will
   not boot those.
7. Keep the UFS read-only rule **on** until an explicit, later change
   lifts it for those two new partitions only. Never lift it for Android
   slots.
8. Test: boot with the SD card still inserted (U-Boot should still prefer
   the card). Then boot with the card out. If U-Boot does not find the UFS
   ESP, **stop** and use Undo. Do not flash ABL to "fix" it.
9. Leave a written undo: GPT backup, original userdata size, and the flat
   firmware + `qdl` host.

Nothing in this repository performs steps 3–8. The dry-run helper only
prints that they are future work.

## Undo paths (conditional)

Undo depends on **what was changed**. Today's SD-only image changes
nothing on UFS, so there is nothing to undo.

| What was changed | Undo | Restores Android userdata? | Needs stock ABL backup? |
|---|---|---|---|
| Nothing (SD + stock ABL, this project) | Pull the card, or Switch boot mode → Android | Yes (never touched) | No |
| Linux partitions added, `userdata` shrunk, **stock ABL kept** | Delete the Linux partitions and grow/recreate `userdata`; or Android factory reset **plus** a table restore from your GPT backup; or full `qdl` | Only if you have a userdata backup (shrink already wiped it) | No |
| Same, but you have **no** GPT backup | Recreate `userdata` to fill the disk by hand, or `qdl` the flat build (wipes everything) | No | No |
| ROCKNIX-ABL flashed, UFS layout still stock | `restore_backup.sh` / `restore_abl.sh` from the `rocknix_abl` folder if `backup_abl.sh` was run first ([Retro Game Corps](https://retrogamecorps.com/2025/03/03/linux-on-the-odin-2-rocknix-guide/), [mitanyan98 Thor write-up](https://mitanyan98.hatenablog.com/entry/2026/04/18/170251)); or `fastboot flash abl` with stock `abl.elf` from the AYN package ([r/AynThor](https://www.reddit.com/r/AynThor/comments/1r2xwbn/)) | Yes, if UFS was not rewritten | **Yes** — without a backup or the stock `abl.elf`, people report being stuck ([r/SBCGaming](https://www.reddit.com/r/SBCGaming/comments/1ukpkj8/stuck_on_rocknix_abl_on_ayn_thor_max/)) |
| ROCKNIX-ABL **and** `installtointernal` | ROCKNIX-ABL menu **Uninstall ROCKNIX** to drop the Linux partitions ([installtointernal](https://rocknix.org/play/installtointernal/)), **then** restore stock ABL as above | `userdata` was already reset by the install | Yes |
| OpenABL flashed | OpenABL menu **Uninstall CFW** for the Linux bits; ABL itself still needs stock `abl` back via fastboot or EDL ([OpenABL README](https://github.com/OpenHandheldCollective/OpenABL)) | Depends on what was installed | Yes |
| Brick / unknown table / bad ABL, no fastboot | EDL ("emergency mode" in the fastboot menu) + `qdl xbl_s_devprg_ns.melf rawprogram*.xml patch*.xml` on the AYN flat build. **Wipes the device.** ([r/AynThor](https://www.reddit.com/r/AynThor/comments/1r2xwbn/), [OpenABL](https://github.com/OpenHandheldCollective/OpenABL)) | No | n/a (this *is* the restore) |

Thorch documents the same last-resort shape without flashing ABL: keep
Android recovery and a known-good SD; shrink is destructive; block-device
mistakes are "painful to recover" ([thorch README](https://github.com/thorch-os/thorch)).

**This project will not automate `qdl`, ABL restore, or partition rewrite.**

## Android OTA / firmware updates

### SD + stock ABL (this project's default)

Android and internal storage are not written (`README.md` safety rules,
`FLASHING.md`). AYN's Android OTA / local `update.zip` / official firmware
package therefore sees the same device they shipped. **Use this path.**

That claim is by construction of the SD-only image (UFS read-only, no ABL
flash), not a separate OTA field study. If an OTA still fails, the cause is
outside this project (already-rooted Android, leftover Magisk, a previously
flashed ABL, etc.).

### Replacement ABL, UFS layout otherwise stock

OTAs are **often blocked** until stock ABL is written back:

* Thor-specific: flashing a non-stock ABL makes OTA fail; running
  `restore_abl.sh` is reported to make OTA work again ("多分" / "probably")
  — [mitanyan98, 2026-04-18](https://mitanyan98.hatenablog.com/entry/2026/04/18/170251).
* Same family (Odin 2 / Thor ROCKNIX guide): restore stock ABL with
  `restore_backup.sh`; changelog 2025-03-05 explicitly adds "potential for
  future OTA update issues" and the restore steps —
  [Retro Game Corps](https://retrogamecorps.com/2025/03/03/linux-on-the-odin-2-rocknix-guide/).
* Narrow restore without `qdl`: `fastboot flash abl abl.elf` from the AYN
  Thor firmware bundle, after ROCKNIX, when Android would no longer boot —
  [r/AynThor](https://www.reddit.com/r/AynThor/comments/1r2xwbn/).
* OpenABL's own recovery story is EDL + flat build if ABL is bad
  ([OpenABL README](https://github.com/OpenHandheldCollective/OpenABL)).

This project **never** flashes ABL, so it does not put you in this state.
If a previous experiment already did, restore stock ABL **before** an
Android firmware update.

### Future UFS install, stock ABL kept

Qualcomm A/B OTAs normally update `boot` / `init_boot` / `vendor_boot` /
`system` / `vendor` (and sometimes ABL) and leave `userdata` alone.
ROCKNIX's internal install keeps those Android slots and only resizes
`userdata` ([installtointernal](https://rocknix.org/play/installtointernal/)).

**UNVERIFIED on Thor:** whether AYN's OTA payload or checker also wants the
original `userdata` size / GPT, or will refuse extra Linux partitions. Treat
a shrink as a risk to *some* Android updates even with stock ABL. If an OTA
then fails, undo the Linux partitions from your GPT backup or `qdl`.

Do not flash ROCKNIX-ABL / OpenABL "so the OTA works" — that is the opposite
of the reported fix.

### fwupd / Linux capsules

Not a supported Android-update path. AYN U-Boot will flash
`\EFI\UpdateCapsule\` onto UFS `uefi_a`. This image ships without fwupd,
without `EFI_CAPSULE_LOADER`, and with `efi=noruntime` (`BOOT.md`,
`kernel/README.md`). Do not add them to "update Android."

## Out of scope (this PR and this project today)

* Any write to UFS, ABL, XBL, `loader`, `uefi_*`, or Android slots
* Shipping `installtointernal`, `thorch-install-internal`, or an Omarchy
  equivalent
* ABL / OpenABL / ROCKNIX-ABL flash or `qdl` automation
* fwupd capsules targeted at UFS
* Lifting `10-thor-ufs-readonly.rules` or teaching `growroot` about UFS
* Panel, UCM, DP, or input changes
* Claiming the SD image has been hardware-booted, or that a UFS-ESP UKI
  will be found by stock U-Boot

## Sources

* ROCKNIX Thor (Switch boot mode; ABL flash only if that menu is missing;
  internal install pointer): https://rocknix.org/devices/ayn/thor-sm8550/
* ROCKNIX `installtointernal` (optional; shrinks `userdata` = factory reset;
  uninstall via ROCKNIX-ABL "Uninstall ROCKNIX"):
  https://rocknix.org/play/installtointernal/
* Thorch (SD first; internal installer never flashes ABL; `--create-from-userdata`
  wipes Android on that partition; keep recovery + SD):
  https://github.com/thorch-os/thorch
* mitanyan98, ROCKNIX on Thor (non-stock ABL → OTA fails; `restore_abl.sh`
  probably restores OTA):
  https://mitanyan98.hatenablog.com/entry/2026/04/18/170251
* Retro Game Corps ROCKNIX guide (backup / `flash_abl.sh` / `restore_backup.sh`;
  2025-03-05 note on future OTA issues):
  https://retrogamecorps.com/2025/03/03/linux-on-the-odin-2-rocknix-guide/
* OpenABL (XBL no ABL fallback; Uninstall CFW; EDL flat build):
  https://github.com/OpenHandheldCollective/OpenABL
* r/AynThor `qdl` flat flash (wipes) and `fastboot flash abl abl.elf`:
  https://www.reddit.com/r/AynThor/comments/1r2xwbn/
* r/SBCGaming, stuck on ROCKNIX ABL without a backup:
  https://www.reddit.com/r/SBCGaming/comments/1ukpkj8/stuck_on_rocknix_abl_on_ayn_thor_max/
* AYN U-Boot boot order, capsules, UFS ESP risk: `BOOT.md` (cites
  https://github.com/AYNTechnologies/u-boot/tree/ayn-sm8550)
* This project's SD-only rule: `README.md`, `FLASHING.md`,
  `10-thor-ufs-readonly.rules`

Historical context only (Phase 3 OpenABL / Phase 4 internal install are
**rejected** as work to do now): `RESEARCH.md`.
