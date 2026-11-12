#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Paint approval mockups at true Thor geometries into a directory."""
from __future__ import annotations

import sys
from pathlib import Path

LIB = Path(__file__).resolve().parent.parent / "src/usr/lib/omarchy-thor"
sys.path.insert(0, str(LIB))

from controls_draw import render_approval_mockups  # noqa: E402


def main() -> int:
    dest = Path(sys.argv[1] if len(sys.argv) > 1 else "/opt/cursor/artifacts")
    render_approval_mockups(dest)
    return 0


if __name__ == "__main__":
    sys.exit(main())
