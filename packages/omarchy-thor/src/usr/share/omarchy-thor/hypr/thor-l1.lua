-- AYN Thor: L1 shortcut layer for the controller's DESKTOP mode (omarchy-thor, fixes-20).
-- Loaded from the omarchy-thor block in ~/.config/hypr/bindings.lua (omarchy-thor-sync).
--
-- How it works
--  * thor-desktop.yaml maps L1 -> KEY_F19 (keysym F19, xkeyboard-config 2.48 symbols/inet:104,
--    bound by nothing in Omarchy) and Y (left / West) -> KEY_F18 (keysym XF86Launch9).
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
--  * Holding L1 is shortcuts only: combos still fire, but no overlay or
--    popup is shown. Home (thor-guide toggle) is the only way to open the
--    controller guide (top full page + bottom companion). L1 release never
--    closes that guide. The 1 s timer is a submap watchdog only.
--
-- In desktop mode B and R2 both send mouse Left, A and L2 both send Right, R1 sends Middle
-- (thor-desktop.yaml), and the left stick sends arrow keys like the D-pad, so
-- L1+R2 = L1+B, L1+L2 = L1+A and L1+left stick = L1+D-pad.
--
-- To add a shortcut: add one row to LAYER below ({ button, legend text, key, action })
-- and the matching row in /usr/lib/omarchy-thor/controls_table.py (test-controller-guide.sh).

local SUBMAP = "thor-l1"

-- window_to_next_workspace (fixes-22, L1+Home / F17) was replaced by fullscreen in
-- the panel v1 remap; L1+L3 / L1+R3 still change workspace. Super+Shift+N is unchanged.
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
  { "B",      "app launcher",      "mouse:272", "omarchy-shell omarchy.dock apps" },        -- B = bottom / South; utilities.lua:2 SUPER+ALT+SPACE
  { "A",      "toggle floating",   "mouse:273", hl.dsp.window.float({ action = "toggle" }) }, -- A = right / East / L2; was close (easy accidental L1+L2)
  { "Y",      "on-screen keyboard", "XF86Launch9", "thor-osk toggle" },                     -- Y = left / West / KEY_F18; Y without L1 also toggles the OSK
  { "X",      "bottom control panel", "Escape", "thor-panel toggle" },                      -- X = top / North / Esc; panel v1 (L1+Home takes fullscreen)
  { "Start",  "power menu",        "Return", "omarchy-menu toggle system" },                -- SUPER+ESCAPE / Power key also open it
  { "Select", "close window",      "SUPER + SPACE", hl.dsp.window.close() },                -- was toggle floating; Select is a deliberate reach
  { "R1",     "terminal",          "mouse:274", o.launch_terminal() },                      -- applications.lua:2 SUPER+RETURN
  -- Screenshot = Omarchy's PRINT action (utilities.lua:38). Back is BTN_BACK →
  -- QuickAccess in ayn_mcu.yaml, then KeyBack (XF86Back) in the desktop profile.
  -- L1+Back still screenshots; Back alone is browser/files. Gamepad drops it.
  -- (The button with the play icon is Start.)
  { "Back",   "screenshot",        "XF86Back", "omarchy-capture-screenshot" },
  -- fixes-22: workspaces on the focused monitor, Omarchy's SUPER+SHIFT+TAB / SUPER+TAB
  -- (bindings/tiling.lua:36-37: hl.dsp.focus({ workspace = "m-1" / "m+1" })). thor-desktop.yaml
  -- sends L3 = KEY_F15 (XF86Launch6), R3 = KEY_F16 (XF86Launch7), Home (BTN_MODE, Guide) =
  -- KEY_F17 (XF86Launch8). Home without L1 toggles the controller guide; L1+Home stays fullscreen.
  { "L3",     "previous workspace", "XF86Launch6", hl.dsp.focus({ workspace = "m-1" }) },
  { "R3",     "next workspace",     "XF86Launch7", hl.dsp.focus({ workspace = "m+1" }) },
  { "Home",   "fullscreen", "XF86Launch8", hl.dsp.window.fullscreen({ mode = "fullscreen" }) }, -- was window-to-next-workspace (F17); panel v1
  -- fixes-24: hardware Vol± are NOT on the InputPlumber pad. Vol+ = gpio-keys KEY_VOLUMEUP,
  -- Vol- = pon_resin KEY_VOLUMEDOWN (qcs8550-ayn-common.dtsi); xkb maps them to
  -- XF86AudioRaiseVolume / XF86AudioLowerVolume (symbols/inet). Omarchy binds those to
  -- volume globally (default/hypr/bindings/media.lua). Inside this submap only, they drive
  -- thor-brightness on the focused screen; without L1 the global volume binds still win
  -- (KeybindManager.cpp:652 — submap binds match only inside the submap).
  { "Vol Up",   "brightness up",   "XF86AudioRaiseVolume", "thor-brightness --screen focused +5%", { repeating = true, locked = true } },
  { "Vol Down", "brightness down", "XF86AudioLowerVolume", "thor-brightness --screen focused 5%-", { repeating = true, locked = true } },
}

-- Optional user L1 overrides from thor-controls (Hold L1 tab). Start stays Power.
do
  local home = os.getenv("HOME") or ""
  local ok, custom = pcall(dofile, home .. "/.config/omarchy-thor/thor-l1.generated.lua")
  if ok and type(custom) == "table" then
    for _, row in ipairs(LAYER) do
      if row[1] ~= "Start" and custom[row[1]] ~= nil then
        row[4] = custom[row[1]]
      end
    end
  end
end

local held = false
local timer

local function legend_focus()
  local xd = os.getenv("XDG_RUNTIME_DIR") or "/tmp"
  local f = io.open(xd .. "/thor-l1-focus", "r")
  if not f then return "" end
  local s = (f:read("*l") or ""):gsub("%s+$", "")
  f:close()
  return s
end

-- Home guide writes this while both surfaces are up. Hold-L1 never creates it.
local function guide_showing()
  local xd = os.getenv("XDG_RUNTIME_DIR") or "/tmp"
  local f = io.open(xd .. "/thor-guide-showing", "r")
  if not f then return false end
  f:close()
  return true
end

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

local function leave()
  held = false
  if timer then timer:set_enabled(false) end
  if hl.get_current_submap() == SUBMAP then hl.dispatch(hl.dsp.submap("reset")) end
end

timer = hl.timer(function()
  if not held or hl.get_current_submap() ~= SUBMAP or not hl.is_key_down("F19") then
    leave()                                  -- watchdog: never stay in the layer without L1
  end
end, { timeout = 1000, type = "repeat" })
timer:set_enabled(false)

local function enter()
  held = true
  hl.dispatch(hl.dsp.submap(SUBMAP))
  timer:set_enabled(true)                    -- restarts the 1 s countdown from this press
end

o.bind("F19", "Controller: L1 shortcut layer (hold)", enter, { submap_universal = true })
o.bind("F19", nil, function() if held then leave() end end,
  { release = true, transparent = true, ignore_mods = true, non_consuming = true, submap_universal = true })

hl.define_submap(SUBMAP, function()
  for _, row in ipairs(LAYER) do
    local action, opts = row[4], row[5] or {}
    local name, key = row[1], row[3]
    o.bind(key, "Controller L1 + " .. name .. ": " .. row[2], function()
      -- Home-guide companion is on screen: D-pad focuses the Remap tile;
      -- A confirms only when it is focused. Bare L1+A (no D-pad) still floats.
      -- Hold-L1 itself never shows an overlay, so this path is guide-open only.
      if guide_showing() and (name == "D-pad up" or name == "D-pad down"
                    or name == "D-pad left" or name == "D-pad right") then
        hl.exec_cmd("thor-guide l1-focus remap")
        return
      end
      if guide_showing() and name == "A" and legend_focus() == "remap" then
        hl.exec_cmd("thor-guide l1-open-remap")
        return
      end
      run(action)
    end, opts)
  end
end)
