# AYN Thor (Max) — Full Linux / Omarchy research
Compiled 2026-10-23 (America/Chicago). Rule followed: every claim has a source; anything unverified is marked **UNVERIFIED**.

> **Historical research notes (2026-10-23).** The project rules are stricter than some options below: this project **never** flashes ABL/OpenABL and **never** writes internal UFS. Any "Phase 3"/OpenABL path described here is rejected and listed only for the record.

Upstream clones this research was done against (not part of this repo):
- `rocknix/` = ROCKNIX/distribution @ 8b70f693b874 (2026-10-22 21:24 CDT)
- `linux-master/` = torvalds/linux @ 734bef548a96 (2026-10-22; Makefile = 7.3.0, 7.4 merge window)
- `omarchy/` = basecamp/omarchy branch `quattro` @ 967bbdd7346e (2026-10-22, version file 4.0.0.alpha)
- `openabl` = OpenHandheldCollective/OpenABL @ dad6370 (2026-10-22)
- `thorch/` = thorch-os/thorch @ 82e7472e6cad (2026-07-31)

---
## 1. Hardware per SKU (focus: Max)

| | Lite | Base | Pro | Max |
|---|---|---|---|---|
| SoC | Snapdragon 865 (SM8250), Adreno 650 | Snapdragon 8 Gen 2 (QCS8550/SM8550), 1×3.2 + 4×2.8 + 3×2.0 GHz, Adreno 740 | same | same |
| RAM | 8 GB LPDDR4x | 8 GB LPDDR5x | 12 GB LPDDR5x | **16 GB LPDDR5x** |
| Storage (launch) | 128 GB UFS 3.1 | 128 GB UFS 4.0 | 256 GB UFS 4.0 | **1 TB UFS 4.0** |
| Wi-Fi/BT | Wi-Fi 6 / BT 5.1 | Wi-Fi 7 / BT 5.3 (WCN7850) | same | same |

Common (8 Gen 2 SKUs): top 6" AMOLED 1080×1920 120 Hz; bottom 3.92" AMOLED 1080×1240 60 Hz, both touch; 6000 mAh, 27 W charging; USB-C (USB 3.1) with DP alt-mode 4K60; microSD; 3.5 mm; active fan; 150×94×25.6 mm, 380 g; Android 13 at launch; no cellular modem.
Sources: AYN spec label PDF https://m.media-amazon.com/images/I/B13scv5XxPL.pdf ; ITHome launch article (Max = $429) https://www.ithome.com/0/877/907.htm ; notebookcheck / Android Central launch coverage; LineageOS device page https://wiki.lineageos.org/devices/odin2thor/ (network: None, wifi-only tablet target).

**Conflict to resolve on the device:** AYN's current store page (Batch 7) https://www.ayntec.com/products/ayn-thor lists *all* SKUs as UFS 3.1 and splits Max into "Max512 = 16+512GB" and "Max1TB = 16+1TB"; the LineageOS wiki also says UFS 3.1, 128/512/1024 GB. So a Max is 16 GB RAM for sure, but storage is 512 GB *or* 1 TB, and UFS 3.1 *or* 4.0 depending on batch. → Check `cat /sys/class/ufs*/…` / `getprop ro.boot.ufs*`, Settings → storage, and the box label.

### Hardware blocks as described by the Linux device tree
From ROCKNIX `projects/ROCKNIX/devices/SM8550/linux/dts/qcom/qcs8550-ayn-thor.dts` + `qcs8550-ayn-common.dtsi` and upstream `arch/arm64/boot/dts/qcom/qcs8550-ayntec-thor.dts`:
- Top panel: Chipone ICNA3520 (DSC), DSI1, 1080×1920@120, rotated 90°. Bottom panel: Chipwealth CH13726A, DSI0, 1080×1240.
- Touch: FocalTech FT5426 @0x38 on i2c4 (top) and FT5452 @0x38 on i2c_hub_3 (bottom) → edt-ft5x06 driver.
- Audio: WCD9385 codec + 2× Awinic AW88166 speaker amps (i2c_hub_2 0x34/0x35), AudioReach on ADSP.
- Wi-Fi/BT: WCN7850 (PCIe 17cb:1107, ath12k; BT over UART).
- Battery/charger/USB-C: pmic-glink (battmgr runs on ADSP firmware).
- Gamepad: internal MCU on UART15, "gamepad,rsinput" (VID 0x2020 PID 0x3001).
- RGB stick LEDs: 2× HTR3212 (i2c0, i2c12 @0x3c).
- Fan: pwm-fan; haptics: qcom,hv-haptics; AYN button gpio41; hall/lid sensor gpio17.
- Firmware paths: `qcom/sm8550/ayn/thor/adsp.mbn`, `adsp_dtb.mbn`, `qcom/sm8550/ayn/cdsp.mbn`, `a740_zap.mbn`, `aw883xx_acf.bin`. **No AYN firmware in linux-firmware** (only HDK/QRD + a740_zap under qcom/sm8550).

## 2. Bootloader, slots, EDL, sources
- **Unlock state:** reported to ship *unlocked* from the factory (blog, 2025-12-14: https://mitanyan98.hatenablog.com/entry/2025/12/14/004227). LineageOS lists install_method `fastboot_unlocked` (https://wiki.lineageos.org/devices/odin2thor/install/). → **Still verify on your unit** with `fastboot getvar unlocked` / `fastboot oem device-info`.
- **Fastboot:** Vol-Down + Power, or `adb reboot bootloader`. **A/B device** (current-slot a) per the same blog + LineageOS (A/B).
- **Stock "Switch boot mode":** the stock fastboot menu has a boot-mode switch that hands off to AYN's U-Boot ("=>" prompt) / Linux mode; switching back returns to Android (blog above). ROCKNIX wiki: flashing a replacement ABL is only needed if your fastboot menu *lacks* "Switch boot mode" (https://rocknix.org/devices/ayn/thor-sm8550/). AYN publishes the U-Boot: https://github.com/AYNTechnologies/u-boot ("AYN SM8550 Das U-Boot").
- **OpenABL** (https://github.com/OpenHandheldCollective/OpenABL, @dad6370): patched Qualcomm ABL with UEFI; supports SM8550; flashed with `fastboot flash abl_a/abl_b abl_signed-SM8550.elf` (test-signed via qtestsign). Vol-Down menu: EDL, other slot, Linux/Android mode, boot source SD/USB/internal. Boots BLS entries, `\EFI\Linux\*.efi` UKIs, extlinux, `\EFI\BOOT\BOOTAA64.EFI` (GRUB/systemd-boot/**Limine**), or Android `\KERNEL`. DTB chosen via "Device model" menu. Linux side needs its qcom_scm QSEECOM patch (Linux/0001-…) for UEFI variables. **Risk stated in README:** "XBL starts the ABL in the active slot and never falls back… A bad ABL can always be restored through EDL (9008) with the device's flat build."
- ROCKNIX also packages OpenABL v1.1 (`packages/tools/openabl`, scripts dd to `/dev/block/by-name/abl_a|abl_b`).
- **Root on stock Android:** `adb root` doesn't work; Settings → Thor settings → "Run script as root" does (https://github.com/meltingscales/ayn-thor-root-guide). Stock full OTA `Thor_20251120_ota.zip` linked there (XDA thread).
- **EDL / unbrick:** Reddit r/AynThor https://www.reddit.com/r/AynThor/comments/1r2xwbn/ — get "Thor 20260112 Firmware" (AYN Discord), choose "emergency mode" in fastboot menu, then `qdl xbl_s_devprg_ns.melf rawprogram*.xml patch*.xml` (wipes device). Mirror: https://download.ods.ninja/Android/firmware/thor/ . AYN's public firmware page does not list Thor.
- **Kernel sources:** mainline-based: https://github.com/AYNTechnologies/linux/commits/sm8550/v6.17.5/ (Teguh Sobirin's port). Android 5.15 kernel used by LineageOS: `android_kernel_ayn_qcs8550`. Also AYN `alsa-ucm-conf`, `audioreach-topology` repos. An official AYN Android GPL tarball: **UNVERIFIED** (not found).

## 3. Existing Linux efforts
| Project | Base | Status / notes | Source |
|---|---|---|---|
| **ROCKNIX** | own distro, Linux 7.2 + SM8550 patch stack, Sway + EmulationStation | Official Thor (Base/Pro/Max) support. Works: both screens, Wi-Fi, BT (incl. audio), fan, rumble, stick LEDs, gamepad, GPU (Freedreno/Turnip). Suspend = "Fake Suspend". Install-to-internal (shrinks userdata). | https://rocknix.org/devices/ayn/thor-sm8550/ ; PR #1926 (2025-10-28, added Thor), PR #2754 (merged 2026-05-19, gamescope touch) |
| **Thorch** | Arch Linux ARM + ROCKNIX-derived kernel, KDE Plasma Wayland | Experimental; SD image + internal installer; boots `/KERNEL` Android boot image from a FAT partition labelled `ROCKNIX`; *never flashes ABL*. Last commit 2026-07-31. Reported running on a Thor Max (r/AynThor "It runs Arch, btw", 2026-05-01). | https://github.com/thorch-os/thorch |
| pocknix-os | Arch Linux ARM | Lists Thor as Beta | https://github.com/shuuri-labs/pocknix-os |
| Batocera | Buildroot | Carries RSInput/HTR3212 patches (commit 9a261cc, 2025-10-31) | github.com/batocera-linux |
| Armbian | Debian/Ubuntu | PR 9706 adds Thor kernel patches | github.com/armbian/build |
| armada-os | — | Display map: top = DSI-2 (mdss_dsi1), bottom = DSI-1 | its ayn-thor.conf |
| LineageOS 24.0 | Android | Official nightlies (2026-10-17) | https://wiki.lineageos.org/devices/odin2thor/ |
| postmarketOS | — | Mentioned on handhelds.wtf; **UNVERIFIED** (wiki 403'd) | — |
Thor Lite (SM8250) also has a ROCKNIX DTS (`sm8250-ayn-thorlite.dts`).

## 4. Mainline status (SM8550 + Thor)
- **Thor DTS is upstream (heading for Linux 7.4):** series v9 "arm64: dts: qcom: Support AYN QCS8550 Devices", Aaron Kling, 2026-07-27: https://patchew.org/linux/20260727-ayn-qcs8550-v9-0-e3db456e10e5@gmail.com/ ; applied by Bjorn Andersson as commit `ac99695769bab4d9e21b0458e0f7b0c2165fe2de` (2026-09-25 13:10 CDT). In torvalds master after v7.3, not in v7.3 tag → first release 7.4. Files: `qcs8550-ayntec-thor.dts`, `qcs8550-ayntec-common.dtsi` (+ Odin2 Mini/Portal). Cover letter: RGB LEDs and built-in UART gamepad deliberately *not* included.
- Upstream already has: panel drivers `panel-chipone-icna35xx.c` (thor_top) and `panel-chipwealth-ch13726a.c` (thor_bottom), FT5426/FT5452 in edt-ft5x06, `SND_SOC_AW88166`.
- **Not upstream:** RSInput gamepad driver, HTR3212 LED driver (LineageOS gerrit changes 496442/496441, "Sync with current upstreaming effort" 482158 dated 2026-04-30), Qualcomm hv-haptics, Thor panel calibration bits ROCKNIX carries (patches 0031, 0033, 0509, 1000, …).
- SoC status (https://linux-msm.github.io/mainline-status/soc/sm8550): UFS/clk/pinctrl 6.3, ADSP AudioReach 6.4, DP 6.5, BT 6.6, USB-C 6.6, GPU 6.8, WLAN 6.11, camera 6.15, Venus 6.15/6.16; I2S and DDR freq scaling: not upstream.
- Real suspend on the same QCS8550 is shown working by Azkali's AYANEO Pocket DS Fedora port (2026-07-27): https://azka.li/pocketds/ — so Thor's "fake suspend" is a software gap, not a hard limit (porting needed; **UNVERIFIED** for Thor).

## 5. Omarchy on aarch64 (as of quattro @967bbdd, 2026-10-22)
**Good news: Omarchy now has first-party aarch64 support.**
- Package lists: `install/omarchy-aarch64.packages`, `omarchy-aarch64-qualcomm.packages` (linux-firmware-qcom, qcom-firmware-extract, systemd-ukify, vulkan-freedreno, pipewire-libcamera), plus `-apple`, `-n1x`, `-gb10` lists; `omarchy-x86_64-only.packages` is empty apart from comments.
- Pacman config `default/pacman/aarch64/pacman-*.conf`: `[omarchy]` at `https://pkgs.omarchy.org/{edge,rc,stable}/$arch` + Arch Linux ARM core/extra/alarm via `arm-*mirror.omarchy.org`. Checked live: aarch64 edge DB (HTTP 200) has 219 packages incl. hyprland 0.56.2, omarchy 4.5.0rc1, linux-omarchy 7.2.8 (aarch64), mesa-aurora, qcom-firmware-extract, limine-mkinitcpio-hook, omarchy-steam-fex.
- Platform detection: `bin/omarchy-hw-platform` reads `/proc/device-tree/compatible`; a `qcom,` prefix ⇒ `aarch64-qualcomm`. **Thor would be classified as a Qualcomm laptop.**
- Boot: Limine + UKI (systemd-ukify, DeviceTreeAuto) + limine-snapper-sync; installed from Omarchy ISO (manual/02-getting-started.md). Community ports before official support: omarchy-mac (Asahi), ggalancs/omarchy-arm-utm (had to rebuild herdr, tensaku, omacalc, omacut, omawrite, ttfx, omarchy-nvim, tobi-try, hyprland-preview-share-picker, aether, cliamp, mise, tzupdate, yaru-icon-theme, ttf-ia-writer, xdg-terminal-exec, ufw-docker, yay; OBS browser/CEF plugin x86-only), armarchy, omarchy-arm-fixes.

### What breaks on Thor (laptop assumptions in `install/hardware/qualcomm/`)
1. **Kernel:** `linux-omarchy` aarch64 ships DTBs only for x1e/x1p/hamoa/glymur/sc8280xp; **no sm8550/Thor DTB**, no RSInput/HTR3212/haptics/panel-calibration patches. → need own kernel package.
2. **dtb-uki.sh:** only embeds x1*/hamoa*/glymur*/sc8280xp* DTBs, SMBIOS-matched — Thor has no SMBIOS/ACPI. → must point at Thor DTB (env `OMARCHY_QUALCOMM_DTB_DIR` or patch), or let the bootloader supply the DTB.
3. **firmware.sh:** runs `qcom-firmware-extract` (pulls blobs from a *Windows* partition) and **blacklists qcom_q6v5_pas if ADSP firmware is missing** → would kill audio *and battery/charging* (battmgr runs on ADSP). → skip; install AYN firmware (from ROCKNIX tree or dumped from device).
4. **kernel-params.sh:** adds laptop params (`clk_ignore_unused pd_ignore_unused arm64.nopauth systemd.tpm2_wait=0 iommu.passthrough=0`) → replace with ROCKNIX Thor cmdline (`allow_mismatched_32bit_el0 fw_devlink.strict=1 pcie_ports=compat irqaffinity=0-2 …`).
5. **initramfs.sh:** X1-specific MODULES list → replace with SM8550 display/UFS/PMIC modules (or build-in).
6. **Boot path:** Limine needs UEFI → only possible with **OpenABL** (or AYN U-Boot's EFI, **UNVERIFIED** for Limine). Without flashing ABL, you must use the stock `/KERNEL` Android-boot-image path (as Thorch/ROCKNIX do), and Omarchy's limine/snapper bits are skipped.
7. **ISO installer:** no Thor boot image → install by building an ALARM rootfs on SD (Thorch-style) and running Omarchy's install scripts on-device.
8. **Desktop specifics:** two portrait panels (top DSI-2 1080×1920@120 rotated; bottom DSI-1 1080×1240), touch→output mapping, gamepad input (InputPlumber), no keyboard — Hyprland config needs Thor profile.
9. Possible gaps: any Omarchy package without an aarch64 build in the omarchy repo (repo now has most; x86-only list empty) — check at install time.

## 6. Recommended plan (Thor Max)
**Phase 0 – safety (no flashing):** confirm SKU/storage, `fastboot getvar all`, check menu has "Switch boot mode" + "emergency mode"; download & keep the stock flat firmware (20260112 package / ods.ninja mirror) and `qdl` (installed on box); dump partitions with "Run script as root".
**Phase 1 – prove hardware with zero risk:** boot ROCKNIX (or Thorch) from microSD via stock "Switch boot mode". Verifies screens, Wi-Fi, audio, gamepad on your unit.
**Phase 2 – Omarchy on SD:** Arch Linux ARM rootfs on SD + Omarchy aarch64 repo; kernel = custom `linux-thor` package (ROCKNIX SM8550 7.2 patch stack now, rebase onto 7.4 when released since Thor DTS is mainline there) boot-image packed as `/KERNEL` on the FAT `ROCKNIX`-labelled partition (Thorch layout); AYN firmware package; run Omarchy install with the qualcomm hardware steps overridden (items 2–5 above); Hyprland Thor monitor/touch config; Mesa freedreno/turnip.
**Phase 3 (optional, higher risk):** flash OpenABL to get UEFI → Limine + UKI exactly as Omarchy expects, plus snapshots. Recovery = EDL flat build.
**Phase 4:** internal install (shrink userdata, keep Android) once SD is solid.
  **Rejected as work to do now.** Prepared as docs only: `INTERNAL-INSTALL.md`.
  SD remains the default. Do not run an installer.
**Brick risk:** Phases 0–2 never touch bootloader partitions → near-zero risk. Phase 3 touches ABL (no fallback in XBL); recovery through EDL with the flat build (wipes device).

## 7. Feasibility verdict
- Most hardware works on Linux **today** via ROCKNIX-derived kernels (display ×2, touch ×2, GPU, Wi-Fi 7, BT, audio, gamepad, LEDs, fan, rumble, charging).
- Missing/weak: real suspend (fake suspend only), gamepad/LED drivers not mainline, no official Omarchy Thor support, laptop-oriented Omarchy Qualcomm scripts.
- "Full device support": everything except real suspend is reported working with ROCKNIX patches; Omarchy is realistic as a custom adaptation (Arch ALARM + Omarchy aarch64 repo + custom kernel/firmware), not as a stock ISO install.

## 8. Tools
On the build host: adb, fastboot, mkbootimg/unpack_bootimg, dtc, aarch64-linux-gnu-gcc, **qdl (installed 2026-10-23)**, **zstd, lz4 (installed)**. Missing: simg2img (Debian mirror 500'd), bkerler/edl, qbootctl, pil-squasher, qtestsign (only needed for OpenABL build).
