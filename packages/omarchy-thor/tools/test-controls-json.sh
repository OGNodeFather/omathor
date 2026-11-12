#!/usr/bin/env bash
# Offline checks for controls.json overlays (no InputPlumber).
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
SRC=$ROOT/src
LIB=$SRC/usr/lib/omarchy-thor
BIN=$SRC/usr/bin
export PYTHONPATH=$LIB
fail=0
ok() { echo "  [OK]   $*"; }
bad() { echo "  [FAIL] $*"; fail=1; }

echo "=== syntax ==="
python3 -m py_compile "$LIB/controls_model.py" && ok "py_compile controls_model" || bad "py_compile"
python3 -m py_compile "$BIN/thor-controls-apply" && ok "py_compile thor-controls-apply" || bad "apply"
bash -n "$BIN/thor-remap-menu" && ok "bash -n thor-remap-menu" || bad "remap-menu"
bash -n "$BIN/thor-pad-mode" && ok "bash -n thor-pad-mode" || bad "pad-mode"
grep -q 'thor-controls-apply' "$BIN/thor-pad-mode" && ok "thor-pad-mode calls apply" || bad "pad-mode apply"
grep -q 'controls.json' "$BIN/thor-remap-menu" && ok "remap-menu writes controls.json" || bad "remap still forks yaml"
grep -q 'cp -a "$STOCK"' "$BIN/thor-remap-menu" && bad "remap-menu still copies stock yaml" \
  || ok "remap-menu does not fork stock yaml"

echo "=== generate from empty overrides == stock mapping size ==="
tmp=$(mktemp -d)
stock=$SRC/usr/share/thor/inputplumber/profiles/thor-desktop.yaml
python3 - "$stock" "$tmp" <<'PY' && ok "empty overlay mapping matches stock" || bad "empty overlay"
import sys, yaml
from pathlib import Path
from controls_model import load_stock, apply_overrides
stock = load_stock(Path(sys.argv[1]))
out = apply_overrides(stock, {"version": 1, "desktop": {}})
assert len(out["mapping"]) == len(stock["mapping"]), (len(out["mapping"]), len(stock["mapping"]))
print(f"         {len(stock['mapping'])} stock mappings")
PY

echo "=== override one button ==="
python3 - "$stock" <<'PY' && ok "West override becomes KeyEsc" || bad "override"
import yaml
from pathlib import Path
import sys
from controls_model import load_stock, apply_overrides, button_of
stock = load_stock(Path(sys.argv[1]))
out = apply_overrides(stock, {"desktop": {"West": {"action": "key_esc"}}})
found = None
for e in out["mapping"]:
    n, _ = button_of(e)
    if n == "West":
        found = e["target_events"]
assert found == [{"keyboard": "KeyEsc"}], found
# L1 still F19
for e in out["mapping"]:
    n, _ = button_of(e)
    if n == "LeftBumper":
        assert e["target_events"] == [{"keyboard": "KeyF19"}]
print("         West -> Esc; L1 still F19")
PY

echo "=== reserved L1 / AYN / L1+Start ==="
python3 - "$tmp" <<'PY' && ok "LeftBumper cannot be overridden" || bad "L1 reserved"
from pathlib import Path
import sys
from controls_model import set_desktop_action
try:
    set_desktop_action("LeftBumper", "key_esc", json_path=Path(sys.argv[1]) / "controls.json")
except ValueError:
    pass
else:
    raise SystemExit("L1 was not protected")
PY
python3 - "$tmp" <<'PY' && ok "L1+Start cannot be remapped" || bad "Start reserved"
from pathlib import Path
import sys
from controls_model import set_action
try:
    set_action("l1", "Start", "float", json_path=Path(sys.argv[1]) / "controls.json")
except ValueError:
    pass
else:
    raise SystemExit("L1+Start was not protected")
PY
python3 - "$tmp" <<'PY' && ok "Try/Undo restores only the edited button" || bad "one-button undo"
from pathlib import Path
import sys
from controls_model import (
    current_action, restore_button, set_action, snapshot_button,
)
p = Path(sys.argv[1]) / "undo.json"
set_action("desktop", "West", "osk", json_path=p)
set_action("desktop", "East", "key_esc", json_path=p)
snap = snapshot_button("desktop", "West", json_path=p)
set_action("desktop", "West", "key_enter", json_path=p)
assert current_action("desktop", "West", json_path=p) == "key_enter"
restore_button("desktop", "West", snap, json_path=p)
assert current_action("desktop", "West", json_path=p) == "osk"
assert current_action("desktop", "East", json_path=p) == "key_esc"
print("         West restored; East untouched")
PY

echo "=== parse error does not crash apply ==="
badjson=$tmp/bad.json
echo 'not-json' > "$badjson"
if PYTHONPATH=$LIB python3 -c "from pathlib import Path; from controls_model import load_overrides; load_overrides(Path('$badjson'))" 2>/dev/null; then
  bad "bad json was accepted"
else
  ok "bad json raises"
fi
rm -rf "$tmp"

echo
if (( fail )); then echo "FAILED"; exit 1; fi
echo "all controls.json offline checks passed"
