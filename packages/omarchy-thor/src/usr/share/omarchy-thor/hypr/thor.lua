-- AYN Thor dual-screen layout (Omarchy / Hyprland Lua config).
-- Installed by omarchy-thor-sync from /usr/share/omarchy-thor/hypr/thor.lua when
-- missing (an unmodified copy from an older image is refreshed); once you edit
-- it, it is never touched again.
-- Connector names, modes, rotation and placement follow Thorch @82e7472e
-- (thorch-display-setup: "DSI-2 1080x1920 --rotate right --pos 0x0",
--  "DSI-1 1080x1240 --rotate right", kwinoutputconfig.json scale 2.5).
-- DSI-2 = top 6" Chipone ICNA3520 panel on mdss_dsi1 @ ae96000 (1080x1920@120,
--         backlight ae96000.dsi.0)
-- DSI-1 = bottom 3.92" Chipwealth CH13726A panel on mdss_dsi0 @ ae94000 (1080x1240@60,
--         backlight ae94000.dsi.0); panel-ddic-ch13726a.c rpminiv2 mode ("ch13726a,thor", 60 Hz only)
-- transform 3 = 270 deg (wl_output), the same as xrandr "right" / KWin "Rotated270".
-- Logical sizes at scale 2.5: top 768x432, bottom 496x432 -> bottom centred below top.
hl.monitor({ output = "DSI-2", mode = "1080x1920@120", position = "0x0",   scale = 2.5, transform = 3 })
hl.monitor({ output = "DSI-1", mode = "1080x1240@60",  position = "136x432", scale = 2.5, transform = 3 })
-- External display over USB-C DisplayPort alt mode (DP-1), placed to the right.
hl.monitor({ output = "DP-1", mode = "preferred", position = "auto-right", scale = "auto" })

-- Verified in the shipped DTB (qcs8550-ayn-thor.dtb): dsi@ae94000 (mdss_dsi0) + phy@ae95000
-- and dsi@ae96000 (mdss_dsi1) + phy@ae97000 are status "okay"; panel@0 on dsi0 is
-- "ch13726a,thor" (the 1080x1240 bottom panel), on dsi1 "chipone,icna3520" (1080x1920
-- top), both rotation = <90>. DSI-2=top /
-- DSI-1=bottom is Thorch's mapping (thorch-display-setup, kwinoutputconfig.json,
-- thorch-kwin-touch-map); only hardware can confirm the connector numbering.
-- Touch: Hyprland 0.56 does NOT rotate touch from the monitor transform
-- (InputManager.cpp setTouchDeviceConfigs only applies input:touchdevice:transform
-- when set, default -1). Rotation comes from Thorch's udev
-- LIBINPUT_CALIBRATION_MATRIX "0 -1 1 1 0 0" (/usr/lib/udev/rules.d/90-thor-touchscreen.rules).
-- If touches land rotated on hardware, add e.g. transform = 0..7 to the device
-- lines below (that overrides the udev matrix).
-- Bind each FocalTech touchscreen to its panel. Names come from the DT
-- "label" properties (ROCKNIX patch 0015 lets edt-ft5x06 use them).
-- Check with: hyprctl devices
hl.device({ name = "top_touchscreen", output = "DSI-2" })
hl.device({ name = "bottom_touchscreen", output = "DSI-1" })

-- Floating windows on the Thor panels.
-- Omarchy sizes its floating windows in fixed logical pixels and centres them on
-- the window's monitor (/usr/share/omarchy/default/hypr/apps/system.lua:2-4 and
-- 26-28, apps/localsend.lua). At scale 2.5 the panels are only 768x432 (top) and
-- 496x432 (bottom), so an 875x600 terminal hangs off its monitor and Hyprland
-- draws the overflow on the other panel (DefaultFloatingAlgorithm.cpp centres on
-- the work area without clamping). These rules load after Omarchy's and override
-- the size (a later static size rule replaces an earlier one,
-- WindowRuleApplicator.cpp readStaticRules/applyStaticRule). min() keeps
-- Omarchy's size on a large external display; monitor_w/monitor_h are the logical
-- size of the window's own monitor (Window.cpp calculateSingleExpr), the same
-- expressions Omarchy uses in default/hypr/workspace-modes.lua:201-202.
local function thor_float_size(w, h)
  return { string.format("min(%d,monitor_w*0.9)", w), string.format("min(%d,monitor_h*0.8)", h) }
end
hl.window_rule({ match = { tag = "floating-window" }, size = thor_float_size(875, 600) })
hl.window_rule({ match = { class = "org.omarchy.about" }, size = thor_float_size(920, 480) })
hl.window_rule({ match = { class = "(org\\.localsend\\.)?localsend(_app)?" }, size = thor_float_size(1100, 700) })
