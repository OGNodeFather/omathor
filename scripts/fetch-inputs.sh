#!/usr/bin/env bash
# Download every external build input into $OMATHOR_WORK and verify it against
# manifest/upstream.env. Safe to re-run: files with a matching hash are kept.
# Needs: curl, git, gpg, bsdtar, sha256sum, rsync. Does not need root.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/env.sh"
DL=$B/dl; mkdir -p "$DL" "$B/aur"

fetch() { # url file sha256
  local url=$1 f=$DL/$2 sum=$3
  if [[ -f $f ]] && echo "$sum  $f" | sha256sum -c --status -; then echo "ok   $2"; return; fi
  echo "get  $2  <- $url"; curl -fL --retry 3 -o "$f.part" "$url"; mv "$f.part" "$f"
  echo "$sum  $f" | sha256sum -c -
}

fetch "$LINUX_URL"      "linux-$LINUX_VERSION.tar.xz" "$LINUX_SHA256"
fetch "$EXTRA_FW_URL"   "$EXTRA_FW_FILE"              "$EXTRA_FW_SHA256"
fetch "$GPCAL_URL"      "$GPCAL_FILE"                 "$GPCAL_SHA256"
fetch "$HYPRGRAPHICS_URL" "$HYPRGRAPHICS_FILE"        "$HYPRGRAPHICS_SHA256"
fetch "$HYPRTOOLKIT_URL"  "$HYPRTOOLKIT_FILE"          "$HYPRTOOLKIT_SHA256"
fetch "$ALARM_KEYRING_URL" keyring.pkg.tar.xz         "$ALARM_KEYRING_SHA256"

# Arch Linux ARM rootfs: "latest" moves upstream, so a hash mismatch is expected
# eventually. Then either find the 2026-08-05 file elsewhere or accept a new one
# with ALARM_ALLOW_NEW=1 (the build is then no longer the pinned one).
f=$DL/$ALARM_ROOTFS_FILE
if ! { [[ -f $f ]] && echo "$ALARM_ROOTFS_SHA256  $f" | sha256sum -c --status -; }; then
  curl -fL --retry 3 -o "$f" "$ALARM_ROOTFS_URL"
  curl -fL --retry 3 -o "$f.sig" "$ALARM_ROOTFS_URL.sig"
  if ! echo "$ALARM_ROOTFS_SHA256  $f" | sha256sum -c -; then
    [[ ${ALARM_ALLOW_NEW:-0} = 1 ]] || { echo "ALARM rootfs changed upstream; set ALARM_ALLOW_NEW=1 to accept"; exit 1; }
    echo "WARNING: using a newer ALARM rootfs than the pinned one"
  fi
fi
[[ -f $f.sig ]] || curl -fL --retry 3 -o "$f.sig" "$ALARM_ROOTFS_URL.sig"
G=$(mktemp -d); trap 'rm -rf "$G"' EXIT
bsdtar -xOf "$DL/keyring.pkg.tar.xz" usr/share/pacman/keyrings/archlinuxarm.gpg | gpg --homedir "$G" -q --import
gpg --homedir "$G" --status-fd 1 --verify "$f.sig" "$f" 2>/dev/null | grep -q "VALIDSIG $ALARM_SIGNING_FPR " \
  || { echo "ALARM rootfs signature is not from $ALARM_SIGNING_FPR"; exit 1; }
echo "ok   $ALARM_ROOTFS_FILE (good signature, $ALARM_SIGNING_FPR)"

# Thorch @ pinned commit, then its importer for the ROCKNIX SM8550 tree @ pinned commit
if [[ ! -d $B/thorch/.git ]]; then git clone -q "$THORCH_REPO" "$B/thorch"; fi
git -C "$B/thorch" fetch -q origin "$THORCH_COMMIT" 2>/dev/null || true
git -C "$B/thorch" checkout -q "$THORCH_COMMIT"
if ! grep -qx "RESOLVED_REF=$ROCKNIX_COMMIT" "$ROCKNIX_SM8550_DIR/SOURCE_PROVENANCE" 2>/dev/null; then
  (cd "$B/thorch" && scripts/sync-rocknix-sources.sh --ref "$ROCKNIX_COMMIT")
fi
grep -qx "RESOLVED_REF=$ROCKNIX_COMMIT" "$ROCKNIX_SM8550_DIR/SOURCE_PROVENANCE"

# AUR recipes at pinned commits (built later inside the rootfs as an unprivileged user)
for p in brave-bin:$AUR_BRAVE_REPO:$AUR_BRAVE_COMMIT wvkbd:$AUR_WVKBD_REPO:$AUR_WVKBD_COMMIT; do
  IFS=: read -r name proto rest commit <<<"$p"; repo="$proto:$rest"
  [[ -d $B/aur/$name/.git ]] || git clone -q "$repo" "$B/aur/$name"
  git -C "$B/aur/$name" checkout -q "$commit"
done
echo "FETCH OK -> $B"
