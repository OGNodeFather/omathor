# Packages

## `omarchy-thor/` (ours, GPL-2.0-or-later; split package `thor-extra-firmware`)

`PKGBUILD` builds two packages, installed into the rootfs by `scripts/finalize-rootfs-5.sh`:

* **omarchy-thor**: Setup > AYN Thor menu inside Omarchy's menu, `thor-ctl` (privileged
  helper + sudoers drop-in), `omarchy-thor-sync`, bar widgets, per-screen brightness,
  fan daemon, stick RGB, GPcal, InputPlumber guard, growroot, selftest, and the UEFI boot
  tool **`/usr/lib/thor/mkuki`** with the mkinitcpio post hook `thor-uki`, which rebuild
  `/boot/EFI/BOOT/BOOTAA64.EFI` (the UKI) whenever the initramfs changes.
  Also ships the ROCKNIX #2675 / `0005_Add-AYN-Thor.patch` ALSA UCM
  (`usr/share/alsa/ucm2/AYN/Thor`, BSD-3-Clause): Speaker, Headphones (playback only;
  the 3.5 mm jack is not a headset mic), Mic (DMIC3/SWR_MIC7), DisplayPort. Do not
  re-port; the patch copy is `usr/share/doc/thor-omarchy/rocknix-0005_Add-AYN-Thor-ucm.patch`.
  Offline audio checks: `tools/test-audio-ucm.sh`. DP / Type-C diagnostics:
  `usr/bin/thor-dp-diag` (read-only; does not claim the link works);
  offline: `tools/test-dp-diag.sh`. Input defaults (desktop vs gamepad
  InputPlumber remap): `tools/test-input-defaults.sh`. Lock-screen power-hold
  and OSK (syntax/packaging only): `tools/test-lock-screen.sh`. Wi-Fi reconnect
  (NM retries / iwd mask / bootlog): `tools/test-wifi-reconnect.sh`. Omarchy
  4.5.0-3 stable pin, IgnorePkg, Hyprland 0.56 series hold, and Bar.qml /
  Service.qml hook dry-runs: `tools/test-omarchy-pin.sh`.
* **thor-extra-firmware**: ROCKNIX extra-firmware @88b363e6 `SM8550/` (proprietary
  Qualcomm/AYN blobs, fetched by `scripts/fetch-inputs.sh`, never committed); files that
  linux-firmware also ships go to `/usr/lib/firmware/updates/` instead of overwriting.

`src/` is the package payload. `make-source.sh` packs it into `omarchy-thor-<ver>.tar.gz`
(git-ignored, reproducible) and updates the sha256 in `PKGBUILD`; `finalize-rootfs-5.sh`
runs it for you.

## `thor-hypr56/` (upstream, BSD-3-Clause; rebuilt locally)

Two PKGBUILDs that keep the Hyprland 0.56 stack (Omarchy 4.5.0-3 stable)
installable: ALARM extra ships the Hyprland 0.57 sonames
(`libaquamarine.so=15`, `libhyprgraphics.so=5`) and builds `hyprtoolkit`
against them, while `hyprland 0.56.2-7` needs `libaquamarine.so=14` /
`libhyprgraphics.so=4`. `scripts/fetch-inputs.sh` downloads the pinned
tarballs (commits + sha256 in `manifest/upstream.env`); `scripts/bootstrap-rootfs.sh`
builds and installs them before the main pacman transaction, and
`pacman-ignorepkg` holds them (plus Omarchy's `aquamarine`) afterwards.

* **hyprgraphics** 0.5.1 @ `482d4b7e` — last release with `libhyprgraphics.so=4`
* **hyprtoolkit** 0.6.0 @ `f8cbaf42` — stock sources rebuilt against the above
  and Omarchy's aquamarine 0.15.1, so it records the 0.56 sonames

## AUR packages built during the image build

Recipes fetched at pinned commits by `scripts/fetch-inputs.sh`, built as an unprivileged
user inside the rootfs; `makepkg` checks the upstream source hashes:

* `brave-bin` 1:1.98.60-1, aur.archlinux.org/brave-bin.git @ `64e71813ab58b33694d0a4b4b66fa65974f79fcf`
* `wvkbd` 0.20-1, aur.archlinux.org/wvkbd.git @ `97e855769a8f37f743c4854faf180b261a79c420`
