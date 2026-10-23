# Packages

No PKGBUILDs of our own yet.

* **Coming after image c:** `omarchy-thor`, a package with the Thor menu (Omarchy menu
  extension), `thor-ctl` and the startup hooks. It is being built separately and will be
  added here.
* **AUR packages built during the image build** (recipes fetched at pinned commits by
  `scripts/fetch-inputs.sh`, built as an unprivileged user inside the rootfs; `makepkg`
  checks the upstream source hashes):
  * `brave-bin` 1:1.98.60-1, aur.archlinux.org/brave-bin.git @ `64e71813ab58b33694d0a4b4b66fa65974f79fcf`
  * `wvkbd` 0.20-1, aur.archlinux.org/wvkbd.git @ `97e855769a8f37f743c4854faf180b261a79c420`
