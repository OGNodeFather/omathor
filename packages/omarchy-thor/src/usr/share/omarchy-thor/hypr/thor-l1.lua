-- AYN Thor: L1 shortcut layer for the controller's DESKTOP mode (omarchy-thor, fixes-20).
-- Loaded from the omarchy-thor block in ~/.config/hypr/bindings.lua (omarchy-thor-sync).
--
-- How it works
--  * thor-desktop.yaml maps L1 -> KEY_F19 (keysym F19, xkeyboard-config 2.48 symbols/inet:104,
--    bound by nothing in Omarchy) and X -> KEY_F18 (keysym XF86Launch9, symbols/inet:202).
--    InputPlumber passes press AND release through (0.83 event/value.rs:237), so L1 is a
--    real held key. Gamepad mode (thor-gamepad.yaml) never sends F19, so it is untouched.
--  * Holding F19 enters the submap "thor-l1"; releasing it leaves. Inside the submap
--    Hyprland only matches binds of that submap (managers/KeybindManager.cpp:652), and
--    unbound keys pass through, so nothing else changes; outside it the layer binds never
--    match, so normal desktop controls are unchanged when L1 is not held.
--  * Never stuck: both halves are submap_universal (match in any submap, KeybindManager
--    .cpp:652); the release half is transparent (cannot be shadowed after another bind
--    fired, KeybindManager.cpp:867-868), ignores mods and is non-consuming (the pattern of
--    Omarchy's o.bind_hold, default/hypr/helpers.lua:214-268). A 1 s watchdog
--    (hl.timer, LuaBindingsToplevel.cpp:460-528) also leaves the submap once F19 is no
--    longer down (hl.is_key_down, LuaBindingsToplevel.cpp:418-457), e.g. if InputPlumber
--    restarts mid-hold, and thor-pad-mode resets the submap on every mode switch.
--  * The same timer shows the legend as a notification when L1 is held ~1 s without
--    another button, and dismisses it on release (omarchy-notification-send/-dismiss).
--
-- In desktop mode A and R2 both send mouse Left, B and L2 both send Right, R1 sends Middle
-- (thor-desktop.yaml), and the left stick sends arrow keys like the D-pad, so
-- L1+R2 = L1+A, L1+L2 = L1+B and L1+left stick = L1+D-pad.
--
-- To add a shortcut: add one row to LAYER below ({ button, legend text, key, action }).
-- The legend notification and the bind come from the same row.

local SUBMAP = "thor-l1"
local LEGEND_TITLE = "Thor L1 shortcuts"

-- Omarchy's own actions (default/hypr/bindings/*.lua in Omarchy 4):
local LAYER = {
  -- hl.dsp.window.move({ monitor = ... }): LuaBindingsDispatchers.cpp:871-879 -> dsp_moveToMonitor
  { "D-pad up",    "window to top screen",    "Up",    hl.dsp.window.move({ monitor = "DSI-2" }) },
  { "D-pad down",  "window to bottom screen", "Down",  hl.dsp.window.move({ monitor = "DSI-1" }) },
  -- tiling.lua:55-58 (ALT+TAB): cycle_next + bring_to_top; cycles the focused window's
  -- workspace = the current screen (desktop/state/WindowQuery.cpp:278-281, 310-314)
  { "D-pad left",  "previous window", "Left",  { hl.dsp.window.cycle_next({ next = false }), hl.dsp.window.bring_to_top() } },
  { "D-pad right", "next window",     "Right", { hl.dsp.window.cycle_next(), hl.dsp.window.bring_to_top() } },
  { "A",      "app launcher",      "mouse:272", "omarchy-shell omarchy.dock apps" },        -- utilities.lua:2 SUPER+ALT+SPACE
  { "B",      "close window",      "mouse:273", hl.dsp.window.close() },                    -- tiling.lua:1 SUPER+W
  { "X",      "on-screen keyboard", "XF86Launch9", "thor-osk toggle" },                     -- X = KEY_F18 in thor-desktop.yaml
  { "Y",      "fullscreen",        "Escape", hl.dsp.window.fullscreen({ mode = "fullscreen" }) }, -- tiling.lua:8 SUPER+F
  { "Start",  "Omarchy menu",      "Return", "omarchy-menu toggle root" },                  -- utilities.lua:1 SUPER+SPACE
  { "Select", "toggle floating",   "SUPER + SPACE", hl.dsp.window.float({ action = "toggle" }) }, -- tiling.lua:7 SUPER+T; Select = Super+Space
  { "R1",     "terminal",          "mouse:274", o.launch_terminal() },                      -- applications.lua:2 SUPER+RETURN
  -- Screenshot (utilities.lua:38 PRINT: "omarchy-capture-screenshot") goes on the "play"
  -- button, not bound yet: which evdev code that button sends is unconfirmed. The two
  -- free front buttons on the MCU pad are BTN_MODE and BTN_BACK (rsinput.c keymap, last
  -- two entries); ayn_mcu.yaml turns BTN_MODE into gamepad Guide (passes to the DS5 here)
  -- and BTN_BACK into KeyF1 in every profile. Once confirmed, uncomment ONE row:
  --   BTN_BACK: works as is (already F1 in desktop mode):
  -- { "Play", "screenshot", "F1", "omarchy-capture-screenshot" },
  --   BTN_MODE: also map Guide -> KeyF17 (keysym XF86Launch8, symbols/inet:201) in thor-desktop.yaml:
  -- { "Play", "screenshot", "XF86Launch8", "omarchy-capture-screenshot" },
}

local held, used, shown = false, false, false
local timer

-- string = shell command; plain table = several dispatchers in order; anything else (a
-- dispatcher object or a function) goes through hl.dispatch, which accepts both
-- (LuaBindingsToplevel.cpp:352, LuaBindingsDispatcherUtils.cpp:128-144).
local function run(action)
  if type(action) == "string" then
    hl.exec_cmd(action)
  elseif type(action) == "table" then
    for _, a in ipairs(action) do hl.dispatch(a) end
  else
    hl.dispatch(action)
  end
end

local function legend()
  local lines = {}
  for _, row in ipairs(LAYER) do lines[#lines + 1] = row[1] .. ": " .. row[2] end
  return table.concat(lines, "\n")
end

local function shell_quote(s) return "'" .. s:gsub("'", "'\\''") .. "'" end

local function hide_legend()
  if shown then
    shown = false
    hl.exec_cmd("omarchy-notification-dismiss " .. shell_quote(LEGEND_TITLE))
  end
end

local function leave()
  held = false
  if timer then timer:set_enabled(false) end
  hide_legend()
  if hl.get_current_submap() == SUBMAP then hl.dispatch(hl.dsp.submap("reset")) end
end

timer = hl.timer(function()
  if not held or hl.get_current_submap() ~= SUBMAP or not hl.is_key_down("F19") then
    leave()                                  -- watchdog: never stay in the layer without L1
  elseif not used and not shown then
    shown = true                             -- held ~1 s with no other button: legend
    hl.exec_cmd("omarchy-notification-send -g input-gaming -t 20000 " .. shell_quote(LEGEND_TITLE)
      .. " " .. shell_quote(legend()))
  end
end, { timeout = 1000, type = "repeat" })
timer:set_enabled(false)

local function enter()
  held, used = true, false
  hide_legend()
  hl.dispatch(hl.dsp.submap(SUBMAP))
  timer:set_enabled(true)                    -- restarts the 1 s countdown from this press
end

o.bind("F19", "Controller: L1 shortcut layer (hold)", enter, { submap_universal = true })
o.bind("F19", nil, function() if held then leave() end end,
  { release = true, transparent = true, ignore_mods = true, non_consuming = true, submap_universal = true })

hl.define_submap(SUBMAP, function()
  for _, row in ipairs(LAYER) do
    local action = row[4]
    o.bind(row[3], "Controller L1 + " .. row[1] .. ": " .. row[2], function()
      used = true
      hide_legend()
      run(action)
    end)
  end
end)
