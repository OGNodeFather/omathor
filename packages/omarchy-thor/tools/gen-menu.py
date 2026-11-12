#!/usr/bin/env python3
# Generates src/usr/share/omarchy-thor/menu.jsonc (the Setup > AYN Thor menu
# block that omarchy-thor-sync merges into ~/.config/omarchy/extensions/
# omarchy-menu.jsonc). Every entry is complete (all fields it needs, never a
# partial override: omarchy/omarchy#15229) and carries the device guard.
import json, os, re, sys
W = "omarchy-hw-match-device-tree ayn,thor && omarchy-cmd-present thor-ctl"
I = dict(thor="\U000F0B82", info="\U000F02FD", fan="\U000F0210", fanauto="\U000F171D",
         f1="\U000F1472", f2="\U000F1473", f3="\U000F1474", tune="\U000F062E",
         light="\U000F0335", bat="\U000F0084", led="\U000F032C", off="\U000F081D",
         ledoff="\U000F032D", palette="\U000F03D8", circle="\U000F0765", pick="\U000F0D31",
         b5="\U000F00DE", b6="\U000F00DF", b7="\U000F00E0", pad="\U000F0297",
         toggle="\U000F0521", toggleoff="\U000F0522", swap="\U000F04E1", target="\U000F04FE", gamepad="\U000F0EB5", mouse="\U000F037D",
         mon="\U000F037A", top="\U000F0379", up="\U000F005D", down="\U000F0045",
         kbd="\U000F030C", steth="\U000F04D9", doc="\U000F09EE", hw="\U000F061A",
         gpu="\U000F08AE", sp_med="\U000F0F85", rocket="\U000F14DE", leaf="\U000F032A",
         cap="\U000F0795", floor="\U000F0792", linux="\uf17c")
FT = "omarchy-launch-floating-terminal-with-presentation"
def is_(k, v): return f'thor-ctl is {k} {v}'
rows = []
def add(id_, icon, label, **kw):
    e = {"icon": I[icon], "label": label}
    e.update({k: v for k, v in kw.items() if k != "when"})
    e["when"] = kw.get("when", W)
    rows.append((id_, e))

add("setup.thor", "thor", "AYN Thor", title="AYN Thor")
add("setup.thor.status", "info", "Status", action=f"{FT} 'thor-ctl status'")
# v1 bottom-screen control panel: session-only (off every boot). Menu works in
# desktop and gamepad mode; L1+Y is the desktop-mode shortcut (same toggle).
add("setup.thor.panel", "mon", "Bottom control panel",
    when=W + " && omarchy-cmd-present thor-panel",
    checked="thor-panel status",
    action="thor-panel toggle")
# Fan
add("setup.thor.fan", "fan", "Fan", title="Fan")
add("setup.thor.fan.auto", "fanauto", "Automatic (profile curve)", checked=is_("fan-mode", "auto"), action="thor-menu ctl fan-mode auto")
for p, ic, lab in (("quiet", "f1", "Quiet curve"), ("moderate", "f2", "Moderate curve"), ("aggressive", "f3", "Aggressive curve")):
    add(f"setup.thor.fan.{p}", ic, lab, checked=is_("fan-profile", p), action=f"thor-menu ctl fan-profile {p}")
# fixes-19: tap-able fixed speeds (the old entry needs typing); thor-ctl get fan-speed
# is empty unless the mode is manual, so only the chosen one is checked.
for pct, ic in ((25, "b5"), (50, "b6"), (75, "b6"), (100, "b7")):
    add(f"setup.thor.fan.manual-{pct}", ic, f"Fixed {pct}%", checked=is_("fan-speed", pct), action=f"thor-menu ctl fan-mode manual {pct}")
add("setup.thor.fan.manual", "tune", "Manual speed…", checked=is_("fan-mode", "manual"), action="thor-menu fan-manual")
# Battery (fixes-19): qcom_battmgr charge_control_end_threshold through thor-ctl
add("setup.thor.battery", "bat", "Battery", title="Battery")
add("setup.thor.battery.limit", "bat", "Charge limit", title="Charge limit")
for pct, lab in ((100, "100% (full)"), (90, "90%"), (80, "80%"), (60, "60% (always plugged in)")):
    add(f"setup.thor.battery.limit.{pct}", "bat", lab, checked=is_("charge-limit", pct), action=f"thor-menu ctl charge-limit {pct}")
# Lights
add("setup.thor.lights", "light", "Stick Lights", title="Stick Lights")
add("setup.thor.lights.battery", "bat", "Battery level", checked=is_("rgb-mode", "battery"), action="thor-menu ctl rgb-mode battery")
add("setup.thor.lights.static", "led", "Static colour", checked=is_("rgb-mode", "static"), action="thor-menu ctl rgb-mode static")
add("setup.thor.lights.off", "ledoff", "Off", checked=is_("rgb-mode", "off"), action="thor-menu ctl rgb-mode off")
add("setup.thor.lights.color", "palette", "Colour", title="Colour")
for slug, lab, rgb in (("red", "Red", "255 0 0"), ("orange", "Orange", "255 96 0"), ("yellow", "Yellow", "255 200 0"),
                       ("green", "Green", "0 255 0"), ("cyan", "Cyan", "0 255 255"), ("blue", "Blue", "0 128 255"),
                       ("purple", "Purple", "160 0 255"), ("pink", "Pink", "255 0 128"), ("white", "White", "255 255 255")):
    add(f"setup.thor.lights.color.{slug}", "circle", lab,
        checked=f'[[ $(thor-ctl get rgb-mode) == static && $(thor-ctl get rgb-color) == "{rgb}" ]]',
        action=f"thor-menu ctl rgb-color {rgb}")
add("setup.thor.lights.color.custom", "pick", "Custom…", action="thor-menu rgb-custom")
add("setup.thor.lights.brightness", "b6", "Brightness", title="Light Brightness")
for pct, val, ic in ((25, 64, "b5"), (50, 128, "b6"), (75, 191, "b6"), (100, 255, "b7")):
    add(f"setup.thor.lights.brightness.{pct}", ic, f"{pct}%", checked=is_("rgb-brightness", val), action=f"thor-menu ctl rgb-brightness {val}")
# Controller
add("setup.thor.controller", "pad", "Controller", title="Controller")
DM = W + " && omarchy-cmd-present thor-pad-mode && thor-ctl is inputplumber on && thor-ctl is remap rocknix"
# Help first: desktop vs gamepad is InputPlumber remap only (not Steam Deck / ES).
add("setup.thor.controller.help", "info", "How desktop vs gamepad works",
    when=W + " && omarchy-cmd-present thor-pad-mode",
    action=f"{FT} 'thor-pad-mode help'")
add("setup.thor.controller.mode-desktop", "mouse", "Desktop mode (right stick = mouse)", when=DM, checked="thor-pad-mode is desktop", action="thor-pad-mode desktop")
add("setup.thor.controller.mode-gamepad", "gamepad", "Gamepad mode (InputPlumber remap)", when=DM, checked="thor-pad-mode is gamepad", action="thor-pad-mode gamepad")
# Overlay guide: Home, this row, the top-level Controller guide entry, panel Guide.
add("setup.thor.controller.guide", "info", "Controller guide", when=W + " && omarchy-cmd-present thor-guide", action="thor-guide toggle")
# GTK4 remap app; wizard remains as a fallback (thor-remap-menu).
add("setup.thor.controller.remap-buttons", "swap", "Remap buttons…",
    when=DM + " && omarchy-cmd-present thor-controls",
    action="thor-controls")
add("setup.thor.controller.remap-wizard", "swap", "Remap buttons (wizard)…",
    when=DM + " && omarchy-cmd-present thor-remap-menu",
    action="thor-remap-menu")
add("setup.thor.controller.inputplumber-on", "toggle", "InputPlumber on (remapping)", checked=is_("inputplumber", "on"), action="thor-menu ctl inputplumber on")
add("setup.thor.controller.inputplumber-off", "toggleoff", "InputPlumber off (raw gamepad)", checked=is_("inputplumber", "off"), action="thor-menu ctl inputplumber off")
add("setup.thor.controller.remap-rocknix", "swap", "Remap: ROCKNIX (DualSense)", checked=is_("remap", "rocknix"), action="thor-menu ctl remap rocknix")
add("setup.thor.controller.remap-upstream", "swap", "Remap: InputPlumber default (Xbox Elite)", checked=is_("remap", "upstream"), action="thor-menu ctl remap upstream")
add("setup.thor.controller.calibrate", "target", "Calibrate sticks (GPcal)", when=W + " && omarchy-cmd-present thor-start-gpcal", action=f"{FT} thor-start-gpcal")
add("setup.thor.controller.tester", "gamepad", "Gamepad tester", when=W + " && omarchy-cmd-present thor-start-gamepad-tester", action="thor-start-gamepad-tester")
# GPU clock (thor-gpu; profiles as Thorch thorch-hardwarectl's GPU governors)
add("setup.thor.gpu", "gpu", "GPU Clock", title="GPU Clock")
for p, ic, lab in (("balanced", "sp_med", "Balanced (load-driven, default)"),
                   ("performance", "rocket", "Performance (max clock, hotter)"),
                   ("powersave", "leaf", "Power saver (lowest clock)")):
    add(f"setup.thor.gpu.{p}", ic, lab, checked=is_("gpu-profile", p), action=f"thor-menu ctl gpu-profile {p}")
add("setup.thor.gpu.max", "cap", "Clock cap…", checked='[[ $(thor-ctl get gpu-max) != auto ]]', action="thor-menu gpu-max")
add("setup.thor.gpu.min", "floor", "Clock floor…", checked='[[ $(thor-ctl get gpu-min) != auto ]]', action="thor-menu gpu-min")
add("setup.thor.gpu.status", "info", "GPU status", action=f"{FT} thor-gpu")
# Screens
add("setup.thor.screens", "mon", "Screens", title="Screens")
for scr, lab in (("top", "Top screen"), ("bottom", "Bottom screen")):
    add(f"setup.thor.screens.{scr}", "top", lab, title=f"{lab} brightness")
    for slug, step, ic, l in (("up", "+10%", "up", "Brighter (+10%)"), ("down", "10%-", "down", "Dimmer (-10%)"),
                              ("25", "25%", "b5", "25%"), ("50", "50%", "b6", "50%"), ("100", "100%", "b7", "100%")):
        add(f"setup.thor.screens.{scr}.{slug}", ic, l, action=f"thor-menu brightness {scr} {step}")
add("setup.thor.screens.osk", "kbd", "On-screen keyboard", when=W + " && omarchy-cmd-present thor-osk wvkbd-mobintl", checked="thor-osk status", action="thor-osk toggle")
# Diagnostics
add("setup.thor.diagnostics", "steth", "Diagnostics", title="Diagnostics")
add("setup.thor.diagnostics.selftest", "hw", "Hardware selftest", action=f"{FT} thor-selftest")
add("setup.thor.diagnostics.dp", "mon", "DP / Type-C diag",
    when=W + " && omarchy-cmd-present thor-dp-diag",
    action=f"{FT} thor-dp-diag")
add("setup.thor.diagnostics.report", "doc", "Debug report (to /boot)", action=f"{FT} 'thor-ctl debug-report'")
# Top-level (Select → Controller guide), not four levels under Setup.
add("controller-guide", "pad", "Controller guide",
    when=W + " && omarchy-cmd-present thor-guide",
    action="thor-guide toggle")
# Shortcut from Trigger > Hardware
add("trigger.hardware.thor", "thor", "AYN Thor", target="setup.thor")
# Stub Update > Kernel: linux-omarchy has no SM8550 DTB. provider="" clears the
# upstream "kernels" enumerator so this stays an action, not a Limine picker.
add("update.kernel", "linux", "Kernel", when=W, provider="",
    action=f"{FT} thor-kernel-notice")

out = ["{",
       "  // >>> omarchy-thor menu (generated; omarchy-thor-sync copies the lines between",
       "  // the markers into ~/.config/omarchy/extensions/omarchy-menu.jsonc) >>>"]
for id_, e in rows:
    s = json.dumps(e, ensure_ascii=False, separators=(",", ":"))
    # stripJsonc() would rewrite ",}" / ",]" even inside strings
    assert not re.search(r",\s*[}\]]", s), id_
    out.append(f"  {json.dumps(id_)}: {s},")
out += ["  // <<< omarchy-thor menu <<<", "}"]
dst = sys.argv[1]
open(dst, "w").write("\n".join(out) + "\n")
print(f"{len(rows)} entries -> {dst}")
