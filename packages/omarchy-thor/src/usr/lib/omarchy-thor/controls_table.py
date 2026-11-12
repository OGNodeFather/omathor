# SPDX-License-Identifier: GPL-2.0-or-later
"""Single source of truth for AYN Thor controller bindings (legend + tests).

Face-button letters are Nintendo-style, matching the Thor's printing:
  A = right (East), B = bottom (South), X = top (North), Y = left (West).
Mappings are by InputPlumber position; only the labels use those letters.

Screen geometry (thor.lua, transform 3, scale 2.5):
  Top    DSI-2  6.00\"  1920×1080 px  → logical 768×432  ≈ 367 dpi
  Bottom DSI-1  3.92\"  1240×1080 px  → logical 496×432  ≈ 419 dpi
Tap-target policy: 48 dp at that dpi (Android convention), ~9 mm where it fits.
  Top 48 dp = 48×367/160 = 110 px ≈ 44 logical; 9 mm ≈ 52 logical.
  Bottom 48 dp ≈ 50 logical; 9 mm ≈ 59 logical (7 L1 rows cannot all be 9 mm
  in 432 logical px — tiles use ≥48 dp; documented in docs/CONTROLS.md).
"""
from __future__ import annotations

SCALE = 2.5
TOP = {"name": "DSI-2", "role": "top", "inch": 6.0, "px": (1920, 1080), "logical": (768, 432), "dpi": 367.0}
BOTTOM = {"name": "DSI-1", "role": "bottom", "inch": 3.92, "px": (1240, 1080), "logical": (496, 432), "dpi": 419.0}


def mm_to_logical(mm: float, screen: dict) -> float:
    return mm / 25.4 * screen["dpi"] / SCALE


def dp_to_logical(dp: float, screen: dict) -> float:
    return dp * (screen["dpi"] / 160.0) / SCALE


TOP_TAP_48DP = dp_to_logical(48, TOP)
BOTTOM_TAP_48DP = dp_to_logical(48, BOTTOM)
TOP_TAP_9MM = mm_to_logical(9, TOP)
BOTTOM_TAP_9MM = mm_to_logical(9, BOTTOM)

# Default tokyo-night; live UI overlays Omarchy colors.toml when present.
THEME = {
    "page": "#16161e",
    "card": "#1a1b26",
    "elevated": "#1f2335",
    "border": "#3b4261",
    "hairline": "#292e42",
    "fg": "#c0caf5",
    "muted": "#565f89",
    "accent": "#7aa2f7",
    "yellow": "#e0af68",
    "green": "#9ece6a",
    "green_fg": "#1a1b26",
    "pill_bg": "#24283b",
}

# Glyph kinds consumed by guide_draw.
# pos for face diamonds: "south"|"east"|"north"|"west"

DESKTOP_CARDS = [
    {
        "id": "point",
        "title": "POINT & CLICK",
        "rows": [
            {"glyph": [{"k": "stick", "which": "R"}], "title": "Move pointer", "hint": ""},
            {"glyph": [{"k": "bumper", "t": "R2"}, {"k": "face", "pos": "south", "letter": "B"}],
             "title": "Left click", "hint": ""},
            {"glyph": [{"k": "bumper", "t": "L2"}, {"k": "face", "pos": "east", "letter": "A"}],
             "title": "Right click", "hint": ""},
            {"glyph": [{"k": "hold"}, {"k": "bumper", "t": "R1"}, {"k": "stick", "which": "R"}],
             "title": "Scroll", "hint": ""},
            {"glyph": [{"k": "bumper", "t": "R1"}], "title": "Middle click", "hint": "tap"},
            {"glyph": [{"k": "touch"}], "title": "Tap = click", "hint": "both screens"},
        ],
    },
    {
        "id": "navigate",
        "title": "NAVIGATE & TYPE",
        "rows": [
            {"glyph": [{"k": "dpad", "arms": "all"}, {"k": "stick", "which": "L"}],
             "title": "Arrow keys", "hint": ""},
            {"glyph": [{"k": "start"}], "title": "Enter", "hint": ""},
            {"glyph": [{"k": "face", "pos": "north", "letter": "X"}], "title": "Escape", "hint": ""},
            {"glyph": [{"k": "face", "pos": "west", "letter": "Y"}],
             "title": "On-screen keyboard", "hint": "also at the lock screen", "new": True},
            {"glyph": [{"k": "back"}], "title": "Back", "hint": "browser / files", "new": True},
            {"glyph": [{"k": "select"}], "title": "Omarchy menu", "hint": ""},
        ],
    },
    {
        "id": "system",
        "title": "SYSTEM",
        "rows": [
            {"glyph": [{"k": "home"}], "title": "This guide", "hint": "tap again to close", "new": True},
            {"glyph": [{"k": "hold"}, {"k": "bumper", "t": "L1"}],
             "title": "Window shortcuts", "hint": "see bottom screen"},
            {"glyph": [{"k": "ayn"}], "title": "Desktop ⇄ gamepad", "hint": ""},
            {"glyph": [{"k": "vol"}], "title": "Volume", "hint": "L1 + VOL = brightness"},
            {"glyph": [{"k": "power"}], "title": "Power menu", "hint": "hold 5 s = clean shut down"},
            {"glyph": [{"k": "bumper", "t": "L1"}, {"k": "start"}],
             "title": "Power menu", "hint": "without the power key"},
        ],
    },
]

FOOTER = {
    "lock": "LOCK SCREEN",
    "lock_bits": [
        {"k": "face", "pos": "west", "letter": "Y", "label": "keyboard"},
        {"k": "start", "label": "submit"},
        {"k": "power", "label": "5 s = off", "hold": True},
    ],
    "gamepad": "GAMEPAD MODE",
    "gamepad_text": "everything goes to the game  ·  ",
    "gamepad_ayn": "back to desktop",
}

# Bottom-screen L1 tiles, 2×7, matching the approved mockup order.
L1_TILES = [
    {"glyph": [{"k": "dpad", "arms": "ud"}], "title": "Window to", "hint": "top / bottom screen"},
    {"glyph": [{"k": "dpad", "arms": "lr"}], "title": "Prev / next", "hint": "window (Alt-Tab)"},
    {"glyph": [{"k": "face", "pos": "south", "letter": "B"}, {"k": "bumper", "t": "R2"}],
     "title": "App launcher", "hint": ""},
    {"glyph": [{"k": "select"}], "title": "Close window", "hint": "was L1 + right button", "new": True},
    {"glyph": [{"k": "face", "pos": "west", "letter": "Y"}], "title": "Keyboard", "hint": ""},
    {"glyph": [{"k": "face", "pos": "north", "letter": "X"}], "title": "Control panel", "hint": "bottom screen"},
    {"glyph": [{"k": "bumper", "t": "R1"}], "title": "Terminal", "hint": ""},
    {"glyph": [{"k": "start"}], "title": "Power menu", "hint": "L1 + Start"},
    {"glyph": [{"k": "stickclick", "which": "L3"}, {"k": "stickclick", "which": "R3"}],
     "title": "Workspace", "hint": "prev / next"},
    {"glyph": [{"k": "home"}], "title": "Fullscreen", "hint": ""},
    {"glyph": [{"k": "back"}], "title": "Screenshot", "hint": ""},
    {"glyph": [{"k": "vol"}], "title": "Brightness", "hint": "focused screen"},
    {"glyph": [{"k": "face", "pos": "east", "letter": "A"}, {"k": "bumper", "t": "L2"}],
     "title": "Float window", "hint": "", "new": True},
    {"glyph": [{"k": "ayn"}], "title": "Gamepad mode", "hint": "works without L1 too"},
]

# Header tile on the Home-guide companion (not a LAYER bind). Tap, or D-pad
# then A while the guide is open. Bare L1+A still floats.
REMAP_TILE = {
    "glyph": [{"k": "touch"}, {"k": "face", "pos": "east", "letter": "A"}],
    "title": "Remap buttons",
    "hint": "Tap or press A",
    "new": True,
}

# Hyprland keysyms that thor-l1.lua LAYER must use (same order as L1_TILES
# is NOT required; this is the bind inventory tests grep).
L1_BINDS = [
    ("Up", "window to top screen"),
    ("Down", "window to bottom screen"),
    ("Left", "previous window"),
    ("Right", "next window"),
    ("mouse:272", "app launcher"),          # B / South / R2
    ("SUPER + SPACE", "close window"),      # Select
    ("XF86Launch9", "on-screen keyboard"),  # Y / West
    ("Escape", "bottom control panel"),     # X / North
    ("mouse:274", "terminal"),              # R1
    ("Return", "power menu"),               # Start; Power key / Super+Escape also open it
    ("XF86Launch6", "previous workspace"),
    ("XF86Launch7", "next workspace"),
    ("XF86Launch8", "fullscreen"),          # L1+Home; Home alone = this guide
    ("XF86Back", "screenshot"),
    ("XF86AudioRaiseVolume", "brightness up"),
    ("XF86AudioLowerVolume", "brightness down"),
    ("mouse:273", "toggle floating"),       # A / East / L2
]

# Desktop-mode binds outside the L1 submap (omarchy-thor-sync).
DESKTOP_BINDS = [
    ("XF86Launch9", "thor-osk toggle", "Y / West, locked=true"),
    ("XF86Launch8", "thor-guide toggle", "Home / Guide, locked=true"),
    ("F24", "thor-pad-mode toggle", "AYN key"),
]


def text_guide(columns: int = 80) -> str:
    """Plain-text guide for SSH / tests, generated from the same tables."""
    left = [
        "DESKTOP (Nintendo letters: A right, B bottom, X top, Y left)",
        "Right stick  pointer",
        "B / R2       left click",
        "A / L2       right click",
        "R1           middle click (tap) / hold+R.stick scroll",
        "Touch        tap = click",
        "D-pad / L    arrow keys",
        "Start        Enter",
        "X            Escape",
        "Y            on-screen keyboard (also locked)",
        "Select       Omarchy menu",
        "Home         this guide",
        "AYN key      desktop <-> gamepad",
        "Back         browser / files (XF86Back)",
        "Power        menu; hold 5 s = shut down",
    ]
    right = ["HOLD L1 +", f"{REMAP_TILE['title']} ({REMAP_TILE['hint']})  NEW"]
    for t in L1_TILES:
        extra = "  NEW" if t.get("new") else ""
        hint = f" ({t['hint']})" if t.get("hint") else ""
        right.append(f"{t['title']}{hint}{extra}")
    n = max(len(left), len(right))
    lines = []
    if columns >= 76:
        for i in range(n):
            a = left[i] if i < len(left) else ""
            b = right[i] if i < len(right) else ""
            lines.append(f" {a:<42s} {b}")
    else:
        lines.extend(f" {s}" for s in left)
        lines.append("")
        lines.extend(f" {s}" for s in right)
    lines.append("")
    lines.append(" Home toggles this guide on both screens. Hold L1 for shortcuts (no overlay).")
    lines.append(" Gamepad mode = InputPlumber remap only (not Steam Deck / ES).")
    lines.append(" AYN key toggles desktop <-> gamepad.")
    return "\n".join(lines) + "\n"


def l1_text() -> str:
    lines = ["Thor L1 shortcuts", "-----------------"]
    extra = "  NEW" if REMAP_TILE.get("new") else ""
    lines.append(f"{REMAP_TILE['title']} — {REMAP_TILE['hint']}{extra}")
    for t in L1_TILES:
        extra = "  NEW" if t.get("new") else ""
        hint = f" — {t['hint']}" if t.get("hint") else ""
        lines.append(f"{t['title']}{hint}{extra}")
    lines += ["", "Home closes. Hold L1 for these shortcuts (no overlay)."]
    return "\n".join(lines) + "\n"
