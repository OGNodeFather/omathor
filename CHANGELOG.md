# Changelog

All notable omathor changes. Package version is `omarchy-thor`
`pkgver-pkgrel`. **This branch is an experimental draft:** `2026.10.23-47`,
kernel identity `7.2.0-thor-omarchy-adsp-test+` (linux-7.2 + ROCKNIX
SM8550 tag `20261001` / `c445081a59518f37d9776e5412dd7b14910696f7` +
quilt 0001–0024 from main plus 0050–0053). Main stays `2026.10.23-43` /
`7.2.0-thor-omarchy+`.

**EXPERIMENTAL / UNTESTED.** Do not merge. SD-card test kernel only.

**SD-only.** This release does not touch ABL, OpenABL, the stock
bootloader, or UFS. Lid-close still locks (`HandleLidSwitch*=ignore`;
Hyprland `omarchy-system-lid-close`). There is no auto-login after the
placeholder password is changed.

Draft PRs **#60** (experimental s2idle), **#63** (experimental audio),
and **#65** (experimental s2idle+SoundWire/GPU) are **not** in this
branch and must not be merged. This branch does not rewrite those PRs
or their branches.

There was no previous git tag or `CHANGELOG.md`. Items already on `main`
since the Omarchy 4.5.0-3 pin (`#48`, pkgrel 42) are listed under
"Already on main" so a Thor image built from this tag includes them.

---

## 2026.10.23-47 — EXPERIMENTAL / UNTESTED — 2026-12-05

**DRAFT. Do not merge.** Separate SD-card test kernel for Qualcomm
SoundWire ADSP-recovery series 1230278 v1. `omarchy-thor` **pkgrel 43 →
47**. `LOCALVERSION=-thor-omarchy-adsp-test` → `uname -r`
`7.2.0-thor-omarchy-adsp-test+`. Quilt **0001–0024** from main (0014
SoundWire clock-stop kept) plus **0050–0053** (numbers chosen so this
does not collide with experimental branches' 0025–0049).

Patchwork: https://patchwork.kernel.org/series/1230278/ (Ajay Kumar
Nandam / Ravi Hothi, posted 2026-12-03). Cover Message-ID
`20261203-ak-gt-soundwire-qcom-mmrole-rework-v1-0-046ce68c8b0e@oss.qualcomm.com`.
**Upstream v1, under review, untested on SM8550 / Thor.** Fetched from
lore (patchwork serves Anubis). Original authorship / Signed-off-by
kept.

| Quilt | What | msgid | Adaptation |
|---|---|---|---|
| 0050 | don't touch controller registers once the iface clock provider is gone | `…-v1-1-046ce68c8b0e@oss.qualcomm.com` | 7.2 has no `mm_role`; live-clock check still at the start of resume/suspend. 0014 kept. |
| 0051 | disable runtime PM and only drop hclk if it is still active on unbind | `…-v1-2-046ce68c8b0e@oss.qualcomm.com` | 7.2 `qcom_swrm_remove` has no dependent-role path; same PM/clock balance on the only path. |
| 0052 | dispose `of_irq_get()` mappings on probe failure / unbind | `…-v1-3-046ce68c8b0e@oss.qualcomm.com` | helper before `qcom_swrm_probe` (no `qcom_swrm_multi_master_setup`). |
| 0053 | re-bind a codec/amp that stayed attached across controller re-probe | `…-v1-4-046ce68c8b0e@oss.qualcomm.com` | same helper + probe insert; 7.2 already has the SCP/FIFO helpers. |

**Not imported:** Birk Skyum Dec 2 rebind/IRQ-trigger series
(`20261201-qcom-soundwire-rebind-fixes-v1-1-6c31d05f15b3@pm.me`). Owner
chose only the Qualcomm series. 7.2 still requests the controller IRQ
with `IRQF_TRIGGER_RISING`. If re-probe fails with an IRQ type
mismatch, that complementary patch is the next thing to try — not
folded in here.

**0014 is not dropped.** It still decides clock-stop at runtime-suspend
time. 0050 layers the live-clock skip in front of that path.

### Build-verified (this environment; not Thor hardware)

`aarch64-linux-gnu-gcc` 13.3.0. `scripts/build-kernel.sh` on linux-7.2
tarball `f9fef3d14c0d…9402b3` + ROCKNIX SM8550 `c445081a` + omathor
0001–0024 + **0050–0053** + dts-patches 0001–0002.

- omathor 0001–0024, **0050–0053**, and both dts-patches: `git apply
  --whitespace=nowarn` **clean, no fuzz**. ROCKNIX C patches: mix of
  `git apply` and existing fuzz fallback (unchanged).
- **KERNEL BUILD OK** `7.2.0-thor-omarchy-adsp-test+`
- `Image` 33044992 bytes (ARM64 boot Image)
- Thor DTB `qcs8550-ayn-thor.dtb` 194836 bytes (unchanged; no DTS
  change in this series)
- `drivers/soundwire/qcom.o` 152160; `soundwire-qcom.ko` (unstripped
  177232, staged 42496); `CONFIG_SOUNDWIRE_QCOM=m`. **No new compiler
  warnings** on `drivers/soundwire`.
- No SD image in this environment.

## 2026.10.23-43 — 2026-11-23

Tag: `v2026.10.23-43`. Quilt series on `main`: **0001–0024**.
`omarchy-thor` **pkgrel 42 → 43** (single bump for the release).

**Everything below is untested on Thor hardware** unless a line says
otherwise. This tree has never been booted on a Thor.

### Kernel (this release)

#### 0019 — ath12k: don't advertise EHT-MCS15 unless we support it (`#59`)

- Quilt: `kernel/patches/0019-wifi-ath12k-dont-advertise-EHT-MCS15-to-firmware-unless-we-support-it.patch`
- Upstream: [`83d689bbe8f90ce39961bcc3a64f2ca2ec184019`](https://git.kernel.org/linus/83d689bbe8f90ce39961bcc3a64f2ca2ec184019) (Baochen Qiang; merged via 7.4-rc3)
- Link: https://patch.msgid.link/20261029-ath12k-mcs15-v1-1-3bcfab101f00@oss.qualcomm.com
- Bugzilla: https://bugzilla.kernel.org/show_bug.cgi?id=222136
- Intersects the peer's EHT-MCS15 PHY bits with our own before the WMI
  peer assoc command, so WCN7850 firmware rate control cannot pick MCS15
  (TX abort / multi-minute stall against Wi-Fi 7 APs that advertise it).
- **Untested on Thor hardware.**

#### 0020 — UCSI: set `ucsi->connector` before enabling notifications (`#61`)

- Quilt: `kernel/patches/0020-usb-typec-ucsi-Set-ucsi-connector-before-enabling-notifications.patch`
- Upstream: [`5b4b83c2ffe8740f6f3e54ea4d4962a62c063ef1`](https://git.kernel.org/linus/5b4b83c2ffe8740f6f3e54ea4d4962a62c063ef1) (Uttkarsh Aggarwal; merged via usb-7.3-rc4, 2026-11-17)
- Link: https://patch.msgid.link/20260929092939.1806907-1-uttkarsh.aggarwal@oss.qualcomm.com
- Assigns the connector array before `UCSI_SET_NOTIFICATION_ENABLE` and
  clears it on the unregister error path, so a USB-C plug/unplug during
  init cannot NULL-deref.
- Does not overlap 0016 (alt-mode mux).
- **Untested on Thor hardware.**

#### 0021–0023 — qcom_battmgr SM8350/SM8550 units, acks, signed temperature

Patchwork series: https://patchwork.kernel.org/series/1215491/
(Alexandru Andrieș; v1; cover
`20261119-upstream-qcom-battmgr-fixes-v1-v1-0-ca83700c08c1@gmail.com`).
Applied in series order with original authorship / `Fixes` / `Cc: stable`
/ lore Link tags. Hunk line numbers only.

- **0021** `kernel/patches/0021-power-supply-qcom_battmgr-set-mAh-unit-for-SM8350-and-SM8550.patch`
  — set `battmgr->unit = QCOM_BATTMGR_UNIT_mAh` on the SM8350/SM8550
  probe path so `charge_full` / `charge_full_design` work (no more
  `-ENODATA`).
  Lore: https://lore.kernel.org/r/20261119-upstream-qcom-battmgr-fixes-v1-v1-1-ca83700c08c1@gmail.com
- **0022** `kernel/patches/0022-power-supply-qcom_battmgr-complete-ack-on-callback-payload-errors.patch`
  — complete `&battmgr->ack` with `-ENODATA` on odd/short payloads
  instead of stalling 1s with `-ETIMEDOUT` (uevent abort).
  Lore: https://lore.kernel.org/r/20261119-upstream-qcom-battmgr-fixes-v1-v1-2-ca83700c08c1@gmail.com
- **0023** `kernel/patches/0023-power-supply-qcom_battmgr-fix-negative-temperature-values.patch`
  — signed battery temperature (`int` + `s32` cast) so sub-zero readings
  do not wrap.
  Lore: https://lore.kernel.org/r/20261119-upstream-qcom-battmgr-fixes-v1-v1-3-ca83700c08c1@gmail.com
- **Untested on Thor hardware.** Series author tested 0021/0022 on
  Xiaomi MIX 4 (SM8350), not SM8550 / Thor.

#### 0024 — Bluetooth: hci_serdev stop TX worker before flush

- Quilt: `kernel/patches/0024-Bluetooth-hci_serdev-serialize-flush-with-transmit-work.patch`
- Upstream: [`ee43bade37c4578b52a76cf0cdb199d3c0019506`](https://git.kernel.org/linus/ee43bade37c4578b52a76cf0cdb199d3c0019506) (Zhao Li)
- Lore: https://lore.kernel.org/r/20261116080538.66575-1-enderaoelyther@gmail.com
- `Cc: stable@vger.kernel.org # needs adjustments for <= 7.4`
- Stops `write_work` before `hci_uart_flush()` frees `hu->tx_skb`
  (use-after-free / double-free).
- **7.2 adaptation (noted in the patch header):** keep linux-7.2's
  always-`serdev_device_write_flush()` / `proto->flush` only if
  `HCI_UART_PROTO_READY` control flow; wrap it with the upstream
  disable-worker / hold `HCI_UART_SENDING` / re-enable + replay wakeup
  sequence. Later trees early-return before the serdev flush when the
  proto is not ready.
- **Untested on Thor hardware.**

### Already on main since pkgrel 42 (no previous changelog)

These landed on `main` after `#48` (Omarchy 4.5.0-3 pin) and were not
logged in a release notes file. They are in this tag.

#### Kernel

- **0018 / `#54`** — `usb: dwc3: Notify the glue of role changes from the mode-switch work`
  ([patchwork `20261111090122.134-1-tvlad744@gmail.com`](https://patchwork.kernel.org/project/linux-arm-msm/patch/20261111090122.134-1-tvlad744@gmail.com/),
  Vladyslav Tymoshchuk, v3). Moves glue `pre_set_role()` onto freezable
  `drd_work` so UCSI unplug in s2idle cannot poke QSCRATCH with clocks
  gated (SoC reset). **Untested on Thor hardware.**

#### Controller guide and remap (userspace)

- **`#56`** — Size the controller guide to each output's real logical
  geometry (odd-transform swap; bind the layer surface to the named
  monitor). **Untested on Thor hardware.**
- **`#50`** — Back is `XF86Back` on desktop, nothing in gamepad.
  **Untested on Thor hardware.**
- **`#51`** — `controls.json` remaps as diffs from stock.
  **Untested on Thor hardware.**
- **`#53`** — GTK4 `thor-controls` remap app matching the mockup.
  **Untested on Thor hardware.**
- **`#57`** — First-class remap (legend Remap tile, 48dp tabs, Try/Undo
  of only the edited button). **Untested on Thor hardware.**
- **`#58`** — Home-only guide on both screens; named-output bind (never
  focused). Hold-L1 still runs combos, no overlay. **Untested on Thor
  hardware.**

#### Other

- Rebuild `hyprgraphics` / `hyprtoolkit` for Hyprland 0.56 sonames
  (`packages/thor-hypr56/`). **Untested on Thor hardware.**

### Not in this release

- Draft **`#60`** — experimental s2idle suspend image (quilt 0025–0038 on
  that branch, `LOCALVERSION=-thor-omarchy-s2idle`, sleep enabled).
  **Do not merge.**
- Draft **`#63`** — experimental audio/ADSP test image (quilt 0025–0031,
  `LOCALVERSION=-thor-omarchy-audio`, `pkgrel=45`). **Do not merge.**
- Draft **`#65`** — experimental s2idle + SoundWire/GPU test image
  (quilt 0039–0049, `LOCALVERSION=-thor-omarchy-s2idle-test`,
  `pkgrel=46`). **Do not merge.**
- **This branch** — experimental SoundWire ADSP-recovery test kernel
  (quilt 0050–0053, `LOCALVERSION=-thor-omarchy-adsp-test`,
  `pkgrel=47`). **Do not merge.**

### Quilt series on this tag (0001–0024)

| Quilt | What |
|---|---|
| 0001 | clk qcom alpha-pll Lucid Ole status check |
| 0002 | dispcc-sm8550 knock down display-block resets |
| 0003 | blank DSI panels before dispcc park |
| 0004 | drm/msm/dpu uninit cstate |
| 0005 | a6xx OPP UAF in `a6xx_pm_resume` |
| 0006 | a6xx `pm_runtime_resume_and_get` during resume |
| 0007 | AW88166 start amp once bit-clock runs |
| 0008 | qcs8550-ayn-common PWM fan cooling-maps |
| 0009 | a6xx secondary-rail vote in ARC votes |
| 0010 | a6xx RPMH dependency votes |
| 0011 | drm/msm/dp serialize HPD state updates |
| 0012 | drm/msm/dp don't report link-training success after reinit |
| 0013 | pmic_glink no device access from worker during suspend |
| 0014 | soundwire qcom clock-stop on runtime-suspend |
| 0015 | WCN7850 power-up delay 50→100 ms |
| 0016 | UCSI leave mux to altmode driver for alt-mode partners |
| 0017 | arm-smmu-qcom SM8550 MDSS identity domain |
| 0018 | dwc3 glue role notify from mode-switch work (`#54`) |
| 0019 | ath12k don't advertise EHT-MCS15 (`#59`) |
| 0020 | UCSI connector pointer before notifications (`#61`) |
| 0021 | qcom_battmgr mAh unit for SM8350/SM8550 |
| 0022 | qcom_battmgr complete ack on odd payloads |
| 0023 | qcom_battmgr signed battery temperature |
| 0024 | Bluetooth hci_serdev stop TX worker before flush |

Plus `kernel/dts-patches/0001` (gamepad axis range) and `0002` (lowest GPU OPP).

### Build-verified (this environment; not Thor hardware)

`aarch64-linux-gnu-gcc` 13.3.0. `scripts/fetch-inputs.sh` then
`scripts/build-kernel.sh` on linux-7.2 tarball `f9fef3d14c0d…9402b3` +
ROCKNIX SM8550 `c445081a` + omathor 0001–0024 + dts-patches 0001–0002.

- omathor 0001–0024 and both dts-patches: `git apply --whitespace=nowarn`
  clean (no fuzz). ROCKNIX C patches: mix of `git apply` and existing
  fuzz fallback (unchanged).
- **KERNEL BUILD OK** `7.2.0-thor-omarchy+`
- `Image` 33044992 bytes (ARM64 boot Image)
- Thor DTB `qcs8550-ayn-thor.dtb` 194836 bytes (model "AYN Thor"); also
  the other `qcs8550-*.dtb` from the ROCKNIX dts rsync
- Affected drivers: `ath12k.ko` (mac.o 825976; staged 657560),
  `ucsi.o` 170760 + `ucsi_glink.o` 53960 (`TYPEC_UCSI=y`,
  `UCSI_PMIC_GLINK=y`), `qcom_battmgr.ko` (`BATTERY_QCOM_BATTMGR=m`;
  `qcom_battmgr.o` 83096; staged 23808), `hci_uart.ko` (hci_serdev.o
  89080; unstripped .ko 722544; staged 147360). `BT_HCIUART=m`,
  `SERIAL_DEV_BUS=y`.
- No SD image in this environment. Owner image build:

```sh
export OMATHOR_WORK=$PWD/work OMATHOR_OUT=$PWD/out
bash scripts/fetch-inputs.sh
bash scripts/build-kernel.sh
sudo -E OMATHOR_ACCEPT_UNVERIFIED_BOOTSTRAP=1 bash scripts/build-all.sh
```
