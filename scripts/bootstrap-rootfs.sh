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
#     First installed from Omarchy stable 4.0.6 (no aarch64 packages in Oct 2026), then
#     the rc/edge channel for 4.5.0rc1-1. Official 4.5.0-3 now publishes aarch64 on
#     stable (pkgs.omarchy.org/stable, OMARCHY_CHANNEL in manifest/upstream.env).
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
# Fail closed if a leftover template still points at edge while we pin stable.
if [[ ${OMARCHY_CHANNEL} == stable ]]; then
  grep -q 'pkgs.omarchy.org/stable/' "$R/etc/pacman.conf" \
    || { echo "pacman.conf [omarchy] is not the stable server (${OMARCHY_PKG_SERVER})"; exit 1; }
  if grep -E 'pkgs.omarchy.org/(edge|rc)/' "$R/etc/pacman.conf"; then
    echo "pacman.conf still lists an edge/rc Omarchy server; refusing to install"; exit 1
  fi
fi
# IgnorePkg + DisableSandboxFilesystem before the first -Syu (stock kernels,
# and the Thor kernel has no Landlock). Re-applied after omarchy-apply-system
# overwrites pacman.conf, and again by the pre-refresh-pacman hook on device.
THOR_IGNOREPKG_FILE=$OMATHOR_REPO/packages/omarchy-thor/src/usr/share/omarchy-thor/pacman-ignorepkg \
  bash "$OMATHOR_REPO/packages/omarchy-thor/src/usr/lib/thor/pacman-pins" "$R/etc/pacman.conf"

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
[[ $got = "$OMARCHY_VERSION" ]] || {
  echo "FATAL: omarchy $got installed, pin is $OMARCHY_VERSION (OMARCHY_CHANNEL=$OMARCHY_CHANNEL server=$OMARCHY_PKG_SERVER)"
  exit 1
}
settings=$(C pacman -Q omarchy-settings | cut -d' ' -f2)
[[ $settings == "$OMARCHY_VERSION" ]] || {
  echo "FATAL: omarchy-settings $settings installed, pin is $OMARCHY_VERSION"
  exit 1
}
# Prefer the cached tarball sha256 when pacman left it (verify the pin, not just the name).
pkg=$(ls "$R"/var/cache/pacman/pkg/omarchy-"$OMARCHY_VERSION"-*.pkg.tar.* 2>/dev/null | head -n1 || true)
if [[ -n $pkg && -n ${OMARCHY_PKG_SHA256:-} ]]; then
  gotsha=$(sha256sum "$pkg" | awk '{print $1}')
  [[ $gotsha == "$OMARCHY_PKG_SHA256" ]] || {
    echo "FATAL: $pkg sha256 $gotsha != OMARCHY_PKG_SHA256 $OMARCHY_PKG_SHA256"
    exit 1
  }
fi
spkg=$(ls "$R"/var/cache/pacman/pkg/omarchy-settings-"$OMARCHY_VERSION"-*.pkg.tar.* 2>/dev/null | head -n1 || true)
if [[ -n $spkg && -n ${OMARCHY_SETTINGS_SHA256:-} ]]; then
  gotsha=$(sha256sum "$spkg" | awk '{print $1}')
  [[ $gotsha == "$OMARCHY_SETTINGS_SHA256" ]] || {
    echo "FATAL: $spkg sha256 $gotsha != OMARCHY_SETTINGS_SHA256 $OMARCHY_SETTINGS_SHA256"
    exit 1
  }
fi
echo "BOOTSTRAP OK"
