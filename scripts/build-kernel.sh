#!/usr/bin/env bash
# Build the Thor kernel from ROCKNIX's SM8550 recipe (ROCKNIX tag 20261001 = c445081a59518f37d9776e5412dd7b14910696f7)
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/env.sh"
RK=$ROCKNIX_SM8550_DIR   # synced by scripts/fetch-inputs.sh (Thorch sync-rocknix-sources.sh --ref $ROCKNIX_COMMIT)
SRC=$B/kernel-src; OUT=$B/kernel-out
TARBALL=$B/dl/linux-$LINUX_VERSION.tar.xz
echo "$LINUX_SHA256  $TARBALL" | sha256sum -c -
if [ "${1:-}" != "--reconfig" ]; then   # --reconfig: reuse patched tree, redo config + incremental build
rm -rf "$SRC" "$OUT"; mkdir -p "$SRC" "$OUT"
tar -xf "$TARBALL" --strip-components=1 -C "$SRC"
cd "$SRC"; git init -q; git add -A >/dev/null; git -c user.email=b@b -c user.name=b commit -qm base
# ROCKNIX SM8550 patch stack (C and SoC dtsi). Board DTS is copied next.
for d in "$RK/packages/linux/patches/7.2" "$RK/packages/linux/patches/mainline" "$RK/patches/linux"; do
  for p in $(find "$d" -maxdepth 1 -name '*.patch' | LC_ALL=C sort); do
    if git apply --check --whitespace=nowarn "$p" 2>/dev/null; then git apply --whitespace=nowarn "$p"; echo "applied $(basename $d)/$(basename $p)";
    elif patch -p1 --dry-run --forward --batch <"$p" >/dev/null 2>&1; then patch -p1 --forward --batch <"$p" >/dev/null; echo "applied-fuzz $(basename $d)/$(basename $p)";
    else echo "FAILED $p"; exit 1; fi
  done
done
rsync -a "$RK/linux/dts/" arch/arm64/boot/dts/
# omathor backports after the ROCKNIX dts rsync so kernel/patches/0008 (Thor
# cooling-maps) is not overwritten. C patches 0001-0007/0009+ do not depend on
# the rsync; they stay last relative to ROCKNIX.
for d in "$OMATHOR_REPO/kernel/patches"; do
  for p in $(find "$d" -maxdepth 1 -name '*.patch' | LC_ALL=C sort); do
    if git apply --check --whitespace=nowarn "$p" 2>/dev/null; then git apply --whitespace=nowarn "$p"; echo "applied $(basename $d)/$(basename $p)";
    elif patch -p1 --dry-run --forward --batch <"$p" >/dev/null 2>&1; then patch -p1 --forward --batch <"$p" >/dev/null; echo "applied-fuzz $(basename $d)/$(basename $p)";
    else echo "FAILED $p"; exit 1; fi
  done
done
# Older board-dts patches (gamepad axis, lowest GPU OPP): still after rsync.
for p in $(find "$OMATHOR_REPO/kernel/dts-patches" -maxdepth 1 -name '*.patch' | LC_ALL=C sort); do
  git apply --whitespace=nowarn "$p" || { echo "FAILED $p"; exit 1; }; echo "applied dts-patches/$(basename "$p")"
done
fi
cd "$SRC"
cp "$RK/linux/linux.aarch64.conf" "$OUT/.config"
C="bash scripts/config --file $OUT/.config"
$C --set-str INITRAMFS_SOURCE "" --set-str LOCALVERSION "-thor-omarchy-s2idle-test" --disable LOCALVERSION_AUTO \
   --enable IKCONFIG --enable IKCONFIG_PROC --enable RD_ZSTD --enable RD_GZIP --enable EFI --enable EFI_STUB \
   --set-str DEFAULT_HOSTNAME "omarchy-thor" \
   --enable FW_LOADER_COMPRESS --enable FW_LOADER_COMPRESS_ZSTD --enable FW_LOADER_COMPRESS_XZ
# UEFI boot (stock "UEFI" mode = AYN U-Boot -> \EFI\BOOT\BOOTAA64.EFI = our UKI, see docs/BOOT.md):
# the Image must be an EFI-stub PE (systemd-stub runs it). Safety: the AYN U-Boot supports
# capsule updates that it writes to the internal UFS (arch/arm/mach-snapdragon/capsule_update.c,
# uefi_a), so Linux must never be able to stage a capsule: no capsule loader, no bootloader
# control variables, and no Qualcomm QSEECOM uefisecapp (TrustZone-backed EFI variable store).
$C --enable EFI --enable EFI_STUB --enable EFI_GENERIC_STUB \
   --disable EFI_CAPSULE_LOADER --disable EFI_BOOTLOADER_CONTROL --disable EFI_TEST \
   --disable QCOM_QSEECOM_UEFISECAPP
# Arch linux-firmware ships *.zst files; without FW_LOADER_COMPRESS_ZSTD the kernel cannot load them
# (drivers/base/firmware_loader/main.c tries "<name>.zst" only when CONFIG_FW_LOADER_COMPRESS_ZSTD=y).
# Netfilter pieces needed by Omarchy's ufw (install/config/firewall.sh enables ufw; Arch iptables = iptables-nft):
# (HL: /etc/ufw/before6.rules uses "-m hl"; without it ufw fails "Extension hl revision 0 not supported";
#  ROCKNIX leaves both unset, Arch/ALARM =m.)
for o in NFT_COMPAT NFT_CT NFT_LIMIT NFT_LOG NFT_REJECT NFT_NAT NFT_MASQ NFT_FIB_INET NFT_FIB_IPV4 NFT_FIB_IPV6 \
         NETFILTER_XT_MATCH_RECENT NETFILTER_XT_MATCH_LIMIT NETFILTER_XT_MATCH_COMMENT NETFILTER_XT_MATCH_MULTIPORT \
         NETFILTER_XT_MATCH_STATE NETFILTER_XT_MATCH_HASHLIMIT NETFILTER_XT_MATCH_PKTTYPE NETFILTER_XT_TARGET_LOG \
         IP_NF_FILTER IP_NF_TARGET_REJECT IP_NF_MANGLE IP_NF_NAT IP_NF_TARGET_MASQUERADE \
         IP6_NF_IPTABLES IP6_NF_FILTER IP6_NF_TARGET_REJECT IP6_NF_MANGLE IP6_NF_MATCH_IPV6HEADER IP6_NF_MATCH_RT \
         NETFILTER_XT_MATCH_HL IP6_NF_MATCH_HL; do
  $C --module "$o"; done
# msm DRM as a module (ROCKNIX builds it in). Built in, it probes before the initramfs and
# a hang in its MDSS/DSI takeover of the live U-Boot/ABL display leaves no log anywhere
# (image f: static, black, no /thor-logs). As a module the initramfs thorlog hook loads it
# only after the SD log directory exists (packages/omarchy-thor .../initcpio/hooks/thorlog).
# olddefconfig then also makes DRM_EXEC/GPUVM/SCHED, QCOM_MDT_LOADER, QCOM_UBWC_CONFIG and
# SND_SOC_HDMI_CODEC modules; the panels and DRM_MIPI_DSI stay built in.
$C --module DRM_MSM
# Bluetooth HFP/HSP (headset mic, calls) needs RFCOMM: bluetoothd logged "RFCOMM server failed
# for Hands-Free Voice gateway: socket(STREAM, RFCOMM): Protocol not supported" (thor-logs
# 2bdf616 boot 2 journal l.2225-2226; PipeWire's native HFP backend registers those profiles).
# PAN tethering needs BNEP ("kernel lacks bnep-protocol support", l.1389). Same as Arch/ALARM:
# BT_RFCOMM=m, BT_RFCOMM_TTY=y, BT_BNEP=m, BT_BNEP_MC_FILTER=y, BT_BNEP_PROTO_FILTER=y.
$C --module BT_RFCOMM --enable BT_RFCOMM_TTY --module BT_BNEP --enable BT_BNEP_MC_FILTER --enable BT_BNEP_PROTO_FILTER
# ROCKNIX PR #3636: pcieport needs HOTPLUG_PCI_PCIE here because ACPI is on;
# with pcie_port_pm=force (assemble-image.sh) the port driver takes the Wi-Fi
# link down so the PCIe 0 GDSC (0036) can collapse in s2idle.
$C --enable HOTPLUG_PCI_PCIE
make ARCH=arm64 CROSS_COMPILE="$KCROSS" O="$OUT" olddefconfig
grep -qx "CONFIG_DRM_MSM=m" "$OUT/.config" || { echo "CONFIG_DRM_MSM is not m"; exit 1; }
for o in BT_RFCOMM BT_BNEP; do grep -qx "CONFIG_$o=m" "$OUT/.config" || { echo "CONFIG_$o is not m"; exit 1; }; done
for o in EFI_STUB EFI_GENERIC_STUB HOTPLUG_PCI_PCIE; do grep -qx "CONFIG_$o=y" "$OUT/.config" || { echo "CONFIG_$o is not y"; exit 1; }; done
for o in EFI_CAPSULE_LOADER QCOM_QSEECOM_UEFISECAPP EFI_BOOTLOADER_CONTROL; do
  ! grep -Eq "^CONFIG_$o=(y|m)" "$OUT/.config" || { echo "CONFIG_$o must be off"; exit 1; }; done
DTBS=$(cd "$RK/linux/dts" && find qcom -maxdepth 1 -name 'qcs8550-*.dts' | sed 's/\.dts$/.dtb/' | sort | tr '\n' ' ')
# DTC_FLAGS=-@ keeps __symbols__ in the DTBs, as Thorch build-thorch-kernel.sh:473 does (required by its ABL boot contract).
make ARCH=arm64 CROSS_COMPILE="$KCROSS" O="$OUT" -j"$JOBS" DTC_FLAGS=-@ Image modules $DTBS
make ARCH=arm64 CROSS_COMPILE="$KCROSS" O="$OUT" -s kernelrelease > "$OUT/KRELEASE"
rm -rf "$OUT/modules-stage"
make ARCH=arm64 CROSS_COMPILE="$KCROSS" O="$OUT" INSTALL_MOD_PATH="$OUT/modules-stage" INSTALL_MOD_STRIP=1 DEPMOD=/bin/true modules_install
/usr/sbin/depmod -b "$OUT/modules-stage" "$(cat $OUT/KRELEASE)"
echo "KERNEL BUILD OK $(cat $OUT/KRELEASE)"
