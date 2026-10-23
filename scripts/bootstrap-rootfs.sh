#!/usr/bin/env bash
# Step 2: Arch Linux ARM rootfs + the Omarchy package set, under a qemu-user chroot.
#
# RECONSTRUCTED. On 2026-10-23 this step was run by hand and never saved as a
# script. This file rebuilds it from the logs (pacman-install.log, pacman-rc.log),
# docs/PROGRESS.log and Omarchy's own scripts. It has NOT been re-run end to end;
# run it with care and report any differences. What is known:
#   * rootfs: ArchLinuxARM-aarch64-latest.tar.gz signed 2026-08-05 (manifest/upstream.env)
#   * ALARM's linux-aarch64 kernel package was removed (our kernel comes from build-kernel.sh)
#   * packages: manifest/omarchy-packages.txt, from the Omarchy repo plus ALARM core/extra/alarm.
#     First installed from Omarchy stable (4.0.6-1, which has no aarch64 support), then
#     switched to the rc channel (pkgs.omarchy.org/edge on aarch64, see Omarchy
#     bin/omarchy-upgrade-to-quattro): omarchy/omarchy-settings 4.5.0rc1-1 + vulkan-freedreno.
#     Here that is done in a single pass on the rc/edge server.
#   * pacman needs --disable-sandbox inside qemu-user (seccomp/Landlock fail there).
#   * The exact versions in images a/b are in manifest/rootfs-packages-image-b.txt.
#     Arch repos are rolling, so a re-run gets newer versions unless you use an
#     Arch Linux ARM archive snapshot.
# Run as root after fetch-inputs.sh. Host needs arch-install-scripts, bsdtar, and on x86_64 qemu-user-static + binfmt.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/env.sh"
[[ $EUID -eq 0 ]] || { echo "run as root"; exit 1; }
rootfs_private_ns
[[ ${OMATHOR_ACCEPT_UNVERIFIED_BOOTSTRAP:-0} = 1 ]] || {
  echo "bootstrap-rootfs.sh is reconstructed and has not been re-run; set OMATHOR_ACCEPT_UNVERIFIED_BOOTSTRAP=1 to run it"; exit 1; }
R=$B/rootfs
[[ ! -e $R ]] || { echo "$R already exists; remove it first"; exit 1; }
C() { arch-chroot "$R" "$@"; }
P() { C pacman --disable-sandbox --noconfirm "$@"; }

mkdir -p "$R"; rootfs_bind_self "$R"
bsdtar -xpf "$B/dl/$ALARM_ROOTFS_FILE" -C "$R"
# aarch64 host (Multipass VM on Apple Silicon): native chroot. x86_64 host: needs qemu-user-static + binfmt.
[[ $(C uname -m) = aarch64 ]] || { echo "cannot run aarch64 binaries in the chroot (host $HOST_ARCH: install qemu-user-static + binfmt)"; exit 1; }

C pacman-key --init
C pacman-key --populate archlinuxarm
# Omarchy package signing key (Omarchy bin/omarchy-update-keyring uses --recv-keys from
# keys.openpgp.org). Fetched over HTTPS (VKS API) instead, because plain HKP (port 11371)
# is often blocked; the fingerprint is checked before the key is added.
OMARCHY_KEY=40DFB630FF42BCFFB047046CF0134EE680CAC571
# (/var/tmp, not /tmp: arch-chroot mounts a fresh tmpfs on /tmp)
curl -fsSL --retry 3 -m 60 -o "$R/var/tmp/omarchy.asc" "https://keys.openpgp.org/vks/v1/by-fingerprint/$OMARCHY_KEY"
kh=$(mktemp -d)
[[ $(gpg --homedir "$kh" --show-keys --with-colons "$R/var/tmp/omarchy.asc" | awk -F: '$1=="fpr"{print $10; exit}') == "$OMARCHY_KEY" ]] \
  || { echo "Omarchy key fingerprint mismatch"; exit 1; }
rm -rf "$kh"
C pacman-key --add /var/tmp/omarchy.asc
C pacman-key --lsign-key "$OMARCHY_KEY"
rm -f "$R/var/tmp/omarchy.asc"
# HTTPS ALARM mirror first (the stock mirrorlist only has http://mirror.archlinuxarm.org, a
# geo-redirector; plain HTTP/port 80 is blocked on some build hosts). The stock entry stays as fallback.
grep -q "^Server = ${ALARM_MIRROR}/" "$R/etc/pacman.d/mirrorlist" || \
  sed -i "0,/^Server/s|^Server|Server = ${ALARM_MIRROR}/\$arch/\$repo\nServer|" "$R/etc/pacman.d/mirrorlist"
grep -q '^\[omarchy\]' "$R/etc/pacman.conf" || \
  sed -i "/^\[core\]/i [omarchy]\nServer = ${OMARCHY_PKG_SERVER}\n" "$R/etc/pacman.conf"

P -Rns linux-aarch64 || true
mapfile -t PKGS < <(grep -v -e '^#' -e '^$' "$OMATHOR_REPO/manifest/omarchy-packages.txt")
P -Syu --needed "${PKGS[@]}"
# omarchy-settings' install scriptlet runs before the cups group exists in the same transaction
# ("install: invalid group 'cups'"), so its etc-overrides step (hardened cups-files.conf) is
# incomplete. Re-run that upstream function now that cups is installed. (Reinstalling the
# package instead is refused in a chroot by Omarchy's passwordless-sudo pre-transaction hook.)
# The scriptlet's other failure ("Temporary Omarchy sudo grants remain ...") only concerns a
# marker in /run (a tmpfs inside arch-chroot), so nothing of it lands in the image.
C getent group cups >/dev/null || { echo "cups group missing after install"; exit 1; }
C bash -c 'set -e; source /var/lib/pacman/local/omarchy-settings-*/install; _etc_overrides_apply'
cmp "$R/usr/share/omarchy/etc-overrides/cups-cups-files.conf" "$R/etc/cups/cups-files.conf"
got=$(C pacman -Q omarchy | cut -d' ' -f2)
[[ $got = "$OMARCHY_VERSION" ]] || echo "NOTE: omarchy $got installed (images a/b used $OMARCHY_VERSION)"
echo "BOOTSTRAP OK"
