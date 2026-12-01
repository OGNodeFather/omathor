# How the card boots (image c onwards): stock "UEFI" boot mode -> AYN U-Boot -> UKI

**Status: designed from source and public reports, NOT yet booted on a Thor.**
Nobody has publicly shown a generic distro booting on a *stock* Thor this way
(see "Evidence" below). Images a and b used a ROCKNIX-style `/KERNEL`. The stock ABL
never reads that file; only the replacement ROCKNIX-ABL does. That is why those images
returned to the fastboot menu.

## Chain

```
stock AYN ABL, boot mode "UEFI" (older firmware: "Loader")
  -> AYN U-Boot 2025.01 from the internal `loader` partition (read only, never written by us)
     env: bootcmd=run do_boot; do_boot=bootefi bootmgr
  -> auto-generated boot option for the removable SD card (tried before UFS)
  -> \EFI\BOOT\BOOTAA64.EFI on the card = our UKI (systemd-stub, aarch64)
       .linux   Image (arm64 kernel, EFI stub)     .initrd  initramfs-thor.img
       .dtb     qcs8550-ayn-thor.dtb (fixed)       .cmdline /etc/thor/kernel-cmdline
       .osrel / .uname
  -> Linux 7.2.0-thor-omarchy+, root=PARTUUID=3f9c2d84-7b1e-4a65-8c0d-5e2f1a7b9c46 (card p2)
```

Source: AYNTechnologies/u-boot branch `ayn-sm8550` @5698f9a3
(https://github.com/AYNTechnologies/u-boot/tree/ayn-sm8550):

* `board/qualcomm/ayn.env`: `preboot=scsi scan; usb start;`, `do_boot=bootefi bootmgr`.
  Pure EFI boot manager; no extlinux, no Android boot image.
* `lib/efi_loader/efi_bootmgr.c` (`efi_bootmgr_update_media_device_boot_option`,
  ~l.1108-1190): one `Boot####` per disk, removable media first. `try_load_from_media` /
  `fill_default_file_path` (~l.310-335, 575-600) look for `/EFI/BOOT/BOOTAA64.EFI` on the
  whole disk and every partition.
* Auto-generated options carry only the `efi_guid_bootmenu_auto_generated` marker as optional
  data, and that is not passed on as LoadOptions (~l.680). So the stub uses the UKI's
  `.cmdline`, and there is no initrd path, so `efi_initrd_register` installs no LoadFile2
  and the stub serves its own `.initrd`.
* DT: `bootefi bootmgr` would otherwise hand Linux `$fdtfile` (derived from U-Boot's own
  **Odin 2** DT: `qcom/sm8550-ayn-odin2.dtb`) or U-Boot's Odin 2 DT itself
  (`lib/efi_loader/efi_fdt.c` l.85-125, `efi_helper.c` l.544-566). The UKI's fixed `.dtb`
  replaces it. `.dtbauto` is deliberately **not** used: it matches on the firmware's
  compatible, which says `ayn,odin2`. As a fallback the Thor DTB is also on the ESP as
  `/dtb/qcom/sm8550-ayn-odin2.dtb` and `/dtb/qcom/sm8550-ayn-thor.dtb`.

## Card layout (GPT)

| # | Type | Name / label | Size | Contents |
|---|---|---|---|---|
| 1 | EFI System `C12A7328-…` | `esp` / FAT32 `OMARCHYBOOT` | 1 GiB | mounted at `/boot`: `EFI/BOOT/BOOTAA64.EFI` (UKI), `Image`, `initramfs-thor.img`, `dtbs/`, `dtb/qcom/` fallback copies |
| 2 | Linux root arm64 `B921B045-…` | `storage` / ext4 | rest | Arch Linux ARM + Omarchy; grows to fill the card on first boot |

Fixed IDs: p1 PARTUUID `6a7d6b2e-5f0c-4d8e-9b3a-2c1f0e9d8a71`, p2 PARTUUID
`3f9c2d84-7b1e-4a65-8c0d-5e2f1a7b9c46`, disk GUID `c4e1a7d2-0b3f-4e58-9a6c-7d8e2f1b0a35`.

## Kernel command line

```
audit=0 rw rootwait rootdelay=15 allow_mismatched_32bit_el0 fw_devlink.strict=1
pcie_port_pm=force irqaffinity=0-2 cgroup.memory=nokmem,nosocket nosoftlockup
usbcore.interrupt_interval_override=045e:028e:2 mem_sleep_default=s2idle
ufshcd_core.uic_cmd_timeout=3000 clk_ignore_unused pd_ignore_unused arm64.nopauth
efi=noruntime efi=debug log_buf_len=4M printk.devkmsg=on video=efifb:off
earlycon=efifb keep_bootcon loglevel=5 console=tty0 fbcon=rotate:1 root=PARTUUID=3f9c2d84-7b1e-4a65-8c0d-5e2f1a7b9c46 rootfstype=ext4
```

* Image d: aligned with the known-good ROCKNIX 20261001 Thor KERNEL (boot image header
  cmdline: `quiet rootwait console=tty0 allow_mismatched_32bit_el0 fw_devlink.strict=1 ...`):
  `console=ttyMSM0` and `panic=30` dropped, `log_buf_len=4M printk.devkmsg=on` added so
  the whole boot fits in dmesg/journal.
* Image e: `video=efifb:off`. Under ROCKNIX the ABL boots a raw Image (no EFI), so there is no
  screen_info, no efifb and no fbcon until msm DRM binds. On our path U-Boot exposes a GOP
  over its simple-framebuffer at 0xb8000000 (ayn-uboot `lib/efi_loader/efi_gop.c:468-551`,
  `qcs8550-ayn-odin2-common.dts:36-44`) and efifb (`FB_EFI=y`, `SYSFB=y`) would bind fb0 there
  until msm calls `aperture_remove_all_conflicting_devices()` (`drivers/gpu/drm/msm/msm_kms.c:272`).
  `video=efifb:off` removes that step: `drivers/video/fbdev/efifb.c:377` (`fb_get_options("efifb")`)
  and `drivers/video/fbdev/core/fb_cmdline.c:48-49` (`"off"` -> disabled). Cost: no text until msm binds (same as ROCKNIX).

* First part: Thorch/ROCKNIX's Thor cmdline (as images a/b), minus `quiet` so boot text shows.
* `clk_ignore_unused pd_ignore_unused`: firmware leaves the display clocks/power domains on
  for U-Boot's framebuffer; do not gate them before msm DRM takes over. Same in Armbian's
  EFI/GRUB cmdline for this SoC (`armbian/build config/boards/ayn-odin2.csc`,
  `GRUB_CMDLINE_LINUX_DEFAULT`) and Omarchy's Snapdragon drop-in
  (`install/hardware/qualcomm/kernel-params.sh`).
* `arm64.nopauth`: in both of those as well, and in Armbian's Thor LinuxLoader.cfg.
* `efi=noruntime`: no EFI runtime services, so Linux cannot set EFI variables or stage
  capsules through U-Boot (Armbian uses it on the same U-Boot path).
* `console=tty0` last, so `/dev/console` and the fallback text console are on the screen.
  `fbcon=rotate:1` follows Thorch/ROCKNIX; Armbian's Thor config uses `rotate:3`, so the
  text may be upside down (cosmetic).

## Display handoff (image d)

Image c showed "static, then black" on the Thor. On this path the stock ABL boots AYN's
U-Boot with the Odin 2 DT, which has `/reserved-memory/splash_region@b8000000`, so the ABL
keeps the display running (ABL string "Display keep-alive: splash node present") and U-Boot
only draws into it (simple-framebuffer, U-Boot `dts/upstream/.../qcs8550-ayn-odin2-common.dts`
l.36-44, 135-140). Linux's `dispcc-sm8550.c` probe then reprograms disp_cc_pll0/pll1
(`clk_lucid_ole_pll_configure()`, dispcc-sm8550.c l.1797-1798) under the live MDSS. The
Lucid EVO variant already skips a running PLL ("RCGs that will lock up"), the OLE variant
did not. `kernel/patches/0001-...` backports the upstream fix (lkml 2026-07-13, "graphical
glitches when the mdss driver takes over", Reviewed-by Konrad Dybcio). Renegade/Armbian
LinuxLoader.cfg documents the same class of bug (`DisableDisplayHW = true`, "the dispcc
driver from mainline ... prevents the display hardware from initializing properly if the
display hardware is not disabled before exiting boot services"), which U-Boot cannot do.
`kernel/patches/0002-...` does it from the kernel instead: on `ayn,thor` only, dispcc probe
asserts DISP_CC_MDSS_CORE_BCR (0x8000), DISP_CC_MDSS_CORE_INT2_BCR (0xa000) and
DISP_CC_MDSS_RSCC_BCR (0xc000) for 50 ms before touching the PLLs. It is an SM8550 port of
Armbian's `patch/kernel/archive/sm8750-7.2/0700-armbian-dispcc-sm8750-knockdown-block-resets-on-probe.patch`
(written for the Odin 3 on stock AYN UEFI), with the board gate taken from armadaos-freedom
`0154-clk-qcom-elden-reset-live-display.patch`. dmesg lines: "asserting display block resets
(gdscr=... pll0_mode=...)" before, "display block resets cycled" after. The PLLs are then
either skipped by 0001 (still on) or cold-configured (if the resets cleared them).
`kernel/patches/0003-...` (ROCKNIX next 7.2/0017, PR #3495, tested on the Thor) holds every
DSI panel's reset-gpios asserted from before 0002's BCR reset until dispcc has registered
its clocks (50 ms settle), so neither the BCR reset nor the PLL configure / MDP RCG park
glitches a panel that is still emitting. Order in disp_cc_sm8550_probe(): panels into
reset → 0002 BCR assert/50 ms/deassert → PLL configure (0001 guard) → clock registration →
panel reset GPIOs released (still asserted) for the panel drivers in msm.ko.

`efi=debug` (cmdline) makes the EFI stub print its progress, ending in "Exiting boot
services...", on the top screen through U-Boot's console, and makes the kernel log the EFI
memory map. That separates a hang before ExitBootServices from one after it. It is a separate
argument from `efi=noruntime`; each occurrence is parsed (libstub efi-stub-helper.c:103-104,
efi.c:109-110).

### Boot-path differences still open (image e; source: linux-scout findings-display-handoff.md)
* **F2, splash reg not fixed up.** Under ROCKNIX the Qualcomm ABL rewrites `/reserved-memory/splash_region`
  `reg` from the `DisplaySplashBufferInfo` UEFI variable (`UpdateSplashMemInfo()`, CodeLinaro
  `QcomModulePkg/Library/BootLib/UpdateDeviceTree.c` l.198-288, called at l.1105, tag
  LA.VENDOR.1.0.r2-09400-WAIPIO.QSSI14.0; ROCKNIX-ABL strings "Splash memory region before/after
  updating:", ll.strings:1322/1326). On our path the ABL fixes up U-Boot's appended Odin 2 DT, U-Boot
  uses its built-in FDT (ayn-uboot `arch/arm/mach-snapdragon/board.c:61-95`) and does not touch the
  OS DT's splash node (`of_fixup.c:159-174`, `boot/image-fdt.c`, `lib/efi_loader/efi_dt_fixup.c:89-128`),
  so Linux gets the static 0xb8000000+0x2b00000 from the Thor DT. If the real scanout buffer differs,
  Linux reuses live scanout pages ("static"), then msm takeover leaves black. Unverified; the node is
  kept as is (no invented regions). The boot logs record the live `splash_region*/reg` and `/proc/iomem`.
* **F3, efifb on U-Boot's GOP.** ROCKNIX never has an EFI framebuffer; image e turns it off with
  `video=efifb:off` (see the cmdline section).

## Boot logs on the SD card (no user action)

Every boot writes to the FAT ESP (p1, the card's `OMARCHYBOOT` volume, readable on any PC):
`thor-logs/bootcount` and `thor-logs/boot-N/` (last 10 boots kept):
* `initramfs-info.txt`, `initramfs-dmesg.txt`, `initramfs-state.txt`, `initramfs-display.txt`: from the `thorlog`
  initramfs hook (first hook after `base`). It mounts p1 only if the ESP PARTUUID resolves
  to `/dev/mmcblkNp1` *and* the root PARTUUID resolves to `/dev/mmcblkNp2` on the same
  device, so it can never touch the internal UFS (`/dev/sd*`). It rewrites dmesg every 3 s
  (with `sync`) and stops once the real root is mounted on `/sysroot`. mkinitcpio runs late
  hooks even when the root mount failed; the hook then keeps logging, and its emergency
  hook marks `initramfs-state.txt` before mkinitcpio drops to its interactive shell
  ("Failed to mount the real root device.") instead of panicking.
* `dmesg.txt`, `journal.txt`, `state.txt`, `display.txt`, `wifi.txt`: from `thor-bootlog.service` (every 10 s for
  3 min, then every 60 s for 15 min, and at shutdown). It writes only if `/boot` is
  `/dev/mmcblkNp1` with the ESP PARTUUID and the root is `p2` of the same card.
* `plymouth` was removed from the initramfs HOOKS so the console shows kernel/initramfs
  text (no splash over a possible failure).
`*display.txt` (image e): /proc/cmdline, whether /sys/firmware/efi exists, hexdump of
`/sys/firmware/devicetree/base/reserved-memory/splash_region*/reg`, `ls /dev/fb* /dev/dri`,
/proc/iomem, and dmesg lines matching
`efifb|simpledrm|fb0|dpu|dsi|panel|smmu|splash|dispcc|gdsc|Unhandled context fault|regulator|deferred|msm|mdss|ath12k|board|qca|hci0|bluetooth`,
plus `/sys/kernel/debug/devices_deferred` (debugfs mounted if needed), `ls -l /etc/modprobe.d/qualcomm-adsp-nofw.conf`
and `lsmod | grep q6v5_pas`.
`wifi.txt`: dmesg lines matching `ath12k|pcie|pwrseq|pwrctrl|wcn|mhi|qrtr|firmware|board`,
`devices_deferred`, `lsmod | grep -E 'ath12k|pwrseq|pwrctrl|mhi'`, `lspci -nnk`, `rfkill list`, `nmcli radio`,
`nmcli dev` and the last 50 lines of `journalctl -b -u NetworkManager`. The full dmesg is in `dmesg.txt`.
No EFI variables are written (`efi=noruntime` stays). Not covered: a kernel that dies before
the initramfs starts. pstore/ramoops is not enabled: the Thor DT has no ramoops region and
the Sony SM8550 one (0xffd00000) overlaps the Thor's `llcc_lpi_region@ff800000`; EFI pstore
would write EFI variables (forbidden).

## GPU firmware (Adreno 740)
msm wants `qcom/a740_sqe.fw`, `qcom/gmu_gen70200.bin` (`a6xx_catalog.c`, chip 0x43050a01) and
the zap shader `qcom/sm8550/a740_zap.mbn` (Thor DT `zap-shader { firmware-name }`). All three come
from Arch Linux ARM `linux-firmware-qcom`, the same upstream files ROCKNIX ships for the Thor
(`devices/SM8550/config/kernel-firmware.dat`). msm loads them at the first DRM open
(`msm_drv.c` `load_gpu`). The in-kernel fbdev client opens DRM inside the initramfs, so one
`Direct firmware load for qcom/a740_sqe.fw failed with error -2` / `failed to load a740_sqe.fw`
there is expected and harmless: the display keeps working and the GPU is retried, and loaded, when
Hyprland opens the card from the real root. ROCKNIX and Thorch (966d360d, "fix(thor): align GPU
init and power") keep this firmware out of the initramfs on purpose, and `assemble-image.sh`
enforces the same. `sudo thor-selftest` reports whether the GPU came up.

## Safe mode (console instead of the desktop)

If the screens light up with boot text but go black when the desktop starts, put the card in
a Mac/PC and create an **empty file named `thor-safe-mode`** in the root of its FAT partition
(`OMARCHYBOOT`), e.g. on a Mac: `touch /Volumes/OMARCHYBOOT/thor-safe-mode`. On the next boot
SDDM (`display-manager.service` -> `sddm.service`, the only unit that starts Hyprland here) is
skipped by `ConditionPathExists=!/boot/thor-safe-mode`
(`/usr/lib/systemd/system/sddm.service.d/50-thor-safe-mode.conf`), and the boot ends at the
text login on tty1 (`getty@tty1`), with the boot logs still written to `thor-logs/`. Typing a
login there needs a USB keyboard. Delete the file to get the desktop back.

## Brightness floor

Both panels use DCS brightness, with no PWM. Each driver registers its own backlight:
`ae96000.dsi.0` (top, DSI-2, ICNA3520, max 3413) and `ae94000.dsi.0` (bottom, DSI-1,
CH13726A, max 255). The brightness keys are rebound by `omarchy-thor-sync` to `thor-brightness`,
which drives the backlight of the focused screen. Stock `omarchy-brightness-display` drives only
one device, `omarchy-hw-display`. `systemd-backlight` restores the saved value at boot;
`/usr/lib/udev/rules.d/90-thor-backlight-clamp.rules` sets `ID_BACKLIGHT_CLAMP=10%` on both
devices, so a restored value is at least 10% of max (default 5%, systemd-backlight@.service(8)).
This affects only the value restored at boot; the keys can still go down to 1%.

## ADSP blacklist guard

Omarchy's `install/hardware/qualcomm/firmware.sh` (l.13-27, run from `install/hardware/all.sh:54`)
can write `blacklist qcom_q6v5_pas` to `/etc/modprobe.d/qualcomm-adsp-nofw.conf`, or delete that file.
On the Thor, a blacklisted ADSP means no audio, no battery reporting and no DP alt mode. The file is a
`/dev/null` symlink, created at build time (`scripts/finalize-rootfs.sh`) and re-created on every
boot by `/usr/lib/tmpfiles.d/thor-adsp.conf` (`L+`, owned by omarchy-thor). So any write to it is discarded,
and if it gets deleted or replaced, the next boot restores it.

## Audio (UCM + firmware; no re-port)

omathor already ships the ROCKNIX [#2675](https://github.com/ROCKNIX/distribution/issues/2675)
Thor UCM (`0005_Add-AYN-Thor.patch`) and the SM8550 extra-firmware that card needs.
**Do not re-port UCM.** The in-tree files are identical in the overlay and in
`omarchy-thor`:

* `/usr/share/alsa/ucm2/AYN/Thor/{AYN-Thor,HiFi}.conf` — HiFi verb
* `/usr/share/alsa/ucm2/conf.d/sm8550/{AYN-Thor,ayn-AYNThor-}.conf` — card-name maps
* Patch copy + BSD-3-Clause notice: `/usr/share/doc/thor-omarchy/rocknix-0005_Add-AYN-Thor-ucm.patch`,
  `/usr/share/doc/thor-omarchy/NOTICE`
* Firmware (package `thor-extra-firmware`, never committed): `qcom/sm8550/ayn/thor/{adsp,adsp_dtb}.mbn`,
  `qcom/sm8550/ayn/cdsp.mbn`, `qcom/sm8550/ayn/thor/aw883xx_acf.bin` (Awinic speaker tuning).
  Audio also needs ADSP running (see the blacklist guard above).

HiFi devices, matching the ROCKNIX path:

| Device | Role | Notes |
|---|---|---|
| Speaker | Playback `hw:CARD,0` | Internal AW88166 pair |
| Headphones | Playback `hw:CARD,1` only | **3.5 mm jack is playback only.** No headset mic on the jack. `JackControl "Headphone Jack"` mutes Speaker. |
| Mic | Capture `hw:CARD,2` | Internal mic: WCD938x DMIC3 through SWR_MIC7 (the route #2675 verified) |
| DisplayPort | Playback via `DISPLAY_PORT_RX_0` | `JackControl "DP0 Jack"`. **DP audio waits on DP video.** Skip until a DP sink shows video. |

Bluetooth headset mic is a different path (`BT_RFCOMM` / PipeWire HFP, fixes-19), not the 3.5 mm jack.

`sudo thor-selftest` (Audio section) checks the UCM files and devices, that Headphones
has no `Capture*`, the DMIC3/SWR_MIC7 mic route, ADSP-related firmware when installed,
`aplay`/`arecord` if a card is up, and **skips DP audio** when no DP/HDMI connector is
connected. It prints listen/record steps; it does not play or record by itself.

On the device (after ADSP is running and PipeWire has the AYN-Thor card):

1. **Speakers:** `speaker-test -c 2 -t wav -l 1` (or play any clip).
2. **Jack:** plug 3.5 mm headphones; speakers should mute; play as above. Do not expect a jack mic.
3. **Internal mic:** `arecord -d 3 -f S16_LE -r 48000 /tmp/thor-mic.wav && aplay /tmp/thor-mic.wav`.
4. **DP audio:** only after DP video works. Then `alsaucm -c AYN-Thor set _verb HiFi _enadev DisplayPort` and `speaker-test`. If DP video is still unproven, skip with that reason.

Offline: `packages/omarchy-thor/tools/test-audio-ucm.sh`.

## DisplayPort / USB-C (diagnostics only; video and audio are unproven)

Thor hardware is specified for USB-C DP alt-mode. **This image has never shown DP
video or DP audio on a device.** Do not treat a green selftest line as a working
monitor. The stack that *might* light a sink is already in-tree:

* Kernel: `CONFIG_DRM_MSM_DP`, `CONFIG_TYPEC_DP_ALTMODE`, `CONFIG_UCSI_PMIC_GLINK`
  (`kernel/config-7.2.0-thor-omarchy+`). ADSP must be running (blacklist guard above).
* DRM: msm names the external connector `DP-1` (sometimes `HDMI-A-*` if a bridge
  presents it that way). Sysfs: `/sys/class/drm/card*-DP-*`, `card*-HDMI-*`
  (`status`, `enabled`, `dpms`, `modes`, `edid`).
* Type-C: `/sys/class/typec/port*` from pmic_glink/UCSI. DisplayPort alt-mode is
  SVID `0xff01` on a partner `mode*` node. A port with no partner is the usual
  no-cable case. Charge-only cables never alt-mode.
* Hyprland: `thor.lua` already has `DP-1` at `preferred` / `auto-right`.
* UCM: HiFi `DisplayPort` (`DP0 Jack`, `DISPLAY_PORT_RX_0`). DP audio waits on DP video.

**How to run:** `thor-dp-diag` (Setup > AYN Thor > Diagnostics > DP / Type-C diag)
or `sudo thor-selftest` (it calls the same helper). Offline:
`packages/omarchy-thor/tools/test-dp-diag.sh`.

**How to read it:**

| What you see | Meaning |
|---|---|
| `[OK]` UCM / Hyprland DP-1 / typec port / DRM DP node | The *stack is present*. Not a picture. |
| `[SKIP]` no cable / disconnected / no modes | Expected with nothing plugged. Not a failure. |
| `[SKIP]` no typec / no partner | ADSP/UCSI down, charge-only cable, or empty port. |
| connected + modes, maybe DP SVID active | HPD/EDID *look* ready. Still hardware-unverified. |
| connected but no modes | Cable/HPD without a usable mode list. Not a picture. |

On the device, after a full-featured USB-C-to-DP (or USB-C) cable into a monitor:

1. Re-run `thor-dp-diag`.
2. Look for a typec partner + SVID `0xff01`, and `card*-DP-*` `status=connected` with modes.
3. `hyprctl monitors` should then list `DP-1` (placed to the right of the panels).
4. Only then try DisplayPort UCM playback (see Audio above). If video is still
   unproven, skip audio with that reason.

## Wi-Fi reconnect (late ath12k)

Omarchy 4.5 uses NetworkManager (wpa_supplicant), not iwd. Credentials live in
`/etc/NetworkManager/system-connections/` (fsynced). `wlp1s0` often appears 25–35 s
after kernel start; NM's default `autoconnect-retries-default` is 4, then a 5 min
block — that can look like the network was "forgotten".

* `/etc/NetworkManager/conf.d/30-thor-wifi.conf` sets `autoconnect-retries-default=0`.
  NM source (`nm-manager.c` `_autoconnect_retries_initial`) treats 0 as
  `NM_AUTOCONNECT_RETRIES_FOREVER` after substituting this default for connections
  whose `connection.autoconnect-retries` is `-1` ([NetworkManager.conf](https://www.networkmanager.dev/docs/api/latest/NetworkManager.conf.html)).
* `iwd.service` is disabled and masked (image finalize + package drop-in → `/dev/null`).
* `thor-bootlog` `wifi.txt` lists saved profile names (no PSK), NM/iwd enablement,
  `NetworkManager.state`, and 150 NM journal lines.

Untested on Thor: whether retries were the actual failure mode; rfkill/`WirelessEnabled`
staying off.

## Sleep, lid and sticks (fixes-7)

* **Sleep (main):** off, as on ROCKNIX (`quirks/platforms/SM8550/030-suspend_mode`: "Sleep is currently broken, so
  we'll disable it."). `/etc/systemd/sleep.conf.d/omarchy-sleep-disabled.conf` sets all `Allow*=no`. The file name is the one
  Omarchy tests (`/usr/bin/omarchy-sleep-disabled`), so the menu hides Suspend.
* **Sleep (this EXPERIMENTAL s2idle branch only — do not merge):** Suspend is allowed
  (`omarchy-sleep-s2idle-exp.conf`, `AllowSuspend=yes`) so `systemctl suspend` can
  exercise kernel quilt 0025–0049 (s2idle + SoundWire clock-stop trio + a6xx
  7.4-rc5 GPU fixes + pmic_glink suspend v2). Hibernation stays off. Lid-close
  still does not suspend. Kernel `LOCALVERSION` is `-thor-omarchy-s2idle-test`
  (`pkgrel=46`). Cmdline uses `pcie_port_pm=force` instead of
  `pcie_ports=compat` so pcieport can take the Wi-Fi link down (`CONFIG_HOTPLUG_PCI_PCIE=y`).
  `/usr/lib/systemd/system-sleep/thor-audio-sleep` (ROCKNIX #3636 pre/post 003-audio,
  GPL-2.0) turns PipeWire card profiles off before suspend and back after.
  **Untested on Thor.**
  `kernel/patches/0005` and `0006` backport the mainline a6xx GMU-wrapper resume
  fixes (`8128ae7af6b4`, `e2f57c576f14`): OPP put-after-set, and checked
  `pm_runtime_resume_and_get` with ordered unwind. They do not enable sleep.
* **Lid**: `/etc/systemd/logind.conf.d/30-thor-lid.conf` sets `HandleLidSwitch*=ignore`. The lid input device is
  `gpio-keys-lid`, because gpio_keys.c falls back to `pdev->name` when there is no `label`, so Omarchy's
  `switch:*:Lid Switch` binds never fire. `omarchy-thor-sync` adds `switch:on:gpio-keys-lid` ->
  `omarchy-system-lid-close` and `switch:off:gpio-keys-lid` -> `omarchy-hyprland-monitor-clamshell` to its
  managed block in `~/.config/hypr/bindings.lua`. The boot logs record `hyprctl devices`. Closing the lid
  still locks when no external monitor is connected (unchanged). dts-patches/0003 (ROCKNIX #3636 /
  virtudude) sets `wakeup-event-action = <EV_ACT_DEASSERTED>` so a sleeping Thor wakes on lid
  **open** only; that is not lid-close suspend and does not change the lock bind.
* **Power key (long press, untested on Thor)**: `/etc/systemd/logind.conf.d/31-thor-power.conf` sets
  `HandlePowerKeyLongPress=poweroff` and `PowerKeyIgnoreInhibited=yes`. Holding Power about 5 s
  (logind's long-press duration) should cleanly power off even at the lock screen. Short press is
  unchanged: Omarchy's `HandlePowerKey=ignore` plus Hyprland `XF86PowerOff` -> system menu.
  See [logind.conf(5)](https://www.freedesktop.org/software/systemd/man/latest/logind.conf.html).
  Untested: whether the pm8550 pwrkey reaches logind as `KEY_POWER`, and whether the PMIC's own
  hardware long-press reset fires first.
* **Sticks**: `kernel/dts-patches/0001-...-set-gamepad-axis-range.patch` (Thorch dts-patches/0007) sets
  `&gamepad { axis-range = <1024>; }`, because the rsinput default range of 1408 gives only about 73% deflection.
  `scripts/build-kernel.sh` applies kernel/dts-patches after the ROCKNIX dts rsync.

## GPU clock controls (fixes-15)

* **Lowest OPP**: `kernel/dts-patches/0002-arm64-dts-qcom-sm8550-add-lowest-gpu-opp.patch` (Thorch
  dts-patches/0003, Thorch 966d360d) adds 124.8 MHz at `LOW_SVS_D2` with the same 2136718 kBps DDR vote
  as 220 MHz. It has no `qcom,opp-acd-level`, and `a6xx_gmu_acd_probe()` skips levels without one
  (a6xx_gmu.c, `-EINVAL` -> `continue`). The table grows to 9 levels (the GMU limit is 16 GX votes).
* **Who picks the clock**: msm's devfreq (`simple_ondemand`, 50 ms polling, msm_gpu_devfreq.c) picks
  an OPP, and `a6xx_gmu_set_freq()` sends that level to the GMU. There is no separate
  GMU DCVS loop to fight. The user `min_freq`/`max_freq` are PM QoS limits on that devfreq
  (drivers/devfreq/devfreq.c, `0` = no limit). The GPU stays a devfreq cooling device for the
  sm8550.dtsi thermal zones, so thermal throttling still goes below a user max, even with `performance`.
* **Controls**: `thor-gpu` (status, `list`, `balanced|performance|powersave`, `max|min auto|MHz`,
  `custom MIN MAX`) and Setup > AYN Thor > GPU Clock. Both call `thor-ctl gpu-profile` /
  `thor-ctl gpu-limits` (sudoers `50-thor-ctl`). These write `THORCH_GPU_GOVERNOR`, `THORCH_GPU_MIN_FREQ`
  and `THORCH_GPU_MAX_FREQ` in `/etc/thor/hardware.conf`, then run `thor-hw-defaults apply-gpu`.
  At boot, `thor-hw-defaults apply` applies the same keys. Limits must be exact entries of
  `available_frequencies`. Any other value is ignored, so a stale value can't pin the GPU.
* **Profiles** are the devfreq governors Thorch's `thorch-hardwarectl` offers (and ROCKNIX's
  `gpu_performance_level`): balanced = `simple_ondemand` (default, as on ROCKNIX/Thorch), performance =
  `performance` (always the highest allowed OPP: more heat and battery draw, the fan will ramp),
  powersave = `powersave` (pinned to the lowest OPP, 124.8 MHz; the desktop may stutter). A cap
  or floor shows as `custom`. CPU governors are separate (`THORCH_CPU_GOVERNOR`, untouched).

## Omarchy hardware reinstall guard (fixes-15)

Omarchy's `install/hardware/qualcomm/firmware.sh` runs `qcom-firmware-extract --install`. That tool
mounts NTFS partitions on internal disks to copy Windows firmware when anything the DT names is
missing. On the Thor, a manual `omarchy-apply-hardware` runs this leaf directly once the image manifest
is retired, because `omarchy-hw-platform` reports `aarch64-qualcomm` for `qcom,sm8550`.
* `/usr/share/qcom-firmware-extract/provided.d/ayn,thor.list` lists every DT `firmware-name` of the Thor
  (zap from linux-firmware-qcom, ADSP/CDSP/speaker from thor-extra-firmware). This is the tool's
  documented board interface: listed names are never searched for. "When nothing else is missing, the
  disks are not touched." It also skips the zap-shader mkinitcpio FILES drop-in. Checked offline
  against qcom-firmware-extract 1-5 with a fake DT: `--install` made no mount/lsblk/blkid calls.
* `omarchy-provision-hardware.service.d/10-thor-skip-qualcomm.conf` strips `install/hardware/qualcomm/*`
  from the deferred-steps queue before every run, with the same sed `finalize-rootfs-2.sh` runs at
  build time, in case a reinstall re-queues them while the manifest exists.
* The udev rule `10-thor-ufs-readonly.rules` still keeps the UFS read-only. A read-only mount could
  still read it, which is what the two guards above prevent.
* Not guarded: the other qualcomm leaves of a manual `omarchy-apply-hardware` (`dtb-uki.sh`,
  `kernel-params.sh`, `initramfs.sh`) write Limine/mkinitcpio config on the SD card only. Don't run
  `omarchy-apply-hardware` on the Thor.

## Controller: desktop mode by default (combined-16)

* Every boot loads the InputPlumber profile `thor-desktop.yaml` (`thor-inputplumber-guard` runs
  `thor-pad-mode desktop` once the InputPlumber target is up). IP 0.83 reloads `default.yaml` on every
  start (composite_device/mod.rs:238), so no mode is remembered across boots.
* Desktop mode: right stick = pointer (relative "InputPlumber Mouse", libinput adaptive accel),
  R2/A = left click, L2/B = right click, R1 = middle (hold R1 + right stick = scroll), left stick and
  D-pad = arrow keys, Start = Enter, Select = Super+Space (Omarchy menu), Y = Esc. Hold L1 = shortcut
  layer (fixes-20, below). Gamepad mode: everything to the DS5.
* Toggle: the AYN key, or Setup > AYN Thor > Controller. `ayn_mcu.yaml` maps the AYN key to KeyF24
  (ROCKNIX maps it to KeyHome); unmapped events pass through every profile untranslated
  (composite_device/mod.rs:1498-1499), so the key reaches Hyprland as KEY_F24 even if loading
  `thor-desktop.yaml` failed and IP is on `default.yaml`, and also with InputPlumber off (raw
  gpio-keys-ayn). Hyprland binds the keysym `F24` (xkeyboard-config 2.48
  symbols/inet:113; not KEY_F20, which is XF86AudioMicMute = Omarchy's mic mute). With InputPlumber off, or under the upstream (Xbox Elite) remap, the toggle only shows
  "InputPlumber is not running" / the mode entries are hidden.
* `61-thor-gamepad-joystick.rules` tags the raw "AYN Odin2 Gamepad" as a joystick and sets
  LIBINPUT_IGNORE_DEVICE: its BTN_BACK made udev classify it as an absolute mouse, so libinput moved
  the cursor with the left stick (snapping back to centre) whenever InputPlumber was not grabbing it.
* Check on the device: `thor-pad-mode status`, `inputplumber device 0 profile name`,
  `journalctl -t thor-pad-mode -t thor-inputplumber-guard`.

## Firewall first boot vs NetworkManager (combined-16)

* `thor-firewall-firstboot.service` lacked `DefaultDependencies=no`, so it was implicitly
  `After=basic.target` while being `Before=ufw.service`, and Arch's `ufw.service` is
  `DefaultDependencies=no`, `Before=sysinit.target`, which made an ordering cycle. The cycle exists even when the
  unit is condition-skipped (ordering is resolved before conditions). systemd broke it by deleting
  jobs at random. On both logged boots that included `dbus-broker.service`, and
  NetworkManager (`BindsTo=dbus.service`) was cascade-deleted with it (logged only at debug level). So there was
  no NM, no Wi-Fi and no running ufw, while `systemctl --failed` still showed 0 units.
* Now: `DefaultDependencies=no`, `After=local-fs.target systemd-sysctl.service`,
  `Before=ufw.service sysinit.target network-pre.target shutdown.target`, `Conflicts=shutdown.target`.
  The script only needs /usr, writable /etc and /var/lib, and /tmp, all of which local-fs.target provides.
* ufw also needs the `hl` match (`/etc/ufw/before6.rules`: `-m hl`). Without it, it fails with "Extension hl
  revision 0 not supported". `scripts/build-kernel.sh` now builds `NETFILTER_XT_MATCH_HL` and
  `IP6_NF_MATCH_HL` as modules, which land in /usr/lib/modules on the rootfs and load on demand.
  `kernel/config-7.2.0-thor-omarchy+` records the previous kernel build and still shows them unset until the next build.
* Check on the device: `journalctl -b | grep -i "ordering cycle"` (expect nothing),
  `systemctl is-active NetworkManager ufw`, `ufw status`.

## Pop-out and About stay on one screen (fixes-17)

* Two Omarchy windows resize themselves after the window rules apply, so PR #17's size rules
  could not hold them. SUPER+O (`omarchy-hyprland-window-pop`, lines 6-7 and 29) resizes to an
  exact 1300x900. About (`omarchy-launch-about`) re-adds its remembered size as a numeric rule
  via `hyprctl eval` (lines 90-95) and resizes the window to its measured content (line 186).
  A dispatcher resize ignores window rules in Hyprland 0.56.2 (`Actions::resize` ->
  `CDefaultFloatingAlgorithm::resizeTarget` -> `CWindowTarget::updatePos`).
* `thor.lua` now caps exact resizes of a named floating window at the same 90% x 80% of its
  monitor that the float rules use (691x345 top, 446x345 bottom). It also turns About's numeric
  size rule into that `min()` expression. Relative, mouse and active-window resizes, tiled
  windows, and sizes that already fit are left unchanged. On a large external display, Omarchy's
  sizes still apply.
* About's content is wider than a Thor panel, so on the panels it wraps inside the capped window.
* `omarchy-thor-sync` refreshes an unmodified `~/.config/hypr/thor.lua` from the 470ce8f image.
  Its hashes were added to `thor.lua.legacy-sha256`.
* Check on the device: SUPER+O on a terminal and Menu > About should each stay on one screen.
  `hyprctl clients -j | jq '.[] | select(.floating) | {class, size}'` should show no width over 691.

## Bluetooth, Wi-Fi region, power, battery and fan (fixes-19)

* Bluetooth headset mic, calls and tethering: the kernel now builds `BT_RFCOMM` (with TTY) and
  `BT_BNEP` (with filters) as modules (`scripts/build-kernel.sh`); the build stops if they are not `=m`.
* Wi-Fi region: `regulatory.db` and its signature are in the initramfs (`zz-thor.conf` FILES;
  cfg80211 is built in, so it reads the database before the root filesystem is mounted).
  `85-thor-regdom.rules` runs `set-wireless-regdom` when a Wi-Fi device appears.
  The package depends on `wireless-regdb` and `iw`.
* Brightness floor rule: `10%%` (udev needs `%%` for a literal `%`).
* Logout and shutdown stall: `bt-agent` user service stop timeout 1 s (drop-in), instead of
  Omarchy's 5 s user-manager timeout.
* Power profiles: power-profiles-daemon has no Thor driver, so it only offered power-saver and
  balanced. A drop-in turns on its upstream fake driver (all three profiles; it only prints).
  `thor-power-profile.service` (pulled in by the same drop-in) follows the active profile and runs
  `thor-ctl power-profile`: power-saver = CPU cap 60 %, GPU powersave, quiet fan curve;
  balanced = no cap, GPU balanced, moderate curve; performance = no cap, GPU performance,
  aggressive curve. It only acts on a change from `THOR_POWER_PROFILE`, so Thor-menu choices
  survive reboots. `THOR_POWER_PROFILE_SYNC=0` turns it off. `omarchy-thor-sync` seeds
  `~/.local/state/omarchy/powerprofiles/ac` with `balanced` once (Omarchy otherwise picks
  performance on AC).
* Charge limit: Setup > AYN Thor > Battery > Charge limit (100/90/80/60 %), through
  `thor-ctl charge-limit` -> `charge_control_end_threshold` of qcom_battmgr. The limit is not
  kept by the kernel across boots, so `85-thor-charge-limit.rules` starts
  `thor-charge-limit.service` when the battery appears; it retries for up to 60 s while the
  ADSP battery service starts. 100 is left alone when no limit was ever set.
* Fan: `kernel/patches/0008` puts mainline-style cooling-maps on this tree's Thor DTS, so
  the kernel thermal governor drives `pwm-fan`. `thor-fancontrol` then exits 0 and does not
  write `pwm1`. Without those maps the userspace curve still starts at 55 C (idle 34-46 C,
  0 % at idle by design), follows only CPU and GPU zones, holds 15 s before slowing, and
  kick-starts a stopped fan. Fan > Fixed 25/50/75/100 % is userspace-only and is skipped
  when kernel thermal owns the fan.
* Check on the device: `sudo thor-selftest` has a fixes-19 section; `powerprofilesctl list` should
  show performance; `thor-ctl status` shows the power profile and charge limit.

## Controller: L1 shortcut layer and button guide (fixes-20)

Desktop mode only (gamepad mode unchanged; the AYN key still toggles the mode). Hold L1, press a
button, let go of L1; without L1 every button does what the table above says.

| Desktop mode      | Action                         | Hold L1 +    | Action                                  |
|-------------------|--------------------------------|--------------|-----------------------------------------|
| Right stick       | pointer                        | D-pad up     | send window to the top screen (DSI-2)   |
| B / R2            | left click                     | D-pad down   | send window to the bottom screen (DSI-1)|
| A / L2            | right click                    | D-pad left   | previous window on this screen          |
| R1                | middle click (+ R.stick scroll)| D-pad right  | next window on this screen              |
| D-pad / L.stick   | arrow keys                     | B / R2       | app launcher (Omarchy Apps)             |
| Start (play icon) | Enter                          | A / L2       | toggle floating (was close)             |
| X (top)           | Esc                            | Y (left)     | on-screen keyboard (thor-osk toggle)    |
| Select            | Omarchy menu (Super+Space)     | X (top)      | bottom control panel (thor-panel toggle)|
| L1                | (hold) shortcut layer          | Start        | power / system menu (was Omarchy menu)  |
| Y (left)          | on-screen keyboard (also locked) | Select     | close window (was toggle floating)      |
| AYN key           | desktop <-> gamepad            | R1           | terminal (as Super+Return)              |
| Back              | XF86Back (browser / files)     | Back         | screenshot (as Print)                   |
| L3 / R3 (clicks)  | nothing on its own             | L3           | previous workspace on this screen       |
| Home              | controller guide toggle        | R3           | next workspace on this screen           |
|                   |                                | Home         | fullscreen                              |
| Vol Up / Vol Down | volume (Omarchy)               | Vol Up/Down  | brightness up/down (focused screen)     |

* Face-button letters are Nintendo-style (A right, B bottom, X top, Y left), matching
  the Thor's printing. Because B/R2 both send left click, A/L2 right click and the left
  stick arrow keys, L1 + R2 = L1 + B, L1 + L2 = L1 + A and L1 + left stick = L1 + D-pad. No L1 drag-to-move/resize:
  that needs a button that is not already a click. Per-screen UI sizes and where
  each overlay opens: `docs/CONTROLS.md`.
* L1 + Back = screenshot (fixes-21; Omarchy's Print action). Back is BTN_BACK →
  QuickAccess in `ayn_mcu.yaml`; the desktop profile maps that to KeyBack (XF86Back)
  so Back alone is browser/files. Gamepad mode leaves QuickAccess unmapped (nothing).
  The button with the play icon is Start.
* L1 + L3 / R3 = workspaces (fixes-22). Omarchy gives each screen its own workspaces 1-10
  (default/hypr/monitor-workspaces.lua). L1 + L3 / R3 = Omarchy's Super+Shift+Tab / Super+Tab
  (`m-1` / `m+1`, bindings/tiling.lua:36-37): previous / next workspace that exists on this screen,
  wrapping; with a single workspace they do nothing. L1 + Home is fullscreen (panel v1; it used
  to move the focused window to the next workspace slot). Super+Shift+N is unchanged.
  `thor-desktop.yaml` maps L3 -> KeyF15, R3 -> KeyF16, Home (BTN_MODE, Guide) -> KeyF17
  (keysyms XF86Launch6/7/8, symbols/inet:199-201). Home without L1 toggles the
  controller guide; L1+Home stays fullscreen. Gamepad mode is unchanged (it never
  sends F19, so L1+Y is desktop-mode only; the Setup > AYN Thor panel toggle works
  in both modes).
* On-screen keyboard (Y, L1+Y, Super+Shift+K, the bar icon; fixes-23): `thor-osk` opens wvkbd on the
  bottom screen, 192 px high in every case, 44% of the 432 px panel (4 rows of 48 px; was 380 px,
  nearly the whole bottom screen, when typing on the top screen, 216 on the bottom;
  `THOR_OSK_HEIGHT` overrides, clamped to 120-216). Typing into a top-screen window it floats over the bottom
  screen (`--non-exclusive`); typing on the bottom screen it reserves its space so the window shrinks
  above it. Colours come from the current Omarchy theme
  (`~/.local/state/omarchy/current/theme/colors.toml`), read each time it opens.
* **Y = OSK, locked and unlocked (experimental, untested on Thor):** desktop-mode **Y**
  (left face, printed Y, InputPlumber West, `XF86Launch9` / KEY_F18) is one Hyprland
  bindl (`thor-osk toggle`, `{ locked = true }`). The same bind fires at the lock
  screen and on the desktop; L1+Y still toggles the OSK. Face-button
  letters are Nintendo-style: A right, B bottom, X top, Y left. `thor.lua` adds `hl.layer_rule({ match = { namespace = "^wvkbd$" }, above_lock = 2 })`
  so wvkbd should render above the session lock and accept touch
  ([Hyprland layer rules](https://wiki.hypr.land/configuring/core/rules/layer-rules/)).
  Mixed reports: [Hyprland #6195](https://github.com/hyprwm/Hyprland/issues/6195) (wvkbd +
  abovelock works) vs later reports that the layer still drew under the lock after the
  `abovelock` → `above_lock` rename.
  Works only in controller desktop mode (gamepad mode does not send F18). Existing
  users with an unmodified `thor.lua` pick up the layer rule on `omarchy-thor-sync`;
  if you edited `thor.lua`, add the `hl.layer_rule` line by hand.
* L1 + Vol Up / Vol Down = brightness on the focused screen (fixes-24). Hardware Vol+ is
  `gpio-keys` `KEY_VOLUMEUP`, Vol− is `pon_resin` `KEY_VOLUMEDOWN` (`qcs8550-ayn-common.dtsi`);
  they are not claimed by InputPlumber, so Hyprland sees `XF86AudioRaiseVolume` /
  `XF86AudioLowerVolume`. Without L1 those keys still change volume (Omarchy
  `default/hypr/bindings/media.lua`); inside the L1 submap they run
  `thor-brightness --screen focused +5%` / `5%-`.
* UI scale stays 2.5 on both panels (fixes-24; Thorch `kwinoutputconfig.json`). Cursor size
  is 32 (was Omarchy's 24). Touch (fixes-24b / panel fit): Hyprland 0.56 detaches touch from
  the pointer; `thor-touch-cursor.so` warps the cursor to the finger on down/motion via the
  EventBus, always using the device's bound output (DSI-1 / DSI-2) — motion no longer follows
  the focused monitor. `transform = 0` overwrites the KWin udev 90° matrix (Hyprland does
  not also apply the output transform). Stick mouse still works. Edge workspace swipe
  gestures stay off.
* **Home** toggles the controller guide on both screens (full page on the top
  6", L1 companion + Remap tile on the bottom 3.92"). Holding L1 is shortcuts
  only — combos still work, no overlay. Tap anywhere or press Home again to
  dismiss. See `docs/CONTROLS.md` for sizes (top 1920×1080 @ 6", bottom
  1240×1080 @ ~3.92", scale 2.5) and external-display placement.
* Remap buttons (fixes-24b): Setup > AYN Thor > Controller > **Remap buttons…** runs
  `thor-remap-menu` (omarchy-menu-select wizard). It edits
  `~/.config/omarchy-thor/inputplumber/thor-desktop.yaml` and reloads with `thor-pad-mode`.
  L1 is reserved for the shortcut layer. `thor-pad-mode` still prefers that user path over
  stock for both desktop and gamepad profiles.
* How: `thor-desktop.yaml` maps L1 -> KeyF19 and X -> KeyF18 (keysyms F19 / XF86Launch9,
  xkeyboard-config 2.48 symbols/inet:104/202; no Omarchy bind uses them). InputPlumber passes press
  and release (IP 0.83 event/value.rs:237). `/usr/share/omarchy-thor/hypr/thor-l1.lua`, loaded from the
  omarchy-thor block of `~/.config/hypr/bindings.lua` (omarchy-thor-sync replaces older blocks in
  place), enters the Hyprland submap `thor-l1` on F19 press and leaves it on release. Hyprland 0.56.2
  only matches a submap's binds inside it (KeybindManager.cpp:652) and passes unbound keys through.
* Never stuck: the enter/leave binds work in any submap; the leave bind cannot be shadowed by the
  shortcut that just fired (transparent, KeybindManager.cpp:867-868; Omarchy's o.bind_hold pattern);
  a 1 s watchdog leaves the layer once F19 is no longer held; `thor-pad-mode` resets the submap on
  every mode switch. If anything still looks odd: press and release L1 once.
* Legend: **Home**, Select → **Controller guide**, Setup > AYN Thor > Controller >
  Controller guide, or the bottom-panel **Guide** button opens `thor-guide` (themed
  overlay, same table as `thor-guide --text`). First three logins toast
  "Press Home for the controller guide". `thor-button-guide` remains as a text/SSH
  wrapper.
* Check on the device: `sudo thor-selftest` (fixes-20 lines); `hyprctl submap` while holding L1
  should print `thor-l1`.

## Input defaults (discoverability)

In-tree stack (no Steam Deck game mode, no EmulationStation frontend — gamepad
mode is an InputPlumber profile switch only):

| Piece | Path |
|---|---|
| Desktop profile | `packages/omarchy-thor/src/usr/share/thor/inputplumber/profiles/thor-desktop.yaml` |
| Gamepad profile (empty mapping) | `…/profiles/thor-gamepad.yaml` |
| ROCKNIX composite device | `…/inputplumber/02-ayn-thor-controller.yaml` (also `overlay/etc/inputplumber/devices.d/`) |
| AYN MCU map (AYN key = F24) | `…/inputplumber/ayn_mcu.yaml` (also overlay) |
| Mode switch | `packages/omarchy-thor/src/usr/bin/thor-pad-mode` |
| Boot default = desktop | `…/usr/lib/thor/inputplumber-guard` |
| AYN key bind | `omarchy-thor-sync` → `o.bind("F24", …, "thor-pad-mode toggle")` |
| L1 layer (desktop only) | `…/hypr/thor-l1.lua` |
| Button guide | `…/usr/bin/thor-guide` (overlay) / `thor-button-guide` (text wrapper) |
| Remap wizard | `…/usr/bin/thor-remap-menu` |
| Raw-pad udev | `…/usr/lib/udev/rules.d/61-thor-gamepad-joystick.rules` |
| Stick range (unchanged) | `kernel/dts-patches/0001-…-set-gamepad-axis-range.patch` |

Discoverability: Setup > AYN Thor > Controller now leads with **How desktop vs
gamepad works** (`thor-pad-mode help`), labels desktop as **right stick = mouse**
and gamepad as **InputPlumber remap**, and the button guide states the same
limit. `thor-ctl status` prints the current pad mode. `thor-selftest` has an
offline-safe Input defaults section (`THOR_SELFTEST_INPUT_ONLY=1`;
`packages/omarchy-thor/tools/test-input-defaults.sh`).

On the device: `thor-pad-mode help`, `thor-pad-mode status` (expect `desktop`
after boot), AYN key toggles, Setup > AYN Thor > Controller > Button guide,
`sudo thor-selftest` (gpio-keys-ayn + Input defaults). Out of scope: kernel/DTS
rewrites, Steam Deck game mode, ES, UCM/DP, panel UI, UFS/ABL/EFI/fwupd.

## Bottom control panel (v1)

Off by default every boot (no persistent "panel on" flag under `~/.config`). Toggle:
**Setup > AYN Thor > Bottom control panel**, or **L1+Y** in desktop mode. The first
show in a session cold-starts `thor-panel-ui`; later hide/show unmap/remap the
layer (SIGUSR1 / SIGUSR2) so the process stays alive. `thor-panel status` is the
**visible** state (`$XDG_RUNTIME_DIR/thor-panel-$UID/ready`), not merely "process
exists" — after reboot that directory is gone, so status is off. Independent of
desktop vs gamepad mode once on. When ON, DSI-1 is panel-only: windows that open
or move there are sent to DSI-2 with a short toast. When OFF, DSI-1 is a normal
second desktop again (guard off).

Omarchy Quickshell notification overlays (namespace `omarchy-notifications`,
`WlrLayer.Overlay`) are kept off DSI-1. Upstream default `displayMode: "active"`
pins a new deck to the focused output and critical cards (first-run
“Setup Wi-Fi”, “Update System”) stay until dismissed — that is what stuck on
the bottom panel. `omarchy-thor-sync` seeds `notifications.displayMode=specific`
and `displayName=DSI-2` in `~/.config/omarchy/shell.json` while the user is
still on that default, and `notif-top-only` (same pacman-hook pattern as the
top-only bar) marks DSI-1 `awayFrom` and drops its Overlay canvas. The panel’s
own `toast()` is unchanged (`omarchy-notification-send`). Opt out of the seed
with `notifications=no` in `~/.config/omarchy-thor/sync.conf`; the QML patch
still refuses DSI-1.

The layer is bound exclusively to **DSI-1** (never the focused monitor). Logical size is
**496×432** from `thor.lua` (DSI-1 1080×1240, transform 3, scale 2.5 — swap on odd
transform, then divide; unrotated 432×496 overflows the shortcut row onto DSI-2).

Layout (OSK hidden), top → bottom:

1. Shortcut row (always visible): Close · Maximize · workspace prev · workspace next · **Guide**.
   Same Hyprland 0.56 Lua dispatchers as the L1 layer (`hl.dsp.window.close()`,
   `hl.dsp.window.fullscreen({ mode = "maximized" })`, `hl.dsp.focus({ workspace = "m-1" / "m+1" })`).
   No send-window-to-other-screen button.
2. Dense 2×4 dashboard (Omarchy theme colours from
   `~/.local/state/omarchy/current/theme/colors.toml`), captions kept, icons added:
   CPU | GPU, RAM | Battery, Wi-Fi | BT, Fan | LED. Battery shows
   `% · W · estimated Wh · time remaining` from `/sys/class/power_supply/battery`
   (`power_now`, `charge_counter` × `voltage_now`, `time_to_empty_avg` /
   `time_to_full_avg`). Wi-Fi / BT open the same Omarchy pickers as the top bar
   (`omarchy-shell summon omarchy.network` / `omarchy.bluetooth`; 4.5.0-3
   dropped `omarchy-launch-wifi` / `omarchy-launch-bluetooth`). Fan tap cycles
   auto → 25 → 50 → 75 → 100 via `thor-ctl fan-mode`, which now applies `pwm1`
   immediately. LED tap cycles battery → static → off; long-press (or the colour
   swatch) opens a compact colour + brightness sheet (`thor-ctl` / `thor-rgb`).
   A thin strip under the grid holds power profile + per-screen brightness.
   No charge-limit or volume controls.

When the OSK opens (`thor-osk` / wvkbd, still 192 px / 216 cap): the shortcut row stays
above, stats hide, OSK takes the bottom half (`--non-exclusive` while the panel owns DSI-1).

Wiring (existing helpers only; missing sensors show "—"):

* Fan: tap cycles auto → 25% → 50% → 75% → 100% → auto via `thor-ctl fan-mode`
  (same path as Setup > AYN Thor > Fan). `thor-ctl` writes `/var/lib/thor-fan/mode`
  and then applies `pwm1` now (USR1 to `thor-fancontrol`, or `thor-fancontrol once`).
  The tile shows live `pwmfan` duty (same walk as `thor-fan bar`) so it stays
  consistent with the top bar. Mode still works if the hwmon node is missing.
* Brightness: ±10% per panel via `thor-brightness --screen top|bottom` (`ae96000.dsi.0` /
  `ae94000.dsi.0`). Displayed % is those sysfs nodes. Missing backlight shows "—".
* Power profile: tap cycles power-saver → balanced → performance via `powerprofilesctl set`
  (then `thor-power-profile.service` runs `thor-ctl power-profile`). Fallback:
  `omarchy-powerprofiles-set`, then `thor-ctl power-profile`.
* LED: `thor-ctl rgb-mode` / `rgb-color` / `rgb-brightness` (same as Setup > Stick Lights),
  falling back to `thor-rgb` apply/set/off/battery.
* CPU / GPU / RAM / Battery / Wi-Fi / BT are read from the same absolute paths as
  `thor-selftest` / `thor-fan` / `thor-gpu` (`/proc/stat`, `/proc/meminfo`, thermal zones,
  `3d00000.gpu` devfreq, `power_supply`, default route, rfkill). Paths are never CWD-relative.
  Refresh does not spawn helpers every tick.

Safety: SD-only, no ABL/UFS/EFI/fwupd changes. `thor-panel` never writes those.

## Safety: why this cannot write the Thor's internal storage

* AYN's U-Boot applies EFI **capsules** found in `\EFI\UpdateCapsule\` to the internal
  UFS `uefi_a` partition (`arch/arm/mach-snapdragon/capsule_update.c` l.162-215;
  `CONFIG_EFI_CAPSULE_ON_DISK=y`). The image never contains that directory: the build,
  `mkuki` and `thor-selftest` all check for it. The kernel has `EFI_CAPSULE_LOADER` off,
  `efi=noruntime`, and fwupd is not installed.
* EFI variables: U-Boot stores non-volatile variables in `ubootefi.var` on the first
  ESP-type partition it registers (`efi_var_file.c`, `efi_variable.c` ~l.403). Only
  non-volatile `SetVariable` calls write it. Our chain is just U-Boot + the stub. There is
  no systemd-boot (which writes `LoaderSystemToken` etc.) and no runtime services, so we add
  no variable writes of our own. Whatever U-Boot's own boot-option code does is stock
  firmware behaviour in UEFI mode. If the Thor's UFS has an ESP-type partition, U-Boot may
  already be writing there in UEFI mode whatever the card holds (not verified).
* The kernel has `QCOM_QSEECOM_UEFISECAPP` off (TrustZone EFI variable store).
* Linux side: internal UFS is read-only/hidden (udev rule, also in the initramfs);
  `growroot` and `mkuki` refuse to act unless `/` or `/boot` is on the SD controller
  `mmc@8804000`.
* A future internal-UFS install is documented only in `INTERNAL-INSTALL.md`.
  This image does not ship an installer. Do not run one. SD remains the default.

## Why a UKI as BOOTAA64.EFI and nothing else

* U-Boot only auto-loads `\EFI\BOOT\BOOTAA64.EFI`, so a second "fallback" loader could
  never be reached without a menu.
* systemd-boot/Limine/GRUB would add a menu (needs input working in U-Boot, which is
  untested) and, for systemd-boot, EFI variable writes.
* The same approach (ukify UKI with an embedded DTB at `/efi/boot/bootaa64.efi`) booted
  Armbian on an SM8550 Odin 2 Mini (Clownacy, armbian/build issue #9570, 2026-09-01),
  though through ROCKNIX-ABL's EFI rather than AYN U-Boot.

## Updating Omarchy on Thor

This image pins **Omarchy 4.5.0-3** from the **stable** aarch64 channel
(`https://pkgs.omarchy.org/stable/$arch`, Hyprland **0.56.2-7**). It does **not**
use Omarchy's kernel, Limine, or `\EFI\UpdateCapsule`. The Thor boots our own
Linux 7.2 UKI at `\EFI\BOOT\BOOTAA64.EFI`.

**Do not use Menu > Update > Kernel.** That path installs `linux-omarchy`, which
has no SM8550 / `ayn,thor` device tree (the families it ships are x1e*, glymur,
hamoa, mahua, purwa, sc8280xp, …). Installing it and booting it would not start
the panels. On this image the menu entry is stubbed to a notice, `omarchy-kernel`
is wrapped, and pacman `IgnorePkg` plus a PreTransaction hook refuse
`linux-omarchy` / `linux-aarch64` / `linux-aurora` (and their headers/dtbs).

**Hyprland stays on 0.56.x.** Stable ships 0.56.2-7. Edge currently ships 0.57,
which is untested on Thor's Lua / lock / OSK / `above_lock` stack. A series hold
(not `IgnorePkg`) still lets a 0.56.x pkgrel from stable apply, and aborts a
transaction that would install 0.57. Stay on `pkgs.omarchy.org/stable`; do not
run `omarchy-channel-set edge`.

**`omarchy-update` on a live card is still risky and untested on Thor.** The
image now talks to stable (not edge), so it should not jump to Hyprland 0.57, and
the kernel IgnorePkg / hooks should stop `linux-omarchy`. An in-place `-Syu` can
still overwrite packaged Omarchy QML; the `thor-bar-top-only` /
`thor-notif-top-only` hooks re-patch those files and **fail loudly** (log +
exit 1) if the layout no longer matches. There is no Snapper rollback. **The SD
card image is the rollback:** keep a copy of the `.img` you flashed, and rebuild
from this repo rather than treating the live card as the upgrade path.

UKI rebuilds (initramfs / cmdline only, not an Omarchy kernel switch):
`/usr/lib/thor/mkuki` (package `omarchy-thor`) rebuilds
`/boot/EFI/BOOT/BOOTAA64.EFI` with `ukify` every time mkinitcpio regenerates
`initramfs-thor.img` (post hook `thor-uki`). The previous UKI is kept as
`/boot/EFI/thor/BOOTAA64.EFI.previous`. To edit the cmdline, change
`/etc/thor/kernel-cmdline`, then run `sudo mkinitcpio -p thor`. Check with
`sudo thor-selftest` (Boot section).

## Evidence and open risks

* Stock "Switch boot mode" = AYN U-Boot: mitanyan98 blog 2025-12-14 (Thor, "BOOT MODE -
  Loader", U-Boot `=>` prompt), https://mitanyan98.hatenablog.com/entry/2025/12/14/004227.
  Newer firmware labels it "UEFI": r/EmulationOnAndroid 2026-06-06,
  https://www.reddit.com/r/EmulationOnAndroid/comments/1tyultj/ (Odin 2 Portal).
* **Not verified on any specific unit:** that the `loader` partition holds U-Boot (if it is
  empty, the Thor drops back to the fastboot menu and this route cannot work without
  writing internal storage, which we won't do), and that AYN's Thor U-Boot matches the
  public `ayn-sm8550` branch.
* Display after ExitBootServices: the Renegade/Armbian LinuxLoader turns the display off
  first (`DisableDisplayHW = true`) because mainline dispcc may fail to take over a running
  display. U-Boot leaves it on; kernel/patches/0002 resets the display block at dispcc probe
  instead (untested on the Thor). Scanout stops at that point, so until msm lights the
  panels there is no console on screen; the ESP logs (thor-logs) are the fallback.
* Boot-text rotation (`fbcon=rotate:1` vs Armbian's `3`) is unverified.
