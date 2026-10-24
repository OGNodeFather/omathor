#!/usr/bin/env bash
# Offline UCM / thor-selftest audio checks (no Thor, no ALSA card required).
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
SRC=$ROOT/src
REPO=$(cd "$ROOT/../.." && pwd)
HIFI=$SRC/usr/share/alsa/ucm2/AYN/Thor/HiFi.conf
CARD=$SRC/usr/share/alsa/ucm2/AYN/Thor/AYN-Thor.conf
fail=0
ok() { echo "  [OK]   $*"; }
bad() { echo "  [FAIL] $*"; fail=1; }

echo "=== shipped UCM (no re-port) ==="
[[ -f $HIFI && -f $CARD ]] && ok "package UCM AYN/Thor/{AYN-Thor,HiFi}.conf" || bad "package UCM missing"
for l in AYN-Thor.conf ayn-AYNThor-.conf; do
  p=$SRC/usr/share/alsa/ucm2/conf.d/sm8550/$l
  [[ -L $p ]] && ok "package symlink $l -> $(readlink "$p")" || bad "package symlink $l"
done
if diff -q "$REPO/overlay/usr/share/alsa/ucm2/AYN/Thor/HiFi.conf" "$HIFI" >/dev/null \
   && diff -q "$REPO/overlay/usr/share/alsa/ucm2/AYN/Thor/AYN-Thor.conf" "$CARD" >/dev/null; then
  ok "overlay UCM matches package UCM (identical ROCKNIX 0005 / #2675 profile)"
else
  bad "overlay UCM differs from package UCM"
fi
[[ -f $SRC/usr/share/doc/thor-omarchy/rocknix-0005_Add-AYN-Thor-ucm.patch ]] \
  && ok "provenance patch in package docs" || bad "missing rocknix-0005 patch"

echo "=== HiFi devices ==="
for d in Speaker Headphones Mic DisplayPort; do
  grep -q "SectionDevice.\"$d\"" "$HIFI" && ok "SectionDevice $d" || bad "missing $d"
done
sec=$(awk '/SectionDevice\."Headphones"/{p=1} p{print} p && /^}$/{exit}' "$HIFI")
grep -q 'Comment "Headphones Playback"' <<<"$sec" && ok "Headphones comment is playback" || bad "Headphones comment"
grep -q 'PlaybackPCM' <<<"$sec" && ok "Headphones PlaybackPCM" || bad "Headphones PlaybackPCM"
if grep -qE 'CapturePCM|CaptureChannels|CapturePriority' <<<"$sec"; then
  bad "Headphones has Capture* (jack must be playback-only, not a 3.5 mm headset mic)"
else
  ok "Headphones has no Capture* (jack is playback-only)"
fi
grep -q 'JackControl "Headphone Jack"' <<<"$sec" && ok "Headphones JackControl" || bad "Headphones JackControl"
grep -q "SWR_MIC7" "$HIFI" && grep -q "DMIC3 Switch" "$HIFI" \
  && ok "Mic is WCD938x DMIC3 / SWR_MIC7" || bad "Mic route"
grep -q 'JackControl "DP0 Jack"' "$HIFI" && ok "DisplayPort DP0 Jack" || bad "DisplayPort jack"
grep -q 'SPK_L PCM Playback Volume' "$CARD" && grep -q 'SPK_R PCM Playback Volume' "$CARD" \
  && ok "BootSequence keeps SPK_L/SPK_R (Thorch delta is documented, not applied)" \
  || bad "BootSequence missing SPK_* volume lines"

echo "=== license / provenance ==="
for n in "$SRC/usr/share/doc/thor-omarchy/NOTICE" \
         "$SRC/usr/share/licenses/omarchy-thor/NOTICE" \
         "$REPO/overlay/usr/share/doc/thor-omarchy/NOTICE" \
         "$REPO/NOTICE.md"; do
  rel=${n#"$REPO/"}
  grep -q 'BSD-3-Clause' "$n" && grep -q '#2675' "$n" \
    && ok "$rel cites #2675 + BSD-3-Clause" \
    || bad "$rel missing #2675 or BSD-3-Clause"
done

echo "=== thor-selftest audio (sysroot = package src) ==="
bash -n "$SRC/usr/bin/thor-selftest" && ok "thor-selftest bash -n" || bad "thor-selftest bash -n"
out=$(THOR_SELFTEST_ROOT=$SRC THOR_SELFTEST_AUDIO_ONLY=1 "$SRC/usr/bin/thor-selftest" 2>&1 || true)
printf '%s\n' "$out" | sed 's/^/         /'
echo "$out" | grep -q '\[OK\].*UCM AYN/Thor' && ok "selftest sees shipped UCM" || bad "selftest missed UCM files"
echo "$out" | grep -q '\[OK\].*UCM device Speaker' && ok "selftest Speaker" || bad "selftest Speaker"
echo "$out" | grep -q '\[OK\].*UCM device Headphones' && ok "selftest Headphones" || bad "selftest Headphones"
echo "$out" | grep -q '\[OK\].*UCM device Mic' && ok "selftest Mic" || bad "selftest Mic"
echo "$out" | grep -q '\[OK\].*UCM device DisplayPort' && ok "selftest DisplayPort" || bad "selftest DisplayPort"
echo "$out" | grep -q '\[OK\].*playback-only' && ok "selftest jack playback-only" || bad "selftest jack playback-only"
echo "$out" | grep -q '\[OK\].*DMIC3 / SWR_MIC7' && ok "selftest mic route" || bad "selftest mic route"
echo "$out" | grep -q 'DP audio: SKIP' && ok "selftest skips DP audio without a sink" || bad "selftest DP skip"
echo "$out" | grep -q 'not a headset mic' && ok "selftest states jack is not a headset mic" || bad "selftest jack mic wording"
if echo "$out" | grep -q '\[FAIL\]'; then
  bad "selftest audio-only reported FAIL off-device"
else
  ok "selftest audio-only has no FAIL off-device"
fi

echo
if (( fail )); then echo "FAILED"; exit 1; fi
echo "all audio UCM offline checks passed"
