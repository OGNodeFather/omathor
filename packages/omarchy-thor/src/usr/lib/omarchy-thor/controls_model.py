# SPDX-License-Identifier: GPL-2.0-or-later
"""controls.json overrides (diff against stock) for the desktop InputPlumber profile.

Stock YAML stays the image default. User remaps live in
~/.config/omarchy-thor/controls.json and are applied on top, so a later
image update of thor-desktop.yaml still flows through. Parse errors fall
back to stock; AYN (capability-map F24) and L1 (LeftBumper) are reserved.
"""
from __future__ import annotations

import copy
import json
import os
import subprocess
from pathlib import Path

import yaml

STOCK = Path("/usr/share/thor/inputplumber/profiles/thor-desktop.yaml")
STOCK_GAMEPAD = Path("/usr/share/thor/inputplumber/profiles/thor-gamepad.yaml")
USER_DIR = Path(os.environ.get("XDG_CONFIG_HOME", Path.home() / ".config")) / "omarchy-thor"
JSON_PATH = USER_DIR / "controls.json"
GEN_PATH = USER_DIR / "inputplumber" / "thor-desktop.generated.yaml"
GEN_GAMEPAD = USER_DIR / "inputplumber" / "thor-gamepad.generated.yaml"
L1_GEN = USER_DIR / "thor-l1.generated.lua"

PROTECTED = {"LeftBumper"}  # AYN is KeyF24 in every profile, not overridable here

def _key(*names: str) -> list[dict]:
    return [{"keyboard": n} for n in names]


def _mouse(button: str) -> list[dict]:
    return [{"mouse": {"button": button}}]


TARGETS = {
    "mouse_left": _mouse("Left"),
    "mouse_right": _mouse("Right"),
    "mouse_middle": _mouse("Middle"),
    "scroll_up": _key("KeyUp"),
    "scroll_down": _key("KeyDown"),
    "key_enter": _key("KeyEnter"),
    "key_esc": _key("KeyEsc"),
    "key_menu": _key("KeyLeftMeta", "KeySpace"),
    "key_space": _key("KeySpace"),
    "key_up": _key("KeyUp"),
    "key_down": _key("KeyDown"),
    "key_left": _key("KeyLeft"),
    "key_right": _key("KeyRight"),
    "key_tab": _key("KeyTab"),
    "key_back": _key("KeyBack"),
    "key_shift": _key("KeyLeftShift"),
    "key_ctrl": _key("KeyLeftCtrl"),
    "key_alt": _key("KeyLeftAlt"),
    "key_meta": _key("KeyLeftMeta"),
    "combo_ctrl_c": _key("KeyLeftCtrl", "KeyC"),
    "combo_ctrl_v": _key("KeyLeftCtrl", "KeyV"),
    "combo_ctrl_x": _key("KeyLeftCtrl", "KeyX"),
    "combo_ctrl_z": _key("KeyLeftCtrl", "KeyZ"),
    "combo_alt_tab": _key("KeyLeftAlt", "KeyTab"),
    "combo_super_return": _key("KeyLeftMeta", "KeyEnter"),
    "combo_super_escape": _key("KeyLeftMeta", "KeyEsc"),
    "combo_super_space": _key("KeyLeftMeta", "KeySpace"),
    "combo_print": _key("KeyPrint"),
    "osk": _key("KeyF18"),
    "guide": _key("KeyF17"),
    "omarchy_launcher": _key("KeyLeftMeta", "KeyLeftAlt", "KeySpace"),
    "omarchy_terminal": _key("KeyLeftMeta", "KeyEnter"),
    "omarchy_screenshot": _key("KeyPrint"),
    "omarchy_menu": _key("KeyLeftMeta", "KeySpace"),
    "omarchy_power": _key("KeyLeftMeta", "KeyEsc"),
    "omarchy_fullscreen": _key("KeyF17"),  # L1+Home; desktop Home is the guide
    "omarchy_close": _key("KeyLeftMeta", "KeyW"),
    "omarchy_float": _key("KeyLeftMeta", "KeyV"),
    "vol_up": _key("KeyVolumeUp"),
    "vol_down": _key("KeyVolumeDown"),
    "brightness_up": _key("KeyBrightnessUp"),
    "brightness_down": _key("KeyBrightnessDown"),
    "cmd_f13": _key("KeyF13"),
    "cmd_f14": _key("KeyF14"),
    "cmd_f21": _key("KeyF21"),
    "cmd_f22": _key("KeyF22"),
    "nothing": [],
}

# L1 Hyprland actions (not InputPlumber). Written to thor-l1.generated.lua.
L1_ACTIONS = {
    "remap": ' "thor-controls" ',
    "power": ' "omarchy-menu toggle system" ',
    "launcher": ' "omarchy-shell omarchy.dock apps" ',
    "terminal": " o.launch_terminal() ",
    "osk": ' "thor-osk toggle" ',
    "panel": ' "thor-panel toggle" ',
    "screenshot": ' "omarchy-capture-screenshot" ',
    "close": " hl.dsp.window.close() ",
    "float": ' hl.dsp.window.float({ action = "toggle" }) ',
    "fullscreen": ' hl.dsp.window.fullscreen({ mode = "fullscreen" }) ',
    "guide": ' "thor-guide toggle" ',
}

OMARCHY_PICKER = [
    ("omarchy_launcher", "App launcher"),
    ("omarchy_terminal", "Terminal"),
    ("omarchy_screenshot", "Screenshot"),
    ("omarchy_menu", "Omarchy menu"),
    ("omarchy_power", "Power menu"),
    ("guide", "Controller guide"),
    ("osk", "On-screen keyboard"),
    ("omarchy_close", "Close window"),
    ("omarchy_float", "Toggle float"),
    ("vol_up", "Volume up"),
    ("vol_down", "Volume down"),
    ("brightness_up", "Brightness up"),
    ("brightness_down", "Brightness down"),
]

L1_PICKER = [
    ("launcher", "App launcher"),
    ("terminal", "Terminal"),
    ("osk", "On-screen keyboard"),
    ("panel", "Control panel"),
    ("screenshot", "Screenshot"),
    ("close", "Close window"),
    ("float", "Toggle float"),
    ("fullscreen", "Fullscreen"),
    ("guide", "Controller guide"),
    ("power", "Power menu"),
]

COMMAND_SLOTS = [
    ("cmd_f13", "Command slot 1 (F13)"),
    ("cmd_f14", "Command slot 2 (F14)"),
    ("cmd_f21", "Command slot 3 (F21)"),
    ("cmd_f22", "Command slot 4 (F22)"),
]

SCROLL_PICKER = [
    ("scroll_up", "Scroll up"),
    ("scroll_down", "Scroll down"),
]

KEY_PICKER = [
    ("key_enter", "Enter"),
    ("key_esc", "Escape"),
    ("key_space", "Space"),
    ("key_tab", "Tab"),
    ("key_back", "Back (XF86Back)"),
    ("key_up", "Up"),
    ("key_down", "Down"),
    ("key_left", "Left"),
    ("key_right", "Right"),
    ("combo_ctrl_c", "Ctrl+C"),
    ("combo_ctrl_v", "Ctrl+V"),
    ("combo_ctrl_x", "Ctrl+X"),
    ("combo_ctrl_z", "Ctrl+Z"),
    ("combo_alt_tab", "Alt+Tab"),
    ("combo_super_return", "Super+Enter"),
    ("combo_super_escape", "Super+Esc"),
    ("combo_print", "Print (screenshot)"),
]


def _paths(stock: Path | None = None, json_path: Path | None = None,
           gen_path: Path | None = None) -> tuple[Path, Path, Path]:
    return stock or STOCK, json_path or JSON_PATH, gen_path or GEN_PATH


def button_of(entry: dict) -> tuple[str | None, str | None]:
    se = entry.get("source_event") or {}
    gp = se.get("gamepad") or {}
    if "button" in gp:
        return gp["button"], "button"
    if "trigger" in gp:
        return gp["trigger"]["name"], "trigger"
    return None, None


def load_stock(path: Path | None = None) -> dict:
    p = path or STOCK
    data = yaml.safe_load(p.read_text(encoding="utf-8"))
    if not isinstance(data, dict) or "mapping" not in data:
        raise ValueError(f"stock profile {p} has no mapping")
    return data


def _empty_overrides() -> dict:
    return {"version": 1, "desktop": {}, "gamepad": {}, "l1": {}, "apps": {}, "commands": {}}


def load_overrides(path: Path | None = None) -> dict:
    p = path or JSON_PATH
    empty = _empty_overrides()
    if not p.is_file():
        return empty
    data = json.loads(p.read_text(encoding="utf-8"))
    if not isinstance(data, dict):
        raise ValueError("controls.json must be an object")
    for key in ("desktop", "gamepad", "l1", "apps", "commands"):
        val = data.get(key) or {}
        if not isinstance(val, dict):
            raise ValueError(f"controls.json {key} must be an object")
        data[key] = val
    data.setdefault("version", 1)
    return data


def save_overrides(data: dict, path: Path | None = None) -> None:
    p = path or JSON_PATH
    p.parent.mkdir(parents=True, exist_ok=True)
    data = dict(data)
    for key, val in _empty_overrides().items():
        data.setdefault(key, val)
    p.write_text(json.dumps(data, indent=2, sort_keys=True) + "\n", encoding="utf-8")


def apply_overrides(stock: dict, overrides: dict) -> dict:
    out = copy.deepcopy(stock)
    desktop = (overrides or {}).get("desktop") or {}
    mapping = list(out.get("mapping") or [])
    by_btn: dict[str, int] = {}
    kinds: dict[str, str] = {}
    for i, e in enumerate(mapping):
        n, k = button_of(e)
        if n:
            by_btn[n] = i
            kinds[n] = k or "button"
    for btn, spec in desktop.items():
        if btn in PROTECTED:
            continue
        if not isinstance(spec, dict):
            continue
        act = spec.get("action")
        if act == "stock" or act is None:
            continue
        if act not in TARGETS:
            raise ValueError(f"unknown action {act!r} for {btn}")
        kind = kinds.get(btn) or spec.get("kind") or "button"
        if kind == "trigger":
            src = {"gamepad": {"trigger": {"name": btn, "deadzone": 0.3}}}
        else:
            src = {"gamepad": {"button": btn}}
        entry = {
            "name": f"Override {btn}",
            "source_event": src,
            "target_events": copy.deepcopy(TARGETS[act]),
        }
        if btn in by_btn:
            mapping[by_btn[btn]] = entry
        else:
            mapping.append(entry)
            by_btn[btn] = len(mapping) - 1
    out["mapping"] = mapping
    return out


def write_generated(data: dict, path: Path | None = None, stock_path: Path | None = None) -> Path:
    p = path or GEN_PATH
    p.parent.mkdir(parents=True, exist_ok=True)
    stock_path = stock_path or STOCK
    header: list[str] = [
        "# Generated by thor-controls-apply from stock + controls.json.",
        "# Edit controls.json (or thor-controls / thor-remap-menu); do not edit this file.",
        "",
    ]
    if stock_path.is_file():
        for line in stock_path.read_text(encoding="utf-8").splitlines():
            if line.startswith("#"):
                header.append(line)
            elif line.strip() == "":
                continue
            else:
                break
    body = yaml.safe_dump(data, sort_keys=False, default_flow_style=False)
    p.write_text("\n".join(header) + "\n" + body, encoding="utf-8")
    return p


def focused_window_class() -> str:
    try:
        raw = subprocess.check_output(
            ["hyprctl", "activewindow", "-j"], stderr=subprocess.DEVNULL, timeout=1,
        )
        data = json.loads(raw.decode())
        return str(data.get("class") or data.get("initialClass") or "").strip()
    except Exception:
        return ""


def generate(stock_path: Path | None = None, json_path: Path | None = None,
             gen_path: Path | None = None, app_class: str | None = None) -> Path:
    stock_path, json_path, gen_path = _paths(stock_path, json_path, gen_path)
    stock = load_stock(stock_path)
    overrides = load_overrides(json_path)
    desktop = dict(overrides.get("desktop") or {})
    cls = app_class if app_class is not None else focused_window_class()
    if cls:
        extra = ((overrides.get("apps") or {}).get(cls) or {}).get("desktop") or {}
        desktop.update(extra)
    merged = dict(overrides)
    merged["desktop"] = desktop
    data = apply_overrides(stock, merged)
    out = write_generated(data, gen_path, stock_path)
    try:
        if STOCK_GAMEPAD.is_file():
            gp = apply_overrides(load_stock(STOCK_GAMEPAD), {"desktop": overrides.get("gamepad") or {}})
            write_generated(gp, GEN_GAMEPAD, STOCK_GAMEPAD)
    except Exception:
        pass
    write_l1_lua(overrides.get("l1") or {})
    write_command_binds(overrides.get("commands") or {})
    return out


def reset(json_path: Path | None = None, gen_path: Path | None = None) -> None:
    jp = json_path or JSON_PATH
    gp = gen_path or GEN_PATH
    for p in (jp, gp, GEN_GAMEPAD, L1_GEN, USER_DIR / "thor-commands.lua"):
        if p.is_file():
            p.unlink()


def current_action(layer: str, btn: str, json_path: Path | None = None) -> str:
    data = load_overrides(json_path)
    spec = (data.get(layer) or {}).get(btn) or {}
    return spec.get("action") or "stock"


def current_app_action(win_class: str, btn: str, json_path: Path | None = None) -> str:
    spec = (focused_app_overrides(win_class, json_path) or {}).get(btn) or {}
    return spec.get("action") or "stock"


def set_action(layer: str, btn: str, action: str, json_path: Path | None = None) -> dict:
    if btn in PROTECTED:
        raise ValueError(f"{btn} is reserved")
    if layer == "l1" and btn in ("Start", "Return"):
        raise ValueError("L1+Start is reserved for the Power menu")
    data = load_overrides(json_path)
    bucket = data.setdefault(layer if layer in ("desktop", "gamepad", "l1") else "desktop", {})
    if action == "stock":
        bucket.pop(btn, None)
    else:
        if layer != "l1" and action not in TARGETS:
            raise ValueError(f"unknown action {action!r}")
        if layer == "l1" and action not in L1_ACTIONS:
            raise ValueError(f"unknown L1 action {action!r}")
        bucket[btn] = {"action": action}
    save_overrides(data, json_path)
    return data


def set_desktop_action(btn: str, action: str, json_path: Path | None = None) -> dict:
    return set_action("desktop", btn, action, json_path)


def snapshot_button(
    layer: str, btn: str, json_path: Path | None = None, app_class: str | None = None,
) -> dict | None:
    data = load_overrides(json_path)
    if layer == "perapp" and app_class:
        spec = ((data.get("apps") or {}).get(app_class) or {}).get("desktop") or {}
        val = spec.get(btn)
        return dict(val) if isinstance(val, dict) else None
    spec = (data.get(layer) or {}).get(btn)
    return dict(spec) if isinstance(spec, dict) else None


def restore_button(
    layer: str, btn: str, spec: dict | None, json_path: Path | None = None,
    app_class: str | None = None,
) -> None:
    data = load_overrides(json_path)
    if layer == "perapp" and app_class:
        apps = data.setdefault("apps", {})
        slot = apps.setdefault(app_class, {"desktop": {}})
        bucket = slot.setdefault("desktop", {})
    else:
        bucket = data.setdefault(layer, {})
    if spec is None:
        bucket.pop(btn, None)
    else:
        bucket[btn] = spec
    save_overrides(data, json_path)


def set_app_override(win_class: str, btn: str, action: str, json_path: Path | None = None) -> dict:
    data = load_overrides(json_path)
    apps = data.setdefault("apps", {})
    slot = apps.setdefault(win_class, {"desktop": {}})
    desk = slot.setdefault("desktop", {})
    if action == "stock":
        desk.pop(btn, None)
    else:
        desk[btn] = {"action": action}
    save_overrides(data, json_path)
    return data


def focused_app_overrides(win_class: str, json_path: Path | None = None) -> dict:
    data = load_overrides(json_path)
    slot = (data.get("apps") or {}).get(win_class) or {}
    return slot.get("desktop") or {}


def write_l1_lua(l1: dict, path: Path | None = None) -> None:
    """Optional overrides file. Empty dict removes it (stock LAYER)."""
    p = path or L1_GEN
    if not l1:
        if p.is_file():
            p.unlink()
        return
    p.parent.mkdir(parents=True, exist_ok=True)
    lines = ["-- generated by thor-controls; do not edit", "return {"]
    for btn, spec in l1.items():
        if btn in ("Start", "Return"):
            continue
        act = (spec or {}).get("action")
        lua = L1_ACTIONS.get(act)
        if not lua:
            continue
        lines.append(f"  [{btn!r}] = {lua.strip()},")
    lines.append("}")
    p.write_text("\n".join(lines) + "\n", encoding="utf-8")


def write_command_binds(commands: dict, path: Path | None = None) -> None:
    p = path or (USER_DIR / "thor-commands.lua")
    if not commands:
        if p.is_file():
            p.unlink()
        return
    p.parent.mkdir(parents=True, exist_ok=True)
    keys = ["F13", "F14", "F21", "F22"]
    lines = ["-- generated by thor-controls; loaded from omarchy-thor-sync"]
    for i, key in enumerate(keys):
        cmd = (commands.get(f"cmd_f{['13','14','21','22'][i]}") or {}).get("shell")
        if not cmd:
            continue
        safe = cmd.replace("\\", "\\\\").replace("'", r"\'")
        lines.append(f'o.bind("{key}", "thor-controls command", \'{safe}\')')
    p.write_text("\n".join(lines) + "\n", encoding="utf-8")


def set_command(slot: str, shell: str, json_path: Path | None = None) -> dict:
    data = load_overrides(json_path)
    cmds = data.setdefault("commands", {})
    if not shell:
        cmds.pop(slot, None)
    else:
        cmds[slot] = {"shell": shell}
    save_overrides(data, json_path)
    return data
