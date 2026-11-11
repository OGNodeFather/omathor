# SPDX-License-Identifier: GPL-2.0-or-later
"""Cairo painter for the Thor controller guide, one layout per physical screen.

Draws in *logical* pixels (thor.lua scale 2.5). Callers that want a device-pixel
PNG scale the cairo context by 2.5 onto a 1920×1080 (top) or 1240×1080 (bottom)
surface — the actual panel framebuffer size, not a stretched copy of the other.
"""
from __future__ import annotations

import math
import os
import re
from pathlib import Path

import cairo

from controls_table import (
    BOTTOM,
    BOTTOM_TAP_48DP,
    DESKTOP_CARDS,
    FOOTER,
    L1_TILES,
    SCALE,
    THEME,
    TOP,
    TOP_TAP_48DP,
)

# Layout constants are logical px, tuned per screen — not a uniform scale.
TOP_PAD = 10
TOP_HEADER_H = 32
TOP_FOOTER_H = 44
TOP_GAP = 8
TOP_CARD_PAD = 10
TOP_ROW_GLYPH_W = 94

BOT_PAD = 8
BOT_HEADER_H = 30
BOT_GAP = 5
BOT_TILE_PAD_X = 10
BOT_GLYPH_W = 92

SANS = ["Inter", "Noto Sans", "DejaVu Sans", "sans-serif"]
MONO = ["JetBrains Mono", "CaskaydiaCove Nerd Font", "DejaVu Sans Mono", "monospace"]


class Overflow(list):
    """Record of ink that landed outside the canvas or below the tap-target floor."""


def _hex(c: str) -> tuple[float, float, float]:
    c = c.lstrip("#")
    return int(c[0:2], 16) / 255.0, int(c[2:4], 16) / 255.0, int(c[4:6], 16) / 255.0


def _set(cr: cairo.Context, c: str, a: float = 1.0) -> None:
    r, g, b = _hex(c)
    cr.set_source_rgba(r, g, b, a)


def _rr(cr: cairo.Context, x: float, y: float, w: float, h: float, r: float) -> None:
    r = min(r, w / 2, h / 2)
    cr.new_sub_path()
    cr.arc(x + w - r, y + r, r, -math.pi / 2, 0)
    cr.arc(x + w - r, y + h - r, r, 0, math.pi / 2)
    cr.arc(x + r, y + h - r, r, math.pi / 2, math.pi)
    cr.arc(x + r, y + r, r, math.pi, 3 * math.pi / 2)
    cr.close_path()


def _font(cr: cairo.Context, size: float, weight: str = "normal", mono: bool = False) -> None:
    family = MONO[0] if mono else SANS[0]
    sl = cairo.FONT_SLANT_NORMAL
    wt = cairo.FONT_WEIGHT_BOLD if weight in ("bold", "semibold") else cairo.FONT_WEIGHT_NORMAL
    cr.select_font_face(family, sl, wt)
    cr.set_font_size(size)


def _text(cr: cairo.Context, x: float, y: float, s: str, color: str, size: float,
          weight: str = "normal", mono: bool = False, anchor: str = "left") -> cairo.TextExtents:
    _font(cr, size, weight, mono)
    ext = cr.text_extents(s)
    tx = x
    if anchor == "center":
        tx = x - ext.width / 2 - ext.x_bearing
    elif anchor == "right":
        tx = x - ext.width - ext.x_bearing
    _set(cr, color)
    cr.move_to(tx, y)
    cr.show_text(s)
    return ext


def _fit_text(cr: cairo.Context, s: str, size: float, max_w: float, weight: str = "normal",
              mono: bool = False) -> str:
    _font(cr, size, weight, mono)
    if cr.text_extents(s).width <= max_w:
        return s
    ell = "…"
    for n in range(len(s), 0, -1):
        t = s[:n].rstrip() + ell
        if cr.text_extents(t).width <= max_w:
            return t
    return ell


class Recorder:
    def __init__(self, w: float, h: float) -> None:
        self.w, self.h = w, h
        self.boxes: list[tuple[str, float, float, float, float]] = []
        self.taps: list[tuple[str, float, float]] = []

    def add(self, name: str, x: float, y: float, w: float, h: float) -> None:
        self.boxes.append((name, x, y, w, h))

    def tap(self, name: str, w: float, h: float) -> None:
        self.taps.append((name, w, h))

    def overflows(self, pad: float = 0.6) -> list[str]:
        bad = []
        for name, x, y, w, h in self.boxes:
            if x < -pad or y < -pad or x + w > self.w + pad or y + h > self.h + pad:
                bad.append(
                    f"{name} ({x:.1f},{y:.1f} {w:.1f}×{h:.1f}) outside {self.w:.0f}×{self.h:.0f}"
                )
        return bad


# ---------------------------------------------------------------------------
# glyphs
# ---------------------------------------------------------------------------

def _circle(cr, cx, cy, r, fill=None, stroke=None, lw=1.2):
    cr.new_sub_path()
    cr.arc(cx, cy, r, 0, 2 * math.pi)
    if fill:
        _set(cr, fill)
        cr.fill_preserve()
    if stroke:
        _set(cr, stroke)
        cr.set_line_width(lw)
        cr.stroke()
    else:
        cr.new_path()


def _face(cr, x, y, pos: str, letter: str, theme: dict) -> float:
    """Positional diamond (N/E/S/W) + printed letter. Returns width used."""
    r = 3.35
    gap = 8.6
    cx, cy = x + gap, y
    spots = {
        "north": (cx, cy - gap * 0.58),
        "east": (cx + gap * 0.58, cy),
        "south": (cx, cy + gap * 0.58),
        "west": (cx - gap * 0.58, cy),
    }
    for k, (px, py) in spots.items():
        if k == pos:
            _circle(cr, px, py, r, fill=theme["accent"], stroke=None)
        else:
            _circle(cr, px, py, r * 0.92, fill=None, stroke=theme["border"], lw=1.2)
    _text(cr, cx + gap + 3, y + 3.6, letter, theme["fg"], 11.5, "bold")
    return gap * 2 + 16


def _pill(cr, x, y, label: str, theme: dict, h: float = 16, fs: float = 8.0) -> float:
    _font(cr, fs, "bold", mono=True)
    tw = cr.text_extents(label).width
    w = max(22, tw + 10)
    _rr(cr, x, y - h / 2, w, h, 4.5)
    _set(cr, theme["pill_bg"])
    cr.fill_preserve()
    _set(cr, theme["border"])
    cr.set_line_width(1.0)
    cr.stroke()
    _text(cr, x + w / 2, y + fs * 0.35, label, theme["fg"], fs, "bold", mono=True, anchor="center")
    return w


def _hold_tag(cr, x, y, theme: dict) -> float:
    _text(cr, x, y + 3.2, "HOLD", theme["yellow"], 7.5, "bold")
    return 26


def _stick(cr, x, y, which: str, theme: dict) -> float:
    _circle(cr, x + 8, y, 7.2, fill=None, stroke=theme["border"], lw=1.3)
    _text(cr, x + 8, y + 3.4, which, theme["fg"], 8, "bold", anchor="center")
    return 18


def _stickclick(cr, x, y, which: str, theme: dict) -> float:
    _circle(cr, x + 7, y, 6.4, fill=theme["accent"], stroke=None)
    _font(cr, 7.5, "bold")
    _text(cr, x + 18, y + 3.2, which, theme["fg"], 9.5, "bold")
    return 18 + cr.text_extents(which).width + 2


def _dpad(cr, x, y, arms: str, theme: dict) -> float:
    # Plus-shaped d-pad; `arms` is "all"/"ud"/"lr"/"up"/"down"/"left"/"right".
    arm = 4.4
    thick = 4.2
    cx, cy = x + 9, y
    on = set()
    if arms in ("all", "ud", "up"):
        on.add("n")
    if arms in ("all", "ud", "down"):
        on.add("s")
    if arms in ("all", "lr", "left"):
        on.add("w")
    if arms in ("all", "lr", "right"):
        on.add("e")
    if arms == "ud":
        on = {"n", "s"}
    if arms == "lr":
        on = {"w", "e"}

    def arm_col(tag):
        return theme["accent"] if tag in on else theme["border"]

    cr.set_line_width(thick)
    cr.set_line_cap(cairo.LINE_CAP_SQUARE)
    cr.set_line_join(cairo.LINE_JOIN_MITER)
    _set(cr, arm_col("n"))
    cr.move_to(cx, cy)
    cr.line_to(cx, cy - arm - 1)
    cr.stroke()
    _set(cr, arm_col("s"))
    cr.move_to(cx, cy)
    cr.line_to(cx, cy + arm + 1)
    cr.stroke()
    _set(cr, arm_col("w"))
    cr.move_to(cx, cy)
    cr.line_to(cx - arm - 1, cy)
    cr.stroke()
    _set(cr, arm_col("e"))
    cr.move_to(cx, cy)
    cr.line_to(cx + arm + 1, cy)
    cr.stroke()
    _circle(cr, cx, cy, 1.6, fill=theme["card"])
    return 18


def _start(cr, x, y, theme: dict) -> float:
    w, h = 18, 16
    _rr(cr, x, y - h / 2, w, h, 4)
    _set(cr, theme["pill_bg"])
    cr.fill_preserve()
    _set(cr, theme["border"])
    cr.set_line_width(1.0)
    cr.stroke()
    _set(cr, theme["fg"])
    cr.move_to(x + 6.2, y - 4.2)
    cr.line_to(x + 6.2, y + 4.2)
    cr.line_to(x + 13.2, y)
    cr.close_path()
    cr.fill()
    return w


def _select(cr, x, y, theme: dict) -> float:
    return _pill(cr, x, y, "SELECT", theme, h=16, fs=7.2)


def _back(cr, x, y, theme: dict) -> float:
    _set(cr, theme["fg"])
    cr.set_line_width(1.6)
    cr.set_line_cap(cairo.LINE_CAP_ROUND)
    cr.set_line_join(cairo.LINE_JOIN_ROUND)
    cr.move_to(x + 11, y - 4)
    cr.line_to(x + 4, y)
    cr.line_to(x + 11, y + 4)
    cr.stroke()
    cr.move_to(x + 4, y)
    cr.line_to(x + 16, y)
    cr.line_to(x + 16, y + 5)
    cr.stroke()
    return 18


def _home(cr, x, y, theme: dict) -> float:
    _set(cr, theme["fg"])
    cr.set_line_width(1.5)
    cr.set_line_join(cairo.LINE_JOIN_ROUND)
    cr.set_line_cap(cairo.LINE_CAP_ROUND)
    cr.move_to(x + 2, y + 1)
    cr.line_to(x + 9, y - 6)
    cr.line_to(x + 16, y + 1)
    cr.stroke()
    cr.rectangle(x + 4.5, y + 1, 9, 7)
    cr.stroke()
    return 18


def _power(cr, x, y, theme: dict) -> float:
    # IEC power: circle with a gap at 12 o'clock and a vertical stem.
    cx, cy, r = x + 8, y + 1.2, 5.6
    _set(cr, theme["fg"])
    cr.set_line_width(1.7)
    cr.set_line_cap(cairo.LINE_CAP_ROUND)
    cr.arc(cx, cy, r, math.radians(305), math.radians(235))
    cr.stroke()
    cr.move_to(cx, cy - r - 1.2)
    cr.line_to(cx, cy - 0.4)
    cr.stroke()
    return 16


def _ayn(cr, x, y, theme: dict) -> float:
    return _pill(cr, x, y, "AYN", theme, h=16, fs=8.0)


def _vol(cr, x, y, theme: dict) -> float:
    return _pill(cr, x, y, "VOL ±", theme, h=16, fs=7.2)


def _touch(cr, x, y, theme: dict) -> float:
    _text(cr, x, y + 3.4, "touch", theme["accent"], 10, "bold")
    return 32


def _slash(cr, x, y, theme: dict) -> float:
    _text(cr, x, y + 3.4, "/", theme["muted"], 10)
    return 8


def _plus(cr, x, y, theme: dict) -> float:
    _text(cr, x, y + 3.4, "+", theme["muted"], 10)
    return 10


def paint_glyphs(cr, x, y, glyphs: list[dict], theme: dict, max_w: float) -> float:
    cx = x
    i = 0
    while i < len(glyphs):
        g = glyphs[i]
        k = g.get("k")
        used = 0
        if k == "hold":
            used = _hold_tag(cr, cx, y, theme)
        elif k == "face":
            used = _face(cr, cx, y, g.get("pos", "south"), g.get("letter", "?"), theme)
        elif k == "bumper":
            used = _pill(cr, cx, y, g.get("t", "L1"), theme)
        elif k == "stick":
            used = _stick(cr, cx, y, g.get("which", "R"), theme)
        elif k == "stickclick":
            used = _stickclick(cr, cx, y, g.get("which", "L3"), theme)
        elif k == "dpad":
            arms = g.get("arms", "all")
            if arms == "ud":
                used = _dpad(cr, cx, y, "up", theme)
                cx += used + 4
                used = _dpad(cr, cx, y, "down", theme)
            elif arms == "lr":
                used = _dpad(cr, cx, y, "left", theme)
                cx += used + 4
                used = _dpad(cr, cx, y, "right", theme)
            else:
                used = _dpad(cr, cx, y, arms, theme)
        elif k == "start":
            used = _start(cr, cx, y, theme)
        elif k == "select":
            used = _select(cr, cx, y, theme)
        elif k == "back":
            used = _back(cr, cx, y, theme)
        elif k == "home":
            used = _home(cr, cx, y, theme)
        elif k == "power":
            used = _power(cr, cx, y, theme)
        elif k == "ayn":
            used = _ayn(cr, cx, y, theme)
        elif k == "vol":
            used = _vol(cr, cx, y, theme)
        elif k == "touch":
            used = _touch(cr, cx, y, theme)
        else:
            used = 8
        cx += used
        if i + 1 < len(glyphs):
            nxt = glyphs[i + 1]["k"]
            plus_pairs = {("bumper", "stick"), ("bumper", "start"), ("bumper", "power")}
            slash_left = {"bumper", "face", "dpad", "stick", "start"}
            slash_right = {"bumper", "face", "stick", "start", "dpad"}
            if k == "hold":
                cx += 3
            elif (k, nxt) in plus_pairs:
                cx += 3
                cx += _plus(cr, cx, y, theme)
                cx += 2
            elif k in slash_left and nxt in slash_right:
                cx += 3
                cx += _slash(cr, cx, y, theme)
                cx += 3
            else:
                cx += 5
        i += 1
    return min(cx - x, max_w)


def _new_badge(cr, x, y, theme: dict) -> float:
    label = "NEW"
    fs = 7.0
    _font(cr, fs, "bold")
    tw = cr.text_extents(label).width
    w, h = tw + 8, 11
    _rr(cr, x, y - h / 2, w, h, 3.5)
    _set(cr, theme["green"])
    cr.fill()
    _text(cr, x + w / 2, y + fs * 0.35, label, theme["green_fg"], fs, "bold", anchor="center")
    return w


# ---------------------------------------------------------------------------
# theme
# ---------------------------------------------------------------------------

def load_theme() -> dict[str, str]:
    colors = dict(THEME)
    state = os.environ.get("XDG_STATE_HOME", str(Path.home() / ".local/state"))
    path = Path(state) / "omarchy/current/theme/colors.toml"
    try:
        text = path.read_text(encoding="utf-8")
    except OSError:
        return colors
    found = {}
    for key in (
        "foreground", "background", "dark_background", "lighter_background",
        "selection", "accent", "yellow", "green",
    ):
        m = re.search(rf'^{key}\s*=\s*"(#[0-9A-Fa-f]{{6}})"', text, re.M)
        if m:
            found[key] = m.group(1)
    if "dark_background" in found:
        colors["page"] = found["dark_background"]
    if "background" in found:
        colors["card"] = found["background"]
        colors["elevated"] = found["background"]
    if "lighter_background" in found:
        colors["pill_bg"] = found["lighter_background"]
        colors["elevated"] = found["lighter_background"]
    if "foreground" in found:
        colors["fg"] = found["foreground"]
    if "accent" in found:
        colors["accent"] = found["accent"]
    if "yellow" in found:
        colors["yellow"] = found["yellow"]
    if "green" in found:
        colors["green"] = found["green"]
    if "selection" in found:
        colors["border"] = found["selection"]
    return colors


# ---------------------------------------------------------------------------
# top screen — full guide (768×432 logical → 1920×1080 px)
# ---------------------------------------------------------------------------

def paint_full(cr: cairo.Context, theme: dict, rec: Recorder | None = None) -> dict:
    W, H = TOP["logical"]
    rec = rec or Recorder(W, H)
    _set(cr, theme["page"])
    cr.rectangle(0, 0, W, H)
    cr.fill()
    rec.add("page", 0, 0, W, H)

    # header
    _text(cr, TOP_PAD + 2, TOP_PAD + 18, "Controller guide", theme["fg"], 15.5, "bold")
    # DESKTOP MODE pill
    pill_x = 158
    _font(cr, 8, "bold")
    lab = "DESKTOP MODE"
    tw = cr.text_extents(lab).width
    pw, ph = tw + 14, 16
    _rr(cr, pill_x, TOP_PAD + 5, pw, ph, 8)
    _set(cr, theme["accent"])
    cr.fill()
    _text(cr, pill_x + pw / 2, TOP_PAD + 16, lab, theme["page"], 8, "bold", anchor="center")
    # AYN key outline pill
    ayn_x = pill_x + pw + 8
    lab2 = "AYN key = gamepad mode"
    _font(cr, 8, "normal")
    tw2 = cr.text_extents(lab2).width
    pw2, ph2 = tw2 + 16, 16
    _rr(cr, ayn_x, TOP_PAD + 5, pw2, ph2, 8)
    _set(cr, theme["border"])
    cr.set_line_width(1.1)
    cr.stroke()
    _text(cr, ayn_x + pw2 / 2, TOP_PAD + 16, lab2, theme["muted"], 8, anchor="center")

    hint = "tap anywhere · Home closes"
    _text(cr, W - TOP_PAD - 28, TOP_PAD + 17, hint, theme["muted"], 8.5, anchor="right")
    # close button
    cx, cy, crd = W - TOP_PAD - 12, TOP_PAD + 14, 9
    _circle(cr, cx, cy, crd, fill=None, stroke=theme["border"], lw=1.1)
    _set(cr, theme["fg"])
    cr.set_line_width(1.3)
    cr.set_line_cap(cairo.LINE_CAP_ROUND)
    d = 3.4
    cr.move_to(cx - d, cy - d)
    cr.line_to(cx + d, cy + d)
    cr.move_to(cx + d, cy - d)
    cr.line_to(cx - d, cy + d)
    cr.stroke()
    hit = max(TOP_TAP_48DP, 2 * crd + 8)
    hx = min(cx - hit / 2, W - hit - 2)
    hy = max(2.0, cy - hit / 2)
    hx = max(2.0, hx)
    rec.add("close", hx, hy, hit, min(hit, H - hy - 2))
    rec.tap("close", hit, hit)

    # three cards
    cards_y = TOP_HEADER_H + 4
    cards_h = H - cards_y - TOP_FOOTER_H - 4
    n = 3
    card_w = (W - 2 * TOP_PAD - (n - 1) * TOP_GAP) / n
    rows_n = 6
    inner_top = 22
    row_h = (cards_h - inner_top - 8) / rows_n

    for i, card in enumerate(DESKTOP_CARDS):
        x = TOP_PAD + i * (card_w + TOP_GAP)
        y = cards_y
        _rr(cr, x, y, card_w, cards_h, 10)
        _set(cr, theme["card"])
        cr.fill_preserve()
        _set(cr, theme["border"])
        cr.set_line_width(1.0)
        cr.stroke()
        rec.add(f"card-{card['id']}", x, y, card_w, cards_h)
        _text(cr, x + TOP_CARD_PAD, y + 16, card["title"], theme["muted"], 9, "bold")
        for ri, row in enumerate(card["rows"]):
            ry = y + inner_top + ri * row_h
            if ri > 0:
                cr.set_line_width(0.8)
                _set(cr, theme["hairline"])
                cr.move_to(x + 8, ry)
                cr.line_to(x + card_w - 8, ry)
                cr.stroke()
            gy = ry + row_h / 2
            paint_glyphs(cr, x + TOP_CARD_PAD, gy, row["glyph"], theme, TOP_ROW_GLYPH_W)
            tx = x + TOP_CARD_PAD + TOP_ROW_GLYPH_W + 4
            title = row["title"]
            hint_s = row.get("hint") or ""
            badge = row.get("new")
            max_title = card_w - (tx - x) - TOP_CARD_PAD - (22 if badge else 0)
            # two-line title when a hint is present (matches mockup "On-screen keyboard")
            _font(cr, 12.5, "bold")
            words = title.split()
            line1, line2 = title, ""
            if hint_s and cr.text_extents(title).width > max_title and len(words) > 1:
                line1, line2 = words[0], " ".join(words[1:])
                if cr.text_extents(line1).width > max_title:
                    line1 = _fit_text(cr, line1, 12.5, max_title, "bold")
            else:
                line1 = _fit_text(cr, title, 12.5, max_title, "bold")
            if line2:
                _text(cr, tx, gy - 2.5, line1, theme["fg"], 12.5, "bold")
                _text(cr, tx, gy + 10.5, _fit_text(cr, line2, 12.5, max_title, "bold"),
                      theme["fg"], 12.5, "bold")
                if hint_s:
                    _text(cr, tx, gy + 20.5, _fit_text(cr, hint_s, 8.5, max_title),
                          theme["muted"], 8.5)
            else:
                ty = gy + ( -2 if hint_s else 4)
                _text(cr, tx, ty, line1, theme["fg"], 12.5, "bold")
                if hint_s:
                    _text(cr, tx, ty + 11, _fit_text(cr, hint_s, 8.5, max_title),
                          theme["muted"], 8.5)
            if badge:
                _new_badge(cr, x + card_w - TOP_CARD_PAD - 28, gy - (8 if line2 else 2), theme)
            rec.add(f"row-{card['id']}-{ri}", x + 4, ry, card_w - 8, row_h)
            rec.tap(f"row-{card['id']}-{ri}", card_w - 8, row_h)

    # footer chips
    fy = H - TOP_FOOTER_H
    fw1 = W * 0.52 - TOP_PAD
    fw2 = W - fw1 - TOP_GAP - 2 * TOP_PAD
    _rr(cr, TOP_PAD, fy, fw1, TOP_FOOTER_H - 8, 10)
    _set(cr, theme["card"])
    cr.fill_preserve()
    _set(cr, theme["border"])
    cr.set_line_width(1.0)
    cr.stroke()
    rec.add("footer-lock", TOP_PAD, fy, fw1, TOP_FOOTER_H - 8)
    _text(cr, TOP_PAD + 10, fy + 22, FOOTER["lock"], theme["muted"], 8.5, "bold")
    fx = TOP_PAD + 92
    # Y keyboard · Start submit · hold Power 5 s = off
    fx += paint_glyphs(cr, fx, fy + 18, [{"k": "face", "pos": "west", "letter": "Y"}], theme, 40)
    _text(cr, fx + 2, fy + 22, "keyboard", theme["fg"], 10)
    fx += 58
    _text(cr, fx, fy + 22, "·", theme["muted"], 10)
    fx += 10
    fx += paint_glyphs(cr, fx, fy + 18, [{"k": "start"}], theme, 22)
    _text(cr, fx + 2, fy + 22, "submit", theme["fg"], 10)
    fx += 46
    _text(cr, fx, fy + 22, "·", theme["muted"], 10)
    fx += 12
    _text(cr, fx, fy + 22, "hold", theme["yellow"], 8, "bold")
    fx += 32
    fx += paint_glyphs(cr, fx, fy + 18, [{"k": "power"}], theme, 18)
    _text(cr, fx + 4, fy + 22, "5 s = off", theme["fg"], 10)

    x2 = TOP_PAD + fw1 + TOP_GAP
    _rr(cr, x2, fy, fw2, TOP_FOOTER_H - 8, 10)
    _set(cr, theme["card"])
    cr.fill_preserve()
    _set(cr, theme["border"])
    cr.set_line_width(1.0)
    cr.stroke()
    rec.add("footer-gamepad", x2, fy, fw2, TOP_FOOTER_H - 8)
    _text(cr, x2 + 10, fy + 16, FOOTER["gamepad"], theme["muted"], 8.5, "bold")
    _text(cr, x2 + 108, fy + 16, "everything goes to the game  ·", theme["fg"], 10)
    aw = paint_glyphs(cr, x2 + 292, fy + 12, [{"k": "ayn"}], theme, 40)
    _text(cr, x2 + 10, fy + 30, "back to desktop", theme["fg"], 10)
    rec.add("ayn-footer", x2 + 292, fy + 4, aw + 4, 20)

    return {"kind": "full", "logical": (W, H), "px": TOP["px"], "recorder": rec}


# ---------------------------------------------------------------------------
# bottom screen — L1 tiles (496×432 logical → 1240×1080 px)
# ---------------------------------------------------------------------------

def paint_l1(cr: cairo.Context, theme: dict, rec: Recorder | None = None) -> dict:
    W, H = BOTTOM["logical"]
    rec = rec or Recorder(W, H)
    _set(cr, theme["page"])
    cr.rectangle(0, 0, W, H)
    cr.fill()
    rec.add("page", 0, 0, W, H)

    # header: HOLD L1 shortcuts
    hx = BOT_PAD + 2
    _text(cr, hx, BOT_PAD + 18, "HOLD", theme["yellow"], 8, "bold")
    hx += 32
    hx += paint_glyphs(cr, hx, BOT_PAD + 14, [{"k": "bumper", "t": "L1"}], theme, 30) + 6
    _text(cr, hx, BOT_PAD + 18, "shortcuts", theme["fg"], 15, "bold")
    _text(cr, W - BOT_PAD, BOT_PAD + 18, "release L1 to close", theme["muted"], 8.5, anchor="right")

    grid_y = BOT_HEADER_H + 2
    cols, rows = 2, 7
    gap = BOT_GAP
    grid_h = H - grid_y - BOT_PAD
    tile_w = (W - 2 * BOT_PAD - gap) / cols
    tile_h = (grid_h - (rows - 1) * gap) / rows
    rec.tap("l1-tile-min", tile_w, tile_h)

    for i, tile in enumerate(L1_TILES):
        c, r = i % cols, i // cols
        x = BOT_PAD + c * (tile_w + gap)
        y = grid_y + r * (tile_h + gap)
        _rr(cr, x, y, tile_w, tile_h, 9)
        _set(cr, theme["card"])
        cr.fill_preserve()
        _set(cr, theme["border"])
        cr.set_line_width(1.0)
        cr.stroke()
        rec.add(f"tile-{i}-{tile['title']}", x, y, tile_w, tile_h)
        rec.tap(f"tile-{i}", tile_w, tile_h)
        gy = y + tile_h / 2
        paint_glyphs(cr, x + BOT_TILE_PAD_X, gy, tile["glyph"], theme, BOT_GLYPH_W)
        tx = x + BOT_TILE_PAD_X + BOT_GLYPH_W
        max_w = tile_w - BOT_GLYPH_W - BOT_TILE_PAD_X * 2 - (26 if tile.get("new") else 0)
        title = _fit_text(cr, tile["title"], 12.5, max_w, "bold")
        hint = tile.get("hint") or ""
        if hint:
            _text(cr, tx, gy - 2, title, theme["fg"], 12.5, "bold")
            _text(cr, tx, gy + 11, _fit_text(cr, hint, 8.5, max_w), theme["muted"], 8.5)
        else:
            _text(cr, tx, gy + 4, title, theme["fg"], 12.5, "bold")
        if tile.get("new"):
            _new_badge(cr, x + tile_w - 32, y + 10, theme)

    return {
        "kind": "l1",
        "logical": (W, H),
        "px": BOTTOM["px"],
        "recorder": rec,
        "tile_h": tile_h,
        "tile_w": tile_w,
        "min_tap": BOTTOM_TAP_48DP,
    }


def paint(cr: cairo.Context, kind: str, theme: dict | None = None) -> dict:
    theme = theme or load_theme()
    if kind in ("l1", "bottom"):
        return paint_l1(cr, theme)
    return paint_full(cr, theme)


def render_png(kind: str, path: str | Path, theme: dict | None = None) -> dict:
    """Paint at the panel's real pixel size (scale 2.5 applied to the context)."""
    spec = BOTTOM if kind in ("l1", "bottom") else TOP
    pw, ph = spec["px"]
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, pw, ph)
    cr = cairo.Context(surf)
    cr.scale(SCALE, SCALE)
    info = paint(cr, kind, theme)
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    surf.write_to_png(str(path))
    info["path"] = str(path)
    info["png_w"], info["png_h"] = pw, ph
    return info


def overflow_report(kind: str, theme: dict | None = None) -> list[str]:
    spec = BOTTOM if kind in ("l1", "bottom") else TOP
    lw, lh = spec["logical"]
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, int(lw), int(lh))
    cr = cairo.Context(surf)
    info = paint(cr, kind, theme)
    rec: Recorder = info["recorder"]
    bad = rec.overflows()
    if kind in ("l1", "bottom"):
        floor = BOTTOM_TAP_48DP - 0.5
        th = info.get("tile_h", 0)
        if th < floor:
            bad.append(f"L1 tile height {th:.1f} < 48dp floor {floor:.1f}")
    return bad
