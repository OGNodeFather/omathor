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
# Pinned upstream inputs (versions, commits, URLs, sha256)
# shellcheck source=../../manifest/upstream.env
source "$OMATHOR_REPO/manifest/upstream.env"
mkdir -p "$B"
