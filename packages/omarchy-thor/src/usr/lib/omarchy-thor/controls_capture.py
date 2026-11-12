# SPDX-License-Identifier: GPL-2.0-or-later
"""Capture a controller button for thor-controls.

Primary: InputPlumber 0.83 CompositeDevice intercept mode.
  SetInterceptMode exists as the InterceptMode property setter
  (ShadowBlip/InputPlumber v0.83.0 src/dbus/interface/composite_device.rs,
  `set_intercept_mode`, polkit action
  org.shadowblip.Input.CompositeDevice.SetInterceptMode).
  Modes: 0=None, 1=Pass, 2=Always, 3=GamepadOnly.
  Intercepted events are emitted as org.shadowblip.Input.DBusDevice.InputEvent
  (src/dbus/interface/target/dbus.rs).

Fallback: evdev read of /dev/input/event* (and /dev/inputplumber/sources)
if D-Bus/polkit intercept fails. Timeout and B (South) cancel.
"""
from __future__ import annotations

import os
import select
import struct
import subprocess
import time
from typing import Callable

SVC = "org.shadowblip.InputPlumber"
IFACE = "org.shadowblip.Input.CompositeDevice"
DBUS_IFACE = "org.shadowblip.Input.DBusDevice"
DEV_NAME = "AYN Thor Layout"

# Linux input_event: timeval + type + code + value. 64-bit timeval = 24 bytes.
_EVENT = struct.Struct("llHHi")
EV_KEY = 0x01

# Nintendo letters: A=East (right), B=South (bottom), X=North, Y=West.
BTN_TO_IP = {
    0x130: "South",   # BTN_SOUTH / B
    0x131: "East",    # BTN_EAST / A
    0x133: "North",   # BTN_NORTH / X
    0x134: "West",    # BTN_WEST / Y
    0x136: "LeftBumper",
    0x137: "RightBumper",
    0x13a: "Select",
    0x13b: "Start",
    0x13c: "Guide",
    0x13d: "LeftStick",
    0x13e: "RightStick",
    0x220: "DPadUp",
    0x221: "DPadDown",
    0x222: "DPadLeft",
    0x223: "DPadRight",
    0x13f: "QuickAccess",  # some pads
    0x13c + 0: "Guide",
}

CANCEL_BTNS = {"South"}  # B
RESERVED = {"LeftBumper"}  # L1 never captured as a remap target
KEY_F24 = 194  # AYN key — reserved, same as capability-map F24


def _bus(*args: str, timeout: float = 3.0) -> str:
    try:
        out = subprocess.check_output(
            ["busctl", "--system", *args],
            stderr=subprocess.DEVNULL, timeout=timeout,
        )
        return out.decode("utf-8", "replace").strip()
    except (OSError, subprocess.SubprocessError):
        return ""


def find_composite() -> str | None:
    tree = _bus("--list", "tree", SVC)
    last = None
    for tok in tree.split():
        if "/CompositeDevice" in tok:
            name = _bus("get-property", SVC, tok, IFACE, "Name")
            if DEV_NAME in name:
                return tok
            if "s \"" in name or name.startswith("s "):
                last = tok
    return last


def set_intercept(path: str, mode: int) -> bool:
    """mode 0/1/2/3. Property setter = SetInterceptMode in 0.83."""
    r = subprocess.run(
        ["busctl", "--system", "set-property", SVC, path, IFACE,
         "InterceptMode", "u", str(int(mode))],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=3,
        check=False,
    )
    return r.returncode == 0


def dbus_device_paths(composite: str) -> list[str]:
    raw = _bus("get-property", SVC, composite, IFACE, "DbusDevices")
    # as "ao { /org/.../device0, ... }"
    out = []
    for tok in raw.replace(",", " ").replace("{", " ").replace("}", " ").split():
        if tok.startswith("/org/"):
            out.append(tok.strip('"'))
    return out


def _parse_ip_button(event: str) -> str | None:
    # "Gamepad:Button:South" or "Button:South"
    event = event.strip().strip('"')
    parts = event.split(":")
    if not parts:
        return None
    name = parts[-1]
    if name in ("South", "East", "North", "West", "Start", "Select", "Guide",
                "LeftBumper", "RightBumper", "LeftStick", "RightStick",
                "DPadUp", "DPadDown", "DPadLeft", "DPadRight", "QuickAccess",
                "LeftTrigger", "RightTrigger"):
        return name
    return None


def capture_intercept(
    timeout_s: float = 8.0,
    cancel: Callable[[], bool] | None = None,
) -> tuple[str | None, str]:
    """Return (button_id or None, method_note). None = timeout/cancel."""
    path = find_composite()
    if not path:
        return None, "no composite device"
    if not set_intercept(path, 2):  # Always — events over DBus
        return None, "SetInterceptMode failed"
    try:
        dbuses = dbus_device_paths(path)
        deadline = time.monotonic() + timeout_s
        proc = subprocess.Popen(
            ["busctl", "--system", "monitor", "--match",
             f"type='signal',interface='{DBUS_IFACE}',member='InputEvent'"],
            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True,
        )
        assert proc.stdout is not None
        buf = ""
        while time.monotonic() < deadline:
            if cancel and cancel():
                return None, "cancel"
            remain = max(0.05, deadline - time.monotonic())
            r, _, _ = select.select([proc.stdout], [], [], min(0.2, remain))
            if not r:
                continue
            line = proc.stdout.readline()
            if not line:
                break
            buf += line
            # busctl monitor prints the event string and a double
            if "InputEvent" not in buf and "Gamepad" not in buf and "Button" not in buf:
                if len(buf) > 4000:
                    buf = buf[-2000:]
                continue
            btn = None
            for tok in buf.replace("\"", " ").split():
                b = _parse_ip_button(tok)
                if b:
                    btn = b
                    break
            buf = ""
            if not btn:
                continue
            if btn in CANCEL_BTNS:
                return None, "B cancel"
            if btn in RESERVED:
                continue
            return btn, "intercept"
        return None, "timeout"
    finally:
        try:
            proc.kill()
        except Exception:
            pass
        set_intercept(path, 0)


def _iter_evdev() -> list[str]:
    nodes = []
    for root in ("/dev/inputplumber/sources", "/dev/input"):
        try:
            names = os.listdir(root)
        except OSError:
            continue
        for n in names:
            if n.startswith("event"):
                nodes.append(os.path.join(root, n))
    return nodes


def capture_evdev(
    timeout_s: float = 8.0,
    cancel: Callable[[], bool] | None = None,
) -> tuple[str | None, str]:
    fds: list[int] = []
    try:
        for p in _iter_evdev():
            try:
                fd = os.open(p, os.O_RDONLY | os.O_NONBLOCK)
            except OSError:
                continue
            fds.append(fd)
        if not fds:
            return None, "no evdev nodes"
        deadline = time.monotonic() + timeout_s
        while time.monotonic() < deadline:
            if cancel and cancel():
                return None, "cancel"
            remain = max(0.05, deadline - time.monotonic())
            r, _, _ = select.select(fds, [], [], min(0.2, remain))
            for fd in r:
                try:
                    data = os.read(fd, _EVENT.size * 8)
                except OSError:
                    continue
                for off in range(0, len(data) - _EVENT.size + 1, _EVENT.size):
                    _s, _us, typ, code, value = _EVENT.unpack_from(data, off)
                    if typ != EV_KEY or value != 1:
                        continue
                    if code == KEY_F24:
                        continue  # AYN reserved
                    btn = BTN_TO_IP.get(code)
                    if not btn:
                        continue
                    if btn in CANCEL_BTNS:
                        return None, "B cancel"
                    if btn in RESERVED:
                        continue
                    return btn, "evdev"
        return None, "timeout"
    finally:
        for fd in fds:
            try:
                os.close(fd)
            except OSError:
                pass


def capture_button(
    timeout_s: float = 8.0,
    cancel: Callable[[], bool] | None = None,
) -> dict:
    """Try intercept, then evdev. `{button, method, note}`."""
    btn, note = capture_intercept(timeout_s, cancel)
    if btn:
        return {"button": btn, "method": "intercept", "note": note}
    if note in ("B cancel", "cancel"):
        return {"button": None, "method": "intercept", "note": note}
    btn2, note2 = capture_evdev(timeout_s, cancel)
    method = "evdev" if btn2 or note2 != "no evdev nodes" else "none"
    return {"button": btn2, "method": method, "note": f"{note}; {note2}"}


def nav_intercept_start() -> bool:
    path = find_composite()
    if not path:
        return False
    return set_intercept(path, 3)  # GamepadOnly while the app is up


def nav_intercept_stop() -> None:
    path = find_composite()
    if path:
        set_intercept(path, 0)


def watch_buttons(
    on_press: Callable[[str], None],
    should_stop: Callable[[], bool],
    timeout_s: float = 86400.0,
    intercept_mode: int = 3,
) -> None:
    """Call on_press(button_id) for each pad press until should_stop().

    Prefers InputPlumber intercept (GamepadOnly) so A/B do not click the
    desktop. Falls back to evdev. Always restores intercept mode 0.
    """
    path = find_composite()
    used = bool(path) and set_intercept(path, intercept_mode)
    deadline = time.monotonic() + timeout_s
    proc = None
    fds: list[int] = []
    try:
        if used:
            proc = subprocess.Popen(
                ["busctl", "--system", "monitor", "--match",
                 f"type='signal',interface='{DBUS_IFACE}',member='InputEvent'"],
                stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True,
            )
            assert proc.stdout is not None
            buf = ""
            while time.monotonic() < deadline and not should_stop():
                remain = max(0.05, deadline - time.monotonic())
                r, _, _ = select.select([proc.stdout], [], [], min(0.2, remain))
                if not r:
                    continue
                line = proc.stdout.readline()
                if not line:
                    break
                buf += line
                btn = None
                for tok in buf.replace("\"", " ").split():
                    b = _parse_ip_button(tok)
                    if b:
                        btn = b
                        break
                buf = ""
                if btn and btn not in RESERVED:
                    on_press(btn)
            return
        for p in _iter_evdev():
            try:
                fds.append(os.open(p, os.O_RDONLY | os.O_NONBLOCK))
            except OSError:
                continue
        while time.monotonic() < deadline and not should_stop():
            if not fds:
                time.sleep(0.2)
                continue
            remain = max(0.05, deadline - time.monotonic())
            r, _, _ = select.select(fds, [], [], min(0.2, remain))
            for fd in r:
                try:
                    data = os.read(fd, _EVENT.size * 8)
                except OSError:
                    continue
                for off in range(0, len(data) - _EVENT.size + 1, _EVENT.size):
                    _s, _us, typ, code, value = _EVENT.unpack_from(data, off)
                    if typ != EV_KEY or value != 1 or code == KEY_F24:
                        continue
                    btn = BTN_TO_IP.get(code)
                    if btn and btn not in RESERVED:
                        on_press(btn)
    finally:
        if proc is not None:
            try:
                proc.kill()
            except Exception:
                pass
        for fd in fds:
            try:
                os.close(fd)
            except OSError:
                pass
        if used and path:
            set_intercept(path, 0)
