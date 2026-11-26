#!/usr/bin/env bash
# Full build, in order. Run as root (fetch + kernel are run as $SUDO_USER when available).
# Result: $OMATHOR_OUT/$NAME.img + .sha256 (raw, uncompressed; flash with Etcher).
# Default output is the UEFI UKI image (historically "image c"): GPT + ESP with
# EFI/BOOT/BOOTAA64.EFI, omarchy-thor + thor-extra-firmware via finalize-rootfs-5.sh.
# IMAGE_B=1 (default) still includes finalize-rootfs-4.sh (on-screen keyboard;
# historically "image b"). IMAGE_B=0 skips that step only; finalize-5 and UKI
# assembly still run. Behavior of IMAGE_B is unchanged.
# Works on x86_64 (cross kernel + qemu-user chroot) and natively on aarch64 (build-mac.sh VM).
set -euo pipefail
here=$(dirname "${BASH_SOURCE[0]}")
source "$here/lib/env.sh"
[[ $EUID -eq 0 ]] || { echo "run as root (sudo -E)"; exit 1; }
asuser() { if [[ -n ${SUDO_USER:-} ]]; then sudo -E -u "$SUDO_USER" "$@"; else "$@"; fi; }
asuser bash "$here/fetch-inputs.sh"
asuser bash "$here/build-kernel.sh"
bash "$here/bootstrap-rootfs.sh"
bash "$here/finalize-rootfs.sh"
bash "$here/finalize-rootfs-2.sh"
bash "$here/finalize-rootfs-3.sh"
[[ ${IMAGE_B:-1} = 1 ]] && bash "$here/finalize-rootfs-4.sh"
bash "$here/finalize-rootfs-5.sh"   # omarchy-thor + thor-extra-firmware packages, UEFI boot tool (mkuki)
export NAME=${NAME:-thor-omarchy-$(date +%Y%m%d)}
bash "$here/assemble-image.sh"
W=${W:-$B/img-work}
mkdir -p "$OMATHOR_OUT"; mv "$W/$NAME.img" "$OMATHOR_OUT/"
(cd "$OMATHOR_OUT" && sha256sum "$NAME.img" > "$NAME.img.sha256" && cat "$NAME.img.sha256")
