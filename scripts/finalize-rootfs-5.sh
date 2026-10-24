#!/bin/bash
# Part 5 (image "c"): everything Thor-specific becomes the pacman packages
# omarchy-thor + thor-extra-firmware (packages/omarchy-thor/PKGBUILD): Setup > AYN Thor
# menu, thor-ctl + sudoers drop-in, per-user sync, per-screen brightness, stock skel
# files, pacman sandbox via hook, and the UEFI boot tool /usr/lib/thor/mkuki with its
# mkinitcpio post hook (replaces the ABL-only /boot/KERNEL).
# Run as root after finalize-rootfs-4.sh. No network: both PKGBUILD sources are local
# (src tarball from make-source.sh + the ROCKNIX firmware tarball from fetch-inputs.sh).
# Dependencies (systemd-ukify etc.) must already be installed (manifest/omarchy-packages.txt).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/env.sh"; R=$B/rootfs; P=$OMATHOR_REPO/packages/omarchy-thor
[[ $EUID -eq 0 ]] || { echo "run as root"; exit 1; }
rootfs_private_ns; rootfs_bind_self "$R"   # pacman CheckSpace needs a mount point (lib/env.sh)
C() { arch-chroot "$R" "$@"; }
pkgver=$(sed -n 's/^pkgver=//p' "$P/PKGBUILD"); pkgrel=$(sed -n 's/^pkgrel=//p' "$P/PKGBUILD"); V=$pkgver-$pkgrel
[[ -f $R/usr/share/omarchy/config/omarchy/shell.json ]] || { echo "rootfs?"; exit 1; }
C pacman -Q systemd-ukify >/dev/null || { echo "systemd-ukify missing in the rootfs (bootstrap-rootfs.sh installs it)"; exit 1; }

# 1. Build both packages as an unprivileged user (sources packed by make-source.sh)
if [[ -n ${SUDO_USER:-} ]]; then runuser -u "$SUDO_USER" -- "$P/make-source.sh"; else "$P/make-source.sh"; fi
W=$R/var/tmp/omarchy-thor; rm -rf "$W"; install -d "$W"
cp "$P"/{PKGBUILD,omarchy-thor.install,thor-extra-firmware.README,omarchy-thor-$pkgver.tar.gz} "$W/"
cp "$B/dl/$EXTRA_FW_FILE" "$W/"
C id -u thorbuild >/dev/null 2>&1 || C useradd -r -m -d /var/tmp/thorbuild thorbuild
C chown -R thorbuild /var/tmp/omarchy-thor
# -d: thor-extra-firmware (a dependency of omarchy-thor) is built in the same run
C runuser -u thorbuild -- bash -c 'cd /var/tmp/omarchy-thor && makepkg -f -d --noconfirm'
install -d "$B/pkgs"; cp "$W"/omarchy-thor-$V-aarch64.pkg.tar.* "$W"/thor-extra-firmware-$V-aarch64.pkg.tar.* "$B/pkgs/"
if C bash -c "pacman -Qlpq /var/tmp/omarchy-thor/*.pkg.tar.* | grep -E '__pycache__|\.pyc$'"; then echo "bytecode in package"; exit 1; fi

# 2. Remove the pre-package copies (old /usr/local and /etc paths from the overlay, and
#    unowned files the packages now own). Refuse if another package owns one of them.
rm -f "$R"/usr/local/bin/thor-{fan,firstboot-password,osk,remap,selftest}
rm -rf "$R/usr/local/lib/thor"
rm -f "$R/etc/initcpio/post/thor-abl-kernel" "$R/etc/modules-load.d/thor-fan.conf" \
      "$R/etc/pacman.d/hooks/thor-bar-top-only.hook" "$R/etc/pacman.d/hooks/thor-notif-top-only.hook" \
      "$R/etc/tmpfiles.d/thor-fan.conf" \
      "$R/etc/udev/hwdb.d/61-thor-ft5x06.hwdb" "$R/etc/udev/rules.d/90-thor-touchscreen.rules" \
      "$R/usr/lib/sysusers.d/thor-fan.conf" "$R/usr/share/licenses/thor-omarchy/NOTICE"
rmdir "$R/usr/share/licenses/thor-omarchy" 2>/dev/null || true
for u in thor-growroot thor-firewall-firstboot thor-placeholder-guard; do
  rm -f "$R/etc/systemd/system/$u.service" "$R"/etc/systemd/system/*.target.wants/$u.service
done
cp -p "$R/etc/thor/hardware.conf" "$W/hardware.conf.before"
for pk in thor-extra-firmware omarchy-thor; do
  L=$(C bash -c "pacman -Qlpq /var/tmp/omarchy-thor/$pk-$V-*.pkg.tar.* | grep -v '/\$'")
  while read -r f; do
    [[ -e $R$f || -L $R$f ]] || continue
    # re-runnable: files already owned by our own packages are upgraded by pacman -U
    if o=$(C pacman -Qoq "$f" 2>/dev/null); then
      [[ $o == omarchy-thor || $o == thor-extra-firmware ]] && continue
      echo "owned by another package ($o): $f"; exit 1
    fi
    rm -f "$R$f"
  done <<<"$L"
done

# 3. Install (sysusers creates group thor, tmpfiles fixes /var/lib/thor-fan, udev/hwdb
#    hooks run; the mkinitcpio post hook skips the UKI inside the chroot and
#    assemble-image.sh builds it once /etc/thor/kernel-cmdline is written)
C bash -c "pacman --disable-sandbox --noconfirm -U /var/tmp/omarchy-thor/thor-extra-firmware-$V-*.pkg.tar.* /var/tmp/omarchy-thor/omarchy-thor-$V-*.pkg.tar.*"
cmp "$W/hardware.conf.before" "$R/etc/thor/hardware.conf"
C systemctl enable thor-growroot.service thor-firewall-firstboot.service thor-placeholder-guard.service thor-bootlog.service
C systemd-tmpfiles --create /usr/lib/tmpfiles.d/thor-fan.conf
C gpasswd -a omarchy thor
C groupdel thorfan 2>/dev/null || true
C chgrp -R thor /var/lib/thor-fan
python3 "$SCRIPTS/fix-mtree-meta.py" "$R" thor-extra-firmware

# 4. Stock skel (omarchy-settings files) + the package's hooks/thor.lua for new users
for f in hypr/autostart.lua hypr/bindings.lua hypr/monitors.lua omarchy/shell.json; do
  install -m644 "$R/usr/share/omarchy/config/$f" "$R/etc/skel/.config/$f"
done
python3 "$SCRIPTS/fix-mtree-meta.py" "$R" omarchy-settings
for t in post-boot pre-refresh-pacman; do
  install -Dm755 "$R/usr/share/omarchy-thor/hooks/$t.d/50-omarchy-thor" "$R/etc/skel/.config/omarchy/hooks/$t.d/50-omarchy-thor"
done
install -m644 "$R/usr/share/omarchy-thor/hypr/thor.lua" "$R/etc/skel/.config/hypr/thor.lua"

# 5. Image user: one sync now (the post-boot hook repeats it at every login)
C runuser -u omarchy -- env HOME=/home/omarchy XDG_RUNTIME_DIR=/tmp omarchy-thor-sync --force
C runuser -u omarchy -- env HOME=/home/omarchy XDG_RUNTIME_DIR=/tmp omarchy-thor-sync --force | grep -qx 'omarchy-thor-sync: up to date'
rm -rf "$R/home/omarchy/.local/state/omarchy-thor/backup"
# The image is a fresh install, so mark every shipped Omarchy migration done, as the
# ISO does (omarchy-provision-user --first-install). Otherwise the first update replays
# all of them on a new install and the login toast keeps asking to run them.
C runuser -u omarchy -- bash -c 'd=$HOME/.local/state/omarchy/migrations; mkdir -p "$d"; for m in /usr/share/omarchy/migrations/*.sh; do [[ -f $m ]] && touch "$d/${m##*/}"; done'
n=$(ls "$R/usr/share/omarchy/migrations/"*.sh | wc -l); m=$(ls "$R/home/omarchy/.local/state/omarchy/migrations/" | wc -l)
(( n > 0 && m >= n )) || { echo "migration markers: $m of $n"; exit 1; }

# 6. Safety checks for the UEFI boot path: no firmware updater, no capsule staging
for p in fwupd fwupd-efi linux linux-aarch64 linux-omarchy limine limine-mkinitcpio-hook; do ! C pacman -Q "$p" >/dev/null 2>&1 || { echo "$p must not be installed"; exit 1; }; done
[[ ! -e $R/boot/EFI/UpdateCapsule ]] || { echo "EFI/UpdateCapsule present"; exit 1; }
rm -f "$R/boot/KERNEL" "$R/boot/KERNEL.previous"   # ABL-only artefact of images a/b

# 7. Checks (log reviewed by hand)
L=$B/finalize-5-checks.log
C visudo -c | tee "$L"
C bash -c 'pacman -Qkk omarchy-thor thor-extra-firmware omarchy-settings' >>"$L" 2>&1 || true
C env SUDO_USER=omarchy thor-selftest >>"$L" 2>&1 || true

# 8. Cleanup as in part 4
C userdel -r thorbuild || true
rm -rf "$W" "$R"/var/cache/pacman/pkg/*
: > "$R/etc/machine-id"; rm -f "$R/var/lib/systemd/random-seed" "$R"/etc/ssh/ssh_host_*
rm -rf "$R"/var/log/journal/* "$R"/tmp/*
echo FINALIZE-5 OK
