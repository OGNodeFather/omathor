# SPDX-License-Identifier: GPL-2.0-or-later
"""Cairo painter for thor-controls.

Design coordinates are the top-panel mockup (768×432). Callers pass the
output's real logical size; the design is scaled to fill that canvas so the
layer never assumes 768×432 and never paints taller than the bound output.
"""
from __future__ import annotations

from pathlib import Path

import cairo

from controls_table import BOTTOM_TAP_48DP, SCALE, TOP_TAP_48DP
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
