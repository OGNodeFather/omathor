#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Approval mockups at true Thor runtime geometries. Does not change live UI.

Top DSI-2  768×432 logical @ scale 2.5 → 1920×1080
Bottom DSI-1 496×432 logical @ scale 2.5 → 1240×1080

Layouts are authored per screen (bottom is not a squashed copy of top).
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

LIB = Path(__file__).resolve().parent.parent / "src/usr/lib/omarchy-thor"
sys.path.insert(0, str(LIB))

import cairo  # noqa: E402

from controls_draw import (  # noqa: E402
    ACTIONS,
    DEFAULT_ACTION,
    DETAIL,
    LEFT_ROWS,
    SEL_FILL,
)
from controls_table import BOTTOM, BOTTOM_TAP_48DP, SCALE, TOP, TOP_TAP_48DP  # noqa: E402
from guide_draw import (  # noqa: E402
    Recorder,
    _begin_output,
    _circle,
    _font,
    _new_badge,
    _rr,
    _set,
    _text,
    _title_block,
    load_theme,
    paint_glyphs,
)

# Stock Hold-L1 tiles (Start = Power). Live L1_TILES on this branch is not used.
L1_STOCK = [
    {"glyph": [{"k": "dpad", "arms": "ud"}], "title": "Window to", "hint": "top / bottom screen"},
    {"glyph": [{"k": "dpad", "arms": "lr"}], "title": "Prev / next", "hint": "window (Alt-Tab)"},
    {"glyph": [{"k": "face", "pos": "south", "letter": "B"}, {"k": "bumper", "t": "R2"}],
     "title": "App launcher", "hint": ""},
    {"glyph": [{"k": "select"}], "title": "Close window", "hint": "was L1 + right button", "new": True},
    {"glyph": [{"k": "face", "pos": "west", "letter": "Y"}], "title": "Keyboard", "hint": ""},
    {"glyph": [{"k": "face", "pos": "north", "letter": "X"}], "title": "Control panel", "hint": "bottom screen"},
    {"glyph": [{"k": "bumper", "t": "R1"}], "title": "Terminal", "hint": ""},
    {"glyph": [{"k": "start"}], "title": "Power menu", "hint": "L1 + Start", "new": True},
    {"glyph": [{"k": "stickclick", "which": "L3"}, {"k": "stickclick", "which": "R3"}],
     "title": "Workspace", "hint": "prev / next"},
    {"glyph": [{"k": "home"}], "title": "Fullscreen", "hint": ""},
    {"glyph": [{"k": "back"}], "title": "Screenshot", "hint": ""},
    {"glyph": [{"k": "vol"}], "title": "Brightness", "hint": "focused screen"},
    {"glyph": [{"k": "face", "pos": "east", "letter": "A"}, {"k": "bumper", "t": "L2"}],
     "title": "Float window", "hint": "", "new": True},
    {"glyph": [{"k": "ayn"}], "title": "Gamepad mode", "hint": "works without L1 too"},
]

TABS = ("Desktop", "Hold L1", "Gamepad", "Per-app")
KEY_ROWS = [
    "Enter", "Escape", "Space", "Tab", "Back (XF86Back)",
    "Ctrl+C", "Ctrl+V", "Super+Enter", "Alt+Tab", "Print",
]
OMARCHY_ROWS = [
    "App launcher", "Terminal", "Screenshot", "Omarchy menu", "Power menu",
    "Controller guide", "On-screen keyboard", "Close window", "Toggle float",
    "Fullscreen", "Workspace prev", "Workspace next", "Volume up", "Brightness up",
]
CURRENT_LABEL = "On-screen keyboard"
PAD = 8


def _tap(screen: dict) -> float:
    """48dp in this panel's logical px, rounded up so the overflow floor passes."""
    raw = 48.0 * (screen["dpi"] / 160.0) / SCALE
    return math.ceil(raw * 4) / 4  # 0.25 px grid, always ≥ 48dp


def _floor(screen: dict) -> float:
    return 48.0 * (screen["dpi"] / 160.0) / SCALE - 0.5


def _chevron(cr, x: float, y: float, color: str) -> None:
    _set(cr, color)
    cr.move_to(x, y - 1.8)
    cr.line_to(x + 6.2, y - 1.8)
    cr.line_to(x + 3.1, y + 2.4)
    cr.close_path()
    cr.fill()


def _btn(cr, canvas, theme, x, y, w, h, lab, primary=False, name="") -> None:
    _rr(cr, x, y, w, h, 8)
    if primary:
        _set(cr, theme["accent"])
        cr.fill()
        _text(cr, x + w / 2, y + h / 2 + 3.5, lab, theme["page"], 9, "bold", anchor="center")
    else:
        _set(cr, theme["pill_bg"])
        cr.fill_preserve()
        _set(cr, theme["border"])
        cr.set_line_width(1.0)
        cr.stroke()
        _text(cr, x + w / 2, y + h / 2 + 3.5, lab, theme["fg"], 9, "bold", anchor="center")
    canvas.add(name or lab, x, y, w, h)
    canvas.tap(name or lab, w, h)


def _close(cr, rec, canvas, theme, W, tap: float) -> None:
    hit = tap
    hx, hy = W - PAD - hit, PAD * 0.5
    cx, cy, crd = hx + hit / 2, hy + hit / 2, 9
    _circle(cr, cx, cy, crd, fill=None, stroke=theme["border"], lw=1.1)
    _set(cr, theme["fg"])
    cr.set_line_width(1.3)
    d = 3.4
    cr.move_to(cx - d, cy - d)
    cr.line_to(cx + d, cy + d)
    cr.move_to(cx + d, cy - d)
    cr.line_to(cx - d, cy + d)
    cr.stroke()
    rec.add("close", hx, hy, hit, hit)
    rec.tap("close", hit, hit)
    canvas.add("close", hx, hy, hit, hit)


def _tabbar(cr, canvas, theme, x, y, w, h, active: str) -> None:
    n = len(TABS)
    gap = 6
    tw = (w - (n - 1) * gap) / n
    for i, lab in enumerate(TABS):
        tx = x + i * (tw + gap)
        on = lab == active
        _rr(cr, tx, y, tw, h, 8)
        if on:
            _set(cr, theme["accent"])
            cr.fill()
            _text(cr, tx + tw / 2, y + h / 2 + 4, lab, theme["page"], 9, "bold",
                  anchor="center")
        else:
            _set(cr, theme["border"])
            cr.set_line_width(1.1)
            cr.stroke()
            _text(cr, tx + tw / 2, y + h / 2 + 4, lab, theme["muted"], 9, "bold",
                  anchor="center")
        if lab == "Per-app":
            _chevron(cr, tx + tw - 14, y + h / 2, theme["page"] if on else theme["muted"])
        canvas.add(f"tab-{lab}", tx, y, tw, h)
        canvas.tap(f"tab-{lab}", tw, h)


def _action_cell(cr, canvas, theme, x, y, w, h, aid, lab, on, sub="") -> None:
    _rr(cr, x, y, w, h, 8)
    if on:
        _set(cr, SEL_FILL)
        cr.fill_preserve()
        _set(cr, theme["green"])
        cr.set_line_width(1.8)
        cr.stroke()
        color = theme["green"]
    else:
        _set(cr, theme["pill_bg"])
        cr.fill_preserve()
        _set(cr, theme["border"])
        cr.set_line_width(1.0)
        cr.stroke()
        color = theme["fg"]
    if sub and on:
        _text(cr, x + w / 2, y + h / 2 - 4, lab, color, 10, "bold", anchor="center")
        _text(cr, x + w / 2, y + h / 2 + 10, sub, theme["muted"], 8, anchor="center")
    else:
        _text(cr, x + w / 2, y + h / 2 + 4, lab, color, 10, "bold", anchor="center")
    canvas.add(f"action-{aid}", x, y, w, h)
    canvas.tap(f"action-{aid}", w, h)


def _action_grid(cr, canvas, theme, x, y, w, h, selected_aid=DEFAULT_ACTION) -> None:
    cols, rows = 3, 3
    gap = 8
    cell_w = (w - (cols - 1) * gap) / cols
    cell_h = (h - (rows - 1) * gap) / rows
    for i, (aid, lab) in enumerate(ACTIONS):
        c, r = i % cols, i // cols
        ax = x + c * (cell_w + gap)
        ay = y + r * (cell_h + gap)
        sub = "currently does this" if aid == selected_aid else ""
        _action_cell(cr, canvas, theme, ax, ay, cell_w, cell_h, aid, lab,
                     aid == selected_aid, sub=sub)


def _footer_row(cr, canvas, theme, x, y, w, h, buttons) -> None:
    n = len(buttons)
    gap = 8
    try_extra = 16 if any(b[2] for b in buttons) and n == 4 else 0
    base = (w - (n - 1) * gap - try_extra) / n
    bx = x
    for bid, lab, primary in buttons:
        bw = base + (try_extra if primary else 0)
        _btn(cr, canvas, theme, bx, y, bw, h, lab, primary, bid)
        bx += bw + gap


def paint_legend_bottom(cr, theme: dict, rec: Recorder | None = None) -> dict:
    """Hold-L1 legend at 496×432: stock 2×7 (Start = Power) + Remap bar, no footer note."""
    screen = BOTTOM
    tap = _tap(screen)
    rec, canvas, W, H, out_w, out_h, sx, sy = _begin_output(
        cr, theme, rec, screen["logical"], screen["logical"]
    )
    cr.set_line_cap(cairo.LINE_CAP_ROUND)

    bar_h = max(tap, 52.0)
    bar_x, bar_y, bar_w = PAD, 5.0, W - 2 * PAD
    # Page title on the left of the bar (not a tap target).
    title_w = 168
    _text(cr, bar_x + 6, bar_y + 18, "HOLD", theme["yellow"], 8, "bold")
    hx = bar_x + 38
    hx += paint_glyphs(cr, hx, bar_y + 16, [{"k": "bumper", "t": "L1"}], theme, 30) + 6
    _text(cr, hx, bar_y + 20, "shortcuts", theme["fg"], 13, "bold")
    _text(cr, bar_x + 6, bar_y + bar_h - 10, "release L1 to close", theme["muted"], 8)

    # Remap tile — ≥48dp, highlighted as the legend-local focus.
    rx = bar_x + title_w
    rw = bar_w - title_w
    ry, rh = bar_y, bar_h
    _rr(cr, rx, ry, rw, rh, 9)
    _set(cr, "#243044")
    cr.fill_preserve()
    _set(cr, theme["accent"])
    cr.set_line_width(1.8)
    cr.stroke()
    gy = ry + rh / 2
    paint_glyphs(
        cr, rx + 10, gy,
        [{"k": "touch"}, {"k": "face", "pos": "east", "letter": "A"}],
        theme, 90,
    )
    tx = rx + 92
    _title_block(
        cr, tx, gy, "Remap buttons", "tap or A", True, theme, rw - 102,
        fs=12.0, hint_fs=8.5,
    )
    canvas.add("remap", rx, ry, rw, rh)
    canvas.tap("remap", rw, rh)

    grid_y = bar_y + bar_h + 3
    bot = 6
    cols, rows = 2, 7
    gap = 2.5
    grid_h = H - grid_y - bot
    tile_w = (W - 2 * PAD - gap) / cols
    tile_h = (grid_h - (rows - 1) * gap) / rows
    canvas.tap("l1-tile-min", tile_w, tile_h)

    for i, tile in enumerate(L1_STOCK):
        c, r = i % cols, i // cols
        x = PAD + c * (tile_w + gap)
        y = grid_y + r * (tile_h + gap)
        _rr(cr, x, y, tile_w, tile_h, 9)
        _set(cr, theme["card"])
        cr.fill_preserve()
        _set(cr, theme["border"])
        cr.set_line_width(1.0)
        cr.stroke()
        canvas.add(f"tile-{i}-{tile['title']}", x, y, tile_w, tile_h)
        canvas.tap(f"tile-{i}", tile_w, tile_h)
        gy = y + tile_h / 2
        paint_glyphs(cr, x + 8, gy, tile["glyph"], theme, 88)
        _title_block(
            cr, x + 96, gy, tile["title"], tile.get("hint") or "",
            bool(tile.get("new")), theme, tile_w - 108,
            fs=11.5, hint_fs=8.0,
        )

    cr.restore()
    return {
        "kind": "l1",
        "logical": (out_w, out_h),
        "recorder": rec,
        "tile_h": tile_h * sy,
        "tile_w": tile_w * sx,
        "scale_xy": (sx, sy),
        "tap": tap,
    }


def _header_top(cr, rec, canvas, theme, W, tap, active="Desktop") -> float:
    h = tap
    y = (PAD * 0.5)
    _text(cr, PAD + 2, y + h / 2 + 5, "Controls", theme["fg"], 15, "bold")
    _close(cr, rec, canvas, theme, W, tap)
    tabs_x = 118
    tabs_w = W - tabs_x - tap - PAD - 6
    _tabbar(cr, canvas, theme, tabs_x, y, tabs_w, h, active)
    return y + h + 6


def _header_bottom(cr, rec, canvas, theme, W, tap, active="Desktop") -> float:
    h = tap
    y = 4.0
    _text(cr, PAD, y + h / 2 + 5, "Controls", theme["fg"], 13, "bold")
    _close(cr, rec, canvas, theme, W, tap)
    tabs_x = 92
    tabs_w = W - tabs_x - tap - PAD - 4
    _tabbar(cr, canvas, theme, tabs_x, y, tabs_w, h, active)
    return y + h + 5


def _left_list(cr, canvas, theme, x, y, w, avail_h, selected="West") -> None:
    n = len(LEFT_ROWS)
    gap = 3
    row_h = min(36.0, (avail_h - 14 - (n - 1) * gap) / n)
    for i, row in enumerate(LEFT_ROWS):
        ry = y + i * (row_h + gap)
        sel = row["id"] == selected
        _rr(cr, x, ry, w, row_h, 8)
        _set(cr, theme["card"])
        cr.fill_preserve()
        if sel:
            _set(cr, theme["accent"])
            cr.set_line_width(1.8)
        else:
            _set(cr, theme["border"])
            cr.set_line_width(1.0)
        cr.stroke()
        paint_glyphs(cr, x + 8, ry + row_h / 2, row["glyph"], theme, 52)
        _text(cr, x + 64, ry + row_h / 2 + 4, row["title"], theme["fg"], 11, "bold")
        canvas.add(f"row-{row['id']}", x, ry, w, row_h)
        canvas.tap(f"row-{row['id']}", w, row_h)
    more_y = y + n * (row_h + gap)
    _text(cr, x + 6, more_y + 10, "+ 9 more · scroll", theme["muted"], 8.5)


def _chip_row(cr, canvas, theme, x, y, w, h, selected="West") -> None:
    vis = LEFT_ROWS[:7]
    gap = 4
    cw = (w - (len(vis) - 1) * gap) / len(vis)
    for i, row in enumerate(vis):
        cx = x + i * (cw + gap)
        sel = row["id"] == selected
        _rr(cr, cx, y, cw, h, 8)
        _set(cr, theme["card"])
        cr.fill_preserve()
        if sel:
            _set(cr, theme["accent"])
            cr.set_line_width(1.8)
        else:
            _set(cr, theme["border"])
            cr.set_line_width(1.0)
        cr.stroke()
        paint_glyphs(cr, cx + 4, y + h / 2, row["glyph"], theme, cw - 8)
        canvas.add(f"row-{row['id']}", cx, y, cw, h)
        canvas.tap(f"row-{row['id']}", cw, h)


def _identity(cr, theme, x, y, w) -> float:
    title, sub = DETAIL["West"]
    _text(cr, x, y + 14, title, theme["fg"], 12, "bold")
    _font(cr, 12, "bold")
    gx = x + cr.text_extents(title).width + 8
    paint_glyphs(cr, gx, y + 10, LEFT_ROWS[3]["glyph"], theme, 36)
    _text(cr, gx + 34, y + 14, sub, theme["muted"], 8)
    _text(cr, x, y + 30, f"Currently: {CURRENT_LABEL}", theme["yellow"], 9, "bold")
    return 36


def _pane(cr, canvas, theme, x, y, w, h) -> None:
    _rr(cr, x, y, w, h, 10)
    _set(cr, theme["card"])
    cr.fill()
    canvas.add("detail", x, y, w, h)


def paint_remap(cr, theme: dict, view: str, screen: dict, rec: Recorder | None = None) -> dict:
    """view: main|capture|keys|omarchy|try. screen is TOP or BOTTOM."""
    tap = _tap(screen)
    rec, canvas, W, H, out_w, out_h, sx, sy = _begin_output(
        cr, theme, rec, screen["logical"], screen["logical"]
    )
    cr.set_line_cap(cairo.LINE_CAP_ROUND)
    bottom = screen is BOTTOM or screen["logical"] == BOTTOM["logical"]
    if bottom:
        body_y = _header_bottom(cr, rec, canvas, theme, W, tap)
    else:
        body_y = _header_top(cr, rec, canvas, theme, W, tap)

    fy = H - PAD - tap
    bh = tap

    if bottom:
        # Authored 496×432: not a squashed 768 copy.
        if view == "main":
            _chip_row(cr, canvas, theme, PAD, body_y, W - 2 * PAD, tap)
            y = body_y + tap + 6
            rx, rw = PAD, W - 2 * PAD
            rh = fy - 6 - y
            _pane(cr, canvas, theme, rx, y, rw, rh)
            inner_x, inner_w = rx + 10, rw - 20
            _text(cr, inner_x, y + 16, f"Currently: {CURRENT_LABEL}  ·  tap a glyph or press it",
                  theme["yellow"], 9, "bold")
            grid_y = y + 24
            grid_h = fy - 8 - grid_y
            _action_grid(cr, canvas, theme, inner_x, grid_y, inner_w, grid_h)
            _footer_row(
                cr, canvas, theme, inner_x, fy, inner_w, bh,
                [("reset-one", "Reset button", False), ("reset-all", "Reset all", False),
                 ("try", "Try for 15 s", True), ("save", "Save", False)],
            )
        else:
            rx, ry, rw = PAD, body_y, W - 2 * PAD
            rh = fy - 6 - ry
            _pane(cr, canvas, theme, rx, ry, rw, rh)
            inner_x, inner_w = rx + 10, rw - 20
            id_h = _identity(cr, theme, inner_x, ry + 4, inner_w)
            content_y = ry + 4 + id_h + 4
            _paint_view(
                cr, canvas, theme, view, inner_x, content_y, inner_w,
                fy - 8 - content_y, fy, bh, tap, compact=True,
            )
    else:
        list_x, list_w = PAD, 248
        _left_list(cr, canvas, theme, list_x, body_y, list_w, fy - body_y, "West")
        rx = list_x + list_w + 10
        rw = W - rx - PAD
        ry, rh = body_y, H - body_y - PAD
        _pane(cr, canvas, theme, rx, ry, rw, rh)
        inner_x, inner_w = rx + 12, rw - 24
        id_h = _identity(cr, theme, inner_x, ry + 6, inner_w)
        content_y = ry + 6 + id_h + 6
        _paint_view(
            cr, canvas, theme, view, inner_x, content_y, inner_w, fy - 8 - content_y,
            fy, bh, tap, compact=False,
        )

    cr.restore()
    return {
        "kind": view,
        "logical": (out_w, out_h),
        "recorder": rec,
        "scale_xy": (sx, sy),
        "tap": tap,
        "screen": "bottom" if bottom else "top",
    }


def _paint_view(cr, canvas, theme, view, x, y, w, h, fy, bh, tap, compact: bool) -> None:
    if view == "capture":
        box_h = max(tap * 2.2, h)
        _rr(cr, x, y, w, box_h, 10)
        _set(cr, theme["accent"])
        cr.set_dash([6, 4])
        cr.set_line_width(1.6)
        cr.stroke()
        cr.set_dash([])
        _text(cr, x + w / 2, y + box_h / 2 - 10, "Press the button you want to change",
              theme["fg"], 13 if compact else 14, "bold", anchor="center")
        _text(cr, x + w / 2, y + box_h / 2 + 10,
              "InputPlumber intercept · 8 s · B cancels · AYN/L1 ignored",
              theme["muted"], 8.5, anchor="center")
        canvas.add("capture", x, y, w, box_h)
        canvas.tap("capture", w, min(box_h, tap * 2))
        _btn(cr, canvas, theme, x, fy, w, bh, "Cancel (B)", name="cancel")
        return

    if view in ("keys", "omarchy"):
        items = KEY_ROWS if view == "keys" else OMARCHY_ROWS
        heading = "Key / combo" if view == "keys" else "Omarchy action"
        _text(cr, x, y + 12, heading, theme["accent"], 9, "bold")
        py = y + 20
        ph = tap
        gap = 4
        vis = max(1, int((fy - 8 - py) / (ph + gap)))
        for i, lab in enumerate(items[:vis]):
            ay = py + i * (ph + gap)
            on = i == 0
            _rr(cr, x, ay, w, ph, 8)
            if on:
                _set(cr, SEL_FILL)
                cr.fill_preserve()
                _set(cr, theme["green"])
                cr.set_line_width(1.6)
                cr.stroke()
                _text(cr, x + w / 2, ay + ph / 2 + 4, lab, theme["green"], 10, "bold",
                      anchor="center")
            else:
                _set(cr, theme["pill_bg"])
                cr.fill_preserve()
                _set(cr, theme["border"])
                cr.set_line_width(1.0)
                cr.stroke()
                _text(cr, x + w / 2, ay + ph / 2 + 4, lab, theme["fg"], 10, "bold",
                      anchor="center")
            canvas.add(f"pick-{i}", x, ay, w, ph)
            canvas.tap(f"pick-{i}", w, ph)
        more = max(0, len(items) - vis)
        _text(cr, x, fy - 6, f"+ {more} more · scroll · B back", theme["muted"], 8)
        half = (w - 8) / 2
        _btn(cr, canvas, theme, x, fy, half, bh, "Back (B)", name="back")
        _btn(cr, canvas, theme, x + half + 8, fy, half, bh, "Choose (A)", True, "choose")
        return

    if view == "try":
        _text(cr, x + w / 2, y + 28, "Trying this remap", theme["fg"], 14, "bold",
              anchor="center")
        _text(cr, x + w / 2, y + 50, f"Y → {CURRENT_LABEL}  ·  only this button",
              theme["muted"], 10, anchor="center")
        cy = y + (h * 0.55)
        _circle(cr, x + w / 2, cy, 34, fill=None, stroke=theme["accent"], lw=4)
        _text(cr, x + w / 2, cy + 6, "12", theme["fg"], 22, "bold", anchor="center")
        _text(cr, x + w / 2, cy + 52, "seconds left · Keep or Undo reverts only Y",
              theme["muted"], 8.5, anchor="center")
        half = (w - 8) / 2
        _btn(cr, canvas, theme, x, fy, half, bh, "Undo", name="undo")
        _btn(cr, canvas, theme, x + half + 8, fy, half, bh, "Keep", True, "keep")
        return

    # main
    cap_h = max(tap, 52.0)
    _rr(cr, x, y, w, cap_h, 8)
    _set(cr, theme["accent"])
    cr.set_dash([4, 3])
    cr.set_line_width(1.2)
    cr.stroke()
    cr.set_dash([])
    _text(cr, x + w / 2, y + cap_h / 2 - 6, "Press the controller button to edit…",
          theme["fg"], 11, "bold", anchor="center")
    _text(cr, x + w / 2, y + cap_h / 2 + 10, "or pick an action below", theme["muted"], 8,
          anchor="center")
    canvas.add("capture", x, y, w, cap_h)
    canvas.tap("capture", w, cap_h)
    grid_y = y + cap_h + 8
    note_h = 14
    grid_h = fy - 8 - note_h - grid_y
    _action_grid(cr, canvas, theme, x, grid_y, w, grid_h)
    _text(cr, x, fy - 4, "AYN and L1 stay reserved — a bad remap cannot lock you out.",
          theme["yellow"], 8)
    _footer_row(
        cr, canvas, theme, x, fy, w, bh,
        [("reset-one", "Reset button", False), ("reset-all", "Reset all", False),
         ("try", "Try for 15 s", True), ("save", "Save", False)],
    )


def _overflow(info: dict, screen: dict, extra_strict: tuple[str, ...] = ()) -> list[str]:
    rec: Recorder = info["recorder"]
    bad = rec.overflows()
    floor = _floor(screen)
    strict = {
        "close", "save", "try", "reset-one", "reset-all", "undo", "keep",
        "cancel", "back", "choose", "remap", "capture", "l1-tile-min",
        *extra_strict,
    }
    for name, w, h in rec.taps:
        check = (
            name in strict
            or name.startswith("tab-")
            or name.startswith("action-")
            or name.startswith("pick-")
            or name.startswith("tile-")
            or name.startswith("row-") and screen is BOTTOM
        )
        if check and min(w, h) < floor:
            bad.append(
                f"{name} tap {w:.1f}×{h:.1f} < 48dp floor {floor:.1f} "
                f"at {screen['logical'][0]}×{screen['logical'][1]}"
            )
    return bad


def render_approval_mockups(dest: str | Path, theme=None) -> list[dict]:
    dest = Path(dest)
    dest.mkdir(parents=True, exist_ok=True)
    theme = theme or load_theme()
    out: list[dict] = []
    bad: list[str] = []

    def shot(name, screen, painter):
        lw, lh = screen["logical"]
        sc = SCALE
        pw, ph = int(round(lw * sc)), int(round(lh * sc))
        surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, pw, ph)
        cr = cairo.Context(surf)
        cr.scale(sc, sc)
        info = painter(cr)
        path = dest / name
        surf.write_to_png(str(path))
        info["path"] = str(path)
        info["png_w"], info["png_h"] = pw, ph
        hits = _overflow(info, screen)
        info["overflow"] = hits
        if hits:
            bad.extend(f"{name}: {h}" for h in hits)
        out.append(info)
        print(f"{name} {pw}x{ph} logical {lw}x{lh} @ {sc} -> {path}")
        return info

    shot("mockup-l1-legend-bottom.png", BOTTOM,
         lambda cr: paint_legend_bottom(cr, theme))
    for view in ("main", "capture", "keys", "omarchy", "try"):
        shot(f"mockup-remap-{view}-top.png", TOP,
             lambda cr, v=view: paint_remap(cr, theme, v, TOP))
        shot(f"mockup-remap-{view}-bottom.png", BOTTOM,
             lambda cr, v=view: paint_remap(cr, theme, v, BOTTOM))

    if bad:
        print("OVERFLOW", file=sys.stderr)
        for b in bad:
            print(f"  {b}", file=sys.stderr)
        raise SystemExit(1)
    return out


def main() -> int:
    dest = Path(sys.argv[1] if len(sys.argv) > 1 else "/opt/cursor/artifacts")
    render_approval_mockups(dest)
    return 0


if __name__ == "__main__":
    sys.exit(main())
