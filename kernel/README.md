# Kernel

**There are no kernel patches of our own.** The kernel is mainline Linux 7.2 plus the
ROCKNIX SM8550 patch set and device trees from ROCKNIX tag `20261001`
(`c445081a59518f37d9776e5412dd7b14910696f7`). `scripts/build-kernel.sh` applies them in
this order (sorted by name within each directory):

1. `packages/linux/patches/7.2/*.patch`
2. `packages/linux/patches/mainline/*.patch`
3. `patches/linux/*.patch` (SM8550 device patches)
4. `linux/dts/` copied over `arch/arm64/boot/dts/`

The paths are relative to the ROCKNIX SM8550 tree that `scripts/fetch-inputs.sh` imports
with Thorch's `scripts/sync-rocknix-sources.sh --ref <ROCKNIX_COMMIT>`. All of these
are GPL-2.0 and are fetched, not stored here.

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
