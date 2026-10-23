# omathor: Omarchy on the AYN Thor (microSD, stock bootloader)

omathor builds a raw microSD image that runs **Omarchy 4.5 (Arch Linux ARM, Hyprland)**
on the **AYN Thor** (Snapdragon 8 Gen 2 / SM8550, dual screen). It boots through the
Thor's **stock** fastboot menu ("Switch boot mode"). Nothing on the device is unlocked
or reflashed.

This repository holds **source only**: build scripts, the Thor overlay (tools, services,
udev rules, configs), the kernel config, docs and a manifest of pinned upstream inputs.
Images, kernel trees, rootfs, firmware blobs and downloads are **not** in git. The
scripts fetch them and check their hashes.

> Unofficial and experimental. Not affiliated with AYN, ROCKNIX, Thorch or Omarchy.

## Safety rules (non-negotiable)

1. **SD card only.** Boot is the stock ABL's Linux mode: hold **Vol −** + Power, pick
   **Switch boot mode**, press Power, then Power again. The ABL loads `/KERNEL` (an Android
   boot image) from the FAT partition labelled `ROCKNIX` on the card.
2. **Never flash ABL / OpenABL** or any other bootloader, and never use fastboot `flash`.
3. **Never write internal storage.** The image marks the internal UFS read-only and
   hidden (`overlay/usr/lib/udev/rules.d/10-thor-ufs-readonly.rules`, also in the
   initramfs). `growroot` refuses to run unless root is on the microSD (`mmc@8804000`).
4. To get stock Android back, pull the card or use Switch boot mode again.

## Status

**Verified at build time:** GPT and filesystems are clean. The `/KERNEL` header, Image,
initramfs and DTB set match the official ROCKNIX 20261001 `/KERNEL`. `mkabl-kernel`
output is byte-identical to AOSP `mkbootimg`. Device-tree nodes, kernel modules and
`udevadm verify` were checked. The fan controller passed a fake-sysfs test. growroot was
tested on a scratch image.

**Not yet tested on hardware:**
* boot through the stock ABL
* DSI-1/DSI-2 connector order and touch orientation
* InputPlumber virtual gamepad
* the UFS sysfs path
* fan rpm, RGB, backlight
* Wi-Fi (ath12k), Bluetooth
* audio (UCM)
* DP alt mode
* suspend (research only; `s2idle` is on the cmdline)
* the on-screen keyboard (wvkbd) on the bottom screen

See `docs/BUILD-NOTES.md` sections 8 and 9.

**Pending (not in this snapshot):** the **Thor menu** in Omarchy's own menu (fan, LEDs
and other Thor settings), `thor-ctl`, the `omarchy-thor` package and the three related
fixes ("image c"). They were still being built when this snapshot was taken
(2026-10-23, ~05:20 CDT) and will be added under `packages/omarchy-thor/`, `overlay/`
and `scripts/`. The snapshot matches **image b**: image a plus the wvkbd on-screen
keyboard.

## Layout

```
README.md            this file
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
  finalize-rootfs.sh, -2, -3, -4   Thor setup in a qemu chroot (root); -4 = on-screen keyboard
  assemble-image.sh  /KERNEL, FAT "ROCKNIX" + ext4, GPT image (root)
  build-all.sh       runs everything in order
  patch-gpcal-savepath.py
overlay/             files copied into the rootfs (thor-fan, thor-rgb, thor-osk, thor-remap,
                     InputPlumber profile, systemd units, udev rules, hooks, Hyprland thor.lua ...)
kernel/              README (config changes; no own patches) + full resolved .config
packages/            README (AUR pins; omarchy-thor coming)
docs/
  BUILD-NOTES.md     detailed notes for images a/b (layout, first boot, what is in it)
  FLASHING.md        flash with Etcher on macOS + boot steps
  PROGRESS.log       timestamped build history
  RESEARCH.md        hardware/boot research (historical)
```

## Building

**Host:** an x86_64 Linux machine (built on Debian 13) with about 25 GB free. It needs:
`gcc-aarch64-linux-gnu`, `make`, `bc`, `flex`, `bison`, `libssl-dev`, `libelf-dev`,
`device-tree-compiler`, `qemu-user-static` with binfmt, `arch-install-scripts`
(`arch-chroot`), `libarchive-tools` (`bsdtar`), `mtools`, `dosfstools`, `e2fsprogs`,
`fdisk` (`sfdisk`), `rsync`, `git`, `curl`, `gpg` and `python3`. The build cannot run
on macOS; use a Linux VM or a Linux machine.

```sh
export OMATHOR_WORK=$PWD/work      # default; ~20 GB of downloads/trees/rootfs
export OMATHOR_OUT=$PWD/out        # default; finished image goes here
bash scripts/fetch-inputs.sh       # as your user
bash scripts/build-kernel.sh       # as your user
sudo -E OMATHOR_ACCEPT_UNVERIFIED_BOOTSTRAP=1 bash scripts/bootstrap-rootfs.sh
sudo -E bash scripts/finalize-rootfs.sh
sudo -E bash scripts/finalize-rootfs-2.sh
sudo -E bash scripts/finalize-rootfs-3.sh
sudo -E bash scripts/finalize-rootfs-4.sh     # on-screen keyboard (image b)
sudo -E NAME=thor-omarchy-$(date +%Y%m%d) bash scripts/assemble-image.sh
# or all of it:  sudo -E OMATHOR_ACCEPT_UNVERIFIED_BOOTSTRAP=1 bash scripts/build-all.sh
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

The image is raw and uncompressed (about 13 GB, fits a 16 GB+ card; 32 GB intended). On
first boot it grows to fill the card. First login: user `omarchy` with the **placeholder**
password `omarchy`. You are asked to change it right away, and autologin is removed
after the change.

## Reproducibility: what is and isn't pinned

* **Pinned and hash-checked:** Linux 7.2, ROCKNIX tag 20261001, Thorch 82e7472e,
  ROCKNIX extra-firmware 88b363e6, GPcal 2077e7af, the ALARM keyring, and the AUR recipe
  commits (makepkg checks the upstream source hashes). These hashes were re-downloaded
  and matched on 2026-10-23.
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
