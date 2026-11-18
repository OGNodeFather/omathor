# omathor: notices and provenance

omathor is an unofficial, experimental project. It is not affiliated with, endorsed by
or supported by AYN Technologies, ROCKNIX, Thorch, Omarchy/37signals/Basecamp or Arch
Linux ARM.

This file covers the **source repository**. The notice installed into the image is
`overlay/usr/share/doc/thor-omarchy/NOTICE`; keep the two in sync.

## Licensing of this repository

* **Our own files** are GPL-2.0-or-later unless a file says otherwise. That covers the
  build scripts in `scripts/`, the `thor-*` tools written for this project (listed below)
  and the docs. The full GPL-2.0 text is in `LICENSE`.
* **Ported files keep their upstream license and must stay GPL:**

| Path in `overlay/` | Origin | License |
|---|---|---|
| `usr/bin/thor-fancontrol` | Thorch `thorch-fancontrol` @82e7472e, itself adapted from ROCKNIX 524d0c99 | **GPL-2.0-only** (SPDX header kept) |
| `usr/bin/thor-{hw-defaults,rgb,backlight,debug-report}` | Thorch @82e7472e (`thorch-*`, renamed) | GPL-2.0-or-later |
| `usr/bin/thor-start-gpcal`, `usr/bin/thor-start-gamepad-tester`, `usr/share/thor/gamepad-tester/`, `usr/share/applications/thor-{gpcal,gamepad-tester}.desktop` | Thorch `thorch-gamepadcalibration` payload @82e7472e | GPL-2.0-or-later (Thorch LICENSE) |
| `etc/thor/hardware.conf` | Thorch `etc/thorch/hardware.conf` | GPL-2.0-or-later |
| `usr/lib/systemd/system/thor-{fancontrol,hw-defaults,rgb,rgb-battery,rgb-poweroff,debug-report}.service`, `usr/lib/udev/rules.d/90-thor-backlight.rules`, `usr/lib/tmpfiles.d/thor-backlight.conf` | Thorch @82e7472e | GPL-2.0-or-later |
| `etc/udev/rules.d/90-thor-touchscreen.rules` | Thorch `90-thorch-touchscreen-calibration.rules` | GPL-2.0-or-later |
| `etc/skel/.config/hypr/thor.lua` | ours; the values follow Thorch's display setup | GPL-2.0-or-later |
| `etc/inputplumber/devices.d/02-ayn-thor-controller.yaml`, `etc/inputplumber/capability_maps.d/ayn_mcu.yaml` (copies in `usr/share/thor/inputplumber/`) | ROCKNIX @8b70f693 (one change: gpio-keys-ayn `phys_path`, see file header) | GPL-2.0 (ROCKNIX) |
| `usr/share/alsa/ucm2/AYN/Thor/*`, `usr/share/alsa/ucm2/conf.d/sm8550/*` (symlinks), `usr/share/doc/thor-omarchy/rocknix-0005_Add-AYN-Thor-ucm.patch` | ROCKNIX `0005_Add-AYN-Thor.patch` / [#2675](https://github.com/ROCKNIX/distribution/issues/2675) (identical at tag 20261001 and @8b70f693). HiFi: Speaker, Headphones (playback only — not a 3.5 mm headset mic), Mic (DMIC3/SWR_MIC7), DisplayPort. Do not re-port. | BSD-3-Clause (alsa-ucm-conf) |
| `packages/omarchy-thor/src/usr/lib/systemd/system-sleep/thor-audio-sleep` (image `/usr/lib/systemd/system-sleep/thor-audio-sleep`) | ROCKNIX [#3636](https://github.com/ROCKNIX/distribution/pull/3636) `sleep.d/{pre,post}/003-audio` @`3255db623bb64cf4fd154309872f958e7dff2e07` (adapted for systemd-sleep + PipeWire user session) | **GPL-2.0** (SPDX header kept) |
| `scripts/patch-gpcal-savepath.py` | ours; it embeds a 5-line excerpt of GPcal `GPcal.py` to find and replace | ours GPL-2.0-or-later; the excerpt is GPcal's, MIT |

**Our own `thor-*` files** (overlay; most are now shipped by the `omarchy-thor` package under `/usr/bin` and `/usr/lib/thor`, see `packages/omarchy-thor/`, including the UEFI tool `mkuki` and the mkinitcpio post hook `thor-uki`):
* `usr/local/bin/thor-{selftest,fan,remap,osk,firstboot-password}`
* `usr/local/lib/thor/{growroot,inputplumber-guard,bar-top-only,notif-top-only,pacman-sandbox,placeholder-guard,firewall-firstboot}`
* `usr/lib/udev/rules.d/10-thor-ufs-readonly.rules` and `90-thor-fan.rules`
* `etc/udev/hwdb.d/61-thor-ft5x06.hwdb`
* the remaining units, presets and config files under `etc/` and `usr/lib/`

## Fetched at build time and never stored here

| Input | Pin | License |
|---|---|---|
| Linux | 7.2 tarball (sha256 in manifest) | GPL-2.0 |
| ROCKNIX SM8550 patches, DTS and kernel config | tag 20261001 / c445081a | GPL-2.0 |
| Thorch (importer and reference) | 82e7472e | GPL-2.0-or-later |
| ROCKNIX extra-firmware (`SM8550/`) | 88b363e6 | proprietary Qualcomm/AYN binaries. ROCKNIX marks them `PKG_LICENSE="proprietary"` and ships no license text. **Never commit them.** |
| Arch Linux ARM rootfs and packages, incl. `linux-firmware*` | see manifest | various (per package, in `/usr/share/licenses`) |
| Omarchy 4.5.0rc1 | pacman, `pkgs.omarchy.org` | MIT |
| GPcal | 2077e7af | MIT |
| hyprgraphics 0.5.1 + hyprtoolkit 0.6.0 (rebuilt for Hyprland 0.56 sonames, `packages/thor-hypr56/`) | 482d4b7e / f8cbaf42 | BSD-3-Clause |
| wvkbd 0.20 (AUR @97e85576) | | GPL-3.0 + MIT-style (Weston). The image ships its license and source tarball. |
| brave-bin (AUR @64e71813) | | Brave binary license |

All pins, URLs and hashes are in `manifest/upstream.env`.
