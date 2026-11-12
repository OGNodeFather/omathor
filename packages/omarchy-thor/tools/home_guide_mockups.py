#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Home-guide redesign mockups at true Thor runtime geometries.

MOCKUPS ONLY — live Hold-L1 overlay is unchanged until the owner approves.

Top    DSI-2  768×432 logical @ 2.5 → 1920×1080
Bottom DSI-1  496×432 logical @ 2.5 → 1240×1080
Pair          768×864 logical @ 2.5 → 1920×2160  (bottom centred at x=136)
"""
from __future__ import annotations

import sys
from pathlib import Path

LIB = Path(__file__).resolve().parent.parent / "src/usr/lib/omarchy-thor"
sys.path.insert(0, str(LIB))

import cairo  # noqa: E402

from controls_table import BOTTOM, SCALE, TOP  # noqa: E402
from guide_draw import load_theme, paint, paint_full, paint_l1  # noqa: E402


def _png(cr_paint, logical: tuple[int, int], scale: float, dest: Path) -> None:
    lw, lh = logical
    pw, ph = int(round(lw * scale)), int(round(lh * scale))
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, max(1, pw), max(1, ph))
    cr = cairo.Context(surf)
    cr.scale(scale, scale)
    cr_paint(cr)
    dest.parent.mkdir(parents=True, exist_ok=True)
    surf.write_to_png(str(dest))
    print(f"{dest.name} {pw}x{ph} logical {lw}x{lh} @ {scale}")


def render_home_guide_mockups(dest: Path) -> list[str]:
    dest.mkdir(parents=True, exist_ok=True)
    theme = load_theme()
    bad: list[str] = []

    def top(cr):
        paint_full(cr, theme, size=TOP["logical"], home_mode=True)

    def bottom(cr):
        paint_l1(cr, theme, size=BOTTOM["logical"], focus="remap", home_mode=True)

    _png(top, TOP["logical"], SCALE, dest / "mockup-home-guide-top.png")
    _png(bottom, BOTTOM["logical"], SCALE, dest / "mockup-home-guide-bottom.png")

    # Stacked pair at the real layout: DSI-1 centred under DSI-2 (thor.lua 136x432).
    ox = (TOP["logical"][0] - BOTTOM["logical"][0]) // 2
    pair_w = TOP["logical"][0]
    pair_h = TOP["logical"][1] + BOTTOM["logical"][1]
    pw, ph = int(round(pair_w * SCALE)), int(round(pair_h * SCALE))
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, pw, ph)
    cr = cairo.Context(surf)
    cr.scale(SCALE, SCALE)
    cr.set_source_rgb(0.06, 0.06, 0.09)
    cr.paint()
    cr.save()
    paint_full(cr, theme, size=TOP["logical"], home_mode=True)
    cr.restore()
    cr.save()
    cr.translate(ox, TOP["logical"][1])
    paint_l1(cr, theme, size=BOTTOM["logical"], focus="remap", home_mode=True)
    cr.restore()
    pair = dest / "mockup-home-guide-both.png"
    surf.write_to_png(str(pair))
    print(f"{pair.name} {pw}x{ph} logical {pair_w}x{pair_h} @ {SCALE} (bottom x={ox})")

    for kind, spec in (("full", TOP), ("l1", BOTTOM)):
        W, H = spec["logical"]
        surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, W, H)
        info = paint(
            cairo.Context(surf), kind, theme, size=(W, H),
            focus="remap" if kind == "l1" else None, home_mode=True,
        )
        hits = info["recorder"].overflows()
        if hits:
            bad.extend(f"home-{kind}: {h}" for h in hits)
    return bad


def main() -> int:
    dests = [Path(p) for p in sys.argv[1:]] or [
        Path(__file__).resolve().parents[3] / "docs/controls",
        Path("/opt/cursor/artifacts"),
    ]
    bad: list[str] = []
    for dest in dests:
        bad.extend(render_home_guide_mockups(dest))
    if bad:
        for b in bad:
            print(f"OVERFLOW {b}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
