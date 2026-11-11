# Kernel

The kernel is mainline Linux 7.2 plus the ROCKNIX SM8550 patch set and device
trees from ROCKNIX tag `20261001` (`c445081a59518f37d9776e5412dd7b14910696f7`),
then omathor's own backports. `scripts/build-kernel.sh` applies them in this
order (sorted by name within each directory):

1. `packages/linux/patches/7.2/*.patch`
2. `packages/linux/patches/mainline/*.patch`
3. `patches/linux/*.patch` (SM8550 device patches)
4. `linux/dts/` copied over `arch/arm64/boot/dts/`
5. `kernel/patches/*.patch` (omathor backports, stored here, applied after
   the rsync so DTS hunks in this directory are not overwritten)
6. `kernel/dts-patches/*.patch` (also after the rsync)

Steps 1–3 and 5 are relative to the ROCKNIX SM8550 tree that `scripts/fetch-inputs.sh`
imports with Thorch's `scripts/sync-rocknix-sources.sh --ref <ROCKNIX_COMMIT>`.
Those are GPL-2.0 and are fetched, not stored here.

Adreno a6xx resume backports in `kernel/patches/` (linux-7.2 context; no code
adaptation — hunk line numbers only):

* `0005-drm-msm-a6xx-fix-use-after-free-of-OPP-in-a6xx_pm_resume.patch`
  — mainline `8128ae7af6b4dc95e486c5c0a80839a069df578e`
* `0006-drm-msm-a6xx-check-pm_runtime_resume_and_get-during-resume.patch`
  — mainline `e2f57c576f14f96449cfee840860cb9707501d23`

AW88166 speaker-amp start/stop (linux-7.2 + SM8550 `0047`; hunk line numbers
only — no code change vs ROCKNIX):

* `0007-ASoC-codecs-aw88166-start-the-amp-once-the-bit-clock-runs.patch`
  — ROCKNIX `bfb567e6e351262c6cf50b7113790ff515396ee2` (RK3566 `0031`;
  Noxwell). Defers amp start until the stream trigger and drops the
  stop-time DSP firmware reload. Does not overlap SM8550 `0047` (Odin2/Thor
  I2C-hub DSP writes + OF match). Not upstream; untested on SM8550.

Fan cooling-maps (after 0007; DTS, so it needs the post-rsync apply):

* `0008-arm64-dts-qcom-qcs8550-ayn-common-restore-pwm-fan-cooling-maps.patch`
  — port of mainline `qcs8550-ayntec-common.dtsi` cooling-maps (Aaron Kling,
  `ac99695769bab4d9e21b0458e0f7b0c2165fe2de`, 7.4) onto ROCKNIX
  `qcs8550-ayn-common.dtsi`. Restores the maps ROCKNIX #2653 removed;
  keeps this tree's 8 cooling-levels and trip temperatures. Kernel thermal
  then owns the fan; `thor-fancontrol` must stay gated.

GPU power-rail + DP + pmic_glink backports (mainline / drm-msm-next; git
apply --check clean on linux-7.2 + ROCKNIX SM8550 20261001 + 0001-0008;
no code adaptation; untested on Thor hardware):

* `0009-drm-msm-a6xx-Fix-secondary-rail-vote-in-ARC-votes.patch`
  — mainline `128a0edde50780ed9eb93ab5d2e18ca24c1f1c43`
* `0010-drm-msm-a6xx-Fix-RPMH-dependency-votes.patch`
  — mainline `eab0aff8965ee17cf972a37eb6456032c45b7acd`
* `0011-drm-msm-dp-Serialize-HPD-state-updates.patch`
  — mainline `62c6146e5fde2e47f051dd2aa29b99bc469349bf`
* `0012-drm-msm-dp-dont-report-link-training-success-after-a-reinit.patch`
  — mainline `a47987366e7fc2c05aeffc97f8e1f776e583f792`
* `0013-soc-qcom-pmic_glink-Fix-device-access-from-worker-during-suspend.patch`
  — mainline `c7c56b6ec077cb96657494b8c18c2c78625035b1`

SoundWire clock-stop (linux-7.2 + ROCKNIX SM8550; hunk line numbers only
— no code adaptation):

* `0014-soundwire-qcom-decide-about-clock-stop-support-on-runtime-suspend.patch`
  — patchwork `20261028223850.2683359-1-m.szyprowski@samsung.com` (Marek
  Szyprowski). Evaluates `clk_stop_mode1` on every runtime suspend
  instead of once at enumerate. No matching commit in `torvalds/linux`
  master as of 2026-10-30. `git apply --check` clean.

WCN7850 BT power-up delay (linux-7.2 + ROCKNIX SM8550 20261001 +
0001-0014; no code adaptation; untested on Thor hardware):

* `0015-power-sequencing-qcom-wcn-increase-WCN7850-power-up-delay.patch`
  — patchwork `20261102094800.3225454-1-shuai.zhang@oss.qualcomm.com`
  (Shuai Zhang / Cheng Jiang). v1, under review, not merged as of
  2026-11-02. Raises `pwrseq_wcn7850_of_data.pwup_delay_ms` 50→100 so
  BT-first cold boot does not lose HCI 0xfc00 (`Reading QCA version
  information failed (-110)`). Thor ROCKNIX `qcs8550-ayn-common.dtsi`
  uses this path: `wcn7850-pmu` compatible `qcom,wcn7850-pmu` (matches
  `pwrseq_qcom_wcn_of_match` → `pwrseq_wcn7850_of_data`) with
  `wlan-enable-gpios` / `bt-enable-gpios`; `uart14` bluetooth
  `qcom,wcn7850-bt`; `pcieport0` `wifi@0` `pci17cb,1107` consuming the
  PMU regulators. `git apply --check` clean. arm64
  `pwrseq-qcom-wcn.o` compile-tested with the repo config.

UCSI DP-altmode mux (linux-7.2 + ROCKNIX SM8550 20261001 + 0001-0015;
no code adaptation; untested on Thor hardware):

* `0016-usb-typec-ucsi-Leave-the-mux-to-the-altmode-driver-for-alt-mode-partners.patch`
  — patchwork `20261103135046.1654-1-26rote@gmail.com` (Joonhoe Kim).
  v1, Cc: stable. Reviewed-by Heikki Krogerus 2026-11-06
  (`au4DThRaGmNzZ0HU@black.igk.intel.com`). No v2; not merged as of
  2026-11-07. Restores the pre-226ff2e681d0 rule: `typec_set_mode(
  TYPEC_STATE_USB)` only when the partner is USB and not alt mode, so
  pmic_glink altmode keeps the SBU mux for DP. Thor
  `qcs8550-ayn-common.dtsi` is `qcom,sm8550-pmic-glink` with
  `gpio-sbu-mux` and DP combo PHY; config `TYPEC_UCSI=y`,
  `UCSI_PMIC_GLINK=y`, `TYPEC_DP_ALTMODE=y`, `TYPEC_MUX_GPIO_SBU=y`.
  `git apply --check` clean. arm64 `ucsi.o` + `pmic_glink_altmode.o`
  compile-tested with the repo config.

SM8550 MDSS identity domain (linux-7.2 + ROCKNIX SM8550 20261001 +
0001-0016; hunk context adjusted for 7.2; untested on Thor hardware):

* `0017-iommu-arm-smmu-qcom-Add-SM8550-MDSS-compatible.patch`
  — patchwork `20261107-b4-smmu-sm8550-v1-1-777d0a41170b@dxdmail.cc`
  (Nizat Mikayilli). v1. Reviewed-by Konrad Dybcio 2026-11-09
  (`1704850e-c461-4ba1-9a01-7fae3167bf5d@oss.qualcomm.com`). No v2;
  not merged as of 2026-11-11. Adds `qcom,sm8550-mdss` to
  `qcom_smmu_client_of_match` so MDSS gets an identity domain at boot
  and splash scanout does not raise unhandled SMMU context faults
  (black screen at handoff). Upstream hunk assumes `qcom,sm8450-mdss`
  is already in that list (true in 7.4, not in 7.2). 7.2 context is
  `sm8150` / `sm8250` / `x1e80100`; insert `sm8550` after `sm8250`.
  Do not add `sm8450`. Thor `sm8550.dtsi` `display-subsystem@ae00000`
  is `compatible = "qcom,sm8550-mdss"` (`qcs8550-ayn-thor.dts` →
  `qcs8550-ayn-common.dtsi` → `qcs8550.dtsi` → `sm8550.dtsi`).
  `git apply --check` clean. arm64 `arm-smmu-qcom.o` compile-tested
  with the repo config.

dwc3 glue role-switch from freezable work (linux-7.2 + ROCKNIX
SM8550 20261001 + 0001-0017; no code adaptation; untested on Thor
hardware):

* `0018-usb-dwc3-Notify-the-glue-of-role-changes-from-the-mode-switch-work.patch`
  — patchwork `20261111090122.134-1-tvlad744@gmail.com` (Vladyslav
  Tymoshchuk). v3, Suggested-by Thinh Nguyen. Under review, not
  merged as of 2026-11-11. Records the requested USB role and calls
  glue `pre_set_role()` from `__dwc3_set_mode()` on freezable
  `drd_work`, so UCSI (non-freezable system wq) cannot poke QSCRATCH
  in `dwc3_qcom_set_role_notifier()` with glue clocks gated — that
  path resets the SoC when the USB-C cable is unplugged in s2idle.
  Thor `qcs8550-ayn-common.dtsi` is `qcom,sm8550-pmic-glink` UCSI;
  config `USB_DWC3=y`, `USB_DWC3_QCOM=y`, `USB_DWC3_DUAL_ROLE=y`,
  `TYPEC_UCSI=y`, `UCSI_PMIC_GLINK=y`. `git apply --check` clean.
  arm64 `drivers/usb/dwc3/*.o` compile-tested with the repo config.

DP Type-C mux delay + AudioReach mixer/S24_LE (experimental test
image branch; linux-7.2 + ROCKNIX SM8550 20261001 + 0001-0018;
untested on Thor hardware):

* `0019-phy-qcom-qmp-combo-delay-Type-C-mux-switch-while-DP-PHY-is-initializing.patch`
  — patchwork series `1208234` v2 1/3,
  `20261111104434.2222182-2-naidu.nama@oss.qualcomm.com` (Saurabh
  Anand; series posted by naidu nama). v2, under review, not merged
  as of 2026-11-11. Blocks Type-C mux switch while `dp_init_count`
  is non-zero, not only while `dp_powered_on`, so a cable flip
  during DP PHY init cannot corrupt the combo PHY. No code
  adaptation. `git apply --check` clean. Thor
  `qcs8550-ayn-common.dtsi` uses `usb_dp_qmpphy` + `gpio-sbu-mux`.
  config `PHY_QCOM_QMP=y`, `PHY_QCOM_QMP_COMBO=y`. arm64
  `phy-qcom-qmp-combo.o` compile-tested.
* `0020-ASoC-qcom-audioreach-use-a-32-bit-container-for-S24_LE-PCM.patch`
  — patchwork series `1208239` v1 1/2,
  `20261111-q6apm-fixes-v1-1-1beb5702b372@proton.me` (Marc Herrero).
  v1, under review. Sets `bits_per_sample` to 32 when `bit_width`
  is 24 so the ADSP does not walk S24_LE as packed 3-byte words.
  Hunk context adjusted for 7.2: `audioreach_pcm_set_media_format`
  copies the channel map with `memcpy` (upstream 7.3+ converts it
  with a for-loop). Same one-line assignment; no other code change.
  `git apply --check` clean after that tweak. config
  `SND_SOC_QDSP6_APM=m`. arm64 `audioreach.o` compile-tested.
* `0021-ASoC-qcom-audioreach-only-disconnect-the-route-a-mixer-control-owns.patch`
  — patchwork series `1208239` v1 2/2,
  `20261111-q6apm-fixes-v1-2-1beb5702b372@proton.me` (Marc Herrero).
  v1, under review. Only clears a virtual-mixer FE↔BE link when
  `audioreach_is_vmixer_connected()` says this control owns it, so
  alsactl restore / UCM HDMI enable cannot drop headphones or DP.
  No code adaptation. `git apply --check` clean. arm64 `topology.o`
  compile-tested.

Dropped (does not apply cleanly on this tree; not forced):

* ath12k RXDMA ring-size — patchwork
  `20261029095541.685879-1-shengchao.guo@oss.qualcomm.com` (7.3.y
  backport of mainline `643f0bf936176c114d5631da7547e991b5d99f10` +
  `15f7603b69a83a0acc7fcc8992ecbea6110f9424`). 7.2 still has
  `DP_RXDMA_BUF_RING_SIZE` as a 4096 constant and the profile struct in
  `core.h` without `rx_release_ring_size` / `rxdma_buf_ring_size`.
* rpmh timeout UAF — patchwork
  `20261102-rpmh-timeout-uaf-v1-1-f1fe9d38f1b8@oss.qualcomm.com` (Abel
  Vesa). Standalone v1 (b4 change-id
  `20261030-rpmh-timeout-uaf-d4a86e21c0bd`; subject `[PATCH]`, not 1/N;
  no other series members; Maulik Shah skip-read overlap is independent
  and was not a prerequisite). `git apply --check` and
  `patch --dry-run --forward` both fail on linux-7.2 + ROCKNIX SM8550
  20261001 + 0001-0015: 7 of 13 hunks fail. Written against
  `base-commit d89e1d186ec9271bf78e62771779e9fc03bf0fc3` (post-7.2).
  7.2 `rpmh.c` has no `rpmh_read()`, `__fill_rpmh_msg()` takes 4 args
  (no `is_read`), no `send_data:` label in `__rpmh_write()`, and no
  kernel-doc on `rpmh_tx_done()`. Not rewritten. Rechecked 2026-11-07:
  still v1 only, no 7.2-friendly update.
* drm/msm/dp failed-enable teardown — patchwork
  `20261104072048.3486286-1-burke.cates@gmail.com` (Burke Cates).
  Fixes 7.4-rc MST commit `1bda647ce61b` (`msm_dp_display_unprepare`
  calling `msm_dp_ctrl_off_link` without `power_on`). linux-7.2 has no
  `msm_dp_display_unprepare`; disable already gates on `power_on`. Not
  imported (would need the MST split).
* a6xx GMU hibernation restore — patchwork
  `20261103-b4-drm-msm-a6xx-rsc-restore-hibernation-v1-1-3250fd8eefb6@oss.qualcomm.com`
  (Abel Vesa). RFC, experimental hibernation. Excluded.
* DP Type-C reconnect v2 2/3 — patchwork series `1208234`
  `20261111104434.2222182-3-naidu.nama@oss.qualcomm.com` (Saurabh
  Anand). Removes `force_link_train` from
  `msm_dp_ctrl_prepare_stream_on()`. linux-7.2 has no
  `msm_dp_ctrl_prepare_stream_on`; `force_link_train` is still a
  live argument of `msm_dp_ctrl_on_stream()` /
  `msm_dp_display_enable()`. Not rewritten.
* DP Type-C reconnect v2 3/3 — patchwork series `1208234`
  `20261111104434.2222182-4-naidu.nama@oss.qualcomm.com` (Saurabh
  Anand). Threads `bool plugged` through `msm_dp_ctrl_on_link(
  ctrl, panel, plugged)` and `prepare_link`. linux-7.2
  `msm_dp_ctrl_on_link` takes only `msm_dp_ctrl *` (panel is
  already on the ctrl private data) and has no `prepare_link`.
  The two `msm_dp_aux_is_link_connected` abort sites exist, but
  adapting the post-7.2 signatures is not a context-only tweak.
  Not rewritten. Recheck if 7.2 grows that API.

## Config

Base: ROCKNIX `linux/linux.aarch64.conf`. Our changes are made by `scripts/build-kernel.sh`
with `scripts/config`, then `make olddefconfig`:

| Option | Value | Why |
|---|---|---|
| `INITRAMFS_SOURCE` | `""` | the real initramfs comes from mkinitcpio |
| `LOCALVERSION` / `LOCALVERSION_AUTO` | `-thor-omarchy` / off | release `7.2.0-thor-omarchy+` |
| `DEFAULT_HOSTNAME` | `omarchy-thor` | |
| `IKCONFIG`, `IKCONFIG_PROC` | y | `/proc/config.gz` for debugging |
| `RD_ZSTD`, `RD_GZIP` | y | mkinitcpio zstd initramfs |
| `EFI`, `EFI_STUB`, `EFI_GENERIC_STUB` | y | the UKI's systemd-stub starts the kernel's EFI stub (stock "UEFI" boot mode, see `docs/BOOT.md`) |
| `EFI_CAPSULE_LOADER` | **off** (was m) | AYN's U-Boot applies capsules to internal UFS (`uefi_a`); Linux must never stage one |
| `EFI_BOOTLOADER_CONTROL`, `EFI_TEST` | off | no EFI variable writes from Linux |
| `QCOM_QSEECOM_UEFISECAPP` | **off** (was y) | TrustZone-backed EFI variable store (writes go to internal storage on Qualcomm laptops) |
| `FW_LOADER_COMPRESS`, `_ZSTD`, `_XZ` | y | Arch `linux-firmware` ships `*.zst` files |
| `NFT_*`, `NETFILTER_XT_*`, `IP_NF_*`, `IP6_NF_*` (list in the script) | m | Omarchy enables `ufw` (iptables-nft) |

DTBs are built with `DTC_FLAGS=-@` (keeps `__symbols__`, as Thorch's kernel build does).

`config-7.2.0-thor-omarchy+` is the full resolved `.config` of the kernel in images a and b,
kept for reference and for diffing. The build does not read it. Image c differs by the four
EFI-safety rows above (`build-kernel.sh` fails if they are not applied).
