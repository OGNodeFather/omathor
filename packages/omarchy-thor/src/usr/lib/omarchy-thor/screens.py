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
  thor-controls / remap  → `--output` if given, else the focused/launch screen
                           (DSI-1 uses the narrow layout; DSI-2 / DP-1 the wide one).
  Lid closed + DP-1      → both UIs move to the external (clamshell).
  Only one Thor panel    → that panel hosts both (stacked, not clipped).
"""
from __future__ import annotations

import json
import os
import subprocess
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Callable

from controls_table import BOTTOM, SCALE, TOP

# GdkMonitor origin slop. thor.lua centres DSI-1 under DSI-2:
#   x = (768 - 496) / 2 = 136, y = 432
# The old ±16 x window missed that 136 px offset, so find_gdk_monitor
# returned None, gtk4-layer-shell never got set_monitor, and the compositor
# mapped the 496×432 L1 legend onto the focused top panel (DSI-2).
ORIGIN_X_SLACK = 180
ORIGIN_Y_SLACK = 24

MIN_APP_LOGICAL_W = 0  # remap has a dedicated narrow layout for DSI-1 (496×432)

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


def pick_app_output(
    mons: list[dict[str, Any]] | None = None,
    focused: str | None = None,
    forced: str | None = None,
) -> str:
    """Screen for thor-controls / the remap app.

    `--output` wins. Otherwise the launch/focused screen (narrow DSI-1 uses the
    bottom layout). Else DSI-2, else the largest remaining output.
    """
    mons = list_hypr_monitors() if mons is None else mons
    by_name = {m["name"]: m for m in mons}
    if forced and (not mons or forced in by_name):
        return forced
    if focused is None:
        focused = next((m["name"] for m in mons if m.get("focused")), None)
    if focused and focused in by_name:
        return focused
    names = _names(mons)
    if "DSI-2" in names:
        return "DSI-2"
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


def monitor_debug_enabled() -> bool:
    v = (os.environ.get("THOR_MONITOR_DEBUG") or "").strip().lower()
    return v not in ("", "0", "false", "no", "off")


def bind_log_path() -> Path:
    cache = Path(os.environ.get("XDG_CACHE_HOME") or (Path.home() / ".cache"))
    return cache / "omarchy-thor" / "monitor-bind.log"


def log_monitor_bind(msg: str) -> None:
    """Always append a bind decision. Truncate the file if it grows past 256 KiB."""
    path = bind_log_path()
    line = f"{datetime.now(timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')} {msg}\n"
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        if path.is_file() and path.stat().st_size > 256 * 1024:
            try:
                tail = path.read_bytes()[-128 * 1024 :]
                path.write_bytes(tail)
            except OSError:
                pass
        with path.open("a", encoding="utf-8") as fh:
            fh.write(line)
    except OSError:
        pass
    if monitor_debug_enabled():
        try:
            sys_stderr = __import__("sys").stderr
            sys_stderr.write(line)
        except Exception:
            pass


def _norm_gdk_logical(
    w: int, h: int, scale: float, fallback_scale: float = SCALE
) -> tuple[int, int]:
    """Turn a GdkMonitor geometry into landscape logical px.

    GDK on this stack has returned: already-logical 496×432, portrait 432×496,
    or physical 1240×1080 with scale_factor 1 or 2.5. None of those should miss
    DSI-1 when the caller asked for 496×432.
    """
    w, h = int(w), int(h)
    if w <= 0 or h <= 0:
        return (0, 0)
    try:
        sc = float(scale) if scale else 1.0
    except (TypeError, ValueError):
        sc = 1.0
    if max(w, h) >= 1000:
        if h > w:
            w, h = h, w
        div = sc if sc > 1.01 else float(fallback_scale)
        if div <= 0:
            div = float(fallback_scale)
        w, h = int(round(w / div)), int(round(h / div))
    elif w < h:
        w, h = h, w
    return (w, h)


def _gdk_monitor_snapshot(mon: Any) -> dict[str, Any]:
    conn = ""
    desc = ""
    try:
        conn = (mon.get_connector() if hasattr(mon, "get_connector") else "") or ""
    except Exception:
        conn = ""
    try:
        desc = (mon.get_description() if hasattr(mon, "get_description") else "") or ""
    except Exception:
        desc = ""
    x = y = w = h = 0
    try:
        g = mon.get_geometry()
        x, y, w, h = int(g.x), int(g.y), int(g.width), int(g.height)
    except Exception:
        pass
    try:
        scale = float(mon.get_scale_factor()) if hasattr(mon, "get_scale_factor") else 1.0
    except Exception:
        scale = 1.0
    return {
        "native": mon,
        "connector": str(conn),
        "description": str(desc),
        "x": x,
        "y": y,
        "w": w,
        "h": h,
        "scale": scale,
        "logical": _norm_gdk_logical(w, h, scale),
    }


def collect_gdk_snapshots(monitors: Any | None = None) -> list[dict[str, Any]]:
    """List GdkMonitor snapshots. `monitors` is a list of fakes, or a Gio ListModel."""
    if monitors is None:
        try:
            from gi.repository import Gdk
        except ImportError:
            return []
        display = Gdk.Display.get_default()
        if display is None:
            return []
        try:
            monitors = display.get_monitors()
        except Exception:
            return []
    if isinstance(monitors, (list, tuple)):
        return [_gdk_monitor_snapshot(m) for m in monitors]
    n = monitors.get_n_items() if hasattr(monitors, "get_n_items") else 0
    out = []
    for i in range(n):
        try:
            out.append(_gdk_monitor_snapshot(monitors.get_item(i)))
        except Exception:
            continue
    return out


def _snap_brief(s: dict[str, Any]) -> str:
    conn = s.get("connector") or "None"
    desc = (s.get("description") or "").replace("\n", " ")[:40]
    lw, lh = s.get("logical") or (0, 0)
    return (
        f"conn={conn!s} desc={desc!r} geom={s.get('x')},{s.get('y')} "
        f"{s.get('w')}x{s.get('h')}@{s.get('scale')} logical={lw}x{lh}"
    )


def find_gdk_monitor(
    connector: str,
    logical: tuple[int, int],
    origin: tuple[int, int] | None = None,
    *,
    monitors: Any | None = None,
    log_tag: str = "",
    quiet: bool = False,
):
    """GdkMonitor for one named output. Never the focused/first monitor.

    RCA (pkgrel 39, real Thor): gtk4-layer-shell with a NULL output maps onto
    the focused monitor (DSI-2). This function returned None because:
      1. GdkMonitor.get_connector() is often None on this GTK/Wayland stack
         (screens.py find_gdk_monitor, connector exact-match).
      2. get_description() is the panel model string, not "DSI-1".
      3. origin match used ±16 x / ±8 y (old line ~296). thor.lua DSI-1 is at
         position "136x432" (line 23); 136 > 16, so origin never hit. GDK may
         also report x=0 (output-local) vs hyprctl 136 (layout).
      4. size match compared raw geometry; GDK may report 1240×1080 physical
         or a portrait swap, so {gw,gh}=={496,432} failed.
    Callers then skipped gtk_layer_set_monitor and still presented, so the
    496×432 L1 legend appeared as a narrow column on the 768×432 top panel
    with Waybar above. Never fall back to focused/first; return None instead.
    """
    snaps = collect_gdk_snapshots(monitors)
    want = (connector or "").strip().lower()
    want_w, want_h = int(logical[0]), int(logical[1])
    want_box = {want_w, want_h}
    tag = log_tag or want or "gdk"
    picked: dict[str, Any] | None = None
    reason = "no-match"

    def _dump(why: str, hit: dict[str, Any] | None) -> None:
        parts = [
            f"[{tag}] {why}",
            f"want={connector} logical={want_w}x{want_h}",
            f"origin={origin}",
            f"n={len(snaps)}",
        ]
        if hit is not None:
            parts.append(f"picked={_snap_brief(hit)}")
        if monitor_debug_enabled() or hit is None:
            for i, s in enumerate(snaps):
                parts.append(f"  [{i}] {_snap_brief(s)}")
        if not snaps:
            parts.append("gdk-list-empty")
        log_monitor_bind(" ".join(parts))

    if not snaps:
        if not quiet:
            _dump("gdk-list-empty", None)
        return None

    named = [
        s for s in snaps
        if want and (s["connector"] or "").strip().lower() == want
    ]
    if named:
        picked, reason = named[0], "connector-exact"
    if picked is None:
        named = [
            s for s in snaps
            if want and (s["description"] or "").strip().lower() == want
        ]
        if named:
            picked, reason = named[0], "description-exact"
    if picked is None and want:
        named = [
            s for s in snaps
            if want in (s["connector"] or "").strip().lower()
            or want in (s["description"] or "").strip().lower()
        ]
        if named:
            picked, reason = named[0], "name-contains"
    if picked is None and origin is not None:
        ox, oy = int(origin[0]), int(origin[1])
        positioned = [
            s for s in snaps
            if abs(int(s["y"]) - oy) <= ORIGIN_Y_SLACK
            and abs(int(s["x"]) - ox) <= ORIGIN_X_SLACK
        ]
        if positioned:
            sized_pos = [
                s for s in positioned
                if set(s["logical"]) == want_box or {int(s["w"]), int(s["h"])} == want_box
            ]
            pool = sized_pos or positioned
            pool.sort(key=lambda s: abs(int(s["x"]) - ox) + abs(int(s["y"]) - oy))
            picked, reason = pool[0], "origin" if not sized_pos else "origin+size"
    if picked is None:
        sized = [
            s for s in snaps
            if set(s["logical"]) == want_box or {int(s["w"]), int(s["h"])} == want_box
        ]
        if len(sized) == 1:
            picked, reason = sized[0], "unique-size"
        elif len(sized) > 1:
            # Two panels can share a height of 432; prefer lower y for the
            # narrower (bottom) box, upper y for the wider (top) box.
            if want_w <= 640:
                sized.sort(key=lambda s: int(s["y"]), reverse=True)
                picked, reason = sized[0], "size-lower-y"
            else:
                sized.sort(key=lambda s: int(s["y"]))
                picked, reason = sized[0], "size-upper-y"
    if picked is None:
        lw_lo, lw_hi = (460, 640) if want_w <= 640 else (720, 1000)
        band = [
            s for s in snaps
            if lw_lo <= int(s["logical"][0]) <= lw_hi
            and 400 <= int(s["logical"][1]) <= 560
        ]
        if band:
            if want_w <= 640:
                band.sort(key=lambda s: int(s["y"]), reverse=True)
                picked, reason = band[0], "bottom-band"
            else:
                band.sort(key=lambda s: int(s["y"]))
                picked, reason = band[0], "top-band"

    if picked is None:
        if not quiet:
            _dump("no-match-refusing-focused-fallback", None)
        return None
    if not quiet or monitor_debug_enabled():
        _dump(reason, picked)
    return picked["native"]


def attach_output_bind(
    try_bind: Callable[[], bool],
    *,
    tag: str,
    connector: str,
    logical: tuple[int, int],
    origin: tuple[int, int] | None,
    interval_ms: int = 50,
    max_tries: int = 40,
) -> None:
    """Retry try_bind until it succeeds. Never present on the focused output.

    GDK's monitor list can be empty at first map (items-changed fires later).
    Callers must not win.present() until try_bind returns True.
    """
    if try_bind():
        return
    state = {"n": 0, "done": False}

    def give_up() -> None:
        log_monitor_bind(
            f"[{tag}] refusing-focused-fallback want={connector} "
            f"logical={logical[0]}x{logical[1]} origin={origin} "
            f"tries={state['n']} — not mapping; see {bind_log_path()}"
        )

    def tick() -> bool:
        if state["done"]:
            return False
        state["n"] += 1
        if try_bind():
            state["done"] = True
            return False
        if state["n"] >= max_tries:
            give_up()
            return False
        return True

    try:
        from gi.repository import Gdk, GLib
    except ImportError:
        give_up()
        return
    GLib.timeout_add(interval_ms, tick)
    try:
        display = Gdk.Display.get_default()
        if display is None:
            return
        model = display.get_monitors()

        def on_change(*_a: Any) -> None:
            if not state["done"] and try_bind():
                state["done"] = True

        model.connect("items-changed", on_change)
    except Exception:
        pass


def screen_spec(name: str) -> dict:
    if name == "DSI-1":
        return BOTTOM
    return TOP
