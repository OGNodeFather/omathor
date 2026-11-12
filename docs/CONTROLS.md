# AYN Thor controller UI — per-screen layout and placement

Nothing here is kernel, DTS, bootloader, UFS, or partition work. Userspace only.

Face-button **letters** are Nintendo-style to match the Thor's printing
(A right, B bottom, X top, Y left). Mappings are by InputPlumber position
(South / East / North / West). Confirmed from reviews, **not yet pressed on a device**.

## Physical screens (`thor.lua`)

Both panels use **scale 2.5** and **transform 3** (270°, `wl_output`; same as xrandr
`right` / KWin Rotated270). Odd transform swaps the mode, then scale divides it.

| | Top | Bottom |
|---|---|---|
| Connector | DSI-2 | DSI-1 |
| Panel | 6.00" Chipone ICNA3520 | ~3.92" Chipwealth CH13726A |
| Mode | 1080×1920 @120 | 1080×1240 @60 |
| After transform 3 | **1920×1080** px | **1240×1080** px |
| Logical @ scale 2.5 | **768×432** | **496×432** |
| Physical DPI | ≈ 367 | ≈ 419 |
| Effective DPI at 2.5 | ≈ 147 | ≈ 168 |

External: `DP-1` preferred, `position = auto-right`, `scale = auto`.

## Tap targets

Policy: at least **48 dp** at that panel's DPI (Android convention), and **~9 mm**
where it actually fits.

| | Top (367 dpi) | Bottom (419 dpi) |
|---|---|---|
| 48 dp in logical px | ≈ 44 | ≈ 50 |
| 9 mm in logical px | ≈ 52 | ≈ 59 |

The bottom screen is 432 logical px tall. **Seven L1 rows cannot all be 9 mm**
(7 × 59 = 413, plus header and gaps). L1 tiles are therefore **≥ 48 dp**
(~52 logical / ~9.3 mm on the 3.92" panel) and the overflow test fails if they
shrink below that. The full-guide close control is ≥ 48 dp on the top panel.
The bottom-panel shortcut strip (Close / Maximize / WS / Guide) is denser than
48 dp — that row predates this guide and is not enlarged, because doing so
would steal the dashboard.

`thor-controls` is the same runtime-geometry path: one gtk4-layer-shell surface
bound with `set_monitor`, sized from hyprctl / GdkMonitor (odd transform swap,
then scale), cairo-clipped so it cannot spill onto the neighbouring panel.
Close, tabs, the action grid, footer, and the top-screen left button list are
≥ 48 dp. The left list scrolls — 17 desktop rows cannot all be 48 dp in 432
logical px, so extras sit below the fold.

Text: action titles ≥ 12.5 logical px (~31 physical / ~2.1 mm on top), hints ≥ 8.5.
That is larger than the old 12 px terminal guide, not 9 mm tall (9 mm is the
**hit** size).

Layouts are **authored per screen** in `packages/omarchy-thor/src/usr/lib/omarchy-thor/guide_draw.py`
and **sized at runtime** from `hyprctl monitors -j` / `GdkMonitor` geometry (odd transform
swaps the unrotated mode, then scale divides). The overlay never assumes 768×432: each
layer surface is `gtk_layer_set_monitor`'d onto one output and clipped to that output's
logical size. The bottom page is not a scaled copy of the top page, and neither page
may be taller than its output (that spilled the last L1 row onto DSI-1).

## Where each UI opens

| UI | Default output | Why |
|---|---|---|
| Full controller guide | **DSI-2 (top)** | 768×432 is the only Thor panel that fits three cards + footer without clipping. **Home** is the only opener (also Select → Controller guide, Setup → Controller → Controller guide, and the panel **Guide** button). Press Home again to close both screens. |
| L1 shortcut companion | **DSI-1 (bottom)** | 14 tiles at ≥ 48 dp plus the Remap tile. Shown together with the top guide when Home is pressed. Holding L1 still runs combos; it does **not** show an overlay. |
| `thor-controls` / remap | **`--output` if given**, else the focused/launch screen (DSI-1 uses the narrow layout). | Wide editor on DSI-2 / DP-1; compact chip+grid layout on DSI-1. Open from the Home-guide Remap tile (tap, or D-pad then A while the guide is open). Bare L1+A still floats. `thor-remap-menu` remains as a fallback. |
| On-screen keyboard | DSI-1 (existing `thor-osk`) | Unchanged. |
| Bottom control panel | DSI-1 exclusive (existing `thor-panel`) | Unchanged. |

### External display (`DP-1`)

While **either Thor panel is connected**, the guide and L1 tiles stay on the
Thor panels even if DP-1 is focused. A TV is the wrong place for a 6"/3.92"
control overlay.

### Lid closed / a panel missing

Omarchy's lid bind still runs `omarchy-system-lid-close` (locks if there is no
external). If DSI-2 is gone and DP-1 is up (clamshell), **both** guide pages
move to DP-1, each layout fitted into that output so nothing clips. If only
DSI-1 remains, both pages share it (still two layouts, not one stretched
design).

### Focus

The overlay is gtk4-layer-shell, **keyboard mode none**, exclusive zone −1
(does not resize windows). Hold-L1 never focuses DSI-1 and never paints a
popup, so the next L1 action hits the app you were using.

Tap anywhere, the ✕ control, or Home again dismisses both pages. Releasing L1
does **not** close them.

## Bindings this image ships (Phase 1)

Desktop, no modifier (Nintendo letters):

| Input | Action |
|---|---|
| Right stick | pointer |
| B / R2 | left click |
| A / L2 | right click |
| R1 | middle click; hold + right stick = scroll |
| D-pad / left stick | arrows |
| Start | Enter |
| Select | Omarchy menu |
| X | Escape |
| **Y** | **on-screen keyboard** (locked and unlocked; one bindl) |
| **Home** | **controller guide toggle** |
| **Back** | **XF86Back** (browser / files). Gamepad mode: nothing. |
| AYN | desktop ⇄ gamepad |
| Power | short = system menu; hold 5 s = poweroff |
| Vol ± | volume |

Hold L1:

| Combo | Action |
|---|---|
| D-pad up / down | window → top / bottom screen |
| D-pad left / right | prev / next window |
| B / R2 | app launcher |
| **A / L2** | **toggle floating** (was close) |
| **Select** | **close window** (was float) |
| Y | OSK |
| X | bottom control panel |
| **Start** | **power / system menu** (not new; L1+Start stays Power) |
| Remap tile (Home guide, bottom) | **thor-controls** — tap the tile, or D-pad to focus it then A while the guide is open. Bare L1+A still floats. Remap stays open after the guide closes. |
| R1 | terminal |
| Back | screenshot |
| L3 / R3 | prev / next workspace |
| Home | fullscreen |
| Vol ± | brightness of the focused screen |

Gamepad mode is unchanged (InputPlumber pass-through). AYN still toggles.

User remaps are **overrides** in `~/.config/omarchy-thor/controls.json`, applied on
top of stock YAML by `thor-controls-apply` / `thor-controls`. Four tabs:
Desktop, Hold L1, Gamepad, Per-app (focused window class at generate time).
Capture uses InputPlumber intercept then evdev (B cancels; AYN and L1 ignored).
Key/combo, Omarchy action, run-command, and scroll pickers write `TARGETS` /
`thor-l1.generated.lua` / `thor-commands.lua`. Try 15 s Keep/Undo snapshots
and restores **only the edited button**. AYN and L1 stay reserved; L1+Start
stays Power. `thor-pad-mode` loads the generated YAML and falls back to stock
on parse error. `thor-controls-apply reset` (or `thor-remap-menu --reset`)
clears overrides.

## Source of truth

`packages/omarchy-thor/src/usr/lib/omarchy-thor/controls_table.py` feeds:

- the Cairo overlay (`guide_draw.py` / `thor-guide`)
- `thor-guide --text` / `--l1-show` (SSH, `thor-button-guide` wrapper)
- `tools/test-controller-guide.sh` (diff against `thor-l1.lua` LAYER)

## Screenshots

Headless PNGs at each output's **runtime logical size × monitor scale** (not a
stretch of the other screen, and not a hardcoded 768×432 canvas):

- `docs/controls/mockup-home-guide-top.png` — live Home guide, DSI-2 768×432 @ 2.5 → 1920×1080
- `docs/controls/mockup-home-guide-bottom.png` — live companion, DSI-1 496×432 @ 2.5 → 1240×1080
- `docs/controls/mockup-home-guide-both.png` — stacked pair at thor.lua (bottom centred at x=136)
- `docs/controls/legend-top.png` — same top layout (screenshot name)
- `docs/controls/legend-bottom.png` — same bottom layout (screenshot name)
- `docs/controls/legend-external-1920x1080.png` — DP-1 1920×1080 @ 1
- `docs/controls/legend-top-scale2.png` — DSI-2 at thorch's alt scale 2 (960×540 → 1920×1080)
- `docs/controls/legend-bottom-scale2.png` — DSI-1 at scale 2 (620×540 → 1240×1080)
- `docs/controls/remap-top.png` / `remap-bottom.png` — main editor at 768×432@2.5 and 496×432
- `docs/controls/remap-{l1,gamepad,perapp,capture,keys,omarchy,command,try}-{top,bottom}.png` — the other tabs and editor views at both Thor sizes
- `docs/controls/remap-external-1920x1080.png` — DP-1 1920×1080 @ 1
- `docs/controls/remap-top-scale2.png` — DSI-2 at thorch's alt scale 2 (960×540 → 1920×1080)
- `docs/controls/remap-bottom-scale2.png` — DSI-1 at scale 2 (620×540 → 1240×1080)

Regenerate: `PYTHONPATH=packages/omarchy-thor/src/usr/lib/omarchy-thor python3 packages/omarchy-thor/src/usr/bin/thor-guide --screenshot docs/controls` and `…/thor-controls --screenshot docs/controls`.

`--check-overflow` is the same paint path and fails the package tests if any
box leaves its canvas or L1 tiles drop below 48 dp, at every geometry above.

## Verified vs untested

**Verified from source / offline:** geometry vs `thor.lua`, overflow of the
painted layouts, LAYER vs `controls_table.L1_BINDS`, Nintendo letter map in
`thor-remap-menu`, menu / panel / Home / Y binds.

**Untested on Thor hardware:** overlay on the real panels, gtk4-layer-shell
output binding, Home opening both screens together, hold-L1 with no overlay,
the Remap D-pad+A vs L1+A=Float race, InputPlumber intercept / GamepadOnly nav,
capture of every button, Try 15 s on a live profile, per-app class from
`hyprctl activewindow`, command binds after `hyprctl reload`, and whether the
printed letters match Nintendo.
