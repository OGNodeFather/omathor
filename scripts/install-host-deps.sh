#!/usr/bin/env bash
# Install the build-host packages on Debian 13 / Ubuntu 24.04 (x86_64 or aarch64). Run as root.
# On aarch64 (e.g. the Multipass VM from build-mac.sh) everything runs natively: no
# cross compiler, no qemu-user. On x86_64 the kernel is cross-compiled and the rootfs
# chroot runs under qemu-user-static + binfmt.
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "run as root"; exit 1; }
export DEBIAN_FRONTEND=noninteractive
pk=(build-essential bc bison flex libssl-dev libelf-dev device-tree-compiler cpio kmod
    arch-install-scripts libarchive-tools mtools dosfstools e2fsprogs fdisk gdisk
    rsync git curl ca-certificates gnupg python3 zstd xz-utils binutils
    qemu-system-arm qemu-efi-aarch64)   # last two: optional scripts/qemu-uki-test.sh
case $(uname -m) in
  aarch64|arm64) ;;
  x86_64) pk+=(gcc-aarch64-linux-gnu binutils-aarch64-linux-gnu qemu-user-static binfmt-support) ;;
  *) echo "unsupported host $(uname -m)"; exit 1 ;;
esac
apt-get update -q
apt-get install -y -q "${pk[@]}"
if [[ $(uname -m) == x86_64 ]]; then
  # containers/VMs without systemd: register qemu-aarch64 by hand if needed
  mountpoint -q /proc/sys/fs/binfmt_misc || mount -t binfmt_misc binfmt_misc /proc/sys/fs/binfmt_misc
  [[ -e /proc/sys/fs/binfmt_misc/qemu-aarch64 ]] || cat /usr/lib/binfmt.d/qemu-aarch64.conf > /proc/sys/fs/binfmt_misc/register
fi
echo "HOST DEPS OK ($(uname -m))"
