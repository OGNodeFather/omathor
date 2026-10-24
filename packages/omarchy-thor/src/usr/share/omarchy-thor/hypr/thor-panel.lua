-- AYN Thor: window rules for the bottom-screen control panel fallback window
-- (omarchy-thor v1). Loaded from the omarchy-thor block in bindings.lua.
-- The preferred UI is a gtk4-layer-shell exclusive overlay (not a client), so
-- these rules only matter when Layer Shell is unavailable and thor-panel-ui
-- opens a regular GTK window. Harmless when the panel is off.
--
-- Panel-on is session-only (mapped/visible under $XDG_RUNTIME_DIR; the UI
-- process may stay alive while hidden). This file does not start the panel.

if not (hl and hl.window_rule) then return end

hl.window_rule({
  match = { class = "org.omarchy.thor-panel" },
  float = true,
  border_size = 0,
  monitor = "DSI-1",
  size = {496, 432},
})
hl.window_rule({
  match = { class = "thor-panel" },
  float = true,
  border_size = 0,
  monitor = "DSI-1",
  size = {496, 432},
})
