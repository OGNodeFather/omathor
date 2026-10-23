#!/bin/bash
# Pack src/ into the reproducible source tarball the PKGBUILD consumes and
# refresh sha256sums. Run after editing anything under src/ (or tools/gen-menu.py).
set -euo pipefail
cd "$(dirname "$0")"
pkgver=$(sed -n 's/^pkgver=//p' PKGBUILD)
python3 tools/gen-menu.py src/usr/share/omarchy-thor/menu.jsonc
tar --sort=name --owner=0 --group=0 --numeric-owner --mtime="@$(date -d "${pkgver//./-}" +%s)" \
    --exclude=__pycache__ --exclude="*.pyc" --exclude=".omarchy-thor.*" \
    --transform "s,^src,omarchy-thor-$pkgver," -czf "omarchy-thor-$pkgver.tar.gz" src
updpkgsums_local() {
  local a b
  a=$(sha256sum "omarchy-thor-$pkgver.tar.gz" | cut -d' ' -f1)
  sed -i "s/\('\)[0-9a-f]\{64\}\('  *# omarchy-thor-src\)/\1$a\2/" PKGBUILD
  grep -q "$a" PKGBUILD || { echo "could not update sha256sums" >&2; exit 1; }
}
updpkgsums_local
echo "omarchy-thor-$pkgver.tar.gz $(sha256sum "omarchy-thor-$pkgver.tar.gz" | cut -d' ' -f1)"
