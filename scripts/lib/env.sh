# shellcheck shell=bash
# Common paths for the omathor build scripts. Source this; do not execute it.
# Everything large (downloads, kernel tree, rootfs, images) lives OUTSIDE the
# repo in $OMATHOR_WORK / $OMATHOR_OUT, which .gitignore also covers if you
# keep the defaults.
#
#   OMATHOR_WORK         work dir: dl/, aur/, kernel-src/, kernel-out/, rootfs/, img-work/
#                        (default: <repo>/work)
#   OMATHOR_OUT          where finished .img + .sha256 go (default: <repo>/out)
#   ROCKNIX_SM8550_DIR   ROCKNIX SM8550 sources synced by Thorch's
#                        scripts/sync-rocknix-sources.sh (default: $OMATHOR_WORK/thorch/vendor/rocknix-sm8550)
#   JOBS                 make -j value for the kernel (default: nproc)
OMATHOR_REPO=${OMATHOR_REPO:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}
OMATHOR_WORK=${OMATHOR_WORK:-$OMATHOR_REPO/work}
OMATHOR_OUT=${OMATHOR_OUT:-$OMATHOR_REPO/out}
ROCKNIX_SM8550_DIR=${ROCKNIX_SM8550_DIR:-$OMATHOR_WORK/thorch/vendor/rocknix-sm8550}
JOBS=${JOBS:-$(nproc)}
OVERLAY=$OMATHOR_REPO/overlay
SCRIPTS=$OMATHOR_REPO/scripts
B=$OMATHOR_WORK
# Host architecture. On an aarch64 host (e.g. the Multipass VM from build-mac.sh on an
# Apple Silicon Mac) the kernel is compiled natively and the rootfs chroot runs natively;
# on x86_64 the kernel is cross-compiled and the chroot needs qemu-user-static + binfmt.
HOST_ARCH=$(uname -m)
if [[ $HOST_ARCH == aarch64 || $HOST_ARCH == arm64 ]]; then KCROSS=${KCROSS-}; else KCROSS=${KCROSS-aarch64-linux-gnu-}; fi
# Pinned upstream inputs (versions, commits, URLs, sha256)
# shellcheck source=../../manifest/upstream.env
source "$OMATHOR_REPO/manifest/upstream.env"
mkdir -p "$B"
# pacman's CheckSpace needs the chroot root to be a mount point ("could not determine cachedir
# mount point", then "not enough free disk space"); arch-chroot warns about the same thing.
# rootfs_private_ns: re-run the calling script (no arguments) in a private mount namespace, so
# rootfs_bind_self's bind mount of the rootfs onto itself disappears when the script exits.
rootfs_private_ns() {
  [[ -n ${OMATHOR_MNTNS:-} ]] && return 0
  export OMATHOR_MNTNS=1; exec unshare -m --propagation private bash "$0"
}
rootfs_bind_self() { mountpoint -q "$1" || mount --bind "$1" "$1"; }
