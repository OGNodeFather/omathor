#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Home-guide renders at true Thor runtime geometries (live paint path).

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


def render_home_guide(dest: Path, extra_names: dict[str, str] | None = None) -> list[str]:
    dest.mkdir(parents=True, exist_ok=True)
    theme = load_theme()
    bad: list[str] = []
    names = {
        "top": "home-guide-top.png",
        "bottom": "home-guide-bottom.png",
        "both": "home-guide-both.png",
    }

    def top(cr):
        paint_full(cr, theme, size=TOP["logical"])

    def bottom(cr):
        paint_l1(cr, theme, size=BOTTOM["logical"], focus="remap")

    _png(top, TOP["logical"], SCALE, dest / names["top"])
    _png(bottom, BOTTOM["logical"], SCALE, dest / names["bottom"])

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
    paint_full(cr, theme, size=TOP["logical"])
    cr.restore()
    cr.save()
    cr.translate(ox, TOP["logical"][1])
    paint_l1(cr, theme, size=BOTTOM["logical"], focus="remap")
    cr.restore()
    pair = dest / names["both"]
    surf.write_to_png(str(pair))
    print(f"{pair.name} {pw}x{ph} logical {pair_w}x{pair_h} @ {SCALE} (bottom x={ox})")
    aliases = extra_names or {
        "top": "mockup-home-guide-top.png",
        "bottom": "mockup-home-guide-bottom.png",
        "both": "mockup-home-guide-both.png",
    }
    for key, alias in aliases.items():
        if alias == names[key]:
            continue
        src = dest / names[key]
        dst = dest / alias
        dst.write_bytes(src.read_bytes())
        print(f"{dst.name} (copy of {src.name})")

    for kind, spec in (("full", TOP), ("l1", BOTTOM)):
        W, H = spec["logical"]
        surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, W, H)
        info = paint(
            cairo.Context(surf), kind, theme, size=(W, H),
            focus="remap" if kind == "l1" else None,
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
        bad.extend(render_home_guide(dest))
    if bad:
        for b in bad:
            print(f"OVERFLOW {b}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
