# Flashing and booting (macOS + Etcher)

1. Check the image: `shasum -a 256 -c thor-omarchy-c.img.sha256` (or your build's name) must print `OK`.
2. In balenaEtcher (https://etcher.balena.io): **Flash from file**, then the raw `.img`.
   **Select target** is the microSD (32 GB intended; 16 GB+ fits). Check the size and name;
   never pick the Mac disk. Then **Flash!** and leave validation on.
3. If macOS says the disk is not readable, click **Ignore** (the root partition is ext4;
   the small `OMARCHYBOOT` FAT partition does mount). Eject the card.
4. On the Thor: power off and insert the card. Hold **Vol −** and press **Power** to get the
   stock fastboot menu. Use Vol −/+ to pick **Switch boot mode** and press **Power**. The
   menu's boot-mode line should now read **UEFI** (older firmware: **Loader**); if it reads
   Android, switch again. Then press **Power** again to boot (the ROCKNIX wiki's sequence,
   https://rocknix.org/devices/ayn/thor-sm8550/; if the highlighted item is not the start
   entry, pick it with Vol −/+ first).
5. Expected: AYN's U-Boot finds `EFI/BOOT/BOOTAA64.EFI` on the card (its text may be small
   or sideways), then Linux boot messages, then Omarchy. First boot takes longer (the card
   is grown to full size).
6. Back to Android: **Switch boot mode** until it reads **Android**, or remove the card.
   Android and internal storage are untouched.

**Never** flash ABL/OpenABL, never run `fastboot flash`, never write internal storage.
This image needs none of that: it uses the boot mode the stock firmware already has.
How it works and what is unverified: `BOOT.md`.
Internal UFS install is **not offered**. SD remains the default. Prepared notes
(undo, Android OTA, print-only dry-run): `INTERNAL-INSTALL.md`. Do not run
ROCKNIX `installtointernal` or Thorch `thorch-install-internal` on this image.

Images a and b (`/KERNEL` on a FAT partition `ROCKNIX`) **do not boot on a stock Thor**.
That path only exists with the replacement ROCKNIX-ABL, which we don't flash.

First boot: you are logged in automatically as `omarchy` (placeholder password `omarchy`),
and a terminal asks you to set a new password (the on-screen keyboard opens on the bottom
screen). Then run `sudo thor-selftest`. The Audio section covers shipped UCM
(Speaker / Headphones playback-only / internal Mic / DisplayPort); DP audio is
skipped until DP video works. `thor-dp-diag` (Setup > Diagnostics) reports USB-C /
DRM link state only — DP video/audio are unproven; no cable / no modes is a skip,
not a failure. The 3.5 mm jack has no headset mic.
