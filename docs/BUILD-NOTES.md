# AYN Thor Max: Omarchy (Arch Linux ARM) microSD image: build notes for images a and b (2026-10-23)

> **Historical (images a and b).** These images used the ROCKNIX-style `/KERNEL` on a FAT
> partition labelled `ROCKNIX`. **The stock AYN ABL does not read `/KERNEL`**: that path only
> exists in ROCKNIX-ABL, a replacement bootloader, so images a/b return to the fastboot menu on
> a stock Thor. From image c the card boots through the stock **UEFI** boot mode (AYN U-Boot ->
> `\EFI\BOOT\BOOTAA64.EFI`, our UKI). Current boot design: `BOOT.md`; flashing: `FLASHING.md`.

> Copied from the build log of the 2026-10-23 images. Script paths: `build/scripts/X` is now `scripts/X`, `build/overlay` is `overlay/`, `build/...` work files are in `$OMATHOR_WORK` (see the top-level README).

**Output:** `thor-omarchy-20261023.img` is 13,953,418,240 bytes and uncompressed. Its SHA-256 is `20e84811b00262f4e12e97c472ac9dfed6faff2c66f44f5167f4564fcf7e448a` (also in `thor-omarchy-20261023.img.sha256`).
**Image b (recommended, adds the on-screen keyboard):** `thor-omarchy-20261023b.img` is 13,954,466,816 bytes and uncompressed. Its SHA-256 is `f74751f09b543b842583b5fd6660a63db7014fcf6902b0a9d09453cf9669b816` (also in `thor-omarchy-20261023b.img.sha256`). It is the same build plus wvkbd (see section 3a); flash and boot it exactly the same way, using the `b` file names.

It boots entirely from microSD through the stock fastboot menu's **Switch boot mode**.
Building and running it never flashes ABL/OpenABL and never writes internal UFS.

## 1. Flash on macOS (balenaEtcher)
1. Copy `thor-omarchy-20261023.img` and `.sha256` to the Mac. Then check the hash in Terminal: `shasum -a 256 -c thor-omarchy-20261023.img.sha256`, which should print `OK`.
2. Install balenaEtcher from https://etcher.balena.io. Etcher takes a raw `.img` directly.
3. Insert the microSD (≥16 GB; 32 GB is intended) in a card reader. In Etcher:
   - **Flash from file** → choose the `.img`.
   - **Select target** → pick the SD card. Check the size and name; never pick the Mac disk.
   - **Flash!** Etcher validates the write by default; leave that on.
4. If macOS says "The disk you inserted was not readable", click **Ignore** (the root partition is ext4). Eject the card.

## 2. Boot on the Thor
1. Power off. Insert the microSD.
2. Hold **Vol −** and press Power to enter the stock fastboot menu.
3. Use Vol −/+ to select **Switch boot mode**, then press Power. Press Power again to boot. These steps are from the ROCKNIX wiki: https://rocknix.org/devices/ayn/thor-sm8550/.
4. ~~The stock ABL Linux mode loads `/KERNEL` from the FAT partition labelled `ROCKNIX` on the SD card.~~ **Wrong**: the stock ABL never reads `/KERNEL` (only ROCKNIX-ABL does). Image c boots via the stock UEFI mode instead, see `BOOT.md`.
5. To go back to Android, use **Switch boot mode** again or remove the card. Android and internal storage are untouched.

## 3. First boot
- **Root partition growth:** `thor-growroot.service` grows p2 to fill the card. It refuses to run unless all of these hold:
  - root's PARTUUID matches `root=PARTUUID=` on the command line;
  - the disk is `mmcblk*` under `*/8804000.mmc/*` (DT `mmc@8804000`) and not under the UFS controller;
  - root is the last partition.
- **Pacman keyring:** created on first boot by Omarchy's image-target request (`/var/lib/omarchy/image/pacman-keyring`). `/etc/machine-id` is left empty, so it is generated on first boot.
- **Login:** user `omarchy`, placeholder password `omarchy`.
  - SDDM autologins and a Ghostty window asks you to change the password.
  - **Image b:** the on-screen keyboard opens automatically on the bottom screen for this prompt, so the change works with touch only (no keyboard needed); it closes when the prompt ends. A USB/Bluetooth keyboard also works.
  - Original image (no `b`): changing it needs a USB or Bluetooth keyboard.
  - After the change, `thor-placeholder-guard` removes autologin on the next boot.
  - `chage -d 0` is **not** used because SDDM cannot handle expired passwords (sddm#472/#716).
- **Firewall:** ufw is enabled on first boot (`thor-firewall-firstboot`). sshd and systemd-networkd are disabled; NetworkManager is enabled.
- **Self-test:** run `sudo thor-selftest`. It checks:
  - Wi-Fi/BT, both DSI connectors and both touch devices;
  - InputPlumber, fan, RGB, backlight, GPcal;
  - `/boot/KERNEL`, pacman sandbox, and the internal-UFS read-only lock.
  - **Audio / UCM:** shipped ROCKNIX #2675 profile (Speaker, Headphones playback-only,
    Mic DMIC3/SWR_MIC7, DisplayPort), firmware presence, `aplay`/`arecord` when a card
    is up. DP audio is skipped until a DP/HDMI connector is connected. Offline:
    `packages/omarchy-thor/tools/test-audio-ucm.sh`.
  - **DP / Type-C:** `thor-dp-diag` (also under Setup > Diagnostics). Read-only DRM
    `DP-*`/`HDMI-*` status+modes, typec partner/alt-mode if sysfs is there, PipeWire
    or ALSA DisplayPort sink names. `[OK]` on shipped files means the stack is
    present. `[SKIP]` with no cable / no modes is the expected idle result, not a
    failure. Connected+modes is still **not** a claim that DP video works. Offline:
    `packages/omarchy-thor/tools/test-dp-diag.sh`.

## 3a. On-screen keyboard (image b)
- **What:** wvkbd 0.20 (`wvkbd-mobintl`, GPL-3.0), built from AUR `wvkbd` 0.20-1 (aur.archlinux.org/wvkbd.git @97e855769a8f) as a non-root build user; makepkg verified the source sha512 (`1c5204dc…5f682371`). Licenses in `/usr/share/licenses/wvkbd/`, source tarball in `/usr/share/doc/thor-omarchy/sources/`.
- **How to open/close it (`thor-osk` toggles it):**
  - tap the keyboard icon (⌨) in the top bar;
  - app launcher entry **On-Screen Keyboard**;
  - `SUPER + SHIFT + K`;
  - terminal: `thor-osk` (toggle), `thor-osk show|hide|status`.
- **Where it appears:** wvkbd has no option to choose an output, so `thor-osk` briefly focuses the bottom screen (`DSI-1`), starts wvkbd there, waits for its layer to map and gives focus back to the window you were typing in (the same focus-then-launch approach Omarchy's screensaver uses). It uses most of the bottom screen (380 of 432 logical px) when the target window is on the top screen, and half of it when the window is on the bottom screen. If `DSI-1` is not present it opens on the focused screen. Override the output with `THOR_OSK_OUTPUT=DSI-2 thor-osk`.
- **First boot:** `thor-firstboot-password` runs `thor-osk show` before `passwd` and hides it on exit (changed, postponed with Ctrl+C, or window closed).
- **Self-test:** `thor-selftest` has an "On-screen keyboard" section (wvkbd installed, thor-osk, launcher entry).
- **Script:** `scripts/finalize-rootfs-4.sh`.

## 4. Image layout
Copied from Thorch `scripts/build-image.sh` @82e7472e, lines 129-135 and 709-771. That layout is ROCKNIX-compatible.

| Part | Start LBA | Size | Type | Name | FS / label | PARTUUID |
|---|---|---|---|---|---|---|
| p1 | 32768 (16 MiB) | 512 MiB | EBD0A0A2-… (MS basic data), LegacyBIOSBootable | system | FAT32 `ROCKNIX`, id 7E0A-2026 | 6a7d6b2e-5f0c-4d8e-9b3a-2c1f0e9d8a71 |
| p2 | 1081344 | 12.5 GiB (grows) | b921b045-… (Linux root ARM64) | storage | ext4 `omarchy-root`, UUID 8e5b1c3a-… | 3f9c2d84-7b1e-4a65-8c0d-5e2f1a7b9c46 |

**p1 holds `/boot`:** `KERNEL`, `Image`, `initramfs-thor.img`, `dtbs/qcom/qcs8550-*.dtb` (14) and `config-7.2.0-thor-omarchy+`.

**`/boot/KERNEL`** is an Android boot image v0 in ROCKNIX's layout (`packages/linux/package.mk` lines 390-406 @8b70f693):
- The kernel field is gzip(Image) followed by all 14 qcs8550 DTBs. They are compiled with `DTC_FLAGS=-@`, as Thorch requires, and exactly one is "AYN Thor".
- Base 0x10000000, page 2048, os_version 12.0.0.
- The ramdisk is the real initramfs.
- These header values match the official ROCKNIX 20261001 `/KERNEL`.

It is built by `/usr/local/lib/thor/mkabl-kernel`. On the same inputs its output is byte-identical to AOSP `mkbootimg`. On the device it is rebuilt automatically by the mkinitcpio post hook `/etc/initcpio/post/thor-abl-kernel` whenever `initramfs-thor.img` is regenerated. The command line comes from `/etc/thor/kernel-cmdline`, which is Thorch's cmdline with `root=PARTUUID=…`.

No EFI/systemd-boot path is shipped. Only the `/KERNEL` path is proven, by ROCKNIX and Thorch, on the stock ABL.

## 5. How it was built (scripts in `scripts/`)
1. **`build-kernel.sh`:**
   - Starts from linux-7.2 (sha256 f9fef3d1…).
   - Applies ROCKNIX tag 20261001 (c445081a59518f37d9776e5412dd7b14910696f7) SM8550 patches 7.2 + mainline + device patches and DTS, plus the ROCKNIX `linux.aarch64.conf`.
   - Config additions: FW_LOADER_COMPRESS_ZSTD/XZ, IKCONFIG, and netfilter for ufw.
   - Release: `7.2.0-thor-omarchy+`. DTBs are built with `-@`.
2. **Rootfs base:** ALARM aarch64 rootfs (signed 2026-08-05, good signature). Then Omarchy 4.5.0rc1 (ARM "quattro") from `pkgs.omarchy.org/edge` plus ALARM repos, under a qemu chroot.
3. **Firmware:**
   - linux-firmware(-qcom) 20260916-1;
   - ROCKNIX extra-firmware @88b363e6 (Thor adsp/cdsp/tplg/aw883xx);
   - license notes in `/usr/share/licenses/thor-extra-firmware/README`.
   - No Omarchy Windows-firmware script; ADSP is not disabled.
4. **`finalize-rootfs.sh` and `finalize-rootfs-2.sh`:** overlay, Thorch ports, services, Hyprland Thor config, bar patch, InputPlumber, UFS lock, initramfs.
5. **`finalize-rootfs-3.sh`:** records the interactive steps:
   - `-Syu`;
   - Ghostty;
   - Brave from AUR;
   - emulators;
   - ALSA UCM;
   - pacman sandbox;
   - DTBs;
   - cleanup.
6. **`finalize-rootfs-4.sh` (image b):** wvkbd from AUR, `thor-osk`, keybind, bar button, launcher entry, first-boot OSK, selftest check, NOTICE; same cleanup as part 3 (temporary keyring, scdoc build-dep, build user and cache removed; machine-id empty).
7. **`assemble-image.sh`:** cmdline/fstab, `/KERNEL`, FAT (mtools), ext4 (`mkfs.ext4 -d`), GPT (sfdisk), fsck.

   - Image b was assembled with `NAME=thor-omarchy-20261023b W=$OMATHOR_WORK/img-work-b`.

## 6. What is in the image
- **Desktop:** Omarchy 4.5.0rc1 / Hyprland 0.56.2. `~/.config/hypr/thor.lua` sets:
  - DSI-2 = top, 1080x1920@120, transform 3, scale 2.5, at 0x0 (primary);
  - DSI-1 = bottom, 1080x1240@60, transform 3, scale 2.5, at 136x432 (below);
  - DP-1 auto-right;
  - `top_touchscreen` → DSI-2 and `bottom_touchscreen` → DSI-1;
  - touch rotation via Thorch's udev `LIBINPUT_CALIBRATION_MATRIX`.
  - The connector and touch mapping follows Thorch (`thorch-kwin-touch-map`: a90000.i2c→DSI-2, 98c000.i2c→DSI-1).
- **Bar:** shown on the top screen only. A patch to Omarchy's Quickshell `Bar.qml` filters out DSI-1, and a pacman hook reapplies it after upgrades.
- **Notifications:** Omarchy 4.5 Overlay decks default to the focused output (`displayMode: active`); critical cards stay until dismissed. `notif-top-only` marks DSI-1 `awayFrom` and drops its Overlay canvas; `omarchy-thor-sync` seeds `notifications.displayMode=specific` / `displayName=DSI-2`.
- **DTB check (fdtget):** dsi@ae94000/phy@ae95000/dsi@ae96000/phy@ae97000 are all `okay`. The panels are ch13726a,thor (dsi0) and chipone,icna3520 (dsi1).
- **Terminal:** Ghostty 1.3.1-3 (omarchy repo), set with `omarchy-install-terminal ghostty`. SUPER+RETURN runs omarchy-launch-terminal → xdg-terminal-exec → Ghostty.
- **Browser:** Brave is the default (AUR brave-bin 1:1.98.60-1 @64e71813, arm64 zip sha256 f93bd351… verified, built as an unprivileged user). It was installed with `omarchy-install-browser brave` (policies, flags) and set with `omarchy-default-browser brave` (mimeapps). Chromium is kept.
- **Emulators** (repo only): retroarch 1.22.2, libretro-core-info, ppsspp 1.20.4, mgba-qt 0.10.5. No Flathub, Steam, FEX or Steam installer.
- **Controls:** RSInput gamepad, gpio-keys volume and AYN key.
  - **InputPlumber 0.83.0 is enabled** with the ROCKNIX profile (`/etc/inputplumber/devices.d/02-ayn-thor-controller.yaml`, `capability_maps.d/ayn_mcu.yaml`). The one change is that gpio-keys-ayn uses phys `gpio-keys/input0`, which is what our kernel's gpio_keys.c sets. It matches DT model "AYN Thor".
  - **Defaults:** every boot loads desktop mode (`thor-pad-mode desktop`: right stick = pointer). Gamepad mode is that same InputPlumber stack with an empty profile (pass-through DualSense-style pad) — not Steam Deck game mode and not EmulationStation. AYN key (KEY_F24) toggles. Help: Setup > AYN Thor > Controller > How desktop vs gamepad works.
  - **Fallback:** `thor-inputplumber-guard` stops InputPlumber and unhides the raw devices if no virtual gamepad appears within 15 s or the service fails. It logs to the journal and `/run/thor/inputplumber-guard`.
  - **CLI:** `thor-remap status|on|off|profile rocknix|upstream`.
- **Fan:**
  - `kernel/patches/0008` restores pwm-fan cooling-maps on `qcs8550-ayn-common.dtsi` (mainline `qcs8550-ayntec-common.dtsi` pairing; this tree's trips and 8 cooling-levels). The kernel thermal governor then drives the fan.
  - `thor-fancontrol` detects a zone `cdev*` typed `pwm-fan` and exits 0 without writing `pwm1_enable=1`, so userspace does not fight kernel thermal. Without maps the userspace curve still runs.
  - `thor-fan status|profile|set N|auto|bar` (group `thor`). Manual PWM apply is skipped when kernel thermal owns the fan.
- **Other Thorch ports:** thor-hw-defaults, thor-rgb (battery mode), thor-backlight, thor-debug-report, GPcal (gamepad calibration, saved to `/etc/thor/gpcal.sh`). Notices are in `/usr/share/doc/thor-omarchy/NOTICE`.
- **Audio:** ROCKNIX `0005_Add-AYN-Thor.patch` / [#2675](https://github.com/ROCKNIX/distribution/issues/2675)
  UCM (`/usr/share/alsa/ucm2/AYN/Thor`). Already in-tree (overlay + `omarchy-thor`); **do not re-port.**
  HiFi devices: Speaker, Headphones (playback only — not a 3.5 mm headset mic), Mic
  (WCD938x DMIC3 / SWR_MIC7), DisplayPort (`DP0 Jack`). DP audio waits on DP video.
  Firmware: `thor-extra-firmware` ADSP/CDSP + `aw883xx_acf.bin`. BSD-3-Clause
  (`NOTICE`, `/usr/share/licenses/alsa-ucm-conf/`).
  - A future alsa-ucm-conf that ships the same files would make pacman report a file conflict. If that happens, delete those files.
- **pacman:** `DisableSandboxFilesystem`, because the kernel has no Landlock; this follows Thorch. `thor-pacman-sandbox.service` re-adds it at boot if an Omarchy channel refresh overwrites pacman.conf.
- **Internal UFS lock:** `/usr/lib/udev/rules.d/10-thor-ufs-readonly.rules`, also included in the initramfs.
  - It matches block devices whose DEVPATH contains `/1d84000.ufshc/` or whose driver is `ufshcd-qcom` (name verified in ufs-qcom.c).
  - For those it runs `blockdev --setro` and sets `UDISKS_IGNORE=1`, `UDISKS_AUTO=0` and `SYSTEMD_READY=0`.

## 7. Deliberately excluded
- USB gadget/networking (user decision).
- Thorch powerkeyd. Power keeps Omarchy's default: XF86PowerOff opens the system menu.
- Steam, FEX and Flathub.
- OpenABL/ABL flashing, and any writes to internal storage.
- Limine/snapper, which needs UEFI.

### Omarchy installer steps skipped in image-build mode
- **Done by hand:** terminal (Ghostty), default browser (Brave).
- **Skipped:**
  - Qualcomm/x86 hardware deferred steps (replaced by Thor equivalents);
  - Limine/snapper bootloader;
  - Windows firmware.
- **Not fully scanned:** fonts, theme, dotfiles and owner provisioning were not audited one step at a time. They come from Omarchy's normal image-target install, but this is unverified.

## 8. Verified at build time vs needs hardware
**Verified from source or by tests:**
- GPT (sfdisk --verify), fsck.fat and e2fsck are clean.
- `/KERNEL` header, Image, initramfs and DTB set match ROCKNIX.
- `mkabl-kernel` output is byte-identical to `mkbootimg`.
- DT nodes (DSI, panels, touch, ufshc@1d84000, mmc@8804000, rsinput) are as described.
- Kernel modules (ath12k, btqca, hci_uart, pwm-fan) are present.
- The `udevadm verify` rules pass.
- The fan controller passed a fake-sysfs test.
- growroot: the sfdisk/resize2fs steps were tested on a scratch image, and it refuses on a non-SD root.

**Hardware-only (not yet tested on a device):**
- the boot itself through the stock ABL;
- the DSI-1/DSI-2 connector order and touch orientation;
- the InputPlumber virtual gamepad;
- the UFS sysfs path name;
- fan rpm;
- RGB and backlight;
- Wi-Fi (ath12k) and BT;
- audio listen/record (UCM files are shipped; speakers, jack playback, internal mic, DP audio);
- DP alt mode (diagnostics only: `thor-dp-diag`; video/audio still unproven);
- suspend: research only; s2idle is on the cmdline.
- image b: wvkbd on Hyprland 0.56 (virtual-keyboard protocol), landing on the bottom screen, focus returning to the password prompt, the top-bar button and touch typing into Ghostty.

## 9. Sources
- Thorch: https://github.com/thorch-os/thorch @82e7472e6cad5c08a55c3aef92ef5be218621b2c
- ROCKNIX: https://github.com/ROCKNIX/distribution, tag 20261001 (c445081a…) for the kernel; @8b70f693 for the InputPlumber profile, UCM and KERNEL layout
- ROCKNIX extra-firmware @88b363e6
- GPcal: https://github.com/cdeletre/GPcal @2077e7af
- AUR brave-bin @64e71813
- Omarchy 4.5.0rc1-1
- ROCKNIX wiki (boot mode): https://rocknix.org/devices/ayn/thor-sm8550/
- Timestamped milestones: `PROGRESS.log`. Research: `RESEARCH.md`.
