# Flashing and booting (macOS + Etcher)

1. Check the image: `shasum -a 256 -c thor-omarchy-YYYYMMDD.img.sha256` must print `OK`.
2. In balenaEtcher (https://etcher.balena.io): **Flash from file**, then the raw `.img`.
   **Select target** is the microSD (16 GB+, 32 GB intended). Check the size and name;
   never pick the Mac disk. Then **Flash!** and leave validation on.
3. If macOS says the disk is not readable, click **Ignore** (the root partition is ext4). Eject the card.
4. On the Thor: power off and insert the card. Hold **Vol −** and press **Power** to
   get the stock fastboot menu. Use Vol −/+ to pick **Switch boot mode**, press **Power**,
   then **Power** again (ROCKNIX wiki: https://rocknix.org/devices/ayn/thor-sm8550/).
5. Back to Android: Switch boot mode again or remove the card. Android and internal storage are untouched.

**Never** flash ABL/OpenABL, never run `fastboot flash`, never write internal storage.

First boot: the root partition grows to fill the card, then you are logged in
automatically as `omarchy` (placeholder password `omarchy`) and a terminal asks you to set a
new password. On image b the on-screen keyboard opens on the bottom screen for that.
Then run `sudo thor-selftest`. Details: `BUILD-NOTES.md` section 3.
