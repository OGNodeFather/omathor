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

**EXPERIMENTAL s2idle + ADSP recovery + ROCKNIX #3636 + SMMU vote
(0025–0038) — do not merge.** From draft #60 (`b0f4b78`). This branch
keeps that series and adds 0039–0049. Base is #60 merged with main
`e418a8b` (TLC #64) locally; #60's branch was not rewritten.
`LOCALVERSION` is `-thor-omarchy-s2idle-test` (uname
`7.2.0-thor-omarchy-s2idle-test`), `pkgrel=46`. Does not include a
qcom_battmgr charge-limit patch (series 1212056 / 1224947); main's
battmgr 0021–0023 are units/acks/signed-temp only. Untested on Thor
hardware.

* `0025-phy-qcom-qmp-usb-Add-PM-suspend-resume-callbacks.patch`
  — patchwork `20261113103111.156476-2-prashanth.k@oss.qualcomm.com`
  (Prashanth K). v2 1/2, cover
  `20261113103111.156476-1-prashanth.k@oss.qualcomm.com`. Under
  review, not merged as of 2026-11-13. System-sleep
  `pm_runtime_force_suspend/resume` on the USB-only QMP PHY, plus
  `pm_ptr()`. Combo (0026) does not depend on this file; both kept
  as one series. Hunk line numbers refreshed for 7.2; no code
  adaptation. `git apply --check` clean. Config `PHY_QCOM_QMP_USB=y`.
* `0026-phy-qcom-qmp-combo-Add-PM-suspend-resume-callbacks.patch`
  — patchwork `20261113103111.156476-3-prashanth.k@oss.qualcomm.com`
  (Prashanth K). v2 2/2. Under review, not merged as of 2026-11-13.
  Same system-sleep ops on the USB3+DP combo PHY, plus
  `guard(mutex)(&qmp->phy_mutex)` in runtime suspend/resume. 7.2
  already has `phy_mutex` / `phy_mode` / `guard(mutex)` in this
  file. Hunk line numbers refreshed; no code adaptation.
  `git apply --check` clean. Thor USB-C is this PHY; config
  `PHY_QCOM_QMP_COMBO=y`.
* `0027-soundwire-qcom-force-runtime-suspend-across-system-sleep.patch`
  — patchwork
  `20261112-qcom-swr-system-sleep-v1-1-a61a83f6475d@oss.qualcomm.com`
  (Gopi Chandra Sekhar Reddy Kanala). v1, under review, not merged
  as of 2026-11-13. One-line `SET_SYSTEM_SLEEP_PM_OPS(
  pm_runtime_force_suspend, pm_runtime_force_resume)`. Hunk line
  numbers refreshed after 0014; no code adaptation.
  `git apply --check` clean. Config `SOUNDWIRE_QCOM=m`.
  Overlaps ROCKNIX PR #3636 `0808` (clock-stop-gated custom
  `swrm_suspend`/`swrm_resume`); 0027 is kept (Qualcomm v1,
  unconditional). Thor already decides clock-stop in 0014.

**LPASS LPI v2 (0033–0034)** — replaces deleted SM8650-only v1 and
local SM8550 LPI one-liners (old quilt 0026/0027 before the rebase
onto main 0021–0024). The common driver now owns
`lpi_pinctrl_pm_ops`. Fetched from lore (not guessed).

* `0033-pinctrl-qcom-lpass-lpi-Move-dev_pm_ops-to-the-common-driver.patch`
  — lore `20261118-lpass-lpi-system-sleep-v2-1-a6ec7f2ba424@oss.qualcomm.com`
  (Gopi Chandra Sekhar Reddy Kanala). v2 1/2, under review as of
  2026-11-18. `EXPORT_GPL_DEV_PM_OPS(lpi_pinctrl_pm_ops)` in
  `pinctrl-lpass-lpi.c`. Dropped the `pinctrl-hawi-lpass-lpi.c` hunk
  (file not in linux-7.2). Remaining SoC drivers apply with fuzz 0.
* `0034-pinctrl-qcom-lpass-lpi-Force-runtime-suspend-on-system-sleep.patch`
  — lore `20261118-lpass-lpi-system-sleep-v2-2-a6ec7f2ba424@oss.qualcomm.com`.
  v2 2/2. One-line `SYSTEM_SLEEP_PM_OPS` on the common ops from 0033.
  Thor `PINCTRL_SM8550_LPASS_LPI=m`.

**ROCKNIX #3636 SM8550 suspend (0035–0036 + dts 0003)** — GPL-2.0.
https://github.com/ROCKNIX/distribution/pull/3636 merged 2026-11-17
(`3255db623bb64cf4fd154309872f958e7dff2e07`, head `a8bb71ad`).

* `0035-ASoC-codecs-lpass-macro-force-runtime-suspend-across-system-sleep.patch`
  — ROCKNIX `0807` (Armada / Pocknix). `SYSTEM_SLEEP_PM_OPS` on
  lpass rx/tx/va/wsa macros. Hunk lines refreshed for 7.2.
* `0036-clk-qcom-gcc-sm8550-let-the-PCIe-0-GDSC-collapse-in-suspend.patch`
  — ROCKNIX `0123` (Jacob Cook). `pcie_0_gdsc` `PWRSTS_RET_ON` →
  `PWRSTS_OFF_ON`. Needs cmdline `pcie_port_pm=force` (replaces
  `pcie_ports=compat`) and `CONFIG_HOTPLUG_PCI_PCIE=y`.

**arm-smmu interconnect vote (0037–0038)** — so Adreno SMMU-500 keeps a
GEM_NOC/DDR vote across s2idle when the GPU data path is idle. Quilt of
patchwork [series 1217230](https://patchwork.kernel.org/series/1217230/)
v4 (Bibek Kumar Patro; cover
`20261120-smmu_interconnect_addition-v4-0-cab8ee8be0b3@oss.qualcomm.com`).
Fetched from lore (not guessed). **v4, under review.** Does **not**
include dt-bindings 01/20 or other-SoC DTS 03–12 / 14–20.

* `0037-iommu-arm-smmu-Add-interconnect-bandwidth-voting-support.patch`
  — series 1217230 v4 02/20
  (`20261120-smmu_interconnect_addition-v4-2-cab8ee8be0b3@oss.qualcomm.com`).
  Optional `devm_of_icc_get(NULL)` + 1 kBps keep-alive vote in
  `arm-smmu` / `arm-smmu-qcom`. Tested-by Val Packett (sm7325-motorola-dubai)
  kept. Code applied verbatim; hunk lines only (probe 2188 vs 2183;
  `qcom_adreno_smmu_500_impl` 655 vs 659). No C adaptation.
  `CONFIG_ARM_SMMU_QCOM=y`, `CONFIG_INTERCONNECT_QCOM_SM8550=y`.
* `0038-arm64-dts-qcom-sm8550-Add-GEM_NOC-interconnect-for-adreno-SMMU.patch`
  — series 1217230 v4 13/20
  (`20261120-smmu_interconnect_addition-v4-13-cab8ee8be0b3@oss.qualcomm.com`).
  `adreno_smmu@3da0000` `MASTER_GPU_TCU` → `SLAVE_EBI1` `TAG_ALWAYS`.
  Also deletes GPU `interconnect-names = "gfx-mem"` (verbatim v4 hunk;
  a6xx does not `of_icc_get("gfx-mem")`). `MASTER_GPU_TCU` is already
  in 7.2 `include/dt-bindings/interconnect/qcom,sm8550-rpmh.h`. Hunk
  lines only (gpu 2863 vs 2898, adreno_smmu 3049 vs 3073).

**EXPERIMENTAL SoundWire clock-stop trio + a6xx 7.4-rc5 + pmic_glink
suspend v2 (0039–0049) — do not merge.** On top of #60's 0025–0038.
0014 (clock-stop-on-runtime-suspend) and 0013 (altmode freezable wq)
are kept. No DT added (UCSI wakeup is `devm_device_init_wakeup`;
battmgr wakeup is capable but off by default). Not imported: battmgr
charge-limit 1224947, DP 1226078, drm/msm/dp v2 1224281.

* `0039-soundwire-qcom-disable-the-interrupt-before-gating-the-clock.patch`
  — mainline `6c067677192f` (Oleg Keri; merged in v7.4-rc5). Disables
  the controller IRQ before gating hclk. Must land with 0040 and 0041;
  never 6c067677 alone. No code adaptation. `git apply --check` clean.
* `0040-soundwire-qcom-re-arm-the-controller-interrupt-after-gating-the-clock.patch`
  — patchwork series 1225037 (Gopi Chandra Sekhar Reddy Kanala). Under
  review. Re-arms the IRQ after clock-stop so headset plug while idle
  is detected. No code adaptation. `git apply --check` clean.
* `0041-soundwire-qcom-wait-for-the-link-to-stop-before-gating-the-clock.patch`
  — patchwork series 1226031 v2 (Luke Macken). Under review. Waits for
  the frame generator to stop before cutting the clock (silent speakers).
  7.2 already has `SWRM_REG_FRAME_GEN_ENABLED` / `ctrl->reg_layout`.
  No code adaptation. `git apply --check` clean.
* `0042-drm-msm-a6xx-Reset-preemption-records-across-suspend.patch`
  — mainline `034b2e10481f` (Akhil P Oommen; v7.4-rc5). Resets
  preemption records across suspend. `a8xx_preempt.c` is in this 7.2
  tree; hunk kept. Not a duplicate of 0005/0006. `git apply --check`
  clean.
* `0043-drm-msm-a6xx-Fix-GMU-shutdown-idle-check.patch`
  — mainline `575c09d24b6b` (Jie Zhang; v7.4-rc5). Uses
  `CXGXCPUBUSYIGNAHB` and a 100ms timeout. `git apply --check` clean.
* `0044-drm-msm-a6xx-Fix-stale-boot-up-BW-vote.patch`
  — mainline `0989920b0904` (Jie Zhang; v7.4-rc5). Drops the stale
  boot bandwidth vote when the GMU scales BW. Skipped unrequested
  7.4-rc5 adreno commits `5933d231` (BX vote index) and `1c3ce33b`
  (CLX enable). `git apply --check` clean.
* `0045-usb-typec-ucsi_glink-Handle-a-remote-restart.patch` through
  `0049-power-supply-qcom_battmgr-Make-charger-wakeup-capable.patch`
  — pmic_glink suspend series v2, patchwork 1225741 (Vladyslav
  Tymoshchuk; 5 patches; under review; tested upstream on SM8750
  only). 0049 probe context adapted (no charge-limit `if (ret)` in
  7.2). No DT. `git apply --check` clean.

**ADSP recovery group (0028–0032)** — so the sound card can rebind after
an ADSP crash/restart. Fetched from git.kernel.org / lore mboxes (not
guessed). `git apply --check` and `quilt push --fuzz=0` clean on
linux-7.2 + ROCKNIX SM8550 20261001 + omathor 0001–0027. Does **not**
include qcom_battmgr charge-limit series 1212056 (main's 0021–0023
are units/acks/signed-temp).

* `0028-ASoC-soc-core-copy-the-DAI-link-names-into-the-card.patch`
  — mainline `33a130f6ed8c75ed59b12889a417a57fb80d0abf` (sound-7.4-rc3,
  Tyler Baker). Copies DAI names onto the card device so they survive
  component unbind. Hunk line numbers only; no code adaptation.
* `0029-ASoC-qcom-q6apm-Wait-for-SPF-to-be-ready-before-registering.patch`
  — patchwork series 1211656 1/3
  (`20261115032027.414953-2-shengchao.guo@oss.qualcomm.com`, Shawn Guo).
  v1, under review. Polls GET_SPF_STATE with a 100 ms timeout before
  `snd_soc_register_component`. 7.2 adaptation: omitted
  `audioreach_gpr_dest_domain()` (not in 7.2);
  `audioreach_alloc_apm_cmd_pkt()` already sets `GPR_DOMAIN_ID_ADSP`.
* `0030-ASoC-qcom-q6dsp-lpass-clocks-Restore-clocks-after-a-DSP-restart.patch`
  — series 1211656 2/3
  (`20261115032027.414953-3-shengchao.guo@oss.qualcomm.com`). v1.
  `q6dsp_clock_dsp_down/up` plus mutex. No code adaptation.
* `0031-ASoC-qcom-q6prm-Keep-the-clock-controller-across-DSP-restarts.patch`
  — series 1211656 3/3
  (`20261115032027.414953-4-shengchao.guo@oss.qualcomm.com`). v1.
  Keeps the LPASS clock controller under the remoteproc platform
  device. Context refreshed: 7.2 `prm_probe` still uses
  `devm_kzalloc()`, not `devm_kzalloc_obj()`.
* `0032-remoteproc-qcom-pas-Request-stop-before-tearing-down-GLINK-and-SMD.patch`
  — patchwork series 1206290
  (`20261109175752.793130-1-jure.rebernik@luxonis.com`, Jure Rebernik).
  v1, under review, Cc: stable. Adds a `stop_subdev` so
  `qcom_q6v5_request_stop()` runs while GLINK/SMD are still up.
  Context refreshed: linux-7.2.0 has no `pas->bam_dmux`. Touches
  `drivers/remoteproc/qcom_q6v5_pas.c`.

Dropped (ROCKNIX #3636 / LPI v1, with reason):

* SM8650 LPI v1 and local SM8550 LPI one-liners (old quilt 0026/0027
  before rebase onto main) — superseded by Qualcomm v2 0033+0034 which
  put `SYSTEM_SLEEP_PM_OPS` in the common LPI driver. 0026/0027 are now
  qmp-combo and SoundWire.
* ROCKNIX `0808` SoundWire force-suspend — overlaps 0027. 0808 is
  clock-stop-gated (`swrm_suspend`/`swrm_resume` + `sleep_suspended`);
  0027 is Qualcomm v1 unconditional `SET_SYSTEM_SLEEP_PM_OPS`. Thor
  already evaluates clock-stop in 0014. Kept 0027.
* ROCKNIX `pinctrl-hawi-lpass-lpi.c` hunk of v2 1/2 — file not in 7.2.
* ROCKNIX `1030` UFS lane-clock APIs — owner: no UFS changes.
* ROCKNIX PCIe `wake-gpios` ACTIVE_LOW — 7.3 PCI core arms WAKE# as a
  level IRQ; 7.2 does not need the polarity flip.
* ROCKNIX crypto-node disable — 7.3 interconnect `sync_state` / QCE
  BROKEN; 7.2 still has the driver and does not hold INT_MAX that way.
* ROCKNIX geni UART IRQ mask (ROCKNIX `0037`, not omathor 0037),
  rsinput resume (`1006`), Pocket EVO fan tach, AYANEO pocket dts,
  `HandlePowerKey=suspend` / `suspendmode mem` — not Thor / would
  change lid-close lock or power policy. Lid-close stays
  `HandleLidSwitch=ignore` + Hyprland lock.
* patchwork series 1217230 v4 **01/20** (dt-bindings `interconnects`
  on `arm,smmu-v2`) — schema-only; driver compiles without it. Not
  requested.
* patchwork series 1217230 v4 **03–12** and **14–20** — other SoC
  `*.dtsi` Adreno SMMU votes (sm8150 through x1e80100). Thor is
  SM8550; only 13/20 is needed.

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
| `LOCALVERSION` / `LOCALVERSION_AUTO` | `-thor-omarchy-s2idle-test` / off | **EXPERIMENTAL** release `7.2.0-thor-omarchy-s2idle-test` (main stays `-thor-omarchy`; #60 is `-thor-omarchy-s2idle`; #63 is `-thor-omarchy-audio`) |
| `HOTPLUG_PCI_PCIE` | y (was unset) | ROCKNIX #3636: pcieport binds under ACPI so `pcie_port_pm=force` can take the Wi-Fi link down |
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
