# SPDX-License-Identifier: GPL-2.0-or-later
"""Cairo painter for the Thor controller guide, one layout per physical screen.

Draws in the caller's logical pixels — the output's real size from hyprctl /
GdkMonitor, never a hardcoded 768×432 surface. Design coordinates are the
mockup (top 768×432, bottom 496×432); they are scaled to fill the output so
typography and tiles track the actual geometry. Callers that want a device-
pixel PNG scale the cairo context by the monitor scale onto width×height×scale.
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
    REMAP_TILE,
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
TOP_ROW_GLYPH_W = 90

BOT_PAD = 8
BOT_HEADER_H = 30
BOT_GAP = 5
BOT_TILE_PAD_X = 10
BOT_GLYPH_W = 92

# Omarchy ships JetBrainsMono Nerd Font; this host has "JetBrains Mono".
# Labels, headers and body copy use it so ⇄ and the mockup's mono look match.
MONO = (
    "JetBrains Mono",
    "JetBrainsMono Nerd Font",
    "JetBrainsMono NF",
    "CaskaydiaCove Nerd Font",
    "DejaVu Sans Mono",
    "monospace",
)
_UI_FAMILY = None
SWAP = "⇄"  # U+21C4 — JetBrains Mono has no glyph; we stroke it ourselves.


class _Ext:
    __slots__ = ("x_bearing", "y_bearing", "width", "height", "x_advance", "y_advance")

    def __init__(self, width: float, x_advance: float | None = None) -> None:
        self.x_bearing = 0.0
        self.y_bearing = 0.0
        self.width = width
        self.height = 0.0
        self.x_advance = width if x_advance is None else x_advance
        self.y_advance = 0.0


def _ui_family() -> str:
    global _UI_FAMILY
    if _UI_FAMILY:
        return _UI_FAMILY
    dummy = cairo.ImageSurface(cairo.FORMAT_A8, 8, 8)
    cr = cairo.Context(dummy)
    cr.set_font_size(24)
    picked = MONO[-1]
    for name in MONO:
        cr.select_font_face(name, cairo.FONT_SLANT_NORMAL, cairo.FONT_WEIGHT_NORMAL)
        # Real mono W at 24px is ~14; missing families collapse to a tiny fallback.
        if cr.text_extents("W").width >= 12:
            picked = name
            break
    _UI_FAMILY = picked
    return picked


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


def _font(cr: cairo.Context, size: float, weight: str = "normal", mono: bool = True) -> None:
    sl = cairo.FONT_SLANT_NORMAL
    wt = cairo.FONT_WEIGHT_BOLD if weight in ("bold", "semibold") else cairo.FONT_WEIGHT_NORMAL
    cr.select_font_face(_ui_family(), sl, wt)
    cr.set_font_size(size)


def _tracked(cr: cairo.Context, x: float, y: float, s: str, color: str,
             size: float, tracking: float = 1.2, weight: str = "bold") -> float:
    """Uppercase section labels: accent, letter-spaced, JetBrains Mono."""
    _font(cr, size, weight, True)
    _set(cr, color)
    cx = x
    for ch in s:
        cr.move_to(cx, y)
        cr.show_text(ch)
        adv = cr.text_extents(ch).x_advance
        if adv <= 0:
            adv = size * 0.55
        cx += adv + tracking
    cr.new_path()
    return cx - x


def _swap_width(size: float) -> float:
    return size * 0.84


def _draw_swap(cr: cairo.Context, x: float, baseline: float, size: float, color: str) -> float:
    """Stroke a ⇄ so the label matches the mockup on fonts that lack U+21C4."""
    _set(cr, color)
    cr.set_line_width(max(1.15, size * 0.09))
    cr.set_line_cap(cairo.LINE_CAP_ROUND)
    cr.set_line_join(cairo.LINE_JOIN_ROUND)
    w = _swap_width(size)
    h = size * 0.20
    y1 = baseline - size * 0.42
    y2 = baseline - size * 0.08
    cr.new_path()
    cr.move_to(x, y1)
    cr.line_to(x + w, y1)
    cr.move_to(x + w - h, y1 - h)
    cr.line_to(x + w, y1)
    cr.line_to(x + w - h, y1 + h)
    cr.stroke()
    cr.new_path()
    cr.move_to(x + w, y2)
    cr.line_to(x, y2)
    cr.move_to(x + h, y2 - h)
    cr.line_to(x, y2)
    cr.line_to(x + h, y2 + h)
    cr.stroke()
    return w


def _measure(cr: cairo.Context, s: str, size: float, weight: str = "normal") -> float:
    _font(cr, size, weight, True)
    if SWAP not in s:
        return cr.text_extents(s).x_advance
    total = 0.0
    parts = s.split(SWAP)
    for i, part in enumerate(parts):
        if part:
            total += cr.text_extents(part).x_advance
        if i < len(parts) - 1:
            total += _swap_width(size) + size * 0.14
    return total


def _text(cr: cairo.Context, x: float, y: float, s: str, color: str, size: float,
          weight: str = "normal", mono: bool = True, anchor: str = "left") -> cairo.TextExtents:
    _font(cr, size, weight, True)
    if SWAP not in s:
        ext = cr.text_extents(s)
        tx = x
        if anchor == "center":
            tx = x - ext.width / 2 - ext.x_bearing
        elif anchor == "right":
            tx = x - ext.width - ext.x_bearing
        _set(cr, color)
        cr.move_to(tx, y)
        cr.show_text(s)
        cr.new_path()  # do not leave a current point for the next arc to connect to
        return ext
    total = _measure(cr, s, size, weight)
    tx = x
    if anchor == "center":
        tx = x - total / 2
    elif anchor == "right":
        tx = x - total
    parts = s.split(SWAP)
    for i, part in enumerate(parts):
        if part:
            _set(cr, color)
            cr.move_to(tx, y)
            cr.show_text(part)
            tx += cr.text_extents(part).x_advance
            cr.new_path()
        if i < len(parts) - 1:
            tx += _draw_swap(cr, tx, y, size, color) + size * 0.14
    return _Ext(total)


def _fit_text(cr: cairo.Context, s: str, size: float, max_w: float, weight: str = "normal",
              mono: bool = True) -> str:
    _font(cr, size, weight, True)
    if _measure(cr, s, size, weight) <= max_w:
        return s
    ell = "…"
    for n in range(len(s), 0, -1):
        t = s[:n].rstrip() + ell
        if _measure(cr, t, size, weight) <= max_w:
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


class _Canvas:
    """Record design-space boxes in the scaled output coordinate system."""

    __slots__ = ("_rec", "sx", "sy")

    def __init__(self, rec: Recorder, sx: float, sy: float) -> None:
        self._rec = rec
        self.sx, self.sy = sx, sy

    def add(self, name: str, x: float, y: float, w: float, h: float) -> None:
        self._rec.add(name, x * self.sx, y * self.sy, w * self.sx, h * self.sy)

    def tap(self, name: str, w: float, h: float) -> None:
        self._rec.tap(name, w * self.sx, h * self.sy)


def _begin_output(
    cr: cairo.Context,
    theme: dict,
    rec: Recorder | None,
    size: tuple[int, int] | None,
    ref: tuple[int, int],
) -> tuple[Recorder, _Canvas, int, int, int, int, float, float]:
    ref_w, ref_h = int(ref[0]), int(ref[1])
    if size is None:
        W, H = ref_w, ref_h
    else:
        W, H = max(1, int(size[0])), max(1, int(size[1]))
    rec = rec or Recorder(W, H)
    sx, sy = W / ref_w, H / ref_h
    _set(cr, theme["page"])
    cr.rectangle(0, 0, W, H)
    cr.fill()
    rec.add("page", 0, 0, W, H)
    cr.save()
    cr.rectangle(0, 0, W, H)
    cr.clip()
    cr.scale(sx, sy)
    return rec, _Canvas(rec, sx, sy), ref_w, ref_h, W, H, sx, sy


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
    ext = _text(cr, x, y + 3.2, "HOLD", theme["yellow"], 7.5, "bold")
    return ext.x_advance + 3


def _stick(cr, x, y, which: str, theme: dict) -> float:
    """Analog stick: ring with N/E/S/W tick marks, letter beside (not inside)."""
    r = 6.6
    cx, cy = x + r + 2.2, y
    _circle(cr, cx, cy, r, fill=None, stroke=theme["border"], lw=1.4)
    cr.set_line_width(1.35)
    cr.set_line_cap(cairo.LINE_CAP_SQUARE)
    _set(cr, theme["border"])
    for deg in (0, 90, 180, 270):
        a = math.radians(deg)
        cr.new_path()
        cr.move_to(cx + math.cos(a) * (r - 0.3), cy + math.sin(a) * (r - 0.3))
        cr.line_to(cx + math.cos(a) * (r + 2.1), cy + math.sin(a) * (r + 2.1))
        cr.stroke()
    lx = cx + r + 3.6
    ext = _text(cr, lx, y + 3.5, which, theme["fg"], 10, "bold")
    return (lx - x) + ext.width


def _stickclick(cr, x, y, which: str, theme: dict) -> float:
    """Pressed stick (L3/R3): outline ring with a filled centre dot, letter beside."""
    r = 6.3
    cx, cy = x + r + 2.0, y
    _circle(cr, cx, cy, r, fill=None, stroke=theme["border"], lw=1.5)
    _circle(cr, cx, cy, r * 0.52, fill=theme["accent"], stroke=None)
    lx = cx + r + 3.4
    ext = _text(cr, lx, y + 3.3, which, theme["fg"], 9.5, "bold")
    return (lx - x) + ext.width


def _dpad(cr, x, y, arms: str, theme: dict) -> float:
    """Four rounded-square arms in a plus. Highlighted arms are accent; others dim."""
    s = 5.7
    g = 0.7
    cx = x + s + g + s / 2
    cy = y
    on: set[str] = set()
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
    ar, ag, ab = _hex(theme["accent"])

    def sq(ox, oy, lit):
        _rr(cr, ox, oy, s, s, 1.15)
        if lit:
            _set(cr, theme["accent"])
        else:
            cr.set_source_rgba(ar, ag, ab, 0.40)
        cr.fill()

    sq(cx - s / 2, cy - s - g, "n" in on)
    sq(cx - s / 2, cy + g, "s" in on)
    sq(cx - s - g, cy - s / 2, "w" in on)
    sq(cx + g, cy - s / 2, "e" in on)
    return s * 3 + g * 2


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
    # new_sub_path is required — cairo.arc() otherwise draws a line from the
    # current point (the last "hold" glyph) into the arc start.
    cx, cy, r = x + 8, y + 0.4, 5.4
    _set(cr, theme["fg"])
    cr.set_line_width(1.7)
    cr.set_line_cap(cairo.LINE_CAP_ROUND)
    cr.new_sub_path()
    cr.arc(cx, cy, r, math.radians(310), math.radians(230))
    cr.stroke()
    cr.new_path()
    cr.move_to(cx, cy - r - 1.0)
    cr.line_to(cx, cy - 0.8)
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
                used = _dpad(cr, cx, y, "ud", theme)
                cx += used + 3.5
                used = _dpad(cr, cx, y, "ud", theme)
            elif arms == "lr":
                used = _dpad(cr, cx, y, "lr", theme)
                cx += used + 3.5
                used = _dpad(cr, cx, y, "lr", theme)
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


def _title_block(cr, tx: float, gy: float, title: str, hint_s: str, badge: bool,
                 theme: dict, max_w: float, fs: float = 12.0, hint_fs: float = 8.0) -> None:
    """Title in JetBrains Mono; NEW sits immediately after the title text."""
    badge_gap, badge_w = 5.0, 26.0
    extra = (badge_gap + badge_w) if badge else 0.0
    tw = _measure(cr, title, fs, "bold")
    words = title.split()
    # Keep ⇄ titles on one line (splitting "Desktop" / "⇄ gamepad" looks broken).
    wrap = tw + extra > max_w and len(words) > 1 and SWAP not in title
    if wrap:
        line1, line2 = words[0], " ".join(words[1:])
        _text(cr, tx, gy - 2.5, _fit_text(cr, line1, fs, max_w, "bold"), theme["fg"], fs, "bold")
        l2 = _fit_text(cr, line2, fs, max_w - extra, "bold")
        e2 = _measure(cr, l2, fs, "bold")
        _text(cr, tx, gy + 10.5, l2, theme["fg"], fs, "bold")
        if badge:
            _new_badge(cr, tx + e2 + badge_gap, gy + 10.5 - 3.2, theme)
        if hint_s:
            _text(cr, tx, gy + 21.0, hint_s, theme["muted"], hint_fs)
        return
    ty = gy + (-2 if hint_s else 4)
    line1 = _fit_text(cr, title, fs, max_w - extra, "bold")
    e1 = _measure(cr, line1, fs, "bold")
    _text(cr, tx, ty, line1, theme["fg"], fs, "bold")
    if badge:
        _new_badge(cr, tx + e1 + badge_gap, ty - 3.2, theme)
    if hint_s:
        _text(cr, tx, ty + 11, hint_s, theme["muted"], hint_fs)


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
# top screen — full guide (design 768×432; scaled to the output's logical size)
# ---------------------------------------------------------------------------

def paint_full(
    cr: cairo.Context,
    theme: dict,
    rec: Recorder | None = None,
    size: tuple[int, int] | None = None,
    home_mode: bool = False,
) -> dict:
    rec, canvas, W, H, out_w, out_h, sx, sy = _begin_output(
        cr, theme, rec, size, TOP["logical"]
    )

    # header
    _font(cr, 15.5, "bold")
    title_ext = cr.text_extents("Controller guide")
    _text(cr, TOP_PAD + 2, TOP_PAD + 18, "Controller guide", theme["fg"], 15.5, "bold")
    # DESKTOP MODE pill — sit just after the title, whatever the mono advance is
    pill_x = TOP_PAD + 2 + title_ext.width + 10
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

    # close button (far right)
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
    canvas.add("close", hx, hy, hit, min(hit, H - hy - 2))
    canvas.tap("close", hit, hit)

    # Remap buttons — 48dp hit, header chip left of close (does not overlap close).
    # home_mode mockup: no remap chip on top — Remap lives on the bottom companion.
    if home_mode:
        _font(cr, 8, "normal")
        rlab = "↓ bottom: L1 layer + Remap"
        rtw = cr.text_extents(rlab).width
        rpw = rtw + 16
        rx = hx - 6 - rpw
        _rr(cr, rx, TOP_PAD + 5, rpw, 16, 8)
        _set(cr, theme["border"])
        cr.set_line_width(1.1)
        cr.stroke()
        _text(cr, rx + rpw / 2, TOP_PAD + 16, rlab, theme["muted"], 8, anchor="center")
        canvas.add("home-hint", rx, TOP_PAD + 5, rpw, 16)
    else:
        _font(cr, 8, "bold")
        rlab = "Remap buttons"
        rtw = cr.text_extents(rlab).width
        rpw = rtw + 16
        rph = max(16.0, TOP_TAP_48DP)
        rx = hx - 6 - rpw
        ry = max(2.0, TOP_PAD + 14 - rph / 2)
        _rr(cr, rx, TOP_PAD + 5, rpw, 16, 8)
        _set(cr, theme["accent"])
        cr.fill()
        _text(cr, rx + rpw / 2, TOP_PAD + 16, rlab, theme["page"], 8, "bold", anchor="center")
        canvas.add("remap", rx, ry, rpw, rph)
        canvas.tap("remap", rpw, rph)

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
        canvas.add(f"card-{card['id']}", x, y, card_w, cards_h)
        _tracked(cr, x + TOP_CARD_PAD, y + 16, card["title"], theme["accent"], 8.5, tracking=1.35)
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
            tx = x + TOP_CARD_PAD + TOP_ROW_GLYPH_W + 6
            max_title = card_w - (tx - x) - TOP_CARD_PAD
            _title_block(cr, tx, gy, row["title"], row.get("hint") or "",
                         bool(row.get("new")), theme, max_title)
            canvas.add(f"row-{card['id']}-{ri}", x + 4, ry, card_w - 8, row_h)
            canvas.tap(f"row-{card['id']}-{ri}", card_w - 8, row_h)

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
    canvas.add("footer-lock", TOP_PAD, fy, fw1, TOP_FOOTER_H - 8)
    # [LOCK SCREEN] Y keyboard · ▶ submit · hold ⏻ 5 s = off — one flowing line
    fx = TOP_PAD + 10
    bl = fy + 22
    gy = fy + 18
    fx += _tracked(cr, fx, bl, FOOTER["lock"], theme["accent"], 8.0, tracking=1.2) + 8
    fx += paint_glyphs(cr, fx, gy, [{"k": "face", "pos": "west", "letter": "Y"}], theme, 40) + 2
    fx += _text(cr, fx, bl, "keyboard", theme["fg"], 10).x_advance + 8
    fx += _text(cr, fx, bl, "·", theme["muted"], 10).x_advance + 8
    fx += paint_glyphs(cr, fx, gy, [{"k": "start"}], theme, 22) + 2
    fx += _text(cr, fx, bl, "submit", theme["fg"], 10).x_advance + 8
    fx += _text(cr, fx, bl, "·", theme["muted"], 10).x_advance + 8
    fx += _text(cr, fx, bl, "hold", theme["yellow"], 8, "bold").x_advance + 6
    fx += paint_glyphs(cr, fx, gy, [{"k": "power"}], theme, 18) + 4
    _text(cr, fx, bl, "5 s = off", theme["fg"], 10)

    x2 = TOP_PAD + fw1 + TOP_GAP
    _rr(cr, x2, fy, fw2, TOP_FOOTER_H - 8, 10)
    _set(cr, theme["card"])
    cr.fill_preserve()
    _set(cr, theme["border"])
    cr.set_line_width(1.0)
    cr.stroke()
    canvas.add("footer-gamepad", x2, fy, fw2, TOP_FOOTER_H - 8)
    # GAMEPAD MODE everything goes to the game · [AYN]
    # back to desktop
    pad = 10
    cx = x2 + pad
    fy1, fy2 = fy + 16, fy + 30
    cx += _tracked(cr, cx, fy1, FOOTER["gamepad"], theme["accent"], 8.0, tracking=1.2) + 8
    body = "everything goes to the game"
    be = _text(cr, cx, fy1, body, theme["fg"], 10)
    cx += be.x_advance + 8
    cx += _text(cr, cx, fy1, "·", theme["muted"], 10).x_advance + 8
    aw = paint_glyphs(cr, cx, fy + 12, [{"k": "ayn"}], theme, 40)
    canvas.add("ayn-footer", cx, fy + 4, aw + 4, 20)
    _text(cr, x2 + pad, fy2, "back to desktop", theme["fg"], 10)

    cr.restore()
    return {
        "kind": "full",
        "logical": (out_w, out_h),
        "px": (int(round(out_w * SCALE)), int(round(out_h * SCALE))),
        "recorder": rec,
        "scale_xy": (sx, sy),
    }


# ---------------------------------------------------------------------------
# bottom screen — L1 tiles (design 496×432; scaled to the output's logical size)
# ---------------------------------------------------------------------------

def paint_l1(
    cr: cairo.Context,
    theme: dict,
    rec: Recorder | None = None,
    size: tuple[int, int] | None = None,
    focus: str | None = None,
    home_mode: bool = False,
) -> dict:
    rec, canvas, W, H, out_w, out_h, sx, sy = _begin_output(
        cr, theme, rec, size, BOTTOM["logical"]
    )

    pad = 6.0
    bar_h = max(BOTTOM_TAP_48DP, 52.0)
    bar_x, bar_y, bar_w = pad, 5.0, W - 2 * pad
    title_w = 168
    if home_mode:
        _text(cr, bar_x + 6, bar_y + 18, "L1 LAYER", theme["yellow"], 8, "bold")
        _text(cr, bar_x + 6, bar_y + 34, "hold L1 + these", theme["fg"], 11, "bold")
        _text(cr, bar_x + 6, bar_y + bar_h - 8, "Home closes", theme["muted"], 8)
    else:
        _text(cr, bar_x + 6, bar_y + 18, "HOLD", theme["yellow"], 8, "bold")
        hx = bar_x + 38
        hx += paint_glyphs(cr, hx, bar_y + 16, [{"k": "bumper", "t": "L1"}], theme, 30) + 6
        _text(cr, hx, bar_y + 20, "shortcuts", theme["fg"], 13, "bold")
        _text(cr, bar_x + 6, bar_y + bar_h - 10, "release L1 to close", theme["muted"], 8)

    rx = bar_x + title_w
    rw, ry, rh = bar_w - title_w, bar_y, bar_h
    focused = focus == "remap"
    _rr(cr, rx, ry, rw, rh, 9)
    _set(cr, "#243044" if focused else theme["card"])
    cr.fill_preserve()
    _set(cr, theme["accent"] if focused else theme["border"])
    cr.set_line_width(1.8 if focused else 1.0)
    cr.stroke()
    gy = ry + rh / 2
    paint_glyphs(cr, rx + 10, gy, REMAP_TILE["glyph"], theme, 90)
    _title_block(
        cr, rx + 92, gy, REMAP_TILE["title"], REMAP_TILE["hint"],
        bool(REMAP_TILE.get("new")), theme, rw - 102, fs=12.0, hint_fs=8.5,
    )
    canvas.add("remap", rx, ry, rw, rh)
    canvas.tap("remap", rw, rh)

    grid_y = bar_y + bar_h + 3
    bot = 6
    cols, rows_n = 2, 7
    gap = 2.5
    grid_h = H - grid_y - bot
    tile_w = (W - 2 * pad - gap) / cols
    tile_h = (grid_h - (rows_n - 1) * gap) / rows_n
    canvas.tap("l1-tile-min", tile_w, tile_h)

    for i, tile in enumerate(L1_TILES):
        c, r = i % cols, i // cols
        x = pad + c * (tile_w + gap)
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
            bool(tile.get("new")), theme, tile_w - 108, fs=11.5, hint_fs=8.0,
        )

    cr.restore()
    return {
        "kind": "l1",
        "logical": (out_w, out_h),
        "px": (int(round(out_w * SCALE)), int(round(out_h * SCALE))),
        "recorder": rec,
        "tile_h": tile_h * sy,
        "tile_w": tile_w * sx,
        "min_tap": BOTTOM_TAP_48DP,
        "scale_xy": (sx, sy),
    }


def paint(
    cr: cairo.Context,
    kind: str,
    theme: dict | None = None,
    size: tuple[int, int] | None = None,
    focus: str | None = None,
    home_mode: bool = False,
) -> dict:
    theme = theme or load_theme()
    if kind in ("l1", "bottom"):
        return paint_l1(cr, theme, size=size, focus=focus, home_mode=home_mode)
    return paint_full(cr, theme, size=size, home_mode=home_mode)


def render_png(
    kind: str,
    path: str | Path,
    theme: dict | None = None,
    logical: tuple[int, int] | None = None,
    scale: float | None = None,
) -> dict:
    """Paint at the output's pixel size (monitor scale applied to the context)."""
    spec = BOTTOM if kind in ("l1", "bottom") else TOP
    lw, lh = logical or spec["logical"]
    sc = float(SCALE if scale is None else scale)
    pw, ph = int(round(lw * sc)), int(round(lh * sc))
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, max(1, pw), max(1, ph))
    cr = cairo.Context(surf)
    cr.scale(sc, sc)
    info = paint(cr, kind, theme, size=(int(lw), int(lh)))
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    surf.write_to_png(str(path))
    info["path"] = str(path)
    info["png_w"], info["png_h"] = pw, ph
    info["scale"] = sc
    return info


def overflow_report(
    kind: str,
    theme: dict | None = None,
    logical: tuple[int, int] | None = None,
    scale: float | None = None,
    dpi: float | None = None,
) -> list[str]:
    spec = BOTTOM if kind in ("l1", "bottom") else TOP
    lw, lh = logical or spec["logical"]
    sc = float(SCALE if scale is None else scale)
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, int(lw), int(lh))
    cr = cairo.Context(surf)
    info = paint(cr, kind, theme, size=(int(lw), int(lh)))
    rec: Recorder = info["recorder"]
    bad = rec.overflows()
    d = float(spec["dpi"] if dpi is None else dpi)
    floor = 48.0 * (d / 160.0) / sc - 0.5
    if kind in ("l1", "bottom"):
        th = info.get("tile_h", 0)
        if th < floor:
            bad.append(
                f"L1 tile height {th:.1f} < 48dp floor {floor:.1f} "
                f"at {lw}×{lh} scale {sc}"
            )
    for name, w, h in rec.taps:
        if name in ("close", "remap") and min(w, h) < floor:
            bad.append(
                f"{name} tap {w:.1f}×{h:.1f} < 48dp floor {floor:.1f} "
                f"at {lw}×{lh} scale {sc}"
            )
    return bad
