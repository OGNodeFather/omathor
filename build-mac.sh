#!/usr/bin/env bash
# Build the AYN Thor Omarchy microSD image on a Mac with Multipass (Canonical).
# On Apple Silicon the Ubuntu VM is arm64, so the kernel compiles natively and the
# Arch Linux ARM rootfs chroot runs natively (no cross compiler, no qemu-user).
#
# Steps: check multipass -> launch/start an Ubuntu 24.04 LTS VM -> copy this repo into
# the VM's own disk (not a multipass mount: mounts are slow and cannot hold root-owned
# files, device nodes or the 13 GB ext4 image) -> install build deps -> run
# scripts/build-all.sh as a background systemd unit (survives a dropped shell) ->
# poll the log -> multipass transfer the .img + .sha256 back to ./out and verify.
#
# UNTESTED on a real Mac (written and syntax-checked on Linux, 2026-10-23).
#
# Usage: ./build-mac.sh            build (or resume polling a running build)
#        ./build-mac.sh --fetch    only copy a finished image back
#        ./build-mac.sh --delete   delete the VM afterwards (multipass delete --purge)
# Env:   VM=omathor-build CPUS=<cores-2> MEM=8G DISK=64G NAME=thor-omarchy-YYYYMMDD
#        IMAGE_B=1 (on-screen keyboard step)
set -euo pipefail
cd "$(dirname "$0")"; REPO=$PWD
VM=${VM:-omathor-build}
ncpu=$(sysctl -n hw.ncpu 2>/dev/null || nproc); CPUS=${CPUS:-$(( ncpu > 6 ? ncpu - 2 : 4 ))}
MEM=${MEM:-8G}
# Peak use: rootfs ~11 GB + root.img ~13 GB + final .img ~13 GB + kernel tree ~5 GB + downloads
# ~1.5 GB + pacman cache. 64G leaves headroom; the VM disk file only grows as it is used.
DISK=${DISK:-64G}
NAME=${NAME:-thor-omarchy-$(date +%Y%m%d)}
IMAGE_B=${IMAGE_B:-1}
G=/home/ubuntu          # inside the VM
log() { printf '\n[%s] %s\n' "$(date '+%H:%M:%S')" "$*"; }
vm() { multipass exec "$VM" -- "$@"; }

command -v multipass >/dev/null || { echo "Multipass is not installed. Install it with:
  brew install --cask multipass
then run ./build-mac.sh again."; exit 1; }
[[ $(uname -m) == arm64 ]] || echo "NOTE: Intel Mac: the VM is x86_64, so the build cross-compiles and emulates (much slower)."

fetch_back() {
  mkdir -p "$REPO/out"
  log "copying $NAME.img (~13 GB) and .sha256 back to ./out"
  multipass transfer "$VM:$G/out/$NAME.img.sha256" "$REPO/out/"
  multipass transfer "$VM:$G/out/$NAME.img" "$REPO/out/"
  (cd "$REPO/out" && shasum -a 256 -c "$NAME.img.sha256")
  log "done: $REPO/out/$NAME.img  (flash with balenaEtcher, see docs/FLASHING.md)"
  echo "The VM is kept for rebuilds. Remove it with: multipass delete --purge $VM"
}
case ${1:-} in
  --fetch)  fetch_back; exit ;;
  --delete) multipass delete --purge "$VM"; exit ;;
esac

# 1. VM
if ! multipass info "$VM" >/dev/null 2>&1; then
  log "launching Ubuntu 24.04 VM $VM (cpus $CPUS, memory $MEM, disk $DISK)"
  multipass launch 24.04 --name "$VM" --cpus "$CPUS" --memory "$MEM" --disk "$DISK" --timeout 900
else
  multipass start "$VM" 2>/dev/null || true
fi
log "VM: $(vm uname -m) $(vm lsb_release -ds 2>/dev/null)"

running=$(vm systemctl is-active omathor-build 2>/dev/null || true)
if [[ $running != active && $running != activating ]]; then
  # 2. repo -> VM disk (source only; work/ and out/ stay on the Mac side)
  log "copying the repo into the VM"
  COPYFILE_DISABLE=1 tar -C "$REPO" --exclude=./work --exclude=./out --exclude=.git -czf - . \
    | vm bash -c "rm -rf $G/omathor && mkdir -p $G/omathor && tar --warning=no-unknown-keyword -xzf - -C $G/omathor"
  # 3. build deps
  log "installing build dependencies in the VM"
  vm sudo bash "$G/omathor/scripts/install-host-deps.sh"
  # 4. build as a transient systemd unit so it keeps running if this shell or the Mac's
  #    network drops; exit code goes to omathor-build.rc
  log "starting the build (log: $G/omathor-build.log inside the VM)"
  vm sudo rm -f "$G/omathor-build.rc"
  vm sudo systemd-run --unit=omathor-build --collect --setenv=HOME=/root /bin/bash -c \
    "cd $G/omathor && OMATHOR_WORK=$G/work OMATHOR_OUT=$G/out NAME=$NAME IMAGE_B=$IMAGE_B \
     OMATHOR_ACCEPT_UNVERIFIED_BOOTSTRAP=1 bash scripts/build-all.sh >$G/omathor-build.log 2>&1; \
     echo \$? >$G/omathor-build.rc; chmod -R a+rX $G/out 2>/dev/null"
else
  log "a build is already running in $VM; following it"
fi

# 5. poll (caffeinate keeps the Mac awake while this script runs)
command -v caffeinate >/dev/null && { caffeinate -dimsu -w $$ & }
start=$(date +%s)
while ! vm test -f "$G/omathor-build.rc"; do
  sleep 60
  st=$(vm systemctl is-active omathor-build 2>/dev/null || true)
  if [[ $st == inactive || $st == failed ]] && ! vm test -f "$G/omathor-build.rc"; then
    echo "The build unit stopped without a result (VM restarted or killed?). Last log lines:"
    vm tail -40 "$G/omathor-build.log" || true; echo "Run ./build-mac.sh again to restart it."; exit 1
  fi
  printf '[%s] %3d min | %s\n' "$(date '+%H:%M')" $(( ($(date +%s)-start)/60 )) \
    "$(vm bash -c "grep -aE '^(== |FETCH OK|KERNEL BUILD OK|BOOTSTRAP OK|FINALIZE|UKI ok|IMG=)' $G/omathor-build.log | tail -1; tail -c 300 $G/omathor-build.log | tr '\r' '\n' | tail -1" 2>/dev/null | tr '\n' ' ' | cut -c1-160)"
done
rc=$(vm cat "$G/omathor-build.rc")
if [[ $rc != 0 ]]; then
  echo "BUILD FAILED (exit $rc). Last log lines:"; vm tail -40 "$G/omathor-build.log"
  echo "Full log: multipass exec $VM -- less $G/omathor-build.log"; exit 1
fi
fetch_back
