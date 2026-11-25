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

WCN7850 EHT-MCS15 TX abort (linux-7.2 + ROCKNIX SM8550 20261001 +
0001-0018; hunk line numbers only — no code adaptation; untested on
Thor hardware):

* `0019-wifi-ath12k-dont-advertise-EHT-MCS15-to-firmware-unless-we-support-it.patch`
  — mainline `83d689bbe8f90ce39961bcc3a64f2ca2ec184019` (Baochen Qiang;
  merged via 7.4-rc3). Intersects the peer's EHT-MCS15 PHY capability
  bits with our own before the WMI peer assoc command, so firmware
  rate control cannot pick MCS15 on chips that cannot transmit it
  (WCN7850). Kernel bugzilla 222136: upload stalls for minutes on
  Wi-Fi 7 APs that advertise MCS15. Upstream hunks 3359 / 3409;
  ROCKNIX `0501` MAC-from-serial shifts them to 3445 / 3495. Thor
  `pcieport0` `wifi@0` is `pci17cb,1107` / WCN7850; config
  `ATH12K=m`. `git apply --check` clean. arm64
  `drivers/net/wireless/ath/ath12k/*.o` compile-tested with the repo
  config.

UCSI connector pointer before notifications (linux-7.2 + ROCKNIX
SM8550 20261001 + 0001-0019; hunk line numbers only — no code
adaptation; untested on Thor hardware):

* `0020-usb-typec-ucsi-Set-ucsi-connector-before-enabling-notifications.patch`
  — mainline `5b4b83c2ffe8740f6f3e54ea4d4962a62c063ef1` (Uttkarsh
  Aggarwal; merged via usb-7.3-rc4, 2026-11-17). Sets
  `ucsi->connector` after ports are registered and before
  `UCSI_SET_NOTIFICATION_ENABLE`, and clears it on the
  `err_unregister` path, so a connector-change IRQ during init cannot
  dereference NULL. Numbered **0020** after 0019 (ath12k). Does not
  overlap 0016 (`ucsi_partner_change` at 1356). Upstream hunks 2134 /
  2141 / 2155; this tree 2122 / 2129 / 2143. Thor
  `qcs8550-ayn-common.dtsi` is `qcom,sm8550-pmic-glink` UCSI; config
  `TYPEC_UCSI=y`, `UCSI_PMIC_GLINK=y`. `git apply --check` clean.
  arm64 `drivers/usb/typec/ucsi/*.o` compile-tested with the repo
  config.

qcom_battmgr SM8350/SM8550 units, acks, and signed temperature
(linux-7.2 + ROCKNIX SM8550 20261001 + 0001-0020; hunk line numbers
only — no code adaptation; untested on Thor hardware):

* `0021-power-supply-qcom_battmgr-set-mAh-unit-for-SM8350-and-SM8550.patch`
  — patchwork series `1215491` 1/3 (Alexandru Andrieș; v1). Sets
  `battmgr->unit = QCOM_BATTMGR_UNIT_mAh` on the SM8350/SM8550 probe
  path so `charge_full` / `charge_full_design` stop returning
  `-ENODATA`. Upstream hunk 1717; this tree 1690.
* `0022-power-supply-qcom_battmgr-complete-ack-on-callback-payload-errors.patch`
  — series 1215491 2/3. Completes `&battmgr->ack` with `-ENODATA` on
  odd/short payloads instead of stalling 1s with `-ETIMEDOUT`.
* `0023-power-supply-qcom_battmgr-fix-negative-temperature-values.patch`
  — series 1215491 3/3. `status.temperature` and the SC8280XP convert
  helper are signed; SM8350 `BATT_TEMP` is cast to `s32` before
  dividing. Fetched from lore (cover
  `20261119-upstream-qcom-battmgr-fixes-v1-v1-0-ca83700c08c1@gmail.com`).
  Thor `qcom,sm8550-pmic-glink`; config `BATTERY_QCOM_BATTMGR=m`. `git apply
  --check` clean.

Bluetooth hci_serdev flush vs TX worker (linux-7.2 + ROCKNIX SM8550
20261001 + 0001-0023; 7.2 control-flow kept; untested on Thor
hardware):

* `0024-Bluetooth-hci_serdev-serialize-flush-with-transmit-work.patch`
  — mainline `ee43bade37c4578b52a76cf0cdb199d3c0019506` (Zhao Li;
  `Cc: stable` "needs adjustments for <= 7.4"). Stops `write_work`
  before `hci_uart_flush()` frees `hu->tx_skb` (UAF / double-free).
  7.2 always `serdev_device_write_flush()`s and only gates
  `proto->flush` on `HCI_UART_PROTO_READY`; later trees early-return
  before the serdev flush. Adaptation: wrap the 7.2 body with
  `disable_work_sync` / hold `HCI_UART_SENDING` / `enable_work` +
  replay `TX_WAKEUP`. Thor `uart14` `qcom,wcn7850-bt`; config
  `BT_HCIUART=m`. `git apply --check` clean.

**EXPERIMENTAL audio ADSP / mixer / 24-bit / q6apm-dai / SoundWire
(0025–0031) — do not merge.** Separate from draft #60 (s2idle). Based
on main `fbd7d52` (tag `v2026.10.23-43`, pkgrel 43, quilt 0001–0024).
`LOCALVERSION` is `-thor-omarchy-audio` (uname `7.2.0-thor-omarchy-audio+`).
Package **pkgrel=45** (main 43, #60 uses 44). SD-only; no ABL / OpenABL
/ bootloader / UFS changes; lid-close still locks; no auto-login; no
suspend changes from #60. Untested on Thor hardware.

* `0025-ASoC-qcom-q6dsp-lpass-clocks-Set-driver-data-before-registering-clocks.patch`
  — mainline `bd6e011c8121c909daf51c78b56bb3bf7f467889` (yzddMr6;
  merged via 7.4-rc4; fetched from git.kernel.org). Sets q6dsp clock
  driver data before registering clocks so LPASS LPI pinctrl deferred
  probe cannot NULL-deref `clk_vote_q6dsp_block`. Same code; `git apply
  --check` clean. `PINCTRL_SM8550_LPASS_LPI=m`,
  `SND_SOC_QDSP6_PRM_LPASS_CLOCKS=m`.
* `0026-ASoC-qcom-audioreach-use-a-32-bit-container-for-S24_LE-PCM.patch`
  — mainline `feb416ba626e95b12fc238587f8fee93cae66c9c` (Marc Herrero;
  merged via 7.4-rc4). `bits_per_sample = 32` for 24-bit PCM so S24_LE
  does not crash the ADSP. **7.2 hunk-context only:**
  `audioreach_pcm_set_media_format` still `memcpy`s `channel_mapping`
  (7.4 converted that to a logical-mapping loop). Same fix code.
  `SND_SOC_QDSP6_APM_DAI=m`.
* `0027-ASoC-qcom-audioreach-only-disconnect-the-route-a-mixer-control-owns.patch`
  — mainline `562b2cc2aa88e039790248b5f1014c4850a7e528` (Marc Herrero;
  merged via 7.4-rc4). Mixer put only clears the FE↔BE link that
  control owns, so alsactl restore / UCM cannot drop DP or headphone
  audio. Same code; `git apply --check` clean (hunk at 1116, offset
  -124). Touches `sound/soc/qcom/qdsp6/topology.c`.
* `0028-ASoC-qcom-q6apm-dai-queue-playback-buffers-only-while-the-graph-runs.patch`
  — lore v1 1/2 (Perry Dale; Message-ID
  `LV5PR84MB40260AD8BB8842BA97269B9DA7782@LV5PR84MB4026.NAMPRD84.PROD.OUTLOOK.COM`).
  Patchwork Anubis-blocked; fetched from lore mbox, not guessed. Bounds
  `q6apm_dai_ack()` writes after trigger stop so the ADSP does not run
  out of GPR/glink slots. v1, under review, `Cc: stable`. Same code;
  `git apply --check` clean.
* `0029-ASoC-qcom-q6apm-dai-keep-a-playback-stream-running-across-a-PCM-reset.patch`
  — lore v1 2/2 (depends on 0028; Message-ID
  `LV5PR84MB4026E23CD27421FEF1D8B373A7782@LV5PR84MB4026.NAMPRD84.PROD.OUTLOOK.COM`).
  Carries a running stream across `SNDRV_PCM_IOCTL_RESET`. v1, under
  review, not for stable. 7.2 already has
  `scoped_guard(pcm_stream_lock_irqsave)`,
  `snd_pcm_period_elapsed_under_stream_lock`, and
  `guard(pcm_stream_lock_irq)`. Same code; `git apply --check` clean.
* `0030-soundwire-qcom-always-set-master-port_params.num.patch`
  — lore v1 1/4 of patchwork series 1221942 (Srinivas Kandagatla;
  Message-ID `20261125103825.936939-2-srinivas.kandagatla@oss.qualcomm.com`).
  Always set master `port_params.num` / flow / data mode; skip the
  DPn_BLOCK_CTRL_1 write when word-length is `0xff` so the driver does
  not write `bps - 1 = 0xffffffff` past the DPn register range.
  v1, under review, not yet applied, `Cc: stable`. **Minimal 7.2
  context:** keep `ctrl->reg_write` (no `qcom_swrm_port_reg_write`
  from the skipped multi-master patches 3/4–4/4). Same fix code.
* `0031-soundwire-qcom-skip-offset2-write-when-unset.patch`
  — lore v1 2/4 of series 1221942 (Ravi Hothi, posted by Srinivas
  Kandagatla; Message-ID
  `20261125103825.936939-3-srinivas.kandagatla@oss.qualcomm.com`).
  Skip programming offset2 when the DT value is `0xff`
  (`SWR_INVALID_PARAM`). `sm8550.dtsi` uses `0xff` on many ports.
  v1, under review, not yet applied, `Cc: stable`. **Minimal 7.2
  context:** trailing `ctrl->reg_write`. Same fix code. Skip 3/4 and
  4/4 (multi-master only).

Build-verified (this environment; **not Thor hardware**):
`aarch64-linux-gnu-gcc` 13.3.0. `scripts/fetch-inputs.sh` then
`scripts/build-kernel.sh` on linux-7.2 tarball `f9fef3d14c0d…9402b3` +
ROCKNIX SM8550 `c445081a` + omathor 0001–0031 + dts-patches 0001–0002.
omathor 0001–0031 and both dts-patches: `git apply --whitespace=nowarn`
clean (no fuzz). **KERNEL BUILD OK** `7.2.0-thor-omarchy-audio+`.
`Image` 33044992 bytes; Thor DTB `qcs8550-ayn-thor.dtb` 194836 bytes
(model "AYN Thor"). Affected objects: `q6apm-dai.o` 101816 /
`q6apm-dai.ko` (staged 24152; `q6apm_dai_queue_playback`,
`q6apm_dai_ioctl`), `q6dsp-lpass-clocks.o` 23680 (in
`snd-q6dsp-common.ko`, staged 54880), `audioreach.o` 87864 and
`topology.o` 74760 (in `snd-q6apm.ko`, staged 59320),
`drivers/soundwire/qcom.o` 147384 / `soundwire-qcom.ko` (unstripped
172440, staged 41264; `CONFIG_SOUNDWIRE_QCOM=m`; no new compiler
warnings on `qcom.c`).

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

## Config

Base: ROCKNIX `linux/linux.aarch64.conf`. Our changes are made by `scripts/build-kernel.sh`
with `scripts/config`, then `make olddefconfig`:

| Option | Value | Why |
|---|---|---|
| `INITRAMFS_SOURCE` | `""` | the real initramfs comes from mkinitcpio |
| `LOCALVERSION` / `LOCALVERSION_AUTO` | `-thor-omarchy-audio` / off | **EXPERIMENTAL** release `7.2.0-thor-omarchy-audio+` (main stays `-thor-omarchy`) |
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
