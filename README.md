# omathor: Omarchy on the AYN Thor (microSD, stock bootloader)

omathor builds a raw microSD image that runs **Omarchy 4.5.0-3** (Arch Linux ARM,
Hyprland 0.56, **stable** aarch64 channel) on the **AYN Thor** (Snapdragon 8 Gen 2 /
SM8550, dual screen). It boots through the Thor's **stock** fastboot menu
("Switch boot mode" -> **UEFI**), which starts AYN's own U-Boot, which loads
`\EFI\BOOT\BOOTAA64.EFI` from the card (our unified kernel image). Nothing on the
device is unlocked or reflashed. **Not yet booted on a Thor**, see Status.

Do not use Omarchy's **Update > Kernel** on this image (`linux-omarchy` has no
SM8550 device tree). The SD card `.img` is the rollback. See
`docs/BOOT.md` ("Updating Omarchy on Thor").

This repository holds **source only**: build scripts, the Thor overlay (tools, services,
udev rules, configs), the kernel config, docs and a manifest of pinned upstream inputs.
Images, kernel trees, rootfs, firmware blobs and downloads are **not** in git. The
scripts fetch them and check their hashes.

> Unofficial and experimental. Not affiliated with AYN, ROCKNIX, Thorch or Omarchy.

## Safety rules (non-negotiable)

1. **SD card only.** Boot is the stock firmware's **UEFI** boot mode (older firmware:
   "Loader"): hold **Vol −** + Power, pick **Switch boot mode**, press Power, then Power
   again. AYN's U-Boot then runs `EFI/BOOT/BOOTAA64.EFI` from the card's FAT partition.
   (Images a/b relied on a `/KERNEL` file that the stock ABL never reads. That path needs
   the replacement ROCKNIX-ABL, so they don't boot on a stock Thor. Details: `docs/BOOT.md`.)
2. **Never flash ABL / OpenABL** or any other bootloader, and never use fastboot `flash`.
3. **Never write internal storage.** The image marks the internal UFS read-only and
   hidden (`overlay/usr/lib/udev/rules.d/10-thor-ufs-readonly.rules`, also in the
   initramfs). `growroot` refuses to run unless root is on the microSD (`mmc@8804000`).
4. **No EFI capsules, no EFI variable writes.** AYN's U-Boot flashes capsules from
   `\EFI\UpdateCapsule\` to internal UFS, so the image never has that directory. The kernel
   is built without `EFI_CAPSULE_LOADER`/`QCOM_QSEECOM_UEFISECAPP`, boots with
   `efi=noruntime`, and has no fwupd. There is no systemd-boot either.
5. To get stock Android back, pull the card or switch the boot mode back to Android.
   A future internal-UFS install is **docs only** (`docs/INTERNAL-INSTALL.md`):
   do not run one. SD remains the default. Undo is conditional; Android OTAs
   stay on the SD + stock ABL path.

## Status

**Image c (current design): built and checked offline only.** Never booted on a Thor.
* Checked at build time: GPT, ESP type, fixed PARTUUIDs, filesystems (fsck), UKI sections
  (`.linux .initrd .dtb .cmdline .osrel .uname`, no `.dtbauto`), embedded DTB model
  "AYN Thor" and byte-equal to the built DTB, `root=PARTUUID` of p2, no `EFI/UpdateCapsule`,
  no fwupd. Optional: `scripts/qemu-uki-test.sh` boots the unmodified UKI under QEMU + edk2:
  removable-media path, then systemd-stub -> Linux EFI stub (Thor DT installed, initrd) ->
  ExitBootServices, with `efi=debug` passed from the UEFI Shell because the EFI stub is silent
  by default (not a Thor test; the real firmware is U-Boot).
* **Unverified:** that the Thor's internal `loader` partition really holds AYN's U-Boot and
  that it behaves like the public `ayn-sm8550` source; the display after U-Boot hands over
  (`docs/BOOT.md`, "open risks"); boot-text rotation.
* Images a/b also had the Thor tools tested offline (DT nodes, modules, `udevadm verify`,
  fan controller on fake sysfs, growroot on a scratch image).

**Not yet tested on hardware:** everything, including the DSI-1/DSI-2 order and touch
orientation, InputPlumber virtual gamepad, the UFS sysfs path, fan rpm/RGB/backlight,
Wi-Fi (ath12k), Bluetooth, audio (UCM already shipped from ROCKNIX #2675; hardware
unverified), DP alt mode (`thor-dp-diag` reports link state only; video/audio
unproven), suspend (`s2idle`), the on-screen keyboard on the bottom screen, holding
Power ~5 s to shut down at the lock screen, and showing that keyboard with **X** while
locked.

Included: the **omarchy-thor** package (Setup > AYN Thor menu in Omarchy, `thor-ctl`, fan,
RGB, brightness, bottom control panel v1, GPcal, selftest, `mkuki`) and **thor-extra-firmware**,
both built from `packages/omarchy-thor/`. Controller default is **desktop mode**
(right stick = mouse); the AYN key toggles **gamepad mode**, which is an
InputPlumber remap only (not Steam Deck game mode, not EmulationStation).

### Controls / lock screen (experimental, untested on Thor)

The lock is Omarchy's Quickshell session lock (no OSK of its own). Two SD-image
userspace knobs, both **untested on hardware**:

* **Hold Power ~5 s** = clean `poweroff` via logind (`HandlePowerKeyLongPress=poweroff`
  in `/etc/systemd/logind.conf.d/31-thor-power.conf`). Short press still opens Omarchy's
  system menu (`HandlePowerKey=ignore`). Lid-close still locks; idle lock, autologin,
  and the placeholder-password guard are unchanged.
* **Y** (left face button, printed Y, InputPlumber West, `XF86Launch9`) toggles
  `thor-osk` **locked and unlocked** (one bindl). Face-button letters are
  Nintendo-style (A right, B bottom, X top, Y left). wvkbd is told to draw above
  the lock (`above_lock = 2`); some Hyprland reports still have it under the lock.
  **Home** toggles the controller guide (full page on the 6" top screen, L1 tiles
  on the 3.92" bottom screen). Sizes, tap targets, and which screen each UI uses:
  `docs/CONTROLS.md`. Details: `docs/BOOT.md`.

Wi-Fi uses NetworkManager (`autoconnect-retries-default=0` so a late ath12k
`wlp1s0` still reconnects; leftover `iwd` is masked). Untested on Thor.

## Layout

```
README.md            this file
build-mac.sh         one-command build on a Mac (Multipass Ubuntu VM)
LICENSE              GPL-2.0 text (see "License")
NOTICE.md            provenance + licenses of ported files and fetched inputs
manifest/
  upstream.env       pinned versions/commits/URLs/sha256 of every external input
  omarchy-packages.txt          package set installed into the rootfs
  rootfs-packages-image-b.txt   exact package versions in image b (pacman -Q)
scripts/
  lib/env.sh         paths (OMATHOR_WORK, OMATHOR_OUT, ...), sources the manifest
  fetch-inputs.sh    download + verify all inputs (non-root)
  build-kernel.sh    Linux 7.2 + ROCKNIX SM8550 patches, cross-compiled (non-root)
  bootstrap-rootfs.sh  ALARM rootfs + Omarchy packages (root; RECONSTRUCTED, see below)
  finalize-rootfs.sh, -2, -3, -4   Thor setup in the arm64 chroot (root); -4 = on-screen keyboard
  finalize-rootfs-5.sh  builds + installs the omarchy-thor / thor-extra-firmware packages
  assemble-image.sh  cmdline, UKI (BOOTAA64.EFI), ESP FAT + ext4, GPT image, checks (root)
  build-all.sh       runs everything in order
  install-host-deps.sh  apt packages for a Debian/Ubuntu build host (x86_64 or arm64)
  qemu-uki-test.sh   optional QEMU/edk2 smoke test of the UKI
  ufs-internal-dry-run.sh  print-only UFS plan; refuses unless THOR_UFS_DRY_RUN=1 and --print-plan
  fix-mtree-meta.py  helper used by finalize-rootfs-5.sh
  patch-gpcal-savepath.py
overlay/             files copied into the rootfs (thor-fan, thor-rgb, thor-osk, thor-remap,
                     InputPlumber profile, systemd units, udev rules, hooks, Hyprland thor.lua ...)
kernel/              README (config changes; no own patches) + full resolved .config
packages/            omarchy-thor/ PKGBUILD + src (our package), thor-hypr56/ (pinned
                     Hyprland 0.56 libs), and README (AUR pins)
docs/
  CONTROLS.md        per-screen UI sizes, tap targets, where each overlay opens
  BOOT.md            how image c boots (stock UEFI mode, U-Boot, UKI), safety, open risks
  BUILD-NOTES.md     detailed notes for images a/b (layout, first boot, what is in it)
  FLASHING.md        flash with Etcher on macOS + boot steps
  INTERNAL-INSTALL.md  optional future UFS install (docs only; do not run)
  PROGRESS.log       timestamped build history
  RESEARCH.md        hardware/boot research (historical)
```

## Building

### On a Mac (primary path): `./build-mac.sh` with Multipass

**UNTESTED on a real Mac.** It was written and syntax-checked on Linux; the Linux build
it drives was developed on x86_64 Debian 13.

```sh
brew install --cask multipass      # Canonical's Ubuntu VM manager
./build-mac.sh                     # ~1.5-2.5 h on Apple Silicon (estimate), image -> ./out/
```

What it does: launches an **arm64 Ubuntu 24.04** VM
(`multipass launch 24.04 --name omathor-build --cpus <cores-2> --memory 8G --disk 64G`),
copies the repo onto the VM's own disk, and installs the build dependencies
(`scripts/install-host-deps.sh`). It then runs `scripts/build-all.sh` **natively** (arm64
kernel compile and arm64 chroot, no cross compiler and no qemu-user) as a background systemd
unit, prints progress every minute (`caffeinate` keeps the Mac awake), and finally copies
the `.img` + `.sha256` back to `./out/` with `multipass transfer` and verifies the sum.

* Needs ~70 GB free on the Mac: the VM disk grows to ~55-60 GB, plus the 13 GB image copy.
  Override with `CPUS=`, `MEM=`, `DISK=`, `NAME=`, `VM=`.
* Disconnected or closed the terminal? Run `./build-mac.sh` again: it re-attaches to a
  running build. `./build-mac.sh --fetch` only copies a finished image back.
  `./build-mac.sh --delete` removes the VM.
* Retry after a failure: `multipass exec omathor-build -- sudo rm -rf /home/ubuntu/work/rootfs`,
  then `./build-mac.sh` (downloads and the kernel are reused).
* Time estimate (not measured on a Mac): downloads ~5-10 min, kernel ~15-30 min, rootfs +
  Omarchy packages + AUR builds ~45-90 min (network-bound), image ~10 min, copy-back ~5 min.
* Loop devices are not needed: filesystems are built from directories (`mkfs.ext4 -d`,
  mtools) and the GPT is written into a file (`sfdisk`).

### On Linux

**Host:** Debian 13 / Ubuntu 24.04, x86_64 (cross-compile + qemu-user chroot) or arm64
(native), with ~60 GB free. `sudo bash scripts/install-host-deps.sh` installs everything.
On x86_64 that includes `gcc-aarch64-linux-gnu` and `qemu-user-static` with binfmt.

```sh
export OMATHOR_WORK=$PWD/work      # default; downloads/trees/rootfs/image scratch
export OMATHOR_OUT=$PWD/out        # default; finished image goes here
bash scripts/fetch-inputs.sh       # as your user
bash scripts/build-kernel.sh       # as your user
sudo -E OMATHOR_ACCEPT_UNVERIFIED_BOOTSTRAP=1 bash scripts/bootstrap-rootfs.sh
sudo -E bash scripts/finalize-rootfs.sh
sudo -E bash scripts/finalize-rootfs-2.sh
sudo -E bash scripts/finalize-rootfs-3.sh
sudo -E bash scripts/finalize-rootfs-4.sh     # on-screen keyboard
sudo -E bash scripts/finalize-rootfs-5.sh     # omarchy-thor + thor-extra-firmware packages
sudo -E NAME=thor-omarchy-$(date +%Y%m%d) bash scripts/assemble-image.sh
# or all of it:  sudo -E OMATHOR_ACCEPT_UNVERIFIED_BOOTSTRAP=1 bash scripts/build-all.sh
bash scripts/qemu-uki-test.sh out/<name>.img   # optional
```

**Environment variables:**

| Variable | Default | Meaning |
|---|---|---|
| `OMATHOR_WORK` | `<repo>/work` | downloads, kernel tree, rootfs, image scratch |
| `OMATHOR_OUT` | `<repo>/out` | finished `.img` (+ `.sha256` with build-all.sh) |
| `ROCKNIX_SM8550_DIR` | `$OMATHOR_WORK/thorch/vendor/rocknix-sm8550` | ROCKNIX SM8550 tree |
| `JOBS` | `nproc` | kernel make -j |
| `NAME` | `thor-omarchy-YYYYMMDD` | image file name |
| `W` | `$OMATHOR_WORK/img-work` | image scratch dir |
| `THOR_TZ` | `America/Chicago` | image time zone |
| `IMAGE_B` | `1` | build-all.sh: include the on-screen keyboard step |
| `ALARM_ALLOW_NEW` | `0` | accept a newer Arch Linux ARM rootfs than the pinned one |
| `OMATHOR_ACCEPT_UNVERIFIED_BOOTSTRAP` | `0` | required to run the reconstructed bootstrap step |

The image is raw and uncompressed (about 13 GB: 1 GiB ESP + ext4 root; fits a 16 GB+ card,
32 GB intended). On
first boot it grows to fill the card. First login: user `omarchy` with the **placeholder**
password `omarchy`. You are asked to change it right away, and autologin is removed
after the change.

Flashing and booting: `docs/FLASHING.md`.

## Reproducibility: what is and isn't pinned

* **Pinned and hash-checked:** Linux 7.2, ROCKNIX tag 20261001, Thorch 82e7472e,
  ROCKNIX extra-firmware 88b363e6, GPcal 2077e7af, hyprgraphics 482d4b7e + hyprtoolkit
  f8cbaf42 (rebuilt for the Hyprland 0.56 sonames, `packages/thor-hypr56/`), the ALARM
  keyring, and the AUR recipe commits (makepkg checks the upstream source hashes). These
  hashes were re-downloaded and matched on 2026-10-23.
* **Arch Linux ARM rootfs:** pinned by sha256 and signature, but the upstream URL is
  "latest" and will change. `fetch-inputs.sh` then stops unless `ALARM_ALLOW_NEW=1`.
* **Packages (ALARM + Omarchy repos) are rolling.** A rebuild gets newer versions. The
  exact versions in image b are recorded in `manifest/rootfs-packages-image-b.txt`.
  Bit-for-bit rebuilds would need a dated package mirror, which this repo does not set up.
* **`scripts/bootstrap-rootfs.sh` is reconstructed.** That step was done by hand on
  2026-10-23 and never scripted. The file is rebuilt from the logs and has not been re-run
  end to end. `finalize-rootfs-3.sh` likewise records steps that were first done by hand.
* `assemble-image.sh` uses fixed partition and filesystem UUIDs, but `mkfs` timestamps
  and file mtimes make each image's bytes differ.

## License

The project's own code is GPL-2.0-or-later (`LICENSE` has the GPL-2.0 text). Ported
Thorch/ROCKNIX files keep their licenses, and one of them is GPL-2.0-only
(`thor-fancontrol`), so the repository as a whole is distributable under GPL-2.0. See
`NOTICE.md`. If you want a different license for **your own** files, change it before
the first push. Ported files must stay GPL.
