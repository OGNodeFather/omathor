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
-- hyprctl monitors -j width/height are the unrotated mode (1080x1920 / 1080x1240).
-- Odd transform swaps, then scale divides; thor-guide uses that (never 432x768).
-- fixes-24 (scale): keep 2.5 on both panels. Thorch kwinoutputconfig.json uses 2.5 /
-- Rotated270; physical DPI ≈ 367 (top 6") / 419 (bottom 3.92"); effective ≈ 147 / 168.
-- Same scale keeps both panels 432 logical px tall so the bottom strip centres at 136x432.
-- thorch-display-setup's runtime scale=2 disagrees with that JSON; we follow the JSON.
-- Per-monitor scales would break the aligned landscape layout. Cursor size is bumped to
-- 32 in omarchy-thor-sync (Omarchy default 24 is small on these panels).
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
-- Touch (fixes-24/24b): Hyprland 0.56 intentionally detaches touch from the pointer
-- (Touch.cpp + InputManager.cpp:742-745; upstream "touch: detach from pointer input",
-- 2025-08). Lua has no touch events (LuaEventHandler knownEvents) and socket2 posts
-- none, so a small plugin warps the cursor to the finger on down/motion via
-- Event::bus()->m_events.input.touch.* (same bus Touch.cpp emits; hyprgrass pattern)
-- and Pointer::pointerController()->warpTo. Stick mouse (InputPlumber relative) is
-- unchanged. hide_on_touch stays false in omarchy-thor-sync.
-- Rotation: Thorch udev LIBINPUT_CALIBRATION_MATRIX "0 -1 1 1 0 0" (= Hyprland
-- MATRICES[1], 90°; InputManager.hpp:67-72) was written for KWin, which also
-- applies the output rotation to touch. Hyprland 0.56 does not: setTouchDeviceConfigs
-- only stores m_boundOutput (the wlr_cursor_map_input_to_output call is commented
-- out) and Touch.cpp maps e.pos * m_size. Stacking that 90° matrix on transform-3
-- outputs plus the DT touchscreen-swapped-x-y (+ inverted-x) inverted one axis
-- on the bottom panel. transform = 0 writes MATRICES[0] (identity) and replaces
-- the udev matrix so libinput does not add a second rotation. Output binds still
-- map each FocalTech panel (DT labels; ROCKNIX patch 0015). Check: hyprctl devices.
-- Gestures: gestures:workspace_swipe_touch left off (no free pinch/3-finger stack).
hl.device({ name = "top_touchscreen", output = "DSI-2", transform = 0 })
hl.device({ name = "bottom_touchscreen", output = "DSI-1", transform = 0 })
do
  local plug = "/usr/lib/omarchy-thor/thor-touch-cursor.so"
  local f = io.open(plug, "r")
  if f then
    f:close()
    pcall(hl.plugin.load, plug)
  end
end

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

-- Omarchy also resizes two floating windows itself, after the rules above:
--  * SUPER+O (default/hypr/bindings/tiling.lua:11) runs omarchy-hyprland-window-pop,
--    which floats the window and resizes it to an exact 1300x900
--    (bin/omarchy-hyprland-window-pop:6-7,29).
--  * About (omarchy-launch-about) re-adds its remembered size as a numeric rule
--    through hyprctl eval (:90-95), so it lands after this file and wins, and then
--    resizes the window to its measured content (:157-158,186).
-- A dispatcher resize ignores window rules (Actions::resize -> CDefaultFloatingAlgorithm::
-- resizeTarget -> CWindowTarget::updatePos sets the floating box as asked), so both end
-- up wider than a Thor panel. Both scripts reach this Lua state: "hyprctl dispatch X" is
-- eval("return hl.dispatch(X)") and "hyprctl eval" runs here (HyprCtl.cpp
-- dispatchRequest/evalRequest). So cap exactly those two calls:
--  * an exact resize of a named floating window to at most the size the rules above
--    give it (90% x 80% of its monitor). Relative, mouse and active-window resizes,
--    tiled windows and sizes that already fit pass through unchanged;
--  * a numeric size rule for org.omarchy.about becomes the same min() expression.
-- hl.monitor width/height are the unrotated mode (Monitor.cpp: m_pixelSize, swapped
-- for odd transforms and divided by scale into the logical size, as monitor_w is).
local function thor_float_cap(mon)
  local w, h = mon.width, mon.height
  if mon.transform % 2 == 1 then w, h = h, w end
  return math.floor(w / mon.scale * 0.9), math.floor(h / mon.scale * 0.8)
end
local function thor_capped_resize(args)
  if type(args) ~= "table" or args.window == nil or args.relative
     or type(args.x) ~= "number" or type(args.y) ~= "number" then return args end
  local win = hl.get_window(args.window)
  if not (win and win.floating and win.monitor) then return args end
  local cw, ch = thor_float_cap(win.monitor)
  if args.x <= cw and args.y <= ch then return args end
  local capped = {}
  for k, v in pairs(args) do capped[k] = v end
  capped.x, capped.y = math.min(args.x, cw), math.min(args.y, ch)
  return capped
end
local thor_resize = hl.dsp.window.resize
hl.dsp.window.resize = function(args, ...)
  local ok, capped = pcall(thor_capped_resize, args)
  return thor_resize(ok and capped or args, ...)
end
local thor_window_rule = hl.window_rule
hl.window_rule = function(spec, ...)
  if type(spec) == "table" and type(spec.match) == "table" and spec.match.class == "org.omarchy.about"
     and type(spec.size) == "table" and type(spec.size[1]) == "number" and type(spec.size[2]) == "number" then
    spec.size = thor_float_size(math.floor(spec.size[1]), math.floor(spec.size[2]))
  end
  return thor_window_rule(spec, ...)
end

-- Experimental / untested on Thor: keep wvkbd (thor-osk) above the session lock
-- so a lock-screen OSK can be touched. Hyprland 0.56 Lua layer rules
-- (https://wiki.hypr.land/configuring/core/rules/layer-rules/): above_lock
-- "If non-zero, renders the layer above the lock screen. 2 = interactive on
-- lock screen". Namespace is the one thor-osk waits for (`hyprctl layers`,
-- "wvkbd"). Mixed reports: Hyprland #6195 (wvkbd + abovelock works) vs later
-- reports that the layer still drew under the lock after the rule rename.
-- Re-checked against omarchy 4.5.0-3 lock plugin: still WlSessionLock /
-- ext-session-lock (Service.qml) with a password TextField in LockView.qml.
-- QML changes since rc1 (video still-frame, VT-switch focus restore) do not
-- replace the compositor lock surface, so above_lock remains the 0.56
-- mechanism. Hardware (touch/key delivery into that field) is still untested.
hl.layer_rule({ match = { namespace = "^wvkbd$" }, above_lock = 2 })
-- Controller guide overlay (thor-guide). Keyboard mode none; tap to dismiss.
-- above_lock is untested on Thor (same mechanism as wvkbd).
hl.layer_rule({ match = { namespace = "^thor-guide" }, above_lock = 2 })
-- Remap app (thor-controls). Keyboard on demand; bound to one output at runtime.
hl.layer_rule({ match = { namespace = "^thor-controls" }, above_lock = 2 })

