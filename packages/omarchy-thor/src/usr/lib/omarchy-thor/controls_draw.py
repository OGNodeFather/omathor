# SPDX-License-Identifier: GPL-2.0-or-later
"""Cairo painter for thor-controls.

Design coordinates are the top-panel mockup (768×432). Callers pass the
output's real logical size; the design is scaled to fill that canvas so the
layer never assumes 768×432 and never paints taller than the bound output.
"""
from __future__ import annotations

from pathlib import Path

import cairo

from controls_table import BOTTOM, BOTTOM_TAP_48DP, SCALE, TOP_TAP_48DP
from guide_draw import (
    Recorder,
    TOP,
    TOP_PAD,
    _begin_output,
    _circle,
    _font,
    _rr,
    _set,
    _text,
    load_theme,
    paint_glyphs,
    paint_l1,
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
}

# Close / actions / footer must stay ≥48dp after anisotropic scale (DSI-1).
TAP_48 = max(TOP_TAP_48DP, BOTTOM_TAP_48DP)

DEFAULT_SELECTED = "West"
DEFAULT_ACTION = "osk"
SEL_FILL = "#3d4a2e"


def _chevron(cr, x: float, y: float, color: str) -> None:
    """Filled downward triangle matching the mockup Per-app pill."""
    _set(cr, color)
    cr.move_to(x, y - 1.8)
    cr.line_to(x + 6.2, y - 1.8)
    cr.line_to(x + 3.1, y + 2.4)
    cr.close_path()
    cr.fill()


def paint_app(
    cr,
    theme: dict,
    rec: Recorder | None = None,
    selected: str = DEFAULT_SELECTED,
    action: str = DEFAULT_ACTION,
    size: tuple[int, int] | None = None,
) -> dict:
    rec, canvas, W, H, out_w, out_h, sx, sy = _begin_output(
        cr, theme, rec, size, TOP["logical"]
    )
    cr.set_line_cap(cairo.LINE_CAP_ROUND)
    tap_out = TAP_48 * sy  # 48dp in output logical px (height track)

    # header
    _text(cr, TOP_PAD + 2, TOP_PAD + 18, "Controls", theme["fg"], 15.5, "bold")
    tabs = [("Desktop", True), ("Hold L1", False), ("Gamepad", False)]
    tx = 118
    for lab, on in tabs:
        _font(cr, 8, "bold")
        tw = cr.text_extents(lab).width
        pw, ph = tw + 16, 16
        _rr(cr, tx, TOP_PAD + 5, pw, ph, 8)
        if on:
            _set(cr, theme["accent"])
            cr.fill()
            _text(cr, tx + pw / 2, TOP_PAD + 16, lab, theme["page"], 8, "bold",
                  anchor="center")
        else:
            _set(cr, theme["border"])
            cr.set_line_width(1.1)
            cr.stroke()
            _text(cr, tx + pw / 2, TOP_PAD + 16, lab, theme["muted"], 8, anchor="center")
        canvas.add(f"tab-{lab}", tx, TOP_PAD + 5, pw, max(ph, TAP_48 * 0.7))
        tx += pw + 6
    # Per app dropdown (chevron), slightly separated from the mode tabs
    tx += 4
    _font(cr, 8, "bold")
    lab = "Per app"
    tw = cr.text_extents(lab).width
    pw, ph = tw + 24, 16
    _rr(cr, tx, TOP_PAD + 5, pw, ph, 8)
    _set(cr, theme["border"])
    cr.set_line_width(1.1)
    cr.stroke()
    _text(cr, tx + 8, TOP_PAD + 16, lab, theme["muted"], 8)
    _chevron(cr, tx + pw - 14, TOP_PAD + 13, theme["muted"])
    canvas.add("tab-Per app", tx, TOP_PAD + 5, pw, max(ph, TAP_48 * 0.7))

    hint = "touch or D-pad · X-top = back"
    _text(cr, W - TOP_PAD - 28, TOP_PAD + 17, hint, theme["muted"], 8.5, anchor="right")
    cx, cy, crd = W - TOP_PAD - 12, TOP_PAD + 14, 9
    _circle(cr, cx, cy, crd, fill=None, stroke=theme["border"], lw=1.1)
    _set(cr, theme["fg"])
    cr.set_line_width(1.3)
    d = 3.4
    cr.move_to(cx - d, cy - d)
    cr.line_to(cx + d, cy + d)
    cr.move_to(cx + d, cy - d)
    cr.line_to(cx - d, cy + d)
    cr.stroke()
    # Visual ✕ stays in design space; the hit box is square in *output* px so
    # anisotropic scale (DSI-1 496×432) cannot shrink the width below 48dp.
    hit_out = max(tap_out, 2 * crd * sy + 8)
    hx_out = max(2.0, out_w - hit_out - 2.0)
    hy_out = 2.0
    rec.add("close", hx_out, hy_out, hit_out, min(hit_out, out_h - hy_out - 2.0))
    rec.tap("close", hit_out, min(hit_out, out_h - hy_out - 2.0))

    # left list — 9 rows matching the mockup; 48dp floor is the action grid / footer / close
    list_x, list_y = TOP_PAD, 36
    list_w, row_h, row_gap = 250, 36, 4
    for i, row in enumerate(LEFT_ROWS):
        ry = list_y + i * (row_h + row_gap)
        sel = row["id"] == selected
        _rr(cr, list_x, ry, list_w, row_h, 8)
        _set(cr, theme["card"])
        cr.fill_preserve()
        if sel:
            _set(cr, theme["accent"])
            cr.set_line_width(1.8)
        else:
            _set(cr, theme["border"])
            cr.set_line_width(1.0)
        cr.stroke()
        paint_glyphs(cr, list_x + 10, ry + row_h / 2, row["glyph"], theme, 56)
        _text(cr, list_x + 72, ry + 22, row["title"], theme["fg"], 11.5, "bold")
        canvas.add(f"row-{row['id']}", list_x, ry, list_w, row_h)
        canvas.tap(f"row-{row['id']}", list_w, row_h)
    more_y = list_y + len(LEFT_ROWS) * (row_h + row_gap) + 2
    _text(cr, list_x + 8, more_y + 10, "+ 9 more · scroll", theme["muted"], 8.5)

    # right pane
    rx = list_x + list_w + 12
    rw = W - rx - TOP_PAD
    ry = 36
    rh = H - ry - 8
    _rr(cr, rx, ry, rw, rh, 10)
    _set(cr, theme["card"])
    cr.fill()
    canvas.add("detail", rx, ry, rw, rh)

    title, sub = DETAIL.get(selected, (selected, ""))
    _text(cr, rx + 14, ry + 22, title, theme["fg"], 13, "bold")
    _font(cr, 13, "bold")
    title_w = cr.text_extents(title).width
    glyph = next((r["glyph"] for r in LEFT_ROWS if r["id"] == selected), [])
    gx = rx + 14 + title_w + 10
    paint_glyphs(cr, gx, ry + 16, glyph, theme, 40)
    _text(cr, gx + 36, ry + 22, sub, theme["muted"], 8.5)

    box_y = ry + 36
    box_h = 52
    _rr(cr, rx + 14, box_y, rw - 28, box_h, 8)
    _set(cr, theme["accent"])
    cr.set_dash([4, 3])
    cr.set_line_width(1.2)
    cr.stroke()
    cr.set_dash([])
    _text(cr, rx + rw / 2, box_y + 22, "Press the controller button to edit…",
          theme["fg"], 11, "bold", anchor="center")
    _text(cr, rx + rw / 2, box_y + 38,
          "or pick it from the list · capture uses InputPlumber intercept mode, AYN key cancels",
          theme["muted"], 8, anchor="center")
    canvas.add("capture", rx + 14, box_y, rw - 28, box_h)

    grid_y = box_y + box_h + 10
    gap = 8
    cols = 3
    cell_w = (rw - 28 - 2 * gap) / cols
    cell_h = max(TAP_48, 36)
    for i, (aid, lab) in enumerate(ACTIONS):
        c, r = i % cols, i // cols
        ax = rx + 14 + c * (cell_w + gap)
        ay = grid_y + r * (cell_h + gap)
        on = aid == action
        _rr(cr, ax, ay, cell_w, cell_h, 8)
        if on:
            _set(cr, SEL_FILL)
            cr.fill_preserve()
            _set(cr, theme["green"])
            cr.set_line_width(1.8)
            cr.stroke()
            _text(cr, ax + cell_w / 2, ay + cell_h / 2 + 4, lab, theme["green"], 10, "bold",
                  anchor="center")
        else:
            _set(cr, theme["pill_bg"])
            cr.fill_preserve()
            _set(cr, theme["border"])
            cr.set_line_width(1.0)
            cr.stroke()
            _text(cr, ax + cell_w / 2, ay + cell_h / 2 + 4, lab, theme["fg"], 10, "bold",
                  anchor="center")
        canvas.add(f"action-{aid}", ax, ay, cell_w, cell_h)
        canvas.tap(f"action-{aid}", cell_w, cell_h)

    note_y = grid_y + 3 * (cell_h + gap) + 4
    _text(cr, rx + 14, note_y + 10,
          "AYN key (mode switch) and L1 stay reserved, so a bad remap can never lock you out.",
          theme["yellow"], 8.5)

    fy = H - 12 - TAP_48
    btns = [("reset-one", "Reset button", False),
            ("reset-all", "Reset all", False),
            ("try", "Try for 15 s", True),
            ("save", "Save", False)]
    # Even widths like the mockup, Try a bit wider as the primary.
    inner = rw - 28
    gap_b = 8
    try_extra = 18
    base = (inner - 3 * gap_b - try_extra) / 4
    widths = [base, base, base + try_extra, base]
    bx = rx + 14
    bh = TAP_48
    for (bid, lab, primary), bw in zip(btns, widths):
        _rr(cr, bx, fy, bw, bh, 8)
        if primary:
            _set(cr, theme["accent"])
            cr.fill()
            _text(cr, bx + bw / 2, fy + bh / 2 + 3.5, lab, theme["page"], 9, "bold",
                  anchor="center")
        else:
            _set(cr, theme["pill_bg"])
            cr.fill_preserve()
            _set(cr, theme["border"])
            cr.set_line_width(1.0)
            cr.stroke()
            _text(cr, bx + bw / 2, fy + bh / 2 + 3.5, lab, theme["fg"], 9, "bold",
                  anchor="center")
        canvas.add(bid, bx, fy, bw, bh)
        canvas.tap(bid, bw, bh)
        bx += bw + gap_b

    cr.restore()
    return {
        "kind": "app",
        "logical": (out_w, out_h),
        "px": (int(round(out_w * SCALE)), int(round(out_h * SCALE))),
        "recorder": rec,
        "scale_xy": (sx, sy),
    }


def render_png(
    path,
    theme=None,
    selected=DEFAULT_SELECTED,
    action=DEFAULT_ACTION,
    logical: tuple[int, int] | None = None,
    scale: float | None = None,
):
    theme = theme or load_theme()
    lw, lh = logical or TOP["logical"]
    sc = float(SCALE if scale is None else scale)
    pw, ph = int(round(lw * sc)), int(round(lh * sc))
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, max(1, pw), max(1, ph))
    cr = cairo.Context(surf)
    cr.scale(sc, sc)
    info = paint_app(cr, theme, selected=selected, action=action, size=(int(lw), int(lh)))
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
) -> list[str]:
    theme = theme or load_theme()
    lw, lh = logical or TOP["logical"]
    sc = float(SCALE if scale is None else scale)
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, int(lw), int(lh))
    cr = cairo.Context(surf)
    info = paint_app(cr, theme, size=(int(lw), int(lh)))
    rec: Recorder = info["recorder"]
    bad = rec.overflows()
    d = float(TOP["dpi"] if dpi is None else dpi)
    floor = 48.0 * (d / 160.0) / sc - 0.5
    strict = {"close", "save", "try", "reset-one", "reset-all"}
    for name, w, h in rec.taps:
        if name in strict or name.startswith("action-"):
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


# ---------------------------------------------------------------------------
# Approval mockups (static; same theme/glyphs as the live painter)
# ---------------------------------------------------------------------------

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


def _tabs(cr, canvas, theme, W, active: str, y: float = TOP_PAD + 5) -> None:
    tx = 118
    for lab in TABS:
        on = lab == active
        _font(cr, 8, "bold")
        tw = cr.text_extents(lab).width
        pw, ph = tw + 16, 16
        _rr(cr, tx, y, pw, ph, 8)
        if on:
            _set(cr, theme["accent"])
            cr.fill()
            _text(cr, tx + pw / 2, y + 11, lab, theme["page"], 8, "bold", anchor="center")
        else:
            _set(cr, theme["border"])
            cr.set_line_width(1.1)
            cr.stroke()
            _text(cr, tx + pw / 2, y + 11, lab, theme["muted"], 8, anchor="center")
        canvas.add(f"tab-{lab}", tx, y, pw, max(ph, TAP_48 * 0.7))
        tx += pw + 6


def _close(cr, rec, theme, W, H, out_w, out_h, sy) -> None:
    cx, cy, crd = W - TOP_PAD - 12, TOP_PAD + 14, 9
    _circle(cr, cx, cy, crd, fill=None, stroke=theme["border"], lw=1.1)
    _set(cr, theme["fg"])
    cr.set_line_width(1.3)
    d = 3.4
    cr.move_to(cx - d, cy - d)
    cr.line_to(cx + d, cy + d)
    cr.move_to(cx + d, cy - d)
    cr.line_to(cx - d, cy + d)
    cr.stroke()
    hit_out = max(TAP_48 * sy, 2 * crd * sy + 8)
    rec.add("close", max(2.0, out_w - hit_out - 2), 2.0, hit_out, min(hit_out, out_h - 4))
    rec.tap("close", hit_out, hit_out)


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


def _left_list(cr, canvas, theme, x, y, w, row_h, gap, rows, selected, visible) -> None:
    for i, row in enumerate(rows[:visible]):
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
        paint_glyphs(cr, x + 10, ry + row_h / 2, row["glyph"], theme, 56)
        _text(cr, x + 72, ry + row_h / 2 + 4, row["title"], theme["fg"], 11.5, "bold")
        canvas.add(f"row-{row['id']}", x, ry, w, row_h)
        canvas.tap(f"row-{row['id']}", w, row_h)
    more = max(0, len(rows) - visible)
    if more:
        _text(cr, x + 8, y + visible * (row_h + gap) + 10,
              f"+ {more} more · scroll", theme["muted"], 8.5)


def paint_mockup(
    cr,
    theme: dict,
    view: str = "main",
    size: tuple[int, int] | None = None,
    rec: Recorder | None = None,
) -> dict:
    """Static approval frames. `view` is main|capture|keys|omarchy|try|bottom."""
    ref = BOTTOM["logical"] if view == "bottom" else TOP["logical"]
    rec, canvas, W, H, out_w, out_h, sx, sy = _begin_output(cr, theme, rec, size, ref)
    cr.set_line_cap(cairo.LINE_CAP_ROUND)
    row_h = TAP_48
    gap = 4

    if view == "bottom":
        # Authored for DSI-1 496×432 — not a squashed 768 copy.
        _text(cr, TOP_PAD + 2, TOP_PAD + 18, "Controls", theme["fg"], 14, "bold")
        _tabs(cr, canvas, theme, W, "Desktop", y=TOP_PAD + 5)
        _close(cr, rec, theme, W, H, out_w, out_h, sy)
        _text(cr, TOP_PAD + 2, 42, "A confirm · B back · D-pad moves · Nintendo letters",
              theme["muted"], 8)
        list_y, list_w = 52, W - 2 * TOP_PAD
        vis = 5
        _left_list(cr, canvas, theme, TOP_PAD, list_y, list_w, row_h, gap, LEFT_ROWS, "West", vis)
        fy, bh = H - 8 - TAP_48, TAP_48
        inner = W - 2 * TOP_PAD
        bw = (inner - 8) / 2
        _btn(cr, canvas, theme, TOP_PAD, fy, bw, bh, "Reset all", name="reset-all")
        _btn(cr, canvas, theme, TOP_PAD + bw + 8, fy, bw, bh, "Open", True, "open")
        cr.restore()
        return {"kind": "bottom", "logical": (out_w, out_h), "recorder": rec}

    _text(cr, TOP_PAD + 2, TOP_PAD + 18, "Controls", theme["fg"], 15.5, "bold")
    _tabs(cr, canvas, theme, W, "Desktop")
    _text(cr, W - TOP_PAD - 28, TOP_PAD + 17, "A confirm · B back", theme["muted"], 8.5,
          anchor="right")
    _close(cr, rec, theme, W, H, out_w, out_h, sy)

    list_x, list_y, list_w = TOP_PAD, 36, 250
    vis = 5
    _left_list(cr, canvas, theme, list_x, list_y, list_w, row_h, gap, LEFT_ROWS, "West", vis)

    rx = list_x + list_w + 12
    rw = W - rx - TOP_PAD
    ry = 36
    rh = H - ry - 8
    _rr(cr, rx, ry, rw, rh, 10)
    _set(cr, theme["card"])
    cr.fill()
    canvas.add("detail", rx, ry, rw, rh)

    title, sub = DETAIL["West"]
    _text(cr, rx + 14, ry + 22, title, theme["fg"], 13, "bold")
    _font(cr, 13, "bold")
    gx = rx + 14 + cr.text_extents(title).width + 10
    paint_glyphs(cr, gx, ry + 16, LEFT_ROWS[3]["glyph"], theme, 40)
    _text(cr, gx + 36, ry + 22, sub, theme["muted"], 8.5)

    fy, bh = H - 12 - TAP_48, TAP_48

    if view == "capture":
        box_y, box_h = ry + 48, H - (ry + 48) - TAP_48 - 24
        _rr(cr, rx + 14, box_y, rw - 28, box_h, 10)
        _set(cr, theme["accent"])
        cr.set_dash([6, 4])
        cr.set_line_width(1.6)
        cr.stroke()
        cr.set_dash([])
        _text(cr, rx + rw / 2, box_y + box_h / 2 - 10, "Press the button you want to change",
              theme["fg"], 14, "bold", anchor="center")
        _text(cr, rx + rw / 2, box_y + box_h / 2 + 10,
              "InputPlumber intercept · timeout 8 s · B cancels · AYN/L1 ignored",
              theme["muted"], 9, anchor="center")
        canvas.add("capture", rx + 14, box_y, rw - 28, box_h)
        _btn(cr, canvas, theme, rx + 14, fy, rw - 28, bh, "Cancel (B)", name="cancel")

    elif view in ("keys", "omarchy"):
        items = KEY_ROWS if view == "keys" else OMARCHY_ROWS
        heading = "Key / combo" if view == "keys" else "Omarchy action"
        _text(cr, rx + 14, ry + 44, heading, theme["accent"], 9, "bold")
        py = ry + 54
        ph = TAP_48
        vis_p = max(1, int((fy - py - 20) / (ph + 4)))
        for i, lab in enumerate(items[:vis_p]):
            ay = py + i * (ph + 4)
            on = i == 0
            _rr(cr, rx + 14, ay, rw - 28, ph, 8)
            if on:
                _set(cr, SEL_FILL)
                cr.fill_preserve()
                _set(cr, theme["green"])
                cr.set_line_width(1.6)
                cr.stroke()
                _text(cr, rx + 14 + (rw - 28) / 2, ay + ph / 2 + 4, lab, theme["green"], 10,
                      "bold", anchor="center")
            else:
                _set(cr, theme["pill_bg"])
                cr.fill_preserve()
                _set(cr, theme["border"])
                cr.set_line_width(1.0)
                cr.stroke()
                _text(cr, rx + 14 + (rw - 28) / 2, ay + ph / 2 + 4, lab, theme["fg"], 10,
                      "bold", anchor="center")
            canvas.add(f"pick-{i}", rx + 14, ay, rw - 28, ph)
            canvas.tap(f"pick-{i}", rw - 28, ph)
        _text(cr, rx + 14, fy - 6, f"+ {max(0, len(items) - vis_p)} more · scroll · B back",
              theme["muted"], 8)
        _btn(cr, canvas, theme, rx + 14, fy, (rw - 36) / 2, bh, "Back (B)", name="back")
        _btn(cr, canvas, theme, rx + 14 + (rw - 36) / 2 + 8, fy, (rw - 36) / 2, bh,
             "Choose (A)", True, "choose")

    elif view == "try":
        _text(cr, rx + rw / 2, ry + 70, "Trying this remap", theme["fg"], 14, "bold",
              anchor="center")
        _text(cr, rx + rw / 2, ry + 92, "Y → Keyboard (OSK)  ·  only this button",
              theme["muted"], 10, anchor="center")
        # countdown ring-ish
        _circle(cr, rx + rw / 2, ry + 175, 36, fill=None, stroke=theme["accent"], lw=4)
        _text(cr, rx + rw / 2, ry + 180, "12", theme["fg"], 22, "bold", anchor="center")
        _text(cr, rx + rw / 2, ry + 228, "seconds left", theme["muted"], 9, anchor="center")
        inner = rw - 28
        bw = (inner - 8) / 2
        _btn(cr, canvas, theme, rx + 14, fy, bw, bh, "Undo", name="undo")
        _btn(cr, canvas, theme, rx + 14 + bw + 8, fy, bw, bh, "Keep", True, "keep")

    else:  # main — action picker grid visible
        box_y, box_h = ry + 36, 44
        _rr(cr, rx + 14, box_y, rw - 28, box_h, 8)
        _set(cr, theme["accent"])
        cr.set_dash([4, 3])
        cr.set_line_width(1.2)
        cr.stroke()
        cr.set_dash([])
        _text(cr, rx + rw / 2, box_y + 18, "Press the controller button to edit…",
              theme["fg"], 11, "bold", anchor="center")
        _text(cr, rx + rw / 2, box_y + 34, "or pick an action below", theme["muted"], 8,
              anchor="center")
        grid_y = box_y + box_h + 8
        cols, g = 3, 8
        cell_w = (rw - 28 - 2 * g) / cols
        cell_h = TAP_48
        for i, (aid, lab) in enumerate(ACTIONS):
            c, r = i % cols, i // cols
            ax = rx + 14 + c * (cell_w + g)
            ay = grid_y + r * (cell_h + g)
            on = aid == DEFAULT_ACTION
            _rr(cr, ax, ay, cell_w, cell_h, 8)
            if on:
                _set(cr, SEL_FILL)
                cr.fill_preserve()
                _set(cr, theme["green"])
                cr.set_line_width(1.8)
                cr.stroke()
                _text(cr, ax + cell_w / 2, ay + cell_h / 2 + 4, lab, theme["green"], 10,
                      "bold", anchor="center")
            else:
                _set(cr, theme["pill_bg"])
                cr.fill_preserve()
                _set(cr, theme["border"])
                cr.set_line_width(1.0)
                cr.stroke()
                _text(cr, ax + cell_w / 2, ay + cell_h / 2 + 4, lab, theme["fg"], 10,
                      "bold", anchor="center")
            canvas.add(f"action-{aid}", ax, ay, cell_w, cell_h)
            canvas.tap(f"action-{aid}", cell_w, cell_h)
        inner = rw - 28
        gap_b, try_extra = 8, 18
        base = (inner - 3 * gap_b - try_extra) / 4
        widths = [base, base, base + try_extra, base]
        bx = rx + 14
        for (bid, lab, primary), bw in zip(
            [("reset-one", "Reset button", False), ("reset-all", "Reset all", False),
             ("try", "Try for 15 s", True), ("save", "Save", False)],
            widths,
        ):
            _btn(cr, canvas, theme, bx, fy, bw, bh, lab, primary, bid)
            bx += bw + gap_b

    cr.restore()
    return {"kind": view, "logical": (out_w, out_h), "recorder": rec, "scale_xy": (sx, sy)}


def render_approval_mockups(dest: str | Path, theme=None) -> list[dict]:
    """True-geometry approval frames. Top 768×432@2.5, bottom 496×432@2.5."""
    import cairo as _cairo
    dest = Path(dest)
    dest.mkdir(parents=True, exist_ok=True)
    theme = theme or load_theme()
    out = []

    def shot(name, logical, scale, painter):
        lw, lh = logical
        pw, ph = int(round(lw * scale)), int(round(lh * scale))
        surf = _cairo.ImageSurface(_cairo.FORMAT_ARGB32, pw, ph)
        cr = _cairo.Context(surf)
        cr.scale(scale, scale)
        info = painter(cr)
        path = dest / name
        surf.write_to_png(str(path))
        info["path"] = str(path)
        info["png_w"], info["png_h"] = pw, ph
        out.append(info)
        print(f"{name} {pw}x{ph} logical {lw}x{lh} @ {scale} -> {path}")
        return info

    def l1_with_caption(cr):
        info = paint_l1(cr, theme, size=BOTTOM["logical"])
        rec = info["recorder"]
        W, H = BOTTOM["logical"]
        _rr(cr, 8, H - 24, W - 16, 20, 6)
        _set(cr, "#1f2335")
        cr.fill_preserve()
        _set(cr, theme["yellow"])
        cr.set_line_width(1.0)
        cr.stroke()
        _text(cr, W / 2, H - 10,
              "L1+Start = Remap   ·   Power menu moved → Power key (short press)",
              theme["yellow"], 8, "bold", anchor="center")
        rec.add("caption", 8, H - 24, W - 16, 20)
        return info

    shot("mockup-l1-remap-tile.png", BOTTOM["logical"], 2.5, l1_with_caption)
    for view, fname in (
        ("main", "mockup-remap-main-top.png"),
        ("capture", "mockup-remap-capture-top.png"),
        ("keys", "mockup-remap-keys-top.png"),
        ("omarchy", "mockup-remap-omarchy-top.png"),
        ("try", "mockup-remap-try-top.png"),
        ("bottom", "mockup-remap-main-bottom.png"),
    ):
        logical = BOTTOM["logical"] if view == "bottom" else TOP["logical"]
        shot(fname, logical, 2.5,
             lambda cr, v=view, lg=logical: paint_mockup(cr, theme, view=v, size=lg))
    return out

