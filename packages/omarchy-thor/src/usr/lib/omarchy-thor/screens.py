# SPDX-License-Identifier: GPL-2.0-or-later
"""Where each Thor UI opens, and the physical size of each panel.

thor.lua (transform 3, scale 2.5):
  DSI-2 top    6.00"  1080×1920 @120  → 1920×1080 px  logical 768×432  ≈367 dpi
  DSI-1 bottom 3.92"  1080×1240 @60   → 1240×1080 px  logical 496×432  ≈419 dpi
  DP-1         USB-C DisplayPort, auto-right, scale auto

hyprctl monitors -j width/height are Hyprland m_pixelSize (the unrotated
mode), not the layout size. Odd transform swaps, then scale divides:
  logical = (mode_h / scale, mode_w / scale) when transform is 90°/270°.
Dividing the unrotated box by scale (432×768 / 432×496) is what made the
controller guide a tall narrow column that spilled DSI-2 onto DSI-1.

thorch-display-setup used scale 2 at runtime (960×540 / 620×540); thor.lua
follows the kwin JSON and keeps 2.5. Layouts must fit either.

Placement (do not just dump every overlay on the focused output):
  Full controller guide  → DSI-2 (top). Never DP-1 while a Thor panel is up.
  L1 shortcut tiles      → DSI-1 (bottom). Same fallback as the guide if DSI-1 is gone.
  thor-controls / remap  → the screen it was launched from if that screen's logical
                           width is ≥768 (the top panel, or a typical external);
                           otherwise DSI-2; otherwise the largest remaining output.
  Lid closed + DP-1      → both UIs move to the external (clamshell).
  Only one Thor panel    → that panel hosts both (stacked, not clipped).
"""
from __future__ import annotations

import json
import os
import subprocess
from typing import Any

from controls_table import BOTTOM, SCALE, TOP

MIN_APP_LOGICAL_W = 768  # remap / thor-controls needs the top-panel width

# Headless renders / overflow checks: true runtime boxes plus the scale-2 alt.
VERIFY_LAYOUTS = (
    {"kind": "full", "logical": (768, 432), "scale": 2.5, "name": "legend-top",
     "dpi": TOP["dpi"]},
    {"kind": "l1", "logical": (496, 432), "scale": 2.5, "name": "legend-bottom",
     "dpi": BOTTOM["dpi"]},
    {"kind": "full", "logical": (1920, 1080), "scale": 1.0, "name": "legend-external-1920x1080",
     "dpi": 96.0},
    {"kind": "full", "logical": (960, 540), "scale": 2.0, "name": "legend-top-scale2",
     "dpi": TOP["dpi"]},
    {"kind": "l1", "logical": (620, 540), "scale": 2.0, "name": "legend-bottom-scale2",
     "dpi": BOTTOM["dpi"]},
)

# thor-controls: same runtime boxes. Design is 768×432; paint scales to fill.
REMAP_VERIFY = (
    {"logical": (768, 432), "scale": 2.5, "name": "remap-top", "dpi": TOP["dpi"]},
    {"logical": (496, 432), "scale": 2.5, "name": "remap-bottom", "dpi": BOTTOM["dpi"]},
    {"logical": (1920, 1080), "scale": 1.0, "name": "remap-external-1920x1080", "dpi": 96.0},
    {"logical": (960, 540), "scale": 2.0, "name": "remap-top-scale2", "dpi": TOP["dpi"]},
    {"logical": (620, 540), "scale": 2.0, "name": "remap-bottom-scale2", "dpi": BOTTOM["dpi"]},
)


def logical_size_from_monitor(
    mon: dict[str, Any], fallback: tuple[int, int] | None = None
) -> tuple[int, int]:
    """Logical width×height from a hyprctl monitors -j (or Gdk-shaped) dict.

    Same swap-on-odd-transform as thor.lua thor_float_cap and thor-panel-ui:
    Hyprland JSON width/height are the unrotated mode (m_pixelSize). Odd
    transform swaps to the landscape box, then scale divides. Already-logical
    values (both sides < 1000) are used as-is, with a portrait→landscape swap
    when transform is odd so 432×768 never becomes the overlay size.
    """
    fb = fallback or TOP["logical"]
    transform = int(mon.get("transform") or 0)
    try:
        scale = float(mon.get("scale") or SCALE)
    except (TypeError, ValueError):
        scale = SCALE
    if scale <= 0:
        scale = SCALE
    w, h = mon.get("width"), mon.get("height")
    if not isinstance(w, (int, float)) or not isinstance(h, (int, float)):
        lw, lh = mon.get("logical_w"), mon.get("logical_h")
        if isinstance(lw, (int, float)) and isinstance(lh, (int, float)) and lw > 0 and lh > 0:
            w, h = int(lw), int(lh)
        else:
            return fb
    else:
        w, h = int(w), int(h)
    if w <= 0 or h <= 0:
        return fb
    if max(w, h) >= 1000:
        if transform % 2 == 1:
            w, h = h, w
        w, h = int(w / scale), int(h / scale)
    elif transform % 2 == 1 and w < h:
        # Portrait box on a landscape transform-3 panel: the swap was skipped.
        w, h = h, w
    return w, h


def resolve_surface_size(
    hypr: tuple[int, int], gdk: tuple[int, int] | None = None
) -> tuple[int, int]:
    """Size of one layer surface: compositor logical, never taller than the output.

    If GdkMonitor reports the same pair swapped (forgot the rotation), keep the
    hyprctl orientation. Otherwise keep hyprctl width and clamp height so a
    mismatched GDK box cannot spill onto the neighbouring panel.
    """
    hw, hh = int(hypr[0]), int(hypr[1])
    if hw <= 0 or hh <= 0:
        return hypr
    if not gdk:
        return (hw, hh)
    gw, gh = int(gdk[0]), int(gdk[1])
    if gw <= 0 or gh <= 0:
        return (hw, hh)
    if {gw, gh} == {hw, hh}:
        return (hw, hh)
    return (hw, min(hh, gh))


def list_hypr_monitors() -> list[dict[str, Any]]:
    try:
        raw = subprocess.check_output(
            ["hyprctl", "monitors", "-j"], stderr=subprocess.DEVNULL, timeout=2
        )
        data = json.loads(raw.decode())
    except (OSError, subprocess.SubprocessError, json.JSONDecodeError, ValueError):
        return []
    if not isinstance(data, list):
        return []
    out = []
    for m in data:
        if not isinstance(m, dict) or m.get("disabled"):
            continue
        name = m.get("name") or m.get("description") or ""
        if not name:
            continue
        try:
            scale = float(m.get("scale") or SCALE)
        except (TypeError, ValueError):
            scale = SCALE
        logical_w, logical_h = logical_size_from_monitor(m)
        out.append({
            "name": name,
            "x": int(m.get("x") or 0),
            "y": int(m.get("y") or 0),
            "width": m.get("width"),
            "height": m.get("height"),
            "px_w": int(m.get("width") or 0),
            "px_h": int(m.get("height") or 0),
            "scale": scale,
            "logical_w": logical_w,
            "logical_h": logical_h,
            "focused": bool(m.get("focused")),
            "transform": int(m.get("transform") or 0),
        })
    return out


def _names(mons: list[dict[str, Any]]) -> set[str]:
    return {m["name"] for m in mons}


def _largest(mons: list[dict[str, Any]], exclude: set[str] | None = None) -> str | None:
    exclude = exclude or set()
    cand = [m for m in mons if m["name"] not in exclude]
    if not cand:
        return None
    cand.sort(key=lambda m: (m["logical_w"] * m["logical_h"], m["logical_w"]), reverse=True)
    return cand[0]["name"]


def _thor_panel_names(mons: list[dict[str, Any]]) -> set[str]:
    return {n for n in _names(mons) if n.startswith("DSI-")}


def pick_guide_outputs(mons: list[dict[str, Any]] | None = None) -> tuple[str, str]:
    """(full_guide_output, l1_output). Prefers the two Thor panels."""
    mons = list_hypr_monitors() if mons is None else mons
    names = _names(mons)
    thor = _thor_panel_names(mons)
    top = "DSI-2" if "DSI-2" in names else None
    bot = "DSI-1" if "DSI-1" in names else None
    if top is None:
        # Lid closed or DSI-2 unplugged: stay on a Thor panel if one remains,
        # otherwise the largest output (typically DP-1 in clamshell).
        top = "DSI-1" if "DSI-1" in names else _largest(mons)
    if bot is None:
        bot = "DSI-1" if "DSI-1" in names else top
    # Never park the guide on an external while a Thor panel is connected,
    # even if that external is focused.
    if thor:
        if top not in thor:
            top = next(iter(sorted(thor, reverse=True)))  # DSI-2 before DSI-1
        if bot not in thor:
            bot = "DSI-1" if "DSI-1" in thor else top
    if not top:
        top = os.environ.get("THOR_GUIDE_TOP", TOP["name"])
    if not bot:
        bot = os.environ.get("THOR_GUIDE_BOTTOM", BOTTOM["name"])
    return top, bot


def pick_app_output(mons: list[dict[str, Any]] | None = None, focused: str | None = None) -> str:
    """Screen for thor-controls / the remap app.

    Launch-from screen if it is wide enough (top panel or a monitor), else the
    top Thor panel, else the largest remaining output.
    """
    mons = list_hypr_monitors() if mons is None else mons
    by_name = {m["name"]: m for m in mons}
    if focused is None:
        focused = next((m["name"] for m in mons if m.get("focused")), None)
    if focused and focused in by_name and by_name[focused]["logical_w"] >= MIN_APP_LOGICAL_W:
        return focused
    names = _names(mons)
    if "DSI-2" in names:
        return "DSI-2"
    if focused and focused in by_name:
        return focused
    return _largest(mons) or os.environ.get("THOR_APP_OUTPUT", TOP["name"])


def logical_for(name: str, mons: list[dict[str, Any]] | None = None) -> tuple[int, int]:
    mons = list_hypr_monitors() if mons is None else mons
    for m in mons:
        if m["name"] == name and m["logical_w"] > 0:
            return m["logical_w"], m["logical_h"]
    if name == "DSI-1":
        return BOTTOM["logical"]
    return TOP["logical"]


def hypr_output(name: str, mons: list[dict[str, Any]] | None = None) -> dict[str, Any] | None:
    mons = list_hypr_monitors() if mons is None else mons
    for m in mons:
        if m["name"] == name:
            return m
    return None


def gdk_monitor_logical(mon: Any) -> tuple[int, int] | None:
    """GdkMonitor geometry in application pixels (the box GTK will allocate)."""
    try:
        g = mon.get_geometry()
        w, h = int(g.width), int(g.height)
    except Exception:
        return None
    if w <= 0 or h <= 0:
        return None
    return w, h


def find_gdk_monitor(
    connector: str,
    logical: tuple[int, int],
    origin: tuple[int, int] | None = None,
):
    """GdkMonitor for one named output. Never the focused/first monitor."""
    try:
        from gi.repository import Gdk
    except ImportError:
        return None
    display = Gdk.Display.get_default()
    if display is None:
        return None
    try:
        mons = display.get_monitors()
    except Exception:
        return None
    named: list = []
    positioned: list = []
    sized: list = []
    n = mons.get_n_items() if hasattr(mons, "get_n_items") else 0
    want = connector.strip().lower()
    for i in range(n):
        m = mons.get_item(i)
        conn = (m.get_connector() if hasattr(m, "get_connector") else "") or ""
        desc = ((m.get_description() or "") if hasattr(m, "get_description") else "") or ""
        if conn.strip().lower() == want or desc.strip().lower() == want:
            named.append(m)
            continue
        try:
            g = m.get_geometry()
        except Exception:
            continue
        gx, gy = int(g.x), int(g.y)
        gw, gh = int(g.width), int(g.height)
        if origin is not None:
            same_origin = abs(gy - origin[1]) <= 8 and abs(gx - origin[0]) <= 16
        else:
            same_origin = False
        same_box = {gw, gh} == {int(logical[0]), int(logical[1])}
        if same_origin:
            positioned.append(m)
        elif same_box:
            sized.append(m)
    if named:
        return named[0]
    if positioned:
        return positioned[0]
    if sized:
        return sized[0]
    return None


def screen_spec(name: str) -> dict:
    if name == "DSI-1":
        return BOTTOM
    return TOP
