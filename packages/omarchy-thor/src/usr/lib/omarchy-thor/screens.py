# SPDX-License-Identifier: GPL-2.0-or-later
"""Where each Thor UI opens, and the physical size of each panel.

thor.lua (transform 3, scale 2.5):
  DSI-2 top    6.00"  1080×1920 @120  → 1920×1080 px  logical 768×432  ≈367 dpi
  DSI-1 bottom 3.92"  1080×1240 @60   → 1240×1080 px  logical 496×432  ≈419 dpi
  DP-1         USB-C DisplayPort, auto-right, scale auto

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
        scale = float(m.get("scale") or SCALE)
        # hyprctl width/height are the transformed pixel size of the mode.
        pw = int(m.get("width") or 0)
        ph = int(m.get("height") or 0)
        logical_w = int(round(pw / scale)) if pw and scale else 0
        logical_h = int(round(ph / scale)) if ph and scale else 0
        out.append({
            "name": name,
            "x": int(m.get("x") or 0),
            "y": int(m.get("y") or 0),
            "px_w": pw,
            "px_h": ph,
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


def screen_spec(name: str) -> dict:
    if name == "DSI-1":
        return BOTTOM
    return TOP
