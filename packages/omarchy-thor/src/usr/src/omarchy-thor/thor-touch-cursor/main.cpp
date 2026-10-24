// thor-touch-cursor — Hyprland 0.56 plugin: warp the pointer cursor to the finger
// on touch down/motion so the stick-mouse cursor follows the finger on the Thor.
//
// Why a plugin (not Lua / IPC / external daemon):
//  * LuaEventHandler knownEvents has only input.keyboard.key among input
//    (hyprland 0.56.2 src/config/lua/LuaEventHandler.cpp).
//  * socket2 posts no touch events.
//  * libinput grabs the touch nodes, so a second userspace reader gets nothing.
//  * Touch.cpp emits Event::bus()->m_events.input.touch.{down,motion,up}; that is
//    the supported in-process hook (same pattern as hyprgrass).
// Warp uses Pointer::pointerController()->warpTo(..., true) — absolute placement.
// InputPlumber's stick mouse stays a relative pointer and keeps working; we never
// grab or replace the touch devices, so wl_touch delivery to clients is unchanged.
//
// Mapping (DSI-1 / DSI-2, transform 3):
//  * Hyprland 0.56 setTouchDeviceConfigs only stores m_boundOutput; the
//    wlr_cursor_map_input_to_output call is commented out, so the compositor
//    does NOT apply the output transform to touch. Touch.cpp maps with
//    monitor->m_position + (e.pos * monitor->m_size).
//  * SMotionEvent has no device pointer (ITouch.hpp). v1 used the *focused*
//    monitor on motion, so a bottom-screen drag while DSI-2 was focused warped
//    onto the top screen (and looked inverted on one axis against the finger).
//  * We cache the bound output from down and reuse it for motion. e.pos is
//    libinput-normalized; device transform 0 in thor.lua leaves the kernel DT
//    mapping (touchscreen-swapped-x-y + inverted-x) and does not stack the
//    KWin-oriented udev 90° matrix on top of output transform 3.
// SPDX-License-Identifier: GPL-2.0-or-later

// Pull libstdc++ in before `private` is redefined. Otherwise <any> and
// <sstream> are parsed twice with different access and the build fails.
#include <any>
#include <chrono>
#include <sstream>
#include <string>

#define private public
#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/event/EventBus.hpp>
#include <hyprland/src/devices/ITouch.hpp>
#include <hyprland/src/managers/input/InputManager.hpp>
#include <hyprland/src/pointer/PointerController.hpp>
#include <hyprland/src/desktop/state/FocusState.hpp>
#include <hyprland/src/state/MonitorState.hpp>
#include <hyprland/src/helpers/memory/Memory.hpp>
#undef private

inline HANDLE PHANDLE = nullptr;

// SMotionEvent has no device pointer — remember the bound output from down.
static std::string g_lastBoundOutput;

static auto monitorByName(const std::string& name) {
    return State::monitorState()->query().name(name.empty() ? "" : name).run();
}

static void warpToFinger(const Vector2D& pos) {
    Pointer::pointerController()->warpTo(pos, true);
    if (g_pInputManager)
        g_pInputManager->simulateMouseMovement();
}

static void onTouchDown(ITouch::SDownEvent e, Event::SCallbackInfo& /*info*/) {
    // Do not set info.cancelled — wl_touch must still reach clients.
    if (!e.device)
        return;
    if (!e.device->m_boundOutput.empty())
        g_lastBoundOutput = e.device->m_boundOutput;
    auto PMONITOR = monitorByName(g_lastBoundOutput);
    PMONITOR      = PMONITOR ? PMONITOR : Desktop::focusState()->monitor();
    if (!PMONITOR)
        return;
    // Same mapping as Touch.cpp (Hyprland does not apply output transform here).
    warpToFinger(PMONITOR->m_position + (e.pos * PMONITOR->m_size));
}

static void onTouchMotion(ITouch::SMotionEvent e, Event::SCallbackInfo& /*info*/) {
    // Prefer the bound output cached on down. Never map a DSI-1 finger onto
    // whichever monitor happens to have keyboard focus (usually DSI-2).
    auto PMONITOR = monitorByName(g_lastBoundOutput);
    PMONITOR      = PMONITOR ? PMONITOR : Desktop::focusState()->monitor();
    if (!PMONITOR)
        return;
    warpToFinger(PMONITOR->m_position + (e.pos * PMONITOR->m_size));
}

APICALL EXPORT std::string PLUGIN_API_VERSION() {
    return HYPRLAND_API_VERSION;
}

APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE handle) {
    PHANDLE = handle;

    static auto P1 = Event::bus()->m_events.input.touch.down.listen(onTouchDown);
    static auto P2 = Event::bus()->m_events.input.touch.motion.listen(onTouchMotion);

    return {"thor-touch-cursor", "Warp cursor to finger on Thor touchscreens", "omarchy-thor", "0.2"};
}

APICALL EXPORT void PLUGIN_EXIT() {}
