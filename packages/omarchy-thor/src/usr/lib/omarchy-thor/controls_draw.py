# SPDX-License-Identifier: GPL-2.0-or-later
"""Cairo painter for thor-controls. Per-screen layouts at the output's logical size."""
from __future__ import annotations

import math
from pathlib import Path

import cairo

from controls_model import (
    COMMAND_SLOTS,
    KEY_PICKER,
    L1_PICKER,
    OMARCHY_PICKER,
    SCROLL_PICKER,
)
from controls_table import BOTTOM, BOTTOM_TAP_48DP, SCALE, TOP, TOP_TAP_48DP
from guide_draw import (
    Recorder,
    _begin_output,
    _circle,
    _font,
    _rr,
    _set,
    _text,
    load_theme,
    paint_glyphs,
)
from screens import REMAP_VERIFY

LEFT_ROWS = [
    {"id": "South", "title": "Left click", "glyph": [{"k": "face", "pos": "south", "letter": "B"}]},
    {"id": "East", "title": "Right click", "glyph": [{"k": "face", "pos": "east", "letter": "A"}]},
    {"id": "North", "title": "Escape", "glyph": [{"k": "face", "pos": "north", "letter": "X"}]},
    {"id": "West", "title": "On-screen keyboard", "glyph": [{"k": "face", "pos": "west", "letter": "Y"}]},
    {"id": "QuickAccess", "title": "Back", "glyph": [{"k": "back"}]},
    {"id": "Guide", "title": "Controller guide", "glyph": [{"k": "home"}]},
    {"id": "Select", "title": "Omarchy menu", "glyph": [{"k": "select"}]},
    {"id": "Start", "title": "Enter", "glyph": [{"k": "start"}]},
    {"id": "RightBumper", "title": "Middle / scroll", "glyph": [{"k": "bumper", "t": "R1"}]},
    {"id": "LeftTrigger", "title": "L2 (right click)", "glyph": [{"k": "bumper", "t": "L2"}]},
    {"id": "RightTrigger", "title": "R2 (left click)", "glyph": [{"k": "bumper", "t": "R2"}]},
    {"id": "LeftStick", "title": "L3", "glyph": [{"k": "stickclick", "which": "L3"}]},
    {"id": "RightStick", "title": "R3", "glyph": [{"k": "stickclick", "which": "R3"}]},
    {"id": "DPadUp", "title": "D-pad up", "glyph": [{"k": "dpad", "arms": "up"}]},
    {"id": "DPadDown", "title": "D-pad down", "glyph": [{"k": "dpad", "arms": "down"}]},
    {"id": "DPadLeft", "title": "D-pad left", "glyph": [{"k": "dpad", "arms": "left"}]},
    {"id": "DPadRight", "title": "D-pad right", "glyph": [{"k": "dpad", "arms": "right"}]},
]

L1_ROWS = [
    {"id": "D-pad up", "title": "Window to top", "glyph": [{"k": "dpad", "arms": "up"}]},
    {"id": "D-pad down", "title": "Window to bottom", "glyph": [{"k": "dpad", "arms": "down"}]},
    {"id": "D-pad left", "title": "Prev window", "glyph": [{"k": "dpad", "arms": "left"}]},
    {"id": "D-pad right", "title": "Next window", "glyph": [{"k": "dpad", "arms": "right"}]},
    {"id": "B", "title": "App launcher", "glyph": [{"k": "face", "pos": "south", "letter": "B"}]},
    {"id": "A", "title": "Float window", "glyph": [{"k": "face", "pos": "east", "letter": "A"}]},
    {"id": "Y", "title": "Keyboard", "glyph": [{"k": "face", "pos": "west", "letter": "Y"}]},
    {"id": "X", "title": "Control panel", "glyph": [{"k": "face", "pos": "north", "letter": "X"}]},
    {"id": "Select", "title": "Close window", "glyph": [{"k": "select"}]},
    {"id": "R1", "title": "Terminal", "glyph": [{"k": "bumper", "t": "R1"}]},
    {"id": "Back", "title": "Screenshot", "glyph": [{"k": "back"}]},
    {"id": "L3", "title": "Workspace prev", "glyph": [{"k": "stickclick", "which": "L3"}]},
    {"id": "R3", "title": "Workspace next", "glyph": [{"k": "stickclick", "which": "R3"}]},
    {"id": "Home", "title": "Fullscreen", "glyph": [{"k": "home"}]},
    {"id": "Vol Up", "title": "Brightness up", "glyph": [{"k": "vol"}]},
    {"id": "Vol Down", "title": "Brightness down", "glyph": [{"k": "vol"}]},
]

ACTIONS = [
    ("mouse_left", "Left click"),
    ("mouse_right", "Right click"),
    ("mouse_middle", "Middle click"),
    ("osk", "Keyboard (OSK)"),
    ("key_combo", "Key / combo…"),
    ("omarchy", "Omarchy action…"),
    ("scroll", "Scroll up/down"),
    ("command", "Run command…"),
    ("nothing", "Nothing"),
]

DETAIL = {
    "West": ("Left face button", 'printed Y · InputPlumber "West"'),
    "South": ("Bottom face button", 'printed B · InputPlumber "South"'),
    "East": ("Right face button", 'printed A · InputPlumber "East"'),
    "North": ("Top face button", 'printed X · InputPlumber "North"'),
    "QuickAccess": ("Back", "BTN_BACK · desktop XF86Back"),
    "Guide": ("Home / Guide", 'printed Home · InputPlumber "Guide"'),
    "Select": ("Select", "Super+Space · Omarchy menu"),
    "Start": ("Start", "Enter"),
    "RightBumper": ("R1", "middle click · hold + right stick = scroll"),
    "LeftTrigger": ("L2", "right click (same as A)"),
    "RightTrigger": ("R2", "left click (same as B)"),
    "LeftStick": ("L3", "left stick click"),
    "RightStick": ("R3", "right stick click"),
    "DPadUp": ("D-pad up", "arrow up"),
    "DPadDown": ("D-pad down", "arrow down"),
    "DPadLeft": ("D-pad left", "arrow left"),
    "DPadRight": ("D-pad right", "arrow right"),
}

TABS = ("Desktop", "Hold L1", "Gamepad", "Per-app")
TAB_IDS = {"Desktop": "desktop", "Hold L1": "l1", "Gamepad": "gamepad", "Per-app": "perapp"}
PAD = 8
SEL_FILL = "#3d4a2e"
DEFAULT_SELECTED = "West"
DEFAULT_ACTION = "osk"
TAP_48 = max(TOP_TAP_48DP, BOTTOM_TAP_48DP)

ACTION_LABELS = {
    **{a: lab for a, lab in ACTIONS},
    **{a: lab for a, lab in KEY_PICKER},
    **{a: lab for a, lab in OMARCHY_PICKER},
    **{a: lab for a, lab in L1_PICKER},
    **{a: lab for a, lab in COMMAND_SLOTS},
    **{a: lab for a, lab in SCROLL_PICKER},
    "stock": "stock default",
    "nothing": "Nothing",
}


def rows_for(tab: str) -> list[dict]:
    if tab == "l1":
        return L1_ROWS
    return LEFT_ROWS


def actions_for(tab: str) -> list[tuple[str, str]]:
    if tab == "l1":
        return list(L1_PICKER)
    return list(ACTIONS)


def _tap(narrow: bool) -> float:
    raw = BOTTOM_TAP_48DP if narrow else TOP_TAP_48DP
    return math.ceil(raw * 4) / 4


def _chevron(cr, x: float, y: float, color: str) -> None:
    _set(cr, color)
    cr.move_to(x, y - 1.8)
    cr.line_to(x + 6.2, y - 1.8)
    cr.line_to(x + 3.1, y + 2.4)
    cr.close_path()
    cr.fill()


def _btn(cr, canvas, theme, x, y, w, h, lab, primary=False, name="", focus=False) -> None:
    _rr(cr, x, y, w, h, 8)
    if primary:
        _set(cr, theme["accent"])
        cr.fill()
        _text(cr, x + w / 2, y + h / 2 + 3.5, lab, theme["page"], 9, "bold", anchor="center")
    else:
        _set(cr, theme["pill_bg"])
        cr.fill_preserve()
        _set(cr, theme["border"])
        cr.set_line_width(1.8 if focus else 1.0)
        if focus:
            _set(cr, theme["accent"])
        cr.stroke()
        _text(cr, x + w / 2, y + h / 2 + 3.5, lab, theme["fg"], 9, "bold", anchor="center")
    canvas.add(name or lab, x, y, w, h)
    canvas.tap(name or lab, w, h)


def _close(cr, rec, canvas, theme, W, tap: float) -> None:
    hit = tap
    hx, hy = W - PAD - hit, 2.0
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
    canvas.add("close", hx, hy, hit, hit)
    canvas.tap("close", hit, hit)


def _tabbar(cr, canvas, theme, x, y, w, h, active: str, focus: str | None) -> None:
    n = len(TABS)
    gap = 6
    tw = (w - (n - 1) * gap) / n
    for i, lab in enumerate(TABS):
        tx = x + i * (tw + gap)
        on = lab == active
        name = f"tab-{lab}"
        _rr(cr, tx, y, tw, h, 8)
        if on:
            _set(cr, theme["accent"])
            cr.fill()
            _text(cr, tx + tw / 2, y + h / 2 + 4, lab, theme["page"], 9, "bold",
                  anchor="center")
        else:
            _set(cr, theme["border"])
            cr.set_line_width(1.8 if focus == name else 1.1)
            if focus == name:
                _set(cr, theme["accent"])
            cr.stroke()
            _text(cr, tx + tw / 2, y + h / 2 + 4, lab, theme["muted"], 9, "bold",
                  anchor="center")
        if lab == "Per-app":
            _chevron(cr, tx + tw - 14, y + h / 2, theme["page"] if on else theme["muted"])
        canvas.add(name, tx, y, tw, h)
        canvas.tap(name, tw, h)


def _action_grid(cr, canvas, theme, x, y, w, h, items, selected_aid, focus) -> None:
    cols = 3 if len(items) <= 9 else 4
    rows = max(1, math.ceil(len(items) / cols))
    gap = 8
    cell_w = (w - (cols - 1) * gap) / cols
    cell_h = (h - (rows - 1) * gap) / rows if rows else h
    for i, (aid, lab) in enumerate(items):
        c, r = i % cols, i // cols
        ax = x + c * (cell_w + gap)
        ay = y + r * (cell_h + gap)
        on = aid == selected_aid
        name = f"action-{aid}"
        _rr(cr, ax, ay, cell_w, cell_h, 8)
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
            _set(cr, theme["accent"] if focus == name else theme["border"])
            cr.set_line_width(1.8 if focus == name else 1.0)
            cr.stroke()
            color = theme["fg"]
        if on and cell_h >= 40:
            _text(cr, ax + cell_w / 2, ay + cell_h / 2 - 4, lab, color, 10, "bold",
                  anchor="center")
            _text(cr, ax + cell_w / 2, ay + cell_h / 2 + 10, "currently does this",
                  theme["muted"], 8, anchor="center")
        else:
            _text(cr, ax + cell_w / 2, ay + cell_h / 2 + 4, lab, color, 10, "bold",
                  anchor="center")
        canvas.add(name, ax, ay, cell_w, cell_h)
        canvas.tap(name, cell_w, cell_h)


def _footer_row(cr, canvas, theme, x, y, w, h, buttons, focus) -> None:
    n = len(buttons)
    gap = 8
    try_extra = 16 if any(b[2] for b in buttons) and n == 4 else 0
    base = (w - (n - 1) * gap - try_extra) / n
    bx = x
    for bid, lab, primary in buttons:
        bw = base + (try_extra if primary else 0)
        _btn(cr, canvas, theme, bx, y, bw, h, lab, primary, bid, focus=focus == bid)
        bx += bw + gap


def _identity(cr, theme, x, y, selected: str, current: str, rows: list[dict]) -> float:
    title, sub = DETAIL.get(selected, (selected, ""))
    _text(cr, x, y + 14, title, theme["fg"], 12, "bold")
    _font(cr, 12, "bold")
    gx = x + cr.text_extents(title).width + 8
    glyph = next((r["glyph"] for r in rows if r["id"] == selected), [])
    paint_glyphs(cr, gx, y + 10, glyph, theme, 36)
    _text(cr, gx + 34, y + 14, sub, theme["muted"], 8)
    _text(cr, x, y + 30, f"Currently: {current}", theme["yellow"], 9, "bold")
    return 36


def _picker(cr, canvas, theme, x, y, w, fy, bh, items, pick_index, pick_scroll, tap, focus) -> None:
    py = y
    ph, gap = tap, 4
    vis = max(1, int((fy - 8 - py) / (ph + gap)))
    shown = items[pick_scroll:pick_scroll + vis]
    for i, (aid, lab) in enumerate(shown):
        ay = py + i * (ph + gap)
        abs_i = pick_scroll + i
        on = abs_i == pick_index
        name = f"pick-{aid}"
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
            _set(cr, theme["accent"] if focus == name else theme["border"])
            cr.set_line_width(1.8 if focus == name else 1.0)
            cr.stroke()
            _text(cr, x + w / 2, ay + ph / 2 + 4, lab, theme["fg"], 10, "bold",
                  anchor="center")
        canvas.add(name, x, ay, w, ph)
        canvas.tap(name, w, ph)
    more = max(0, len(items) - vis)
    _text(cr, x, fy - 6, f"+ {more} more · scroll · B back", theme["muted"], 8)
    half = (w - 8) / 2
    _btn(cr, canvas, theme, x, fy, half, bh, "Back (B)", name="back", focus=focus == "back")
    _btn(cr, canvas, theme, x + half + 8, fy, half, bh, "Choose (A)", True, "choose",
         focus=focus == "choose")


def paint_app(
    cr,
    theme: dict,
    rec: Recorder | None = None,
    selected: str = DEFAULT_SELECTED,
    action: str = DEFAULT_ACTION,
    size: tuple[int, int] | None = None,
    ui: dict | None = None,
) -> dict:
    ui = dict(ui or {})
    tab = ui.get("tab", "desktop")
    view = ui.get("view", "main")
    selected = ui.get("selected", selected)
    action = ui.get("action", action)
    current = ui.get("current") or ACTION_LABELS.get(action, action)
    focus = ui.get("focus")
    list_scroll = int(ui.get("list_scroll") or 0)
    pick_index = int(ui.get("pick_index") or 0)
    pick_scroll = int(ui.get("pick_scroll") or 0)
    try_left = int(ui.get("try_left") or 12)
    app_class = ui.get("app_class") or "focused app"
    command_text = ui.get("command_text") or ""
    command_slot = ui.get("command_slot") or "cmd_f13"

    out_size = size or TOP["logical"]
    narrow = (out_size[0] / max(out_size[1], 1)) < 1.5
    ref = BOTTOM["logical"] if narrow else TOP["logical"]
    rec, canvas, W, H, out_w, out_h, sx, sy = _begin_output(cr, theme, rec, out_size, ref)
    cr.set_line_cap(cairo.LINE_CAP_ROUND)
    tap = _tap(narrow)
    rows = rows_for(tab)
    ids = {r["id"] for r in rows}
    if selected not in ids and rows:
        selected = rows[0]["id"]
    acts = actions_for(tab)
    active_tab = next((lab for lab, tid in TAB_IDS.items() if tid == tab), "Desktop")

    header_h = tap
    hy = 4.0
    title_fs = 13 if narrow else 15
    _text(cr, PAD, hy + header_h / 2 + 5, "Controls", theme["fg"], title_fs, "bold")
    _close(cr, rec, canvas, theme, W, tap)
    tabs_x = 92 if narrow else 118
    tabs_w = W - tabs_x - tap - PAD - 4
    _tabbar(cr, canvas, theme, tabs_x, hy, tabs_w, header_h, active_tab, focus)
    body_y = hy + header_h + 6
    fy, bh = H - PAD - tap, tap

    if tab == "perapp":
        _text(cr, PAD, body_y + 10, f"Per-app · {app_class}", theme["muted"], 8.5)
        body_y += 14

    if narrow:
        _paint_narrow(
            cr, canvas, theme, W, H, body_y, fy, bh, tap, view, rows, acts,
            selected, action, current, focus, list_scroll, pick_index, pick_scroll,
            try_left, command_text, command_slot,
        )
    else:
        _paint_wide(
            cr, canvas, theme, W, H, body_y, fy, bh, tap, view, rows, acts,
            selected, action, current, focus, list_scroll, pick_index, pick_scroll,
            try_left, command_text, command_slot,
        )

    cr.restore()
    return {
        "kind": "app",
        "logical": (out_w, out_h),
        "px": (int(round(out_w * SCALE)), int(round(out_h * SCALE))),
        "recorder": rec,
        "scale_xy": (sx, sy),
        "narrow": narrow,
        "tap": tap,
        "nav": [b[0] for b in rec.boxes if b[0] not in ("page", "detail")],
    }


def _paint_wide(cr, canvas, theme, W, H, body_y, fy, bh, tap, view, rows, acts,
                selected, action, current, focus, list_scroll, pick_index,
                pick_scroll, try_left, command_text, command_slot) -> None:
    list_x, list_w = PAD, 248
    gap, row_h = 4, tap
    vis = max(1, int((fy - body_y - 16) / (row_h + gap)))
    list_scroll = max(0, min(list_scroll, max(0, len(rows) - vis)))
    shown = rows[list_scroll:list_scroll + vis]
    for i, row in enumerate(shown):
        ry = body_y + i * (row_h + gap)
        sel = row["id"] == selected
        name = f"row-{row['id']}"
        _rr(cr, list_x, ry, list_w, row_h, 8)
        _set(cr, theme["card"])
        cr.fill_preserve()
        if sel or focus == name:
            _set(cr, theme["accent"])
            cr.set_line_width(1.8)
        else:
            _set(cr, theme["border"])
            cr.set_line_width(1.0)
        cr.stroke()
        paint_glyphs(cr, list_x + 8, ry + row_h / 2, row["glyph"], theme, 52)
        _text(cr, list_x + 64, ry + row_h / 2 + 4, row["title"], theme["fg"], 11, "bold")
        canvas.add(name, list_x, ry, list_w, row_h)
        canvas.tap(name, list_w, row_h)
    more = max(0, len(rows) - vis)
    _text(cr, list_x + 6, fy + 2, f"+ {more} more · scroll", theme["muted"], 8.5)

    rx = list_x + list_w + 10
    rw = W - rx - PAD
    ry, rh = body_y, H - body_y - PAD
    _rr(cr, rx, ry, rw, rh, 10)
    _set(cr, theme["card"])
    cr.fill()
    canvas.add("detail", rx, ry, rw, rh)
    inner_x, inner_w = rx + 12, rw - 24
    id_h = _identity(cr, theme, inner_x, ry + 6, selected, current, rows)
    content_y = ry + 6 + id_h + 6
    _paint_view(
        cr, canvas, theme, view, inner_x, content_y, inner_w, fy - 8 - content_y,
        fy, bh, tap, acts, action, focus, pick_index, pick_scroll, try_left,
        command_text, command_slot, compact=False,
    )


def _paint_narrow(cr, canvas, theme, W, H, body_y, fy, bh, tap, view, rows, acts,
                  selected, action, current, focus, list_scroll, pick_index,
                  pick_scroll, try_left, command_text, command_slot) -> None:
    if view == "main":
        vis = min(7, len(rows))
        list_scroll = max(0, min(list_scroll, max(0, len(rows) - vis)))
        shown = rows[list_scroll:list_scroll + vis]
        gap = 4
        cw = (W - 2 * PAD - (len(shown) - 1) * gap) / max(len(shown), 1)
        for i, row in enumerate(shown):
            cx = PAD + i * (cw + gap)
            sel = row["id"] == selected
            name = f"row-{row['id']}"
            _rr(cr, cx, body_y, cw, tap, 8)
            _set(cr, theme["card"])
            cr.fill_preserve()
            if sel or focus == name:
                _set(cr, theme["accent"])
                cr.set_line_width(1.8)
            else:
                _set(cr, theme["border"])
                cr.set_line_width(1.0)
            cr.stroke()
            paint_glyphs(cr, cx + 4, body_y + tap / 2, row["glyph"], theme, cw - 8)
            canvas.add(name, cx, body_y, cw, tap)
            canvas.tap(name, cw, tap)
        y = body_y + tap + 6
        rx, rw = PAD, W - 2 * PAD
        rh = fy - 6 - y
        _rr(cr, rx, y, rw, rh, 10)
        _set(cr, theme["card"])
        cr.fill()
        canvas.add("detail", rx, y, rw, rh)
        inner_x, inner_w = rx + 10, rw - 20
        _text(cr, inner_x, y + 16, f"Currently: {current}  ·  tap a glyph or press it",
              theme["yellow"], 9, "bold")
        grid_y = y + 24
        grid_h = fy - 8 - grid_y
        _action_grid(cr, canvas, theme, inner_x, grid_y, inner_w, grid_h, acts, action, focus)
        _footer_row(
            cr, canvas, theme, inner_x, fy, inner_w, bh,
            [("reset-one", "Reset button", False), ("reset-all", "Reset all", False),
             ("try", "Try for 15 s", True), ("save", "Save", False)],
            focus,
        )
        return

    rx, ry, rw = PAD, body_y, W - 2 * PAD
    _rr(cr, rx, ry, rw, fy - 6 - ry, 10)
    _set(cr, theme["card"])
    cr.fill()
    canvas.add("detail", rx, ry, rw, fy - 6 - ry)
    inner_x, inner_w = rx + 10, rw - 20
    id_h = _identity(cr, theme, inner_x, ry + 4, selected, current, rows)
    content_y = ry + 4 + id_h + 4
    _paint_view(
        cr, canvas, theme, view, inner_x, content_y, inner_w, fy - 8 - content_y,
        fy, bh, tap, acts, action, focus, pick_index, pick_scroll, try_left,
        command_text, command_slot, compact=True,
    )


def _paint_view(cr, canvas, theme, view, x, y, w, h, fy, bh, tap, acts, action,
                focus, pick_index, pick_scroll, try_left, command_text,
                command_slot, compact: bool) -> None:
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
        _btn(cr, canvas, theme, x, fy, w, bh, "Cancel (B)", name="cancel",
             focus=focus == "cancel")
        return

    if view in ("keys", "omarchy", "scroll", "command"):
        if view == "keys":
            items, heading = KEY_PICKER, "Key / combo"
        elif view == "omarchy":
            items, heading = OMARCHY_PICKER, "Omarchy action"
        elif view == "scroll":
            items, heading = SCROLL_PICKER, "Scroll"
        else:
            items, heading = COMMAND_SLOTS, "Run command"
        _text(cr, x, y + 12, heading, theme["accent"], 9, "bold")
        if view == "command":
            _text(cr, x, y + 26, command_text or "tap a slot, then type a shell command",
                  theme["muted"], 8.5)
            y = y + 16
        _picker(cr, canvas, theme, x, y + 20, w, fy, bh, items, pick_index,
                pick_scroll, tap, focus)
        return

    if view == "try":
        _text(cr, x + w / 2, y + 28, "Trying this remap", theme["fg"], 14, "bold",
              anchor="center")
        _text(cr, x + w / 2, y + 50, "only this button · Keep or Undo",
              theme["muted"], 10, anchor="center")
        cy = y + (h * 0.55)
        _circle(cr, x + w / 2, cy, 34, fill=None, stroke=theme["accent"], lw=4)
        _text(cr, x + w / 2, cy + 6, str(try_left), theme["fg"], 22, "bold",
              anchor="center")
        _text(cr, x + w / 2, cy + 52, "seconds left", theme["muted"], 8.5, anchor="center")
        half = (w - 8) / 2
        _btn(cr, canvas, theme, x, fy, half, bh, "Undo", name="undo", focus=focus == "undo")
        _btn(cr, canvas, theme, x + half + 8, fy, half, bh, "Keep", True, "keep",
             focus=focus == "keep")
        return

    cap_h = max(tap, 52.0)
    name = "capture"
    _rr(cr, x, y, w, cap_h, 8)
    _set(cr, theme["accent"])
    cr.set_dash([4, 3])
    cr.set_line_width(1.8 if focus == name else 1.2)
    cr.stroke()
    cr.set_dash([])
    _text(cr, x + w / 2, y + cap_h / 2 - 6, "Press the controller button to edit…",
          theme["fg"], 11, "bold", anchor="center")
    _text(cr, x + w / 2, y + cap_h / 2 + 10, "or pick an action below", theme["muted"], 8,
          anchor="center")
    canvas.add(name, x, y, w, cap_h)
    canvas.tap(name, w, cap_h)
    grid_y = y + cap_h + 8
    note_h = 14
    grid_h = fy - 8 - note_h - grid_y
    _action_grid(cr, canvas, theme, x, grid_y, w, grid_h, acts, action, focus)
    _text(cr, x, fy - 4, "AYN and L1 stay reserved — a bad remap cannot lock you out.",
          theme["yellow"], 8)
    _footer_row(
        cr, canvas, theme, x, fy, w, bh,
        [("reset-one", "Reset button", False), ("reset-all", "Reset all", False),
         ("try", "Try for 15 s", True), ("save", "Save", False)],
        focus,
    )


def render_png(
    path,
    theme=None,
    selected=DEFAULT_SELECTED,
    action=DEFAULT_ACTION,
    logical: tuple[int, int] | None = None,
    scale: float | None = None,
    ui: dict | None = None,
):
    theme = theme or load_theme()
    lw, lh = logical or TOP["logical"]
    sc = float(SCALE if scale is None else scale)
    pw, ph = int(round(lw * sc)), int(round(lh * sc))
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, max(1, pw), max(1, ph))
    cr = cairo.Context(surf)
    cr.scale(sc, sc)
    info = paint_app(
        cr, theme, selected=selected, action=action, size=(int(lw), int(lh)), ui=ui,
    )
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    surf.write_to_png(str(path))
    info["path"] = str(path)
    info["png_w"], info["png_h"] = pw, ph
    info["scale"] = sc
    return info


def overflow_report(
    theme=None,
    logical: tuple[int, int] | None = None,
    scale: float | None = None,
    dpi: float | None = None,
    ui: dict | None = None,
) -> list[str]:
    theme = theme or load_theme()
    lw, lh = logical or TOP["logical"]
    sc = float(SCALE if scale is None else scale)
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, int(lw), int(lh))
    cr = cairo.Context(surf)
    info = paint_app(cr, theme, size=(int(lw), int(lh)), ui=ui)
    rec: Recorder = info["recorder"]
    bad = rec.overflows()
    d = float(TOP["dpi"] if dpi is None else dpi)
    floor = 48.0 * (d / 160.0) / sc - 0.5
    strict_prefix = ("action-", "tab-", "row-", "pick-")
    strict = {
        "close", "save", "try", "reset-one", "reset-all", "undo", "keep",
        "cancel", "back", "choose", "capture",
    }
    for name, w, h in rec.taps:
        if name in strict or name.startswith(strict_prefix):
            if min(w, h) < floor:
                bad.append(
                    f"{name} tap {w:.1f}×{h:.1f} < 48dp floor {floor:.1f} "
                    f"at {lw}×{lh} scale {sc}"
                )
    return bad


def render_all(dest: str | Path, theme=None) -> list[dict]:
    dest = Path(dest)
    dest.mkdir(parents=True, exist_ok=True)
    out = []
    for spec in REMAP_VERIFY:
        path = dest / f"{spec['name']}.png"
        out.append(render_png(
            path, theme=theme, logical=spec["logical"], scale=spec["scale"],
        ))
    return out


SCREENSHOT_VIEWS = (
    ("main", {}),
    ("l1", {"tab": "l1", "selected": "A", "action": "float",
            "current": "Float window"}),
    ("gamepad", {"tab": "gamepad"}),
    ("perapp", {"tab": "perapp", "app_class": "firefox"}),
    ("capture", {"view": "capture"}),
    ("keys", {"view": "keys"}),
    ("omarchy", {"view": "omarchy"}),
    ("command", {"view": "command"}),
    ("try", {"view": "try", "try_left": 12}),
)


def render_views(dest: str | Path, theme=None) -> list[dict]:
    """Main + each editor view at top 768×432@2.5 and bottom 496×432@2.5."""
    dest = Path(dest)
    dest.mkdir(parents=True, exist_ok=True)
    theme = theme or load_theme()
    out = []
    screens = (
        ("top", TOP["logical"], TOP["dpi"]),
        ("bottom", BOTTOM["logical"], BOTTOM["dpi"]),
    )
    for view, extra in SCREENSHOT_VIEWS:
        for side, logical, dpi in screens:
            ui = {"view": "main", "tab": "desktop", "selected": DEFAULT_SELECTED,
                  "action": DEFAULT_ACTION, "current": "On-screen keyboard", **extra}
            path = dest / f"remap-{view}-{side}.png"
            info = render_png(path, theme=theme, logical=logical, scale=SCALE, ui=ui)
            info["overflow"] = overflow_report(
                theme, logical=logical, scale=SCALE, dpi=dpi, ui=ui,
            )
            out.append(info)
    return out
