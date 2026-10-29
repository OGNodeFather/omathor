# Kernel

The kernel is mainline Linux 7.2 plus the ROCKNIX SM8550 patch set and device
trees from ROCKNIX tag `20261001` (`c445081a59518f37d9776e5412dd7b14910696f7`),
then omathor's own backports. `scripts/build-kernel.sh` applies them in this
order (sorted by name within each directory):

1. `packages/linux/patches/7.2/*.patch`
2. `packages/linux/patches/mainline/*.patch`
3. `patches/linux/*.patch` (SM8550 device patches)
4. `kernel/patches/*.patch` (omathor backports, stored here, applied last)
5. `linux/dts/` copied over `arch/arm64/boot/dts/`
6. `kernel/dts-patches/*.patch` (after the rsync, so it cannot overwrite them)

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
