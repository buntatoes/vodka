// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka Win32 GDI32 + USER32 GUI thunks inside libvodka_ntdll.so:
// Full window class registry, 128-slot ring-buffer Win32 message queue (PostMessage, SendMessage,
// GetMessage, PeekMessage, DispatchMessage), window geometry/focus/input state, and dynamic
// libvodkawayland.so native Wayland surface bridge with graceful headless fallback.

const std = @import("std");
const builtin = @import("builtin");
const path_mod = @import("path.zig");
const teb = @import("teb.zig");
const os_thunks = @import("os_thunks.zig");
const game_fixes = @import("game_fixes.zig");
const u32_types = @import("user32/types.zig");
const u32_lifecycle = @import("user32/lifecycle.zig");
const u32_cursor = @import("user32/cursor.zig");
const msg_queue = @import("user32/msg_queue.zig");
const display_probe = @import("host/display_probe.zig");
const x11_types = @import("host/x11_types.zig");
const window_icon = @import("host/window_icon.zig");

pub const PresentationMode = u32_types.PresentationMode;

const win64_cc: std.builtin.CallingConvention = if (builtin.cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;

const RTLD_NOW: c_int = 2;
const RTLD_GLOBAL: c_int = 0x100;
extern "c" fn dlopen(filename: ?[*:0]const u8, flags: c_int) ?*anyopaque;
extern "c" fn dlsym(handle: ?*anyopaque, symbol: [*:0]const u8) ?*anyopaque;
extern "c" fn getenv(name: [*:0]const u8) ?[*:0]const u8;
extern "c" fn open(pathname: [*:0]const u8, flags: c_int) c_int;
extern "c" fn read(fd: c_int, buf: [*]u8, count: usize) isize;
extern "c" fn close(fd: c_int) c_int;
extern "c" fn write(fd: c_int, buf: [*]const u8, count: usize) isize;
const Timespec = extern struct { tv_sec: i64, tv_nsec: i64 };
extern "c" fn clock_gettime(clk_id: c_int, tp: *Timespec) c_int;
extern "c" fn nanosleep(req: *const Timespec, rem: ?*Timespec) c_int;
fn nowTickMs() u32 {
    var ts = Timespec{ .tv_sec = 0, .tv_nsec = 0 };
    if (clock_gettime(os_thunks.POSIX_CLOCK_MONOTONIC, &ts) == 0) {
        const ms: u64 = @intCast(@max(ts.tv_sec, 0) * 1000 + @divTrunc(@max(ts.tv_nsec, 0), 1_000_000));
        return @truncate(ms);
    }
    return 1;
}
const PollFd = extern struct { fd: c_int, events: i16, revents: i16 };
extern "c" fn poll(fds: [*]PollFd, nfds: usize, timeout: c_int) c_int;
const POLLIN: i16 = 0x0001;

const WlCreateWinFn = *const fn (?[*:0]const u8, u32, u32) callconv(.c) u32;
const WlFillRectFn = *const fn (u32, i32, i32, i32, i32, u32) callconv(.c) i32;
const WlPresentFn = *const fn (u32) callconv(.c) i32;
const WlDestroyWinFn = *const fn (u32) callconv(.c) i32;

// Dynamic libwayland-client.so.0 ABI for live Vulkan VK_KHR_wayland_surface handles & wl_seat input
const WlDisplayConnectFn = *const fn (?[*:0]const u8) callconv(.c) ?*anyopaque;
const WlDisplayRoundtripFn = *const fn (?*anyopaque) callconv(.c) c_int;
const WlDisplayDispatchPendingFn = *const fn (?*anyopaque) callconv(.c) c_int;
const WlDisplayFlushFn = *const fn (?*anyopaque) callconv(.c) c_int;
const WlDisplayGetFdFn = *const fn (?*anyopaque) callconv(.c) c_int;
const WlDisplayPrepareReadFn = *const fn (?*anyopaque) callconv(.c) c_int;
const WlDisplayCancelReadFn = *const fn (?*anyopaque) callconv(.c) void;
const WlDisplayReadEventsFn = *const fn (?*anyopaque) callconv(.c) c_int;
const WlProxyAddListenerFn = *const fn (?*anyopaque, *const anyopaque, ?*anyopaque) callconv(.c) c_int;
const WlProxyDestroyFn = *const fn (?*anyopaque) callconv(.c) void;
const WlProxyMarshalCtor0Fn = *const fn (?*anyopaque, u32, *const anyopaque, ?*anyopaque) callconv(.c) ?*anyopaque;
const WlProxyMarshalCtorObjFn = *const fn (?*anyopaque, u32, *const anyopaque, ?*anyopaque, ?*anyopaque) callconv(.c) ?*anyopaque;
const WlProxyMarshalCtorLockFn = *const fn (?*anyopaque, u32, *const anyopaque, ?*anyopaque, ?*anyopaque, ?*anyopaque, ?*anyopaque, u32) callconv(.c) ?*anyopaque;
const WlProxyMarshalCtorBindFn = *const fn (?*anyopaque, u32, *const anyopaque, u32, u32, [*:0]const u8, u32, ?*anyopaque) callconv(.c) ?*anyopaque;
const WlProxyMarshal0Fn = *const fn (?*anyopaque, u32) callconv(.c) void;
const WlProxyMarshalU32Fn = *const fn (?*anyopaque, u32, u32) callconv(.c) void;
const WlProxyMarshalU32x2Fn = *const fn (?*anyopaque, u32, u32, u32) callconv(.c) void;
const WlProxyMarshalPtrFn = *const fn (?*anyopaque, u32, ?*anyopaque) callconv(.c) void;
const WlProxyMarshalStrFn = *const fn (?*anyopaque, u32, [*:0]const u8) callconv(.c) void;
const WlProxyMarshalI32x2Fn = *const fn (?*anyopaque, u32, i32, i32) callconv(.c) void;
const WlProxyMarshalSetCursorFn = *const fn (?*anyopaque, u32, u32, ?*anyopaque, i32, i32) callconv(.c) void;

const WlMessage = extern struct {
    name: [*:0]const u8,
    signature: [*:0]const u8,
    types: [*]?*const WlInterface,
};

const WlInterface = extern struct {
    name: [*:0]const u8,
    version: c_int,
    method_count: c_int,
    methods: ?[*]const WlMessage,
    event_count: c_int,
    events: ?[*]const WlMessage,
};

var g_wl_null_types = [_]?*const WlInterface{ null, null, null, null, null, null };
var g_xdg_get_surf_types = [_]?*const WlInterface{ &g_xdg_surface_interface, null };
var g_xdg_get_top_types = [_]?*const WlInterface{&g_xdg_toplevel_interface};
var g_wp_get_vp_types = [_]?*const WlInterface{ &g_wp_viewport_interface, null };
var g_wp_cursor_shape_get_ptr_types = [_]?*const WlInterface{ &g_wp_cursor_shape_device_interface, null };
var g_zwp_rel_ptr_get_types = [_]?*const WlInterface{ &g_zwp_relative_pointer_interface, null };
var g_zwp_lock_ptr_types = [_]?*const WlInterface{ &g_zwp_locked_pointer_interface, null, null, null, null };
var g_zwp_confine_ptr_types = [_]?*const WlInterface{ &g_zwp_confined_pointer_interface, null, null, null, null };

const g_wp_cursor_shape_manager_requests = [_]WlMessage{
    .{ .name = "destroy", .signature = "", .types = &g_wl_null_types },
    .{ .name = "get_pointer", .signature = "no", .types = &g_wp_cursor_shape_get_ptr_types },
    .{ .name = "get_tablet_tool_v2", .signature = "no", .types = &g_wl_null_types },
};
const g_wp_cursor_shape_manager_interface = WlInterface{
    .name = "wp_cursor_shape_manager_v1",
    .version = 1,
    .method_count = g_wp_cursor_shape_manager_requests.len,
    .methods = &g_wp_cursor_shape_manager_requests,
    .event_count = 0,
    .events = null,
};

const g_wp_cursor_shape_device_requests = [_]WlMessage{
    .{ .name = "destroy", .signature = "", .types = &g_wl_null_types },
    .{ .name = "set_shape", .signature = "uu", .types = &g_wl_null_types },
};
const g_wp_cursor_shape_device_interface = WlInterface{
    .name = "wp_cursor_shape_device_v1",
    .version = 1,
    .method_count = g_wp_cursor_shape_device_requests.len,
    .methods = &g_wp_cursor_shape_device_requests,
    .event_count = 0,
    .events = null,
};

const g_zwp_relative_pointer_manager_requests = [_]WlMessage{
    .{ .name = "destroy", .signature = "", .types = &g_wl_null_types },
    .{ .name = "get_relative_pointer", .signature = "no", .types = &g_zwp_rel_ptr_get_types },
};
const g_zwp_relative_pointer_manager_interface = WlInterface{
    .name = "zwp_relative_pointer_manager_v1",
    .version = 1,
    .method_count = g_zwp_relative_pointer_manager_requests.len,
    .methods = &g_zwp_relative_pointer_manager_requests,
    .event_count = 0,
    .events = null,
};

const g_zwp_relative_pointer_requests = [_]WlMessage{
    .{ .name = "destroy", .signature = "", .types = &g_wl_null_types },
};
const g_zwp_relative_pointer_events = [_]WlMessage{
    .{ .name = "relative_motion", .signature = "uuffff", .types = &g_wl_null_types },
};
const g_zwp_relative_pointer_interface = WlInterface{
    .name = "zwp_relative_pointer_v1",
    .version = 1,
    .method_count = g_zwp_relative_pointer_requests.len,
    .methods = &g_zwp_relative_pointer_requests,
    .event_count = g_zwp_relative_pointer_events.len,
    .events = &g_zwp_relative_pointer_events,
};

const g_zwp_pointer_constraints_requests = [_]WlMessage{
    .{ .name = "destroy", .signature = "", .types = &g_wl_null_types },
    .{ .name = "lock_pointer", .signature = "noo?ou", .types = &g_zwp_lock_ptr_types },
    .{ .name = "confine_pointer", .signature = "noo?ou", .types = &g_zwp_confine_ptr_types },
};
const g_zwp_pointer_constraints_interface = WlInterface{
    .name = "zwp_pointer_constraints_v1",
    .version = 1,
    .method_count = g_zwp_pointer_constraints_requests.len,
    .methods = &g_zwp_pointer_constraints_requests,
    .event_count = 0,
    .events = null,
};

const g_zwp_locked_pointer_requests = [_]WlMessage{
    .{ .name = "destroy", .signature = "", .types = &g_wl_null_types },
    .{ .name = "set_cursor_position_hint", .signature = "ff", .types = &g_wl_null_types },
    .{ .name = "set_region", .signature = "?o", .types = &g_wl_null_types },
};
const g_zwp_locked_pointer_events = [_]WlMessage{
    .{ .name = "locked", .signature = "", .types = &g_wl_null_types },
    .{ .name = "unlocked", .signature = "", .types = &g_wl_null_types },
};
const g_zwp_locked_pointer_interface = WlInterface{
    .name = "zwp_locked_pointer_v1",
    .version = 1,
    .method_count = g_zwp_locked_pointer_requests.len,
    .methods = &g_zwp_locked_pointer_requests,
    .event_count = g_zwp_locked_pointer_events.len,
    .events = &g_zwp_locked_pointer_events,
};

const g_zwp_confined_pointer_requests = [_]WlMessage{
    .{ .name = "destroy", .signature = "", .types = &g_wl_null_types },
    .{ .name = "set_region", .signature = "?o", .types = &g_wl_null_types },
};
const g_zwp_confined_pointer_events = [_]WlMessage{
    .{ .name = "confined", .signature = "", .types = &g_wl_null_types },
    .{ .name = "unconfined", .signature = "", .types = &g_wl_null_types },
};
const g_zwp_confined_pointer_interface = WlInterface{
    .name = "zwp_confined_pointer_v1",
    .version = 1,
    .method_count = g_zwp_confined_pointer_requests.len,
    .methods = &g_zwp_confined_pointer_requests,
    .event_count = g_zwp_confined_pointer_events.len,
    .events = &g_zwp_confined_pointer_events,
};

const ZwpRelativePointerListener = extern struct {
    relative_motion: *const fn (?*anyopaque, ?*anyopaque, u32, u32, i32, i32, i32, i32) callconv(.c) void,
};

const ZwpLockedPointerListener = extern struct {
    locked: *const fn (?*anyopaque, ?*anyopaque) callconv(.c) void,
    unlocked: *const fn (?*anyopaque, ?*anyopaque) callconv(.c) void,
};

const g_wp_viewporter_requests = [_]WlMessage{
    .{ .name = "destroy", .signature = "", .types = &g_wl_null_types },
    .{ .name = "get_viewport", .signature = "no", .types = &g_wp_get_vp_types },
};
const g_wp_viewporter_interface = WlInterface{
    .name = "wp_viewporter",
    .version = 1,
    .method_count = g_wp_viewporter_requests.len,
    .methods = &g_wp_viewporter_requests,
    .event_count = 0,
    .events = null,
};

const g_wp_viewport_requests = [_]WlMessage{
    .{ .name = "destroy", .signature = "", .types = &g_wl_null_types },
    .{ .name = "set_source", .signature = "ffff", .types = &g_wl_null_types },
    .{ .name = "set_destination", .signature = "ii", .types = &g_wl_null_types },
};
const g_wp_viewport_interface = WlInterface{
    .name = "wp_viewport",
    .version = 1,
    .method_count = g_wp_viewport_requests.len,
    .methods = &g_wp_viewport_requests,
    .event_count = 0,
    .events = null,
};

const g_xdg_wm_base_requests = [_]WlMessage{
    .{ .name = "destroy", .signature = "", .types = &g_wl_null_types },
    .{ .name = "create_positioner", .signature = "n", .types = &g_wl_null_types },
    .{ .name = "get_xdg_surface", .signature = "no", .types = &g_xdg_get_surf_types },
    .{ .name = "pong", .signature = "u", .types = &g_wl_null_types },
};
const g_xdg_wm_base_events = [_]WlMessage{
    .{ .name = "ping", .signature = "u", .types = &g_wl_null_types },
};
const g_xdg_wm_base_interface = WlInterface{
    .name = "xdg_wm_base",
    .version = 2,
    .method_count = g_xdg_wm_base_requests.len,
    .methods = &g_xdg_wm_base_requests,
    .event_count = g_xdg_wm_base_events.len,
    .events = &g_xdg_wm_base_events,
};

const g_xdg_surface_requests = [_]WlMessage{
    .{ .name = "destroy", .signature = "", .types = &g_wl_null_types },
    .{ .name = "get_toplevel", .signature = "n", .types = &g_xdg_get_top_types },
    .{ .name = "get_popup", .signature = "n?oo", .types = &g_wl_null_types },
    .{ .name = "set_window_geometry", .signature = "iiii", .types = &g_wl_null_types },
    .{ .name = "ack_configure", .signature = "u", .types = &g_wl_null_types },
};
const g_xdg_surface_events = [_]WlMessage{
    .{ .name = "configure", .signature = "u", .types = &g_wl_null_types },
};
const g_xdg_surface_interface = WlInterface{
    .name = "xdg_surface",
    .version = 2,
    .method_count = g_xdg_surface_requests.len,
    .methods = &g_xdg_surface_requests,
    .event_count = g_xdg_surface_events.len,
    .events = &g_xdg_surface_events,
};

const g_xdg_toplevel_requests = [_]WlMessage{
    .{ .name = "destroy", .signature = "", .types = &g_wl_null_types },
    .{ .name = "set_parent", .signature = "?o", .types = &g_wl_null_types },
    .{ .name = "set_title", .signature = "s", .types = &g_wl_null_types },
    .{ .name = "set_app_id", .signature = "s", .types = &g_wl_null_types },
    .{ .name = "show_window_menu", .signature = "ouii", .types = &g_wl_null_types },
    .{ .name = "move", .signature = "ou", .types = &g_wl_null_types },
    .{ .name = "resize", .signature = "ouu", .types = &g_wl_null_types },
    .{ .name = "set_max_size", .signature = "ii", .types = &g_wl_null_types },
    .{ .name = "set_min_size", .signature = "ii", .types = &g_wl_null_types },
    .{ .name = "set_maximized", .signature = "", .types = &g_wl_null_types },
    .{ .name = "unset_maximized", .signature = "", .types = &g_wl_null_types },
    .{ .name = "set_fullscreen", .signature = "?o", .types = &g_wl_null_types },
    .{ .name = "unset_fullscreen", .signature = "", .types = &g_wl_null_types },
    .{ .name = "set_minimized", .signature = "", .types = &g_wl_null_types },
};
const g_xdg_toplevel_events = [_]WlMessage{
    .{ .name = "configure", .signature = "iia", .types = &g_wl_null_types },
    .{ .name = "close", .signature = "", .types = &g_wl_null_types },
};
const g_xdg_toplevel_interface = WlInterface{
    .name = "xdg_toplevel",
    .version = 2,
    .method_count = g_xdg_toplevel_requests.len,
    .methods = &g_xdg_toplevel_requests,
    .event_count = g_xdg_toplevel_events.len,
    .events = &g_xdg_toplevel_events,
};

const XdgWmBaseListener = extern struct {
    ping: *const fn (?*anyopaque, ?*anyopaque, u32) callconv(.c) void,
};
const XdgSurfaceListener = extern struct {
    configure: *const fn (?*anyopaque, ?*anyopaque, u32) callconv(.c) void,
};
const XdgToplevelListener = extern struct {
    configure: *const fn (?*anyopaque, ?*anyopaque, i32, i32, ?*anyopaque) callconv(.c) void,
    close: *const fn (?*anyopaque, ?*anyopaque) callconv(.c) void,
};

const WlRegistryListener = extern struct {
    global: *const fn (?*anyopaque, ?*anyopaque, u32, [*:0]const u8, u32) callconv(.c) void,
    global_remove: *const fn (?*anyopaque, ?*anyopaque, u32) callconv(.c) void,
};

const WlSeatListener = extern struct {
    capabilities: *const fn (?*anyopaque, ?*anyopaque, u32) callconv(.c) void,
    name: *const fn (?*anyopaque, ?*anyopaque, [*:0]const u8) callconv(.c) void,
};

const WlPointerListener = extern struct {
    enter: *const fn (?*anyopaque, ?*anyopaque, u32, ?*anyopaque, i32, i32) callconv(.c) void,
    leave: *const fn (?*anyopaque, ?*anyopaque, u32, ?*anyopaque) callconv(.c) void,
    motion: *const fn (?*anyopaque, ?*anyopaque, u32, i32, i32) callconv(.c) void,
    button: *const fn (?*anyopaque, ?*anyopaque, u32, u32, u32, u32) callconv(.c) void,
    axis: *const fn (?*anyopaque, ?*anyopaque, u32, u32, i32) callconv(.c) void,
    frame: *const fn (?*anyopaque, ?*anyopaque) callconv(.c) void,
    axis_source: *const fn (?*anyopaque, ?*anyopaque, u32) callconv(.c) void,
    axis_stop: *const fn (?*anyopaque, ?*anyopaque, u32, u32) callconv(.c) void,
    axis_discrete: *const fn (?*anyopaque, ?*anyopaque, u32, i32) callconv(.c) void,
};

const WlKeyboardListener = extern struct {
    keymap: *const fn (?*anyopaque, ?*anyopaque, u32, c_int, u32) callconv(.c) void,
    enter: *const fn (?*anyopaque, ?*anyopaque, u32, ?*anyopaque, ?*anyopaque) callconv(.c) void,
    leave: *const fn (?*anyopaque, ?*anyopaque, u32, ?*anyopaque) callconv(.c) void,
    key: *const fn (?*anyopaque, ?*anyopaque, u32, u32, u32, u32) callconv(.c) void,
    modifiers: *const fn (?*anyopaque, ?*anyopaque, u32, u32, u32, u32, u32) callconv(.c) void,
    repeat_info: *const fn (?*anyopaque, ?*anyopaque, i32, i32) callconv(.c) void,
};

const WlOutputListener = extern struct {
    geometry: *const fn (?*anyopaque, ?*anyopaque, i32, i32, i32, i32, i32, [*:0]const u8, [*:0]const u8, i32) callconv(.c) void,
    mode: *const fn (?*anyopaque, ?*anyopaque, u32, i32, i32, i32) callconv(.c) void,
    done: *const fn (?*anyopaque, ?*anyopaque) callconv(.c) void,
    scale: *const fn (?*anyopaque, ?*anyopaque, i32) callconv(.c) void,
};

pub const WaylandSurfaceHandles = struct {
    wl_display: *anyopaque,
    wl_surface: *anyopaque,
    width: u32,
    height: u32,
};

pub const X11WindowHandles = struct {
    display: *anyopaque,
    window: u64,
    width: u32,
    height: u32,
};

// Dynamic libX11.so.6 / libXrandr.so.2 / libXi.so.6 ABI imported from host/x11_types.zig
const XSetWindowAttributes = x11_types.XSetWindowAttributes;
const XEventBuf = x11_types.XEventBuf;
const XColor = x11_types.XColor;
const X11_EVENT_MASK = x11_types.X11_EVENT_MASK;
const XInitThreadsFn = x11_types.XInitThreadsFn;
const XOpenDisplayFn = x11_types.XOpenDisplayFn;
const XDefaultScreenFn = x11_types.XDefaultScreenFn;
const XRootWindowFn = x11_types.XRootWindowFn;
const XDisplayDimFn = x11_types.XDisplayDimFn;
const XInternAtomFn = x11_types.XInternAtomFn;
const XCreateWindowFn = x11_types.XCreateWindowFn;
const XSelectInputFn = x11_types.XSelectInputFn;
const XStoreNameFn = x11_types.XStoreNameFn;
const XSetWMProtocolsFn = x11_types.XSetWMProtocolsFn;
const XChangePropertyFn = x11_types.XChangePropertyFn;
const XMapWindowFn = x11_types.XMapWindowFn;
const XUnmapWindowFn = x11_types.XUnmapWindowFn;
const XMoveWindowFn = x11_types.XMoveWindowFn;
const XResizeWindowFn = x11_types.XResizeWindowFn;
const XTranslateCoordinatesFn = x11_types.XTranslateCoordinatesFn;
const XSendEventFn = x11_types.XSendEventFn;
const XFlushFn = x11_types.XFlushFn;
const XPendingFn = x11_types.XPendingFn;
const XNextEventFn = x11_types.XNextEventFn;
const XCreateBitmapFromDataFn = x11_types.XCreateBitmapFromDataFn;
const XCreatePixmapCursorFn = x11_types.XCreatePixmapCursorFn;
const XCreateFontCursorFn = x11_types.XCreateFontCursorFn;
const XFreeCursorFn = x11_types.XFreeCursorFn;
const XDefineCursorFn = x11_types.XDefineCursorFn;
const XUndefineCursorFn = x11_types.XUndefineCursorFn;
const XFreePixmapFn = x11_types.XFreePixmapFn;
const XGetAtomNameFn = x11_types.XGetAtomNameFn;
const XFreeFn = x11_types.XFreeFn;
const XGetGeometryFn = x11_types.XGetGeometryFn;
const XQueryPointerFn = x11_types.XQueryPointerFn;
const XWarpPointerFn = x11_types.XWarpPointerFn;
const XGrabPointerFn = x11_types.XGrabPointerFn;
const XUngrabPointerFn = x11_types.XUngrabPointerFn;
const XChangeActivePointerGrabFn = x11_types.XChangeActivePointerGrabFn;
const XcursorImage = x11_types.XcursorImage;
const XcursorImageCreateFn = x11_types.XcursorImageCreateFn;
const XcursorImageLoadCursorFn = x11_types.XcursorImageLoadCursorFn;
const XcursorImageDestroyFn = x11_types.XcursorImageDestroyFn;
const XQueryExtensionFn = x11_types.XQueryExtensionFn;
const XGetEventDataFn = x11_types.XGetEventDataFn;
const XFreeEventDataFn = x11_types.XFreeEventDataFn;
const XGenericEventCookie = x11_types.XGenericEventCookie;
const XIEventMask = x11_types.XIEventMask;
const XIValuatorState = x11_types.XIValuatorState;
const XIRawEvent = x11_types.XIRawEvent;
const XIQueryVersionFn = x11_types.XIQueryVersionFn;
const XISelectEventsFn = x11_types.XISelectEventsFn;
const XRRMonitorInfo = x11_types.XRRMonitorInfo;
const XRRGetMonitorsFn = x11_types.XRRGetMonitorsFn;
const XRRFreeMonitorsFn = x11_types.XRRFreeMonitorsFn;
const XRRGetScreenInfoFn = x11_types.XRRGetScreenInfoFn;
const XRRConfigCurrentRateFn = x11_types.XRRConfigCurrentRateFn;
const XRRFreeScreenConfigInfoFn = x11_types.XRRFreeScreenConfigInfoFn;
const xevReadI32 = x11_types.xevReadI32;
const xevReadU32 = x11_types.xevReadU32;
const xevReadU64 = x11_types.xevReadU64;
const xevReadI64 = x11_types.xevReadI64;

pub const X11MonitorEntry = struct {
    x: i32 = 0,
    y: i32 = 0,
    x11_w: u32 = 1920,
    x11_h: u32 = 1080,
    phys_w: u32 = 1920,
    phys_h: u32 = 1080,
    primary: bool = false,
};

pub const MonitorDesc = struct {
    index: usize = 0,
    x: i32 = 0,
    y: i32 = 0,
    w: u32 = 1920,
    h: u32 = 1080,
    hz: u32 = 60,
    primary: bool = true,
    x11_x: i32 = 0,
    x11_y: i32 = 0,
    x11_w: u32 = 1920,
    x11_h: u32 = 1080,
};

const MonitorModeOverride = struct {
    active: bool = false,
    w: u32 = 0,
    h: u32 = 0,
    hz: u32 = 0,
};

var g_monitor_overrides: [8]MonitorModeOverride = @splat(.{});
var g_test_monitors: [8]X11MonitorEntry = @splat(.{});
var g_test_monitor_count: usize = 0;

pub fn setTestMonitors(mons: []const X11MonitorEntry) void {
    const n = @min(mons.len, g_test_monitors.len);
    for (0..n) |i| g_test_monitors[i] = mons[i];
    g_test_monitor_count = n;
    g_monitor_overrides = @splat(.{});
}

pub fn clearTestMonitors() void {
    g_test_monitor_count = 0;
    g_monitor_overrides = @splat(.{});
}

const X11ClientState = struct {
    probed: bool = false,
    available: bool = false,
    display: ?*anyopaque = null,
    screen: c_int = 0,
    root: u64 = 0,
    primary_x: i32 = 0,
    primary_y: i32 = 0,
    primary_width: u32 = 1920,
    primary_height: u32 = 1080,
    max_width: u32 = 1920,
    max_height: u32 = 1080,
    primary_refresh_hz: u32 = 0,
    monitors: [8]X11MonitorEntry = @splat(.{}),
    monitor_count: usize = 0,
    cursor_monitor_idx: usize = 0,
    wm_delete_window: u64 = 0,
    net_wm_state: u64 = 0,
    net_wm_state_fullscreen: u64 = 0,
    wm_protocols: u64 = 0,
    net_wm_icon: u64 = 0,
    net_wm_name: u64 = 0,
    net_wm_pid: u64 = 0,
    utf8_string: u64 = 0,
    fn_create_window: ?XCreateWindowFn = null,
    fn_select_input: ?XSelectInputFn = null,
    fn_store_name: ?XStoreNameFn = null,
    fn_set_wm_protocols: ?XSetWMProtocolsFn = null,
    fn_change_property: ?XChangePropertyFn = null,
    fn_map_window: ?XMapWindowFn = null,
    fn_unmap_window: ?XUnmapWindowFn = null,
    fn_move_window: ?XMoveWindowFn = null,
    fn_resize_window: ?XResizeWindowFn = null,
    fn_translate_coords: ?XTranslateCoordinatesFn = null,
    fn_send_event: ?XSendEventFn = null,
    fn_flush: ?XFlushFn = null,
    fn_pending: ?XPendingFn = null,
    fn_next_event: ?XNextEventFn = null,
    fn_create_bitmap_from_data: ?XCreateBitmapFromDataFn = null,
    fn_create_pixmap_cursor: ?XCreatePixmapCursorFn = null,
    fn_create_font_cursor: ?XCreateFontCursorFn = null,
    fn_free_cursor: ?XFreeCursorFn = null,
    fn_define_cursor: ?XDefineCursorFn = null,
    fn_undefine_cursor: ?XUndefineCursorFn = null,
    fn_free_pixmap: ?XFreePixmapFn = null,
    fn_get_geometry: ?XGetGeometryFn = null,
    fn_query_pointer: ?XQueryPointerFn = null,
    fn_warp_pointer: ?XWarpPointerFn = null,
    fn_grab_pointer: ?XGrabPointerFn = null,
    fn_ungrab_pointer: ?XUngrabPointerFn = null,
    fn_change_active_pointer_grab: ?XChangeActivePointerGrabFn = null,
    fn_xcursor_create: ?XcursorImageCreateFn = null,
    fn_xcursor_load: ?XcursorImageLoadCursorFn = null,
    fn_xcursor_destroy: ?XcursorImageDestroyFn = null,
    fn_get_event_data: ?XGetEventDataFn = null,
    fn_free_event_data: ?XFreeEventDataFn = null,
    xi_opcode: c_int = 0,
    xi_raw_active: bool = false,
    xi_rem_x: f64 = 0.0,
    xi_rem_y: f64 = 0.0,
    blank_cursor: u64 = 0,
    font_cursors: [16]u64 = @splat(0),
    pointer_grabbed: bool = false,
    pointer_grab_hidden: bool = false,
    pointer_grab_cursor: u64 = 0,
    pointer_inside: bool = false,
    grab_window: u64 = 0,
    last_raw_x: i32 = 0,
    last_raw_y: i32 = 0,
    has_last_raw: bool = false,
    warp_pending: bool = false,
    warp_x: i32 = 0,
    warp_y: i32 = 0,
    warp_time_ms: u32 = 0,
    warp_miss_count: u8 = 0,
    last_set_cursor_pos_ms: u32 = 0,
    warp_burst_count: u8 = 0,
    last_motion_ms: u32 = 0,
};

var g_x11 = X11ClientState{};

const WlClientState = struct {
    probed: bool = false,
    available: bool = false,
    display: ?*anyopaque = null,
    registry: ?*anyopaque = null,
    compositor: ?*anyopaque = null,
    xdg_wm_base: ?*anyopaque = null,
    viewporter: ?*anyopaque = null,
    cursor_shape_mgr: ?*anyopaque = null,
    cursor_shape_dev: ?*anyopaque = null,
    rel_pointer_mgr: ?*anyopaque = null,
    rel_pointer: ?*anyopaque = null,
    pointer_constraints: ?*anyopaque = null,
    locked_pointer: ?*anyopaque = null,
    locked_surface: ?*anyopaque = null,
    pointer_locked: bool = false,
    pointer_is_confined_only: bool = false,
    rel_rem_x: f64 = 0.0,
    rel_rem_y: f64 = 0.0,
    has_drm_syncobj: bool = false,
    has_tearing_control: bool = false,
    seat: ?*anyopaque = null,
    pointer: ?*anyopaque = null,
    keyboard: ?*anyopaque = null,
    pointer_enter_serial: u32 = 0,
    fn_roundtrip: ?WlDisplayRoundtripFn = null,
    fn_dispatch_pending: ?WlDisplayDispatchPendingFn = null,
    fn_flush: ?WlDisplayFlushFn = null,
    fn_get_fd: ?WlDisplayGetFdFn = null,
    fn_prepare_read: ?WlDisplayPrepareReadFn = null,
    fn_cancel_read: ?WlDisplayCancelReadFn = null,
    fn_read_events: ?WlDisplayReadEventsFn = null,
    fn_add_listener: ?WlProxyAddListenerFn = null,
    fn_proxy_destroy: ?WlProxyDestroyFn = null,
    fn_marshal_ctor0: ?WlProxyMarshalCtor0Fn = null,
    fn_marshal_ctor_obj: ?WlProxyMarshalCtorObjFn = null,
    fn_marshal_ctor_lock: ?WlProxyMarshalCtorLockFn = null,
    fn_marshal_bind: ?WlProxyMarshalCtorBindFn = null,
    fn_marshal0: ?WlProxyMarshal0Fn = null,
    fn_marshal_u32: ?WlProxyMarshalU32Fn = null,
    fn_marshal_u32x2: ?WlProxyMarshalU32x2Fn = null,
    fn_marshal_ptr: ?WlProxyMarshalPtrFn = null,
    fn_marshal_str: ?WlProxyMarshalStrFn = null,
    fn_marshal_i32x2: ?WlProxyMarshalI32x2Fn = null,
    fn_marshal_set_cursor: ?WlProxyMarshalSetCursorFn = null,
    iface_registry: ?*const anyopaque = null,
    iface_compositor: ?*const anyopaque = null,
    iface_surface: ?*const anyopaque = null,
    iface_seat: ?*const anyopaque = null,
    iface_pointer: ?*const anyopaque = null,
    iface_keyboard: ?*const anyopaque = null,
    iface_output: ?*const anyopaque = null,
    primary_width: u32 = 1920,
    primary_height: u32 = 1080,
    primary_refresh_hz: u32 = 0,
    monitors: [8]X11MonitorEntry = @splat(.{}),
    monitor_count: usize = 0,
};

pub const WaylandOpenGlResizeCb = *const fn (hwnd: usize, w: i32, h: i32) void;
var g_wl_opengl_resize_cb: ?WaylandOpenGlResizeCb = null;

pub fn registerWaylandOpenGlResizeCallback(cb: ?WaylandOpenGlResizeCb) void {
    g_wl_opengl_resize_cb = cb;
}

var g_wl_client = WlClientState{};
var g_wl_pump_lock: std.atomic.Value(u32) = std.atomic.Value(u32).init(0);
var g_raw_lock: std.atomic.Value(u32) = std.atomic.Value(u32).init(0);
var g_input_trace_checked: bool = false;
var g_input_trace_on: bool = false;
pub fn inputTraceEnabled() bool {
    if (!g_input_trace_checked) {
        g_input_trace_checked = true;
        if (getenv("VODKA_INPUT_TRACE")) |v| {
            g_input_trace_on = v[0] != 0 and v[0] != '0';
        }
    }
    return g_input_trace_on;
}
pub fn inputTrace(comptime fmt: []const u8, args: anytype) void {
    if (!inputTraceEnabled()) return;
    var buf: [256]u8 = undefined;
    const s = std.fmt.bufPrint(&buf, fmt, args) catch return;
    _ = write(2, s.ptr, s.len);
}
var g_key_state: [256]u8 = @splat(0);
var g_key_pressed_since: [256]u8 = @splat(0);
var g_di_mouse_total_x: std.atomic.Value(i64) = std.atomic.Value(i64).init(0);
var g_di_mouse_total_y: std.atomic.Value(i64) = std.atomic.Value(i64).init(0);
var g_di_mouse_total_z: std.atomic.Value(i64) = std.atomic.Value(i64).init(0);
var g_di_mouse_acquired: bool = false;
var g_di_mouse_exclusive: bool = false;
var g_mouse_buttons_mask: usize = 0;

pub const DirectInputMouseSnapshot = struct {
    total_x: i64,
    total_y: i64,
    total_z: i64,
    abs_x: i32,
    abs_y: i32,
    buttons: [8]u8,
};

pub fn copyKeyStateSnapshot(out: *[256]u8) void {
    @memcpy(out, &g_key_state);
}

pub fn readDirectInputMouseSnapshot() DirectInputMouseSnapshot {
    var btns: [8]u8 = @splat(0);
    btns[0] = g_key_state[0x01] & 0x80; // VK_LBUTTON
    btns[1] = g_key_state[0x02] & 0x80; // VK_RBUTTON
    btns[2] = g_key_state[0x04] & 0x80; // VK_MBUTTON
    btns[3] = g_key_state[0x05] & 0x80; // VK_XBUTTON1
    btns[4] = g_key_state[0x06] & 0x80; // VK_XBUTTON2
    return .{
        .total_x = g_di_mouse_total_x.load(.acquire),
        .total_y = g_di_mouse_total_y.load(.acquire),
        .total_z = g_di_mouse_total_z.load(.acquire),
        .abs_x = g_cursor_x,
        .abs_y = g_cursor_y,
        .buttons = btns,
    };
}

pub fn setDirectInputMouseState(acquired: bool, exclusive: bool) void {
    if (g_di_mouse_acquired == acquired and g_di_mouse_exclusive == exclusive) return;
    g_di_mouse_acquired = acquired;
    g_di_mouse_exclusive = exclusive;
    if (!builtin.is_test) updateX11PointerGrab();
}

pub fn setKeyStateForTest(vk: u8, down: bool) void {
    g_key_state[vk] = if (down) 0x80 else 0x00;
    if (down) g_key_pressed_since[vk] = 1;
}

pub fn injectMouseDeltaForTest(dx: i32, dy: i32, dz: i32) void {
    if (dx != 0) _ = g_di_mouse_total_x.fetchAdd(dx, .acq_rel);
    if (dy != 0) _ = g_di_mouse_total_y.fetchAdd(dy, .acq_rel);
    if (dz != 0) _ = g_di_mouse_total_z.fetchAdd(dz, .acq_rel);
}
var g_pointer_hwnd: usize = 0;
var g_shift_down: bool = false;
var g_mouse_in_pointer: bool = false;
var g_pointer_frame_id: u32 = 1;
var g_last_pointer_flags: u32 = 0x00022002; // UPDATE | PRIMARY | INRANGE
var g_last_button_change: i32 = 0;

pub const MOUSE_POINTER_ID: u32 = 1;

pub const PointerInfo = extern struct {
    pointerType: u32 = 4, // PT_MOUSE
    pointerId: u32 = MOUSE_POINTER_ID,
    frameId: u32 = 0,
    pointerFlags: u32 = 0,
    sourceDevice: usize = 0x10001,
    hwndTarget: usize = 0,
    ptPixelLocation: Point = .{ .x = 0, .y = 0 },
    ptHimetricLocation: Point = .{ .x = 0, .y = 0 },
    ptPixelLocationRaw: Point = .{ .x = 0, .y = 0 },
    ptHimetricLocationRaw: Point = .{ .x = 0, .y = 0 },
    dwTime: u32 = 0,
    historyCount: u32 = 1,
    inputData: i32 = 0,
    dwKeyStates: u32 = 0,
    performanceCount: u64 = 0,
    buttonChangeType: i32 = 0,
    _pad: u32 = 0,
};

comptime {
    if (@sizeOf(PointerInfo) != 96) @compileError("Win64 POINTER_INFO must be 96 bytes");
}

pub fn setMouseInPointerEnabled(enabled: bool) void {
    g_mouse_in_pointer = enabled;
}

pub fn isMouseInPointerEnabled() bool {
    return g_mouse_in_pointer;
}

fn pointerMsgFlags() u16 {
    var flags: u16 = 0x2002; // POINTER_MESSAGE_FLAG_PRIMARY | POINTER_MESSAGE_FLAG_INRANGE
    if ((g_mouse_buttons_mask & 0x0001) != 0) flags |= 0x0014; // FIRSTBUTTON | INCONTACT
    if ((g_mouse_buttons_mask & 0x0002) != 0) flags |= 0x0024; // SECONDBUTTON | INCONTACT
    if ((g_mouse_buttons_mask & 0x0010) != 0) flags |= 0x0044; // THIRDBUTTON | INCONTACT
    if ((g_mouse_buttons_mask & 0x0020) != 0) flags |= 0x0084; // FOURTHBUTTON | INCONTACT
    if ((g_mouse_buttons_mask & 0x0040) != 0) flags |= 0x0104; // FIFTHBUTTON | INCONTACT
    return flags;
}

fn packPointerWParam(msg_flags: u16) usize {
    return (@as(usize, msg_flags) << 16) | MOUSE_POINTER_ID;
}

pub fn getPointerInfo(pointer_id: u32, out_opt: ?*PointerInfo) i32 {
    const out = out_opt orelse return 0;
    const hwnd = if (g_pointer_hwnd != 0) g_pointer_hwnd else findHwndByWlSurface(null);
    const sp = cursorScreenPos(hwnd);
    out.* = .{
        .pointerType = 4, // PT_MOUSE
        .pointerId = if (pointer_id != 0) pointer_id else MOUSE_POINTER_ID,
        .frameId = g_pointer_frame_id,
        .pointerFlags = g_last_pointer_flags,
        .sourceDevice = 0x10001,
        .hwndTarget = hwnd,
        .ptPixelLocation = sp,
        .ptHimetricLocation = .{ .x = sp.x * 26, .y = sp.y * 26 },
        .ptPixelLocationRaw = sp,
        .ptHimetricLocationRaw = .{ .x = sp.x * 26, .y = sp.y * 26 },
        .dwTime = nowTickMs(),
        .historyCount = 1,
        .inputData = 0,
        .dwKeyStates = @truncate(g_mouse_buttons_mask),
        .performanceCount = nowTickMs(),
        .buttonChangeType = g_last_button_change,
    };
    return 1;
}

fn mapWaylandPointerCoords(hwnd: usize, sx: i32, sy: i32) Point {
    const lx = sx >> 8;
    const ly = sy >> 8;
    if (findWin(hwnd)) |rec| {
        if (rec.wl_viewport_active and rec.wl_logical_w > 0 and rec.wl_logical_h > 0 and
            (rec.wl_logical_w != rec.width or rec.wl_logical_h != rec.height))
        {
            const mx: i32 = @intCast(@divTrunc(@as(i64, lx) * @as(i64, rec.width), @as(i64, rec.wl_logical_w)));
            const my: i32 = @intCast(@divTrunc(@as(i64, ly) * @as(i64, rec.height), @as(i64, rec.wl_logical_h)));
            return .{ .x = std.math.clamp(mx, 0, @max(rec.width - 1, 0)), .y = std.math.clamp(my, 0, @max(rec.height - 1, 0)) };
        }
    }
    return .{ .x = lx, .y = ly };
}

fn cursorScreenPos(hwnd: usize) Point {
    const target = if (hwnd != 0) hwnd else findHwndByWlSurface(null);
    if (findWin(target)) |rec| {
        return .{ .x = rec.x + g_cursor_x, .y = rec.y + g_cursor_y };
    }
    return .{ .x = g_cursor_x, .y = g_cursor_y };
}

var g_app_active: bool = true;
var g_cursor_show_count: i32 = 0;
var g_clip_active: bool = false;
var g_clip_rect: Rect = .{ .left = 0, .top = 0, .right = 0, .bottom = 0 };
var g_raw_mouse_registered: bool = false;
var g_raw_mouse_target: usize = 0;
var g_raw_mouse_nolegacy: bool = false;
var g_raw_kbd_registered: bool = false;
var g_raw_kbd_target: usize = 0;

pub fn registerRawInputDevice(usage_page: u16, usage: u16, flags: u32, target: usize) void {
    const RIDEV_REMOVE: u32 = 0x00000001;
    const RIDEV_NOLEGACY: u32 = 0x00000030;
    if (usage_page != 1) return; // Generic Desktop Controls
    const removing = (flags & RIDEV_REMOVE) != 0;
    if (usage == 2) { // Mouse
        if (removing) {
            g_raw_mouse_registered = false;
            g_raw_mouse_target = 0;
            g_raw_mouse_nolegacy = false;
        } else {
            g_raw_mouse_registered = true;
            g_raw_mouse_target = target;
            g_raw_mouse_nolegacy = (flags & RIDEV_NOLEGACY) == RIDEV_NOLEGACY;
        }
        updateX11PointerGrab();
    } else if (usage == 6) { // Keyboard
        if (removing) {
            g_raw_kbd_registered = false;
            g_raw_kbd_target = 0;
        } else {
            g_raw_kbd_registered = true;
            g_raw_kbd_target = target;
        }
    }
}

pub fn shouldConfinePointer() bool {
    const cw: i32 = if (g_clip_active) (g_clip_rect.right - g_clip_rect.left) else 0;
    const ch: i32 = if (g_clip_active) (g_clip_rect.bottom - g_clip_rect.top) else 0;
    const cursor_vis = isCursorVisible();
    const active_warp_loop = g_x11.warp_burst_count >= 2 and
        g_x11.last_set_cursor_pos_ms != 0 and
        (nowTickMs() -% g_x11.last_set_cursor_pos_ms) <= 500;

    const core_decision: bool = if (!g_app_active) false else switch (game_fixes.activePolicy().pointer_lock_policy) {
        .disabled => false,
        .clip_or_raw => g_clip_active or (!cursor_vis and g_raw_mouse_registered),
        .smart_fps_confinement => blk: {
            if (g_clip_active or g_di_mouse_exclusive) break :blk true;
            if (!cursor_vis and (g_raw_mouse_registered or g_di_mouse_acquired or active_warp_loop)) break :blk true;
            break :blk false;
        },
    };
    const info = game_fixes.PointerConfineInfo{
        .app_active = g_app_active,
        .cursor_visible = cursor_vis,
        .clip_active = g_clip_active,
        .clip_width = cw,
        .clip_height = ch,
        .raw_mouse_registered = g_raw_mouse_registered,
        .raw_mouse_nolegacy = g_raw_mouse_nolegacy,
        .active_warp_loop = active_warp_loop,
        .core_decision = core_decision,
    };
    return game_fixes.onPointerConfine(&info);
}

fn shouldConfineX11Pointer() bool {
    return g_x11.available and shouldConfinePointer();
}

fn releaseX11PointerGrab() void {
    if (!g_x11.pointer_grabbed) return;
    if (g_x11.display) |disp| {
        if (g_x11.fn_ungrab_pointer) |ug| _ = ug(disp, 0); // CurrentTime
        if (g_x11.fn_flush) |fl| _ = fl(disp);
    }
    g_x11.pointer_grabbed = false;
    g_x11.pointer_grab_hidden = false;
    g_x11.pointer_grab_cursor = 0;
    g_x11.grab_window = 0;
}

fn releaseWaylandPointerLock() void {
    if (g_wl_client.locked_pointer) |lp| {
        if (g_wl_client.fn_marshal0) |m0| m0(lp, 0); // zwp_locked_pointer_v1 / zwp_confined_pointer_v1.destroy
        if (g_wl_client.fn_proxy_destroy) |pd| pd(lp);
        g_wl_client.locked_pointer = null;
        g_wl_client.locked_surface = null;
        g_wl_client.pointer_locked = false;
        g_wl_client.pointer_is_confined_only = false;
        if (g_wl_client.display) |d| {
            if (g_wl_client.fn_flush) |fl| _ = fl(d);
        }
    }
}

fn shouldLockWaylandPointer() bool {
    if (!isCursorVisible()) return true;
    if (g_clip_active) {
        const cw = g_clip_rect.right - g_clip_rect.left;
        const ch = g_clip_rect.bottom - g_clip_rect.top;
        if (cw > 0 and ch > 0 and cw <= 8 and ch <= 8) return true;
    }
    return false;
}

fn wlLockedCb(_: ?*anyopaque, _: ?*anyopaque) callconv(.c) void {
    g_wl_client.pointer_locked = true;
}
fn wlUnlockedCb(_: ?*anyopaque, _: ?*anyopaque) callconv(.c) void {
    g_wl_client.pointer_locked = false;
}
const g_zwp_locked_pointer_listener = ZwpLockedPointerListener{
    .locked = wlLockedCb,
    .unlocked = wlUnlockedCb,
};

fn updateWaylandPointerLock() void {
    if (!g_wl_client.available) return;
    if (!shouldConfinePointer()) {
        releaseWaylandPointerLock();
        return;
    }
    const constraints = g_wl_client.pointer_constraints orelse return;
    const ptr = g_wl_client.pointer orelse return;
    const ctor_lock = g_wl_client.fn_marshal_ctor_lock orelse return;
    const hwnd = findBestActiveHwnd();
    const rec = findWin(hwnd) orelse return;
    const surf = rec.wl_client_surface orelse return;
    const want_confine_only = !shouldLockWaylandPointer();
    if (g_wl_client.locked_pointer != null and
        g_wl_client.locked_surface == surf and
        g_wl_client.pointer_is_confined_only == want_confine_only) return;
    releaseWaylandPointerLock();
    // zwp_pointer_constraints_v1: lock_pointer (opcode 1) for hidden/FPS lock,
    // confine_pointer (opcode 2) for visible ClipCursor confinement; lifetime = PERSISTENT (2).
    const opcode: u32 = if (want_confine_only) 2 else 1;
    const iface = if (want_confine_only) &g_zwp_confined_pointer_interface else &g_zwp_locked_pointer_interface;
    const lp = ctor_lock(constraints, opcode, iface, null, surf, ptr, null, 2);
    if (lp != null) {
        g_wl_client.locked_pointer = lp;
        g_wl_client.locked_surface = surf;
        g_wl_client.pointer_is_confined_only = want_confine_only;
        if (g_wl_client.fn_add_listener) |al| _ = al(lp, &g_zwp_locked_pointer_listener, null);
        if (g_wl_client.display) |d| {
            if (g_wl_client.fn_flush) |fl| _ = fl(d);
        }
    }
}

fn updateX11PointerGrab() void {
    updateWaylandPointerLock();
    if (!g_x11.available) return;
    if (!shouldConfineX11Pointer()) {
        releaseX11PointerGrab();
        return;
    }
    const disp = g_x11.display orelse return;
    const grab_fn = g_x11.fn_grab_pointer orelse return;
    const hwnd = findBestActiveHwnd();
    const rec = findWin(hwnd) orelse return;
    if (rec.x11_window == 0) return;
    const want_hidden = !isCursorVisible();
    const grab_cursor: u64 = resolveX11CursorForCurrent();
    if (g_x11.pointer_grabbed and g_x11.grab_window == rec.x11_window) {
        if (g_x11.pointer_grab_hidden == want_hidden and g_x11.pointer_grab_cursor == grab_cursor) return;
        if (g_x11.fn_change_active_pointer_grab) |capg| {
            const mask: c_uint = 0x004C; // ButtonPressMask | ButtonReleaseMask | PointerMotionMask
            _ = capg(disp, mask, grab_cursor, 0);
            g_x11.pointer_grab_hidden = want_hidden;
            g_x11.pointer_grab_cursor = grab_cursor;
            if (g_x11.fn_flush) |fl| _ = fl(disp);
            return;
        }
    }
    if (g_x11.pointer_grabbed) releaseX11PointerGrab();
    const mask: c_uint = 0x004C; // ButtonPressMask | ButtonReleaseMask | PointerMotionMask
    const rc = grab_fn(disp, rec.x11_window, 1, mask, 1, 1, rec.x11_window, grab_cursor, 0);
    if (rc == 0) { // GrabSuccess
        g_x11.pointer_grabbed = true;
        g_x11.pointer_grab_hidden = want_hidden;
        g_x11.pointer_grab_cursor = grab_cursor;
        g_x11.grab_window = rec.x11_window;
        if (g_x11.fn_flush) |fl| _ = fl(disp);
    }
}

fn dispatchOpenGlResizeNow(rec: *WindowRecord) void {
    if (!rec.pending_opengl_resize) return;
    rec.pending_opengl_resize = false;
    const lp: isize = @intCast((@as(usize, @intCast(rec.height & 0xFFFF)) << 16) | @as(usize, @intCast(rec.width & 0xFFFF)));
    if (rec.wndproc != 0) {
        const bd = windowBorderDelta(rec.style, rec.ex_style);
        var wp = u32_types.WindowPos{
            .hwnd = rec.hwnd,
            .hwndInsertAfter = 0,
            .x = rec.x - bd.left,
            .y = rec.y - bd.top,
            .cx = rec.width + bd.left + bd.right,
            .cy = rec.height + bd.top + bd.bottom,
            .flags = 0x0014, // SWP_NOZORDER | SWP_NOACTIVATE (SWP_NOSIZE intentionally clear so SDL2 resizes!)
        };
        rec.wm_size_from_defproc = false;
        const Fn = *const fn (usize, u32, usize, isize) callconv(win64_cc) isize;
        const f: Fn = @ptrFromInt(rec.wndproc);
        _ = f(rec.hwnd, WM_WINDOWPOSCHANGED, 0, @bitCast(@intFromPtr(&wp)));
        if (!rec.wm_size_from_defproc) {
            _ = f(rec.hwnd, WM_SIZE, 0, lp);
        }
        return;
    }
    _ = pushMessage(.{ .hwnd = rec.hwnd, .message = WM_SIZE, ._pad0 = 0, .wParam = 0, .lParam = lp, .time = nowTickMs(), .pt_x = 0, .pt_y = 0, .lPrivate = 0 });
}

fn flushPendingOpenGlResizesForCurrentThread() void {
    const cur_tid = os_thunks.thunkGetCurrentThreadId();
    const is_main = os_thunks.isMainThread();
    for (&g_windows) |*rec| {
        if (rec.hwnd != 0 and rec.pending_opengl_resize) {
            if (is_main or rec.creator_tid == 0 or rec.creator_tid == cur_tid) {
                dispatchOpenGlResizeNow(rec);
            }
        }
    }
}

fn syncOpenGlDrawableSize(rec: *WindowRecord) void {
    if (rec.presentation_mode != .opengl_drawable) return;
    if (rec.x11_w <= 0 or rec.x11_h <= 0) return;
    if (rec.x11_w == rec.width and rec.x11_h == rec.height) return;
    rec.width = rec.x11_w;
    rec.height = rec.x11_h;
    rec.pending_opengl_resize = true;
    const cur_tid = os_thunks.thunkGetCurrentThreadId();
    if (os_thunks.isMainThread() or rec.creator_tid == 0 or rec.creator_tid == cur_tid) {
        dispatchOpenGlResizeNow(rec);
    }
}

fn syncX11WindowGeometry(hwnd: usize) void {
    const rec = findWin(hwnd) orelse return;
    if (rec.x11_window == 0) return;
    if (g_x11.available) {
        if (g_x11.display) |disp| {
            if (g_x11.fn_get_geometry) |get_geom| {
                var root_ret: u64 = 0;
                var rx: c_int = 0;
                var ry: c_int = 0;
                var rw: c_uint = 0;
                var rh: c_uint = 0;
                var bw: c_uint = 0;
                var depth: c_uint = 0;
                if (get_geom(disp, rec.x11_window, &root_ret, &rx, &ry, &rw, &rh, &bw, &depth) != 0 and rw > 0 and rh > 0) {
                    rec.x11_w = @intCast(rw);
                    rec.x11_h = @intCast(rh);
                    rec.x11_configured = true;
                }
            }
            if (g_x11.fn_translate_coords) |tc| {
                var root_x: c_int = 0;
                var root_y: c_int = 0;
                var child: u64 = 0;
                if (tc(disp, rec.x11_window, g_x11.root, 0, 0, &root_x, &root_y, &child) != 0) {
                    rec.x11_x = root_x;
                    rec.x11_y = root_y;
                    const cx = root_x + @divTrunc(@max(rec.x11_w, 1), 2);
                    const cy = root_y + @divTrunc(@max(rec.x11_h, 1), 2);
                    rec.monitor_idx = findMonitorIndexForX11Point(cx, cy);
                }
            }
        }
    }
    syncOpenGlDrawableSize(rec);
}

const MAX_CUSTOM_CURSORS: usize = 64;
const CustomCursorSlot = struct {
    in_use: bool = false,
    is_blank: bool = false,
    width: u32 = 0,
    height: u32 = 0,
    xhot: u32 = 0,
    yhot: u32 = 0,
    pixels: []u32 = &.{},
    x11_cursor: u64 = 0,
};
var g_custom_cursors: [MAX_CUSTOM_CURSORS]CustomCursorSlot = @splat(.{});

fn findCustomCursor(h: usize) ?*CustomCursorSlot {
    if (h < u32_cursor.HCURSOR_CUSTOM_BASE) return null;
    const idx = h - u32_cursor.HCURSOR_CUSTOM_BASE;
    if (idx >= MAX_CUSTOM_CURSORS) return null;
    if (!g_custom_cursors[idx].in_use) return null;
    return &g_custom_cursors[idx];
}

pub fn registerCustomCursorFromImage(img: u32_cursor.CustomCursorImage) usize {
    for (&g_custom_cursors, 0..) |*slot, idx| {
        if (!slot.in_use) {
            slot.* = .{
                .in_use = true,
                .is_blank = img.is_blank,
                .width = img.width,
                .height = img.height,
                .xhot = img.xhot,
                .yhot = img.yhot,
                .pixels = img.pixels,
                .x11_cursor = 0,
            };
            return u32_cursor.HCURSOR_CUSTOM_BASE + idx;
        }
    }
    var owned = img;
    owned.deinit(std.heap.c_allocator);
    return if (img.is_blank) u32_cursor.cursorHandleForShape(.blank) else u32_cursor.HCURSOR_ARROW;
}

pub fn loadCursorFromFilePath(win_or_posix_path: []const u8) usize {
    const allocator = std.heap.c_allocator;
    const posix = path_mod.win32ToPosixAlloc(allocator, win_or_posix_path, null) catch return u32_cursor.HCURSOR_ARROW;
    defer allocator.free(posix);
    const fd = open(posix.ptr, 0); // O_RDONLY
    if (fd < 0) return u32_cursor.HCURSOR_ARROW;
    defer _ = close(fd);
    var buf: [262144]u8 = undefined;
    var total: usize = 0;
    while (total < buf.len) {
        const n = read(fd, buf[total..].ptr, buf.len - total);
        if (n <= 0) break;
        total += @intCast(n);
    }
    if (total < 22) return u32_cursor.HCURSOR_ARROW;
    const img = u32_cursor.parseCurFileBytes(allocator, buf[0..total]) orelse return u32_cursor.HCURSOR_ARROW;
    return registerCustomCursorFromImage(img);
}

pub fn destroyCustomCursor(h: usize) i32 {
    const slot = findCustomCursor(h) orelse return 1;
    if (slot.x11_cursor != 0) {
        if (g_x11.display) |disp| {
            if (g_x11.fn_free_cursor) |fc| _ = fc(disp, slot.x11_cursor);
        }
    }
    if (slot.pixels.len > 0) std.heap.c_allocator.free(slot.pixels);
    slot.* = .{};
    return 1;
}

fn isCursorHandleBlank(h: usize) bool {
    if (h == 0) return true;
    if (u32_cursor.standardShapeFromHandle(h)) |sh| return sh == .blank;
    if (findCustomCursor(h)) |slot| return slot.is_blank;
    return false;
}

fn currentCursorShape() u32_cursor.CursorShape {
    if (g_current_cursor == 0) return .blank;
    if (u32_cursor.standardShapeFromHandle(g_current_cursor)) |sh| return sh;
    if (findCustomCursor(g_current_cursor)) |slot| {
        return if (slot.is_blank) .blank else .custom_rgba;
    }
    return .arrow;
}

fn isCursorVisible() bool {
    return game_fixes.onCursorVisibility(g_cursor_show_count >= 0 and !isCursorHandleBlank(g_current_cursor));
}

fn ensureX11BlankCursor() u64 {
    if (g_x11.blank_cursor != 0) return g_x11.blank_cursor;
    const disp = g_x11.display orelse return 0;
    const create_bmp = g_x11.fn_create_bitmap_from_data orelse return 0;
    const create_cur = g_x11.fn_create_pixmap_cursor orelse return 0;
    const zero_bits = [_]u8{0};
    const pix = create_bmp(disp, g_x11.root, &zero_bits, 1, 1);
    if (pix == 0) return 0;
    const black = XColor{};
    g_x11.blank_cursor = create_cur(disp, pix, pix, &black, &black, 0, 0);
    if (g_x11.fn_free_pixmap) |fp| _ = fp(disp, pix);
    return g_x11.blank_cursor;
}

fn ensureX11FontCursor(shape: u32_cursor.CursorShape) u64 {
    const idx = @intFromEnum(shape);
    if (idx < g_x11.font_cursors.len and g_x11.font_cursors[idx] != 0) return g_x11.font_cursors[idx];
    const disp = g_x11.display orelse return 0;
    const create_font = g_x11.fn_create_font_cursor orelse return 0;
    const cur = create_font(disp, u32_cursor.x11FontGlyph(shape));
    if (cur != 0 and idx < g_x11.font_cursors.len) g_x11.font_cursors[idx] = cur;
    return cur;
}

fn ensureX11CustomCursor(slot: *CustomCursorSlot) u64 {
    if (slot.is_blank) return ensureX11BlankCursor();
    if (slot.x11_cursor != 0) return slot.x11_cursor;
    const disp = g_x11.display orelse return 0;
    if (slot.pixels.len > 0 and slot.width > 0 and slot.height > 0) {
        if (g_x11.fn_xcursor_create) |xc_create| {
            if (g_x11.fn_xcursor_load) |xc_load| {
                if (xc_create(@intCast(slot.width), @intCast(slot.height))) |xc_img| {
                    defer if (g_x11.fn_xcursor_destroy) |xc_destroy| xc_destroy(xc_img);
                    xc_img.xhot = slot.xhot;
                    xc_img.yhot = slot.yhot;
                    if (xc_img.pixels) |dst| {
                        @memcpy(dst[0..slot.pixels.len], slot.pixels);
                        const cur = xc_load(disp, xc_img);
                        if (cur != 0) {
                            slot.x11_cursor = cur;
                            return cur;
                        }
                    }
                }
            }
        }
    }
    return ensureX11FontCursor(.arrow);
}

fn resolveX11CursorForCurrent() u64 {
    if (!isCursorVisible()) return ensureX11BlankCursor();
    if (findCustomCursor(g_current_cursor)) |slot| {
        const cur = ensureX11CustomCursor(slot);
        if (cur != 0) return cur;
    }
    const shape = currentCursorShape();
    if (shape == .arrow) return 0; // Use native desktop default arrow via XUndefineCursor / grab cursor None
    return ensureX11FontCursor(shape);
}

fn applyCursorVisibilityToX11Window(win: u64) void {
    if (win == 0 or !g_x11.available) return;
    const disp = g_x11.display orelse return;
    const cur = resolveX11CursorForCurrent();
    if (cur == 0) {
        if (g_x11.fn_undefine_cursor) |uc| _ = uc(disp, win);
    } else {
        if (g_x11.fn_define_cursor) |dc| _ = dc(disp, win, cur);
    }
}

fn applyCursorVisibility() void {
    if (g_x11.available) {
        if (g_x11.display) |disp| {
            var touched = false;
            for (&g_windows) |*rec| {
                if (rec.hwnd != 0 and rec.x11_window != 0) {
                    applyCursorVisibilityToX11Window(rec.x11_window);
                    touched = true;
                }
            }
            if (g_x11.pointer_grabbed) {
                const grab_cur = resolveX11CursorForCurrent();
                if (grab_cur != g_x11.pointer_grab_cursor) {
                    if (g_x11.fn_change_active_pointer_grab) |capg| {
                        _ = capg(disp, 0x004C, grab_cur, 0);
                        g_x11.pointer_grab_cursor = grab_cur;
                        g_x11.pointer_grab_hidden = !isCursorVisible();
                        touched = true;
                    }
                }
            }
            if (touched) {
                if (g_x11.fn_flush) |fl| _ = fl(disp);
            }
        }
    }
    if (g_wl_client.available and g_wl_client.pointer_enter_serial != 0) {
        if (!isCursorVisible()) {
            if (g_wl_client.pointer) |ptr| {
                if (g_wl_client.fn_marshal_set_cursor) |sc| {
                    sc(ptr, 0, g_wl_client.pointer_enter_serial, null, 0, 0);
                    if (g_wl_client.display) |d| {
                        if (g_wl_client.fn_flush) |fl| _ = fl(d);
                    }
                }
            }
        } else if (g_wl_client.cursor_shape_dev) |csd| {
            if (g_wl_client.fn_marshal_u32x2) |m2| {
                const wl_shape = u32_cursor.waylandCursorShapeEnum(currentCursorShape());
                // wp_cursor_shape_device_v1.set_shape (opcode 1)
                m2(csd, 1, g_wl_client.pointer_enter_serial, wl_shape);
                if (g_wl_client.display) |d| {
                    if (g_wl_client.fn_flush) |fl| _ = fl(d);
                }
            }
        }
    }
}

fn seedX11PointerPosition(hwnd: usize) void {
    if (!g_x11.available) return;
    const disp = g_x11.display orelse return;
    const qp = g_x11.fn_query_pointer orelse return;
    const rec = findWin(hwnd) orelse return;
    if (rec.x11_window == 0) return;
    if (!rec.x11_configured) syncX11WindowGeometry(hwnd);
    var root_ret: u64 = 0;
    var child_ret: u64 = 0;
    var rx: c_int = 0;
    var ry: c_int = 0;
    var wx: c_int = 0;
    var wy: c_int = 0;
    var mask_ret: c_uint = 0;
    if (qp(disp, rec.x11_window, &root_ret, &child_ret, &rx, &ry, &wx, &wy, &mask_ret) != 0) {
        const inside = wx >= 0 and wy >= 0 and wx < rec.x11_w and wy < rec.x11_h;
        g_x11.pointer_inside = inside;
        if (inside or !g_x11.has_last_raw) {
            g_x11.last_raw_x = wx;
            g_x11.last_raw_y = wy;
            g_x11.has_last_raw = true;
            const pt = mapX11PointerCoords(hwnd, wx, wy);
            g_cursor_x = pt.x;
            g_cursor_y = pt.y;
            g_pointer_hwnd = hwnd;
        }
    }
}

fn activateWindow(hwnd: usize) void {
    if (hwnd == 0) return;
    if (findWin(hwnd)) |rec| {
        if (rec.is_message_only) return;
    }
    g_foreground_hwnd = hwnd;
    g_focus_hwnd = hwnd;
    g_pointer_hwnd = hwnd;
    g_app_active = true;
    _ = thunkPostMessageW(hwnd, 0x001C, 1, 0); // WM_ACTIVATEAPP (TRUE)
    _ = thunkPostMessageW(hwnd, 0x0006, 1, 0); // WM_ACTIVATE (WA_ACTIVE)
    _ = thunkPostMessageW(hwnd, 0x0007, 0, 0); // WM_SETFOCUS
}

fn deactivateWindow(hwnd: usize) void {
    if (hwnd == 0) return;
    releaseX11PointerGrab();
    releaseWaylandPointerLock();
    g_x11.pointer_inside = false;
    g_x11.xi_rem_x = 0.0;
    g_x11.xi_rem_y = 0.0;
    g_wl_client.rel_rem_x = 0.0;
    g_wl_client.rel_rem_y = 0.0;
    g_app_active = false;
    if (g_foreground_hwnd == hwnd) g_foreground_hwnd = 0;
    if (g_focus_hwnd == hwnd) g_focus_hwnd = 0;
    _ = thunkPostMessageW(hwnd, 0x0006, 0, 0); // WM_ACTIVATE (WA_INACTIVE)
    _ = thunkPostMessageW(hwnd, 0x0008, 0, 0); // WM_KILLFOCUS
    _ = thunkPostMessageW(hwnd, 0x001C, 0, 0); // WM_ACTIVATEAPP (FALSE)
}

fn findBestActiveHwnd() usize {
    if (g_foreground_hwnd != 0) {
        if (findWin(g_foreground_hwnd)) |rec| {
            if (!rec.is_message_only and (rec.x11_window != 0 or rec.wl_client_surface != null or rec.wndproc != 0)) return rec.hwnd;
        }
    }
    for (&g_windows) |*rec| {
        if (rec.hwnd != 0 and !rec.is_message_only and (rec.x11_window != 0 or rec.wl_client_surface != null)) return rec.hwnd;
    }
    for (&g_windows) |*rec| {
        if (rec.hwnd != 0 and !rec.is_message_only and rec.wndproc != 0) return rec.hwnd;
    }
    for (&g_windows) |*rec| {
        if (rec.hwnd != 0 and !rec.is_message_only) return rec.hwnd;
    }
    for (&g_windows) |*rec| {
        if (rec.hwnd != 0) return rec.hwnd;
    }
    return 0;
}

fn findHwndByWlSurface(surf: ?*anyopaque) usize {
    if (surf) |s| {
        for (&g_windows) |*rec| {
            if (rec.hwnd != 0 and rec.wl_client_surface == s) return rec.hwnd;
        }
    }
    return findBestActiveHwnd();
}

fn findHwndByX11Window(win: u64) usize {
    if (win != 0) {
        for (&g_windows) |*rec| {
            if (rec.hwnd != 0 and rec.x11_window == win) return rec.hwnd;
        }
    }
    return findBestActiveHwnd();
}

fn mapX11PointerCoords(hwnd: usize, raw_x: i32, raw_y: i32) Point {
    if (findWin(hwnd)) |rec| {
        return u32_types.mapSurfaceToClientCoords(
            raw_x,
            raw_y,
            rec.width,
            rec.height,
            rec.x11_w,
            rec.x11_h,
            rec.presentation_mode,
        );
    }
    return .{ .x = raw_x, .y = raw_y };
}

fn evdevKeyToWinVk(code: u32) u8 {
    return switch (code) {
        1 => 0x1B, // ESC
        2...10 => @intCast('1' + (code - 2)), // 1..9
        11 => '0',
        12 => 0xBD, // OEM_MINUS
        13 => 0xBB, // OEM_PLUS
        14 => 0x08, // BACK
        15 => 0x09, // TAB
        16 => 'Q',
        17 => 'W',
        18 => 'E',
        19 => 'R',
        20 => 'T',
        21 => 'Y',
        22 => 'U',
        23 => 'I',
        24 => 'O',
        25 => 'P',
        26 => 0xDB, // [
        27 => 0xDD, // ]
        28 => 0x0D, // RETURN
        29 => 0x11, // CONTROL
        30 => 'A',
        31 => 'S',
        32 => 'D',
        33 => 'F',
        34 => 'G',
        35 => 'H',
        36 => 'J',
        37 => 'K',
        38 => 'L',
        39 => 0xBA, // ;
        40 => 0xDE, // '
        41 => 0xC0, // `
        42 => 0x10, // LSHIFT -> VK_SHIFT
        43 => 0xDC, // backslash
        44 => 'Z',
        45 => 'X',
        46 => 'C',
        47 => 'V',
        48 => 'B',
        49 => 'N',
        50 => 'M',
        51 => 0xBC, // ,
        52 => 0xBE, // .
        53 => 0xBF, // /
        54 => 0x10, // RSHIFT -> VK_SHIFT
        55 => 0x6A, // KPASTERISK -> VK_MULTIPLY
        56 => 0x12, // LALT -> VK_MENU
        57 => 0x20, // SPACE
        58 => 0x14, // CAPITAL
        59...68 => @intCast(0x70 + (code - 59)), // F1..F10
        71 => 0x67, // KP7 -> VK_NUMPAD7
        72 => 0x68, // KP8 -> VK_NUMPAD8
        73 => 0x69, // KP9 -> VK_NUMPAD9
        74 => 0x6D, // KPMINUS -> VK_SUBTRACT
        75 => 0x64, // KP4 -> VK_NUMPAD4
        76 => 0x65, // KP5 -> VK_NUMPAD5
        77 => 0x66, // KP6 -> VK_NUMPAD6
        78 => 0x6B, // KPPLUS -> VK_ADD
        79 => 0x61, // KP1 -> VK_NUMPAD1
        80 => 0x62, // KP2 -> VK_NUMPAD2
        81 => 0x63, // KP3 -> VK_NUMPAD3
        82 => 0x60, // KP0 -> VK_NUMPAD0
        83 => 0x6E, // KPDOT -> VK_DECIMAL
        87 => 0x7A, // F11
        88 => 0x7B, // F12
        96 => 0x0D, // KPENTER -> VK_RETURN
        97 => 0x11, // RCTRL
        98 => 0x6F, // KPSLASH -> VK_DIVIDE
        100 => 0x12, // RALT
        102 => 0x24, // HOME
        103 => 0x26, // UP
        104 => 0x21, // PRIOR (PgUp)
        105 => 0x25, // LEFT
        106 => 0x27, // RIGHT
        107 => 0x23, // END
        108 => 0x28, // DOWN
        109 => 0x22, // NEXT (PgDn)
        110 => 0x2D, // INSERT
        111 => 0x2E, // DELETE
        else => 0,
    };
}

fn packClientCoords(x: i32, y: i32) isize {
    const ux: u32 = @bitCast(x);
    const uy: u32 = @bitCast(y);
    return @intCast(((uy & 0xFFFF) << 16) | (ux & 0xFFFF));
}

const RawInputHeader = extern struct {
    dwType: u32 = 0, // 0=RIM_TYPEMOUSE, 1=RIM_TYPEKEYBOARD
    dwSize: u32 = 0,
    hDevice: usize = 0,
    wParam: usize = 0,
};

const RawMouse = extern struct {
    usFlags: u16 = 0,
    _pad0: u16 = 0,
    usButtonFlags: u16 = 0,
    usButtonData: u16 = 0,
    ulRawButtons: u32 = 0,
    lLastX: i32 = 0,
    lLastY: i32 = 0,
    ulExtraInformation: u32 = 0,
};

const RawKeyboard = extern struct {
    MakeCode: u16 = 0,
    Flags: u16 = 0,
    Reserved: u16 = 0,
    VKey: u16 = 0,
    Message: u32 = 0,
    ExtraInformation: u32 = 0,
};

const RawInputMousePacket = extern struct {
    header: RawInputHeader = .{},
    mouse: RawMouse = .{},
};

const RawInputKbdPacket = extern struct {
    header: RawInputHeader = .{},
    kbd: RawKeyboard = .{},
};

const RawInputSlot = struct {
    handle: usize = 0,
    size: u32 = 0,
    bytes: [64]u8 = @splat(0),
};

const Ps2Scan = struct { make: u16, extended: bool };

fn evdevKeyToPs2(code: u32) Ps2Scan {
    return switch (code) {
        97 => .{ .make = 0x1D, .extended = true }, // RCTRL
        100 => .{ .make = 0x38, .extended = true }, // RALT
        102 => .{ .make = 0x47, .extended = true }, // HOME
        103 => .{ .make = 0x48, .extended = true }, // UP
        104 => .{ .make = 0x49, .extended = true }, // PRIOR (PgUp)
        105 => .{ .make = 0x4B, .extended = true }, // LEFT
        106 => .{ .make = 0x4D, .extended = true }, // RIGHT
        107 => .{ .make = 0x4F, .extended = true }, // END
        108 => .{ .make = 0x50, .extended = true }, // DOWN
        109 => .{ .make = 0x51, .extended = true }, // NEXT (PgDn)
        110 => .{ .make = 0x52, .extended = true }, // INSERT
        111 => .{ .make = 0x53, .extended = true }, // DELETE
        else => .{ .make = @truncate(code & 0x7F), .extended = false },
    };
}

const RAW_RING_CAP: usize = 2048;
var g_raw_ring: [RAW_RING_CAP]RawInputSlot = @splat(.{});
var g_raw_next_idx: usize = 0;
var g_raw_next_handle: usize = 0x50001;

fn pushRawInputBytes(hwnd: usize, src: []const u8) void {
    if (hwnd == 0 or src.len > 64) return;
    while (g_raw_lock.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {}
    const idx = g_raw_next_idx % RAW_RING_CAP;
    g_raw_next_idx +%= 1;
    const h = g_raw_next_handle;
    g_raw_next_handle += 1;
    g_raw_ring[idx].handle = h;
    g_raw_ring[idx].size = @intCast(src.len);
    @memcpy(g_raw_ring[idx].bytes[0..src.len], src);
    g_raw_lock.store(0, .release);
    _ = thunkPostMessageW(hwnd, 0x00FF, 0, @bitCast(h)); // WM_INPUT (RIM_INPUT=0)
}

fn pushRawMouse(hwnd: usize, dx: i32, dy: i32, btn_flags: u16, btn_data: u16) void {
    if (dx != 0) _ = g_di_mouse_total_x.fetchAdd(dx, .acq_rel);
    if (dy != 0) _ = g_di_mouse_total_y.fetchAdd(dy, .acq_rel);
    if ((btn_flags & 0x0400) != 0) { // RI_MOUSE_WHEEL
        const wz: i16 = @bitCast(btn_data);
        _ = g_di_mouse_total_z.fetchAdd(wz, .acq_rel);
    }
    if (!g_raw_mouse_registered) return;
    const target = if (g_raw_mouse_target != 0 and findWin(g_raw_mouse_target) != null) g_raw_mouse_target else hwnd;
    if (target == 0) return;
    const pkt = RawInputMousePacket{
        .header = .{ .dwType = 0, .dwSize = @sizeOf(RawInputMousePacket), .hDevice = 0x10001, .wParam = 0 },
        .mouse = .{ .usFlags = 0, .usButtonFlags = btn_flags, .usButtonData = btn_data, .lLastX = dx, .lLastY = dy },
    };
    pushRawInputBytes(target, std.mem.asBytes(&pkt));
}

fn pushRawKeyboard(hwnd: usize, scancode: u16, extended: bool, vk: u16, down: bool) void {
    if (!g_raw_kbd_registered) return;
    const target = if (g_raw_kbd_target != 0 and findWin(g_raw_kbd_target) != null) g_raw_kbd_target else hwnd;
    if (target == 0) return;
    var flags: u16 = if (down) 0 else 1; // RI_KEY_MAKE / RI_KEY_BREAK
    if (extended) flags |= 2; // RI_KEY_E0
    const pkt = RawInputKbdPacket{
        .header = .{ .dwType = 1, .dwSize = @sizeOf(RawInputKbdPacket), .hDevice = 0x10002, .wParam = 0 },
        .kbd = .{
            .MakeCode = scancode,
            .Flags = flags,
            .VKey = vk,
            .Message = if (down) 0x0100 else 0x0101,
        },
    };
    pushRawInputBytes(target, std.mem.asBytes(&pkt));
}

pub fn thunkGetRawInputData(hraw: usize, ui_command: u32, p_data: ?*anyopaque, pcb_size: ?*u32, cb_size_header: u32) callconv(win64_cc) u32 {
    const out_sz = pcb_size orelse return 0xFFFFFFFF;
    const in_sz = out_sz.*;
    while (g_raw_lock.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {}
    defer g_raw_lock.store(0, .release);
    for (&g_raw_ring) |*slot| {
        if (slot.handle == hraw and slot.size > 0) {
            // RID_HEADER = 0x10000005, RID_INPUT = 0x10000003
            const want: u32 = if (ui_command == 0x10000005) @sizeOf(RawInputHeader) else slot.size;
            if (p_data == null) {
                out_sz.* = want;
                inputTrace("vodka-in: GetRawInputData h=0x{x} cmd=0x{x} size-query -> want={d}\n", .{ hraw, ui_command, want });
                return 0;
            }
            if (in_sz < want) {
                out_sz.* = want;
                inputTrace("vodka-in: GetRawInputData h=0x{x} cmd=0x{x} SMALL in={d} want={d}\n", .{ hraw, ui_command, in_sz, want });
                return 0xFFFFFFFF;
            }
            const dst: [*]u8 = @ptrCast(p_data.?);
            @memcpy(dst[0..want], slot.bytes[0..want]);
            out_sz.* = want;
            const S = struct { var n: u32 = 0; };
            if (S.n < 20) {
                S.n += 1;
                inputTrace("vodka-in: GetRawInputData h=0x{x} cmd=0x{x} in={d} hdr={d} -> {d}\n", .{ hraw, ui_command, in_sz, cb_size_header, want });
            }
            return want;
        }
    }
    inputTrace("vodka-in: GetRawInputData MISS h=0x{x} cmd=0x{x} in={d}\n", .{ hraw, ui_command, in_sz });
    return 0xFFFFFFFF;
}

const RawInputDeviceListEntry = extern struct {
    hDevice: usize,
    dwType: u32,
    _pad: u32 = 0,
};

pub fn thunkGetRawInputDeviceList(p_list: ?*anyopaque, pui_num: ?*u32, cb_size: u32) callconv(win64_cc) u32 {
    inputTrace("vodka-in: GetRawInputDeviceList p={*} cb={d}\n", .{ p_list, cb_size });
    const num = pui_num orelse return 0xFFFFFFFF;
    if (p_list == null) {
        num.* = 2;
        return 0;
    }
    if (num.* < 2) {
        num.* = 2;
        return 0xFFFFFFFF;
    }
    const entries: [*]RawInputDeviceListEntry = @ptrCast(@alignCast(p_list.?));
    entries[0] = .{ .hDevice = 0x10001, .dwType = 0 }; // RIM_TYPEMOUSE
    entries[1] = .{ .hDevice = 0x10002, .dwType = 1 }; // RIM_TYPEKEYBOARD
    num.* = 2;
    return 2;
}

pub fn thunkGetRawInputDeviceInfoW(hdev: usize, ui_cmd: u32, p_data: ?*anyopaque, pcb_size: ?*u32) callconv(win64_cc) u32 {
    const sz = pcb_size orelse return 0xFFFFFFFF;
    inputTrace("vodka-in: GetRawInputDeviceInfoW h=0x{x} cmd=0x{x} p={*} sz={d}\n", .{ hdev, ui_cmd, p_data, sz.* });
    // RIDI_DEVICENAME = 0x20000007
    if (ui_cmd == 0x20000007) {
        const name = if (hdev == 0x10002) "\\\\?\\HID#VODKA_KBD" else "\\\\?\\HID#VODKA_MOUSE";
        const chars: u32 = @intCast(name.len + 1);
        if (p_data == null) {
            sz.* = chars;
            return 0;
        }
        if (sz.* < chars) {
            sz.* = chars;
            return 0xFFFFFFFF;
        }
        const dst: [*]u16 = @ptrCast(@alignCast(p_data.?));
        for (name, 0..) |c, i| dst[i] = c;
        dst[name.len] = 0;
        sz.* = chars;
        return chars;
    }
    // RIDI_DEVICEINFO = 0x2000000B (32 bytes header+union)
    if (ui_cmd == 0x2000000B) {
        const info_sz: u32 = 32;
        if (p_data == null) {
            sz.* = info_sz;
            return 0;
        }
        if (sz.* < info_sz) {
            sz.* = info_sz;
            return 0xFFFFFFFF;
        }
        const dst: [*]u8 = @ptrCast(p_data.?);
        @memset(dst[0..info_sz], 0);
        std.mem.writeInt(u32, dst[0..4], info_sz, .little);
        std.mem.writeInt(u32, dst[4..8], if (hdev == 0x10002) 1 else 0, .little);
        if (hdev == 0x10002) {
            std.mem.writeInt(u32, dst[8..12], 4, .little); // dwType
            std.mem.writeInt(u32, dst[20..24], 12, .little); // dwNumberOfFunctionKeys
            std.mem.writeInt(u32, dst[28..32], 104, .little); // dwNumberOfKeysTotal
        } else {
            std.mem.writeInt(u32, dst[8..12], 1, .little); // dwId
            std.mem.writeInt(u32, dst[12..16], 5, .little); // dwNumberOfButtons
            std.mem.writeInt(u32, dst[16..20], 1000, .little); // dwSampleRate
            std.mem.writeInt(u32, dst[20..24], 1, .little); // fHasHorizontalWheel
        }
        sz.* = info_sz;
        return info_sz;
    }
    return 0xFFFFFFFF;
}

pub fn thunkGetRawInputDeviceInfoA(hdev: usize, ui_cmd: u32, p_data: ?*anyopaque, pcb_size: ?*u32) callconv(win64_cc) u32 {
    if (ui_cmd == 0x20000007) {
        const sz = pcb_size orelse return 0xFFFFFFFF;
        const name = if (hdev == 0x10002) "\\\\?\\HID#VODKA_KBD" else "\\\\?\\HID#VODKA_MOUSE";
        const chars: u32 = @intCast(name.len + 1);
        if (p_data == null) {
            sz.* = chars;
            return 0;
        }
        if (sz.* < chars) {
            sz.* = chars;
            return 0xFFFFFFFF;
        }
        const dst: [*]u8 = @ptrCast(p_data.?);
        @memcpy(dst[0..name.len], name);
        dst[name.len] = 0;
        sz.* = chars;
        return chars;
    }
    return thunkGetRawInputDeviceInfoW(hdev, ui_cmd, p_data, pcb_size);
}

fn wlRelativeMotionCb(
    _: ?*anyopaque,
    _: ?*anyopaque,
    _: u32,
    _: u32,
    dx_fixed: i32,
    dy_fixed: i32,
    dx_unaccel: i32,
    dy_unaccel: i32,
) callconv(.c) void {
    if (!g_app_active) {
        g_wl_client.rel_rem_x = 0.0;
        g_wl_client.rel_rem_y = 0.0;
        return;
    }
    const raw_dx = if (dx_unaccel != 0 or dy_unaccel != 0) dx_unaccel else dx_fixed;
    const raw_dy = if (dx_unaccel != 0 or dy_unaccel != 0) dy_unaccel else dy_fixed;
    const tx = (@as(f64, @floatFromInt(raw_dx)) / 256.0) + g_wl_client.rel_rem_x;
    const ty = (@as(f64, @floatFromInt(raw_dy)) / 256.0) + g_wl_client.rel_rem_y;
    const ix: i32 = @intFromFloat(@trunc(tx));
    const iy: i32 = @intFromFloat(@trunc(ty));
    g_wl_client.rel_rem_x = tx - @as(f64, @floatFromInt(ix));
    g_wl_client.rel_rem_y = ty - @as(f64, @floatFromInt(iy));
    if (ix != 0 or iy != 0) {
        const hwnd = if (g_pointer_hwnd != 0 and findWin(g_pointer_hwnd) != null)
            g_pointer_hwnd
        else
            findBestActiveHwnd();
        if (hwnd != 0) {
            // When Wayland pointer lock suppresses wl_pointer.motion, keep virtual cursor
            // coordinates and legacy WM_MOUSEMOVE alive unless RIDEV_NOLEGACY is active.
            if (g_wl_client.pointer_locked and !g_wl_client.pointer_is_confined_only and !(g_raw_mouse_registered and g_raw_mouse_nolegacy)) {
                if (findWin(hwnd)) |rec| {
                    g_cursor_x = std.math.clamp(g_cursor_x + ix, 0, @max(rec.width - 1, 0));
                    g_cursor_y = std.math.clamp(g_cursor_y + iy, 0, @max(rec.height - 1, 0));
                } else {
                    g_cursor_x += ix;
                    g_cursor_y += iy;
                }
                const target = effectiveMouseTargetHwnd(hwnd);
                _ = thunkPostMessageW(target, 0x0200, g_mouse_buttons_mask, packClientCoords(g_cursor_x, g_cursor_y));
            }
            pushRawMouse(hwnd, ix, iy, 0, 0);
        }
    }
}
const g_zwp_relative_pointer_listener = ZwpRelativePointerListener{
    .relative_motion = wlRelativeMotionCb,
};

fn effectiveMouseTargetHwnd(window_hwnd: usize) usize {
    if (g_capture_hwnd != 0 and findWin(g_capture_hwnd) != null) return g_capture_hwnd;
    return window_hwnd;
}

fn wlPtrEnterCb(_: ?*anyopaque, _: ?*anyopaque, serial: u32, surf: ?*anyopaque, sx: i32, sy: i32) callconv(.c) void {
    g_wl_client.pointer_enter_serial = serial;
    applyCursorVisibility();
    const hwnd = findHwndByWlSurface(surf);
    g_pointer_hwnd = hwnd;
    const pt = mapWaylandPointerCoords(hwnd, sx, sy);
    g_cursor_x = pt.x;
    g_cursor_y = pt.y;
    inputTrace("vodka-in: wlPtrEnter hwnd=0x{x} raw=({d},{d}) mapped=({d},{d})\n", .{ hwnd, sx >> 8, sy >> 8, pt.x, pt.y });
    if (hwnd != 0) {
        if (!g_app_active or g_foreground_hwnd != hwnd) activateWindow(hwnd);
        updateWaylandPointerLock();
        const target = effectiveMouseTargetHwnd(hwnd);
        if (g_capture_hwnd == 0) {
            _ = thunkPostMessageW(target, 0x0020, target, @intCast((@as(usize, 0x0200) << 16) | 1)); // WM_SETCURSOR (HTCLIENT)
        }
        _ = thunkPostMessageW(target, 0x0200, g_mouse_buttons_mask, packClientCoords(g_cursor_x, g_cursor_y));
        if (g_mouse_in_pointer) {
            const pflags = pointerMsgFlags();
            g_pointer_frame_id +%= 1;
            g_last_pointer_flags = @as(u32, pflags) | 0x00020001; // POINTER_FLAG_UPDATE | POINTER_FLAG_NEW
            g_last_button_change = 0;
            const sp = cursorScreenPos(hwnd);
            const lp = packClientCoords(sp.x, sp.y);
            _ = thunkPostMessageW(target, 0x0249, packPointerWParam(pflags | 0x0001), lp); // WM_POINTERENTER
            _ = thunkPostMessageW(target, 0x0245, packPointerWParam(pflags), lp); // WM_POINTERUPDATE
        }
    }
}
fn wlPtrLeaveCb(_: ?*anyopaque, _: ?*anyopaque, _: u32, surf: ?*anyopaque) callconv(.c) void {
    if (g_mouse_in_pointer) {
        const hwnd = findHwndByWlSurface(surf);
        if (hwnd != 0) {
            g_pointer_frame_id +%= 1;
            g_last_pointer_flags = 0x00022000; // PRIMARY | UPDATE (not INRANGE)
            g_last_button_change = 0;
            const sp = cursorScreenPos(hwnd);
            _ = thunkPostMessageW(hwnd, 0x024A, packPointerWParam(0x2000), packClientCoords(sp.x, sp.y)); // WM_POINTERLEAVE
        }
    }
}
fn wlPtrMotionCb(_: ?*anyopaque, _: ?*anyopaque, _: u32, sx: i32, sy: i32) callconv(.c) void {
    const hwnd = if (g_pointer_hwnd != 0) g_pointer_hwnd else findHwndByWlSurface(null);
    const pt = mapWaylandPointerCoords(hwnd, sx, sy);
    const dx = pt.x - g_cursor_x;
    const dy = pt.y - g_cursor_y;
    g_cursor_x = pt.x;
    g_cursor_y = pt.y;
    if (hwnd != 0) {
        const target = effectiveMouseTargetHwnd(hwnd);
        if (g_capture_hwnd == 0) {
            _ = thunkPostMessageW(target, 0x0020, target, @intCast((@as(usize, 0x0200) << 16) | 1)); // WM_SETCURSOR
        }
        if (!(g_raw_mouse_registered and g_raw_mouse_nolegacy)) {
            _ = thunkPostMessageW(target, 0x0200, g_mouse_buttons_mask, packClientCoords(g_cursor_x, g_cursor_y));
        }
        if (g_mouse_in_pointer) {
            const pflags = pointerMsgFlags();
            g_pointer_frame_id +%= 1;
            g_last_pointer_flags = @as(u32, pflags) | 0x00020000; // POINTER_FLAG_UPDATE
            g_last_button_change = 0;
            const sp = cursorScreenPos(hwnd);
            _ = thunkPostMessageW(target, 0x0245, packPointerWParam(pflags), packClientCoords(sp.x, sp.y)); // WM_POINTERUPDATE
        }
        if (g_wl_client.rel_pointer == null and (dx != 0 or dy != 0)) {
            pushRawMouse(hwnd, dx, dy, 0, 0);
        }
    }
}
fn wlPtrButtonCb(_: ?*anyopaque, _: ?*anyopaque, _: u32, _: u32, btn: u32, state: u32) callconv(.c) void {
    const down = (state != 0);
    const hwnd = if (g_pointer_hwnd != 0) g_pointer_hwnd else findHwndByWlSurface(null);
    var vk: u8 = 0;
    var msg: u32 = 0;
    var mk: usize = 0;
    var ri_btn: u16 = 0;
    var btn_change: i32 = 0;
    switch (btn) {
        0x110 => { // BTN_LEFT
            vk = 0x01;
            msg = if (down) 0x0201 else 0x0202;
            mk = 0x0001;
            ri_btn = if (down) 0x0001 else 0x0002;
            btn_change = if (down) 1 else 2; // FIRSTBUTTON_DOWN / UP
        },
        0x111 => { // BTN_RIGHT
            vk = 0x02;
            msg = if (down) 0x0204 else 0x0205;
            mk = 0x0002;
            ri_btn = if (down) 0x0004 else 0x0008;
            btn_change = if (down) 3 else 4; // SECONDBUTTON_DOWN / UP
        },
        0x112 => { // BTN_MIDDLE
            vk = 0x04;
            msg = if (down) 0x0207 else 0x0208;
            mk = 0x0010;
            ri_btn = if (down) 0x0010 else 0x0020;
            btn_change = if (down) 5 else 6; // THIRDBUTTON_DOWN / UP
        },
        0x113 => { // BTN_SIDE (XButton1)
            vk = 0x05;
            msg = if (down) 0x020B else 0x020C;
            mk = 0x0020;
            ri_btn = if (down) 0x0040 else 0x0080;
            btn_change = if (down) 7 else 8; // FOURTHBUTTON_DOWN / UP
        },
        0x114 => { // BTN_EXTRA (XButton2)
            vk = 0x06;
            msg = if (down) 0x020B else 0x020C;
            mk = 0x0040;
            ri_btn = if (down) 0x0100 else 0x0200;
            btn_change = if (down) 9 else 10; // FIFTHBUTTON_DOWN / UP
        },
        else => return,
    }
    g_key_state[vk] = if (down) 0x80 else 0x00;
    inputTrace("vodka-in: wlPtrBtn hwnd=0x{x} btn=0x{x} down={d} pos=({d},{d})\n", .{ hwnd, btn, @as(u32, if (down) 1 else 0), g_cursor_x, g_cursor_y });
    if (down) g_key_pressed_since[vk] = 1;
    if (down) g_mouse_buttons_mask |= mk else g_mouse_buttons_mask &= ~mk;
    if (hwnd != 0) {
        if (down and (!g_app_active or g_foreground_hwnd != hwnd)) {
            activateWindow(hwnd);
        }
        if (down) updateX11PointerGrab();
        const target = effectiveMouseTargetHwnd(hwnd);
        if (down and g_capture_hwnd == 0) {
            _ = thunkPostMessageW(target, 0x0020, target, @intCast((@as(usize, msg) << 16) | 1)); // WM_SETCURSOR
        }
        var wp = g_mouse_buttons_mask;
        if ((g_key_state[0x10] & 0x80) != 0) wp |= 0x0004; // MK_SHIFT
        if ((g_key_state[0x11] & 0x80) != 0) wp |= 0x0008; // MK_CONTROL
        if (btn == 0x113) wp |= (@as(usize, 1) << 16); // XBUTTON1
        if (btn == 0x114) wp |= (@as(usize, 2) << 16); // XBUTTON2
        _ = thunkPostMessageW(target, msg, wp, packClientCoords(g_cursor_x, g_cursor_y));
        if (g_mouse_in_pointer) {
            const pflags = pointerMsgFlags();
            g_pointer_frame_id +%= 1;
            g_last_pointer_flags = @as(u32, pflags) | (if (down) @as(u32, 0x00010000) else @as(u32, 0x00040000)); // DOWN / UP
            g_last_button_change = btn_change;
            const sp = cursorScreenPos(hwnd);
            const pmsg: u32 = if (down) 0x0246 else 0x0247; // WM_POINTERDOWN / WM_POINTERUP
            _ = thunkPostMessageW(target, pmsg, packPointerWParam(pflags), packClientCoords(sp.x, sp.y));
        }
        pushRawMouse(hwnd, 0, 0, ri_btn, 0);
    }
}
fn wlPtrAxisCb(_: ?*anyopaque, _: ?*anyopaque, _: u32, axis: u32, value: i32) callconv(.c) void {
    const hwnd = if (g_pointer_hwnd != 0) g_pointer_hwnd else findHwndByWlSurface(null);
    if (hwnd == 0) return;
    const delta: i16 = if (value < 0) 120 else -120;
    if (axis == 0) {
        const wp: usize = (@as(usize, @as(u16, @bitCast(delta))) << 16) | (g_mouse_buttons_mask & 0xFFFF);
        const sp = cursorScreenPos(hwnd);
        _ = thunkPostMessageW(hwnd, 0x020A, wp, packClientCoords(sp.x, sp.y));
        if (g_mouse_in_pointer) {
            const pwp: usize = (@as(usize, @as(u16, @bitCast(delta))) << 16) | MOUSE_POINTER_ID;
            _ = thunkPostMessageW(hwnd, 0x024E, pwp, packClientCoords(sp.x, sp.y)); // WM_POINTERWHEEL
        }
        pushRawMouse(hwnd, 0, 0, 0x0400, @bitCast(delta)); // RI_MOUSE_WHEEL
    } else if (axis == 1) {
        const sp = cursorScreenPos(hwnd);
        if (g_mouse_in_pointer) {
            const pwp: usize = (@as(usize, @as(u16, @bitCast(delta))) << 16) | MOUSE_POINTER_ID;
            _ = thunkPostMessageW(hwnd, 0x024F, pwp, packClientCoords(sp.x, sp.y)); // WM_POINTERHWHEEL
        }
        pushRawMouse(hwnd, 0, 0, 0x0800, @bitCast(delta)); // RI_MOUSE_HWHEEL
    }
}
fn wlPtrFrameCb(_: ?*anyopaque, _: ?*anyopaque) callconv(.c) void {}
fn wlPtrAxisSourceCb(_: ?*anyopaque, _: ?*anyopaque, _: u32) callconv(.c) void {}
fn wlPtrAxisStopCb(_: ?*anyopaque, _: ?*anyopaque, _: u32, _: u32) callconv(.c) void {}
fn wlPtrAxisDiscreteCb(_: ?*anyopaque, _: ?*anyopaque, _: u32, _: i32) callconv(.c) void {}

const g_wl_pointer_listener = WlPointerListener{
    .enter = wlPtrEnterCb,
    .leave = wlPtrLeaveCb,
    .motion = wlPtrMotionCb,
    .button = wlPtrButtonCb,
    .axis = wlPtrAxisCb,
    .frame = wlPtrFrameCb,
    .axis_source = wlPtrAxisSourceCb,
    .axis_stop = wlPtrAxisStopCb,
    .axis_discrete = wlPtrAxisDiscreteCb,
};

fn wlKbdKeymapCb(_: ?*anyopaque, _: ?*anyopaque, _: u32, fd: c_int, _: u32) callconv(.c) void {
    if (fd >= 0) _ = close(fd);
}
fn wlKbdEnterCb(_: ?*anyopaque, _: ?*anyopaque, _: u32, surf: ?*anyopaque, _: ?*anyopaque) callconv(.c) void {
    const hwnd = findHwndByWlSurface(surf);
    if (hwnd != 0) {
        activateWindow(hwnd);
    }
}
fn wlKbdLeaveCb(_: ?*anyopaque, _: ?*anyopaque, _: u32, surf: ?*anyopaque) callconv(.c) void {
    const hwnd = findHwndByWlSurface(surf);
    if (hwnd != 0) {
        deactivateWindow(hwnd);
    }
}
fn dispatchKeyEvent(target_hwnd: usize, keycode: u32, down: bool) void {
    const vk = evdevKeyToWinVk(keycode);
    if (vk == 0) return;
    const ps2 = evdevKeyToPs2(keycode);
    g_key_state[vk] = if (down) 0x80 else 0x00;
    if (down) g_key_pressed_since[vk] = 1;
    // Also mirror Left/Right specific modifier VKs (VK_LSHIFT..VK_RMENU)
    switch (keycode) {
        42 => g_key_state[0xA0] = if (down) 0x80 else 0x00,
        54 => g_key_state[0xA1] = if (down) 0x80 else 0x00,
        29 => g_key_state[0xA2] = if (down) 0x80 else 0x00,
        97 => g_key_state[0xA3] = if (down) 0x80 else 0x00,
        56 => g_key_state[0xA4] = if (down) 0x80 else 0x00,
        100 => g_key_state[0xA5] = if (down) 0x80 else 0x00,
        else => {},
    }
    if (vk == 0x10) g_shift_down = down;
    const hwnd = if (target_hwnd != 0) target_hwnd else findBestActiveHwnd();
    if (hwnd != 0) {
        if (down and (!g_app_active or g_foreground_hwnd != hwnd)) {
            activateWindow(hwnd);
        }
        const ext_bit: usize = if (ps2.extended) 0x01000000 else 0;
        const up_bits: usize = if (!down) 0xC0000000 else 0;
        const lparam: isize = @intCast((@as(usize, ps2.make & 0xFF) << 16) | 1 | ext_bit | up_bits);
        _ = thunkPostMessageW(hwnd, if (down) 0x0100 else 0x0101, vk, lparam);
        pushRawKeyboard(hwnd, ps2.make, ps2.extended, vk, down);
        if (down) {
            const ch: u32 = if (vk >= 'A' and vk <= 'Z')
                (if (g_shift_down) vk else vk + 32)
            else if ((vk >= '0' and vk <= '9') or vk == 0x20 or vk == 0x0D or vk == 0x08)
                vk
            else
                0;
            if (ch != 0) _ = thunkPostMessageW(hwnd, 0x0102, ch, lparam); // WM_CHAR
        }
    }
}
fn wlKbdKeyCb(_: ?*anyopaque, _: ?*anyopaque, _: u32, _: u32, keycode: u32, state: u32) callconv(.c) void {
    dispatchKeyEvent(findHwndByWlSurface(null), keycode, state != 0);
}
fn wlKbdModifiersCb(_: ?*anyopaque, _: ?*anyopaque, _: u32, mods_dep: u32, _: u32, _: u32, _: u32) callconv(.c) void {
    g_shift_down = (mods_dep & 1) != 0;
    g_key_state[0x10] = if ((mods_dep & 1) != 0) 0x80 else 0x00;
    g_key_state[0x11] = if ((mods_dep & 4) != 0) 0x80 else 0x00;
    g_key_state[0x12] = if ((mods_dep & 8) != 0) 0x80 else 0x00;
}
fn wlKbdRepeatInfoCb(_: ?*anyopaque, _: ?*anyopaque, _: i32, _: i32) callconv(.c) void {}

const g_wl_keyboard_listener = WlKeyboardListener{
    .keymap = wlKbdKeymapCb,
    .enter = wlKbdEnterCb,
    .leave = wlKbdLeaveCb,
    .key = wlKbdKeyCb,
    .modifiers = wlKbdModifiersCb,
    .repeat_info = wlKbdRepeatInfoCb,
};

fn attachWaylandPointerExtensions() void {
    const ptr = g_wl_client.pointer orelse return;
    const ctor_obj = g_wl_client.fn_marshal_ctor_obj orelse return;
    if (g_wl_client.cursor_shape_mgr) |mgr| {
        if (g_wl_client.cursor_shape_dev == null) {
            // wp_cursor_shape_manager_v1.get_pointer = opcode 1
            g_wl_client.cursor_shape_dev = ctor_obj(mgr, 1, &g_wp_cursor_shape_device_interface, null, ptr);
        }
    }
    if (g_wl_client.rel_pointer_mgr) |mgr| {
        if (g_wl_client.rel_pointer == null) {
            // zwp_relative_pointer_manager_v1.get_relative_pointer = opcode 1
            const rp = ctor_obj(mgr, 1, &g_zwp_relative_pointer_interface, null, ptr);
            g_wl_client.rel_pointer = rp;
            if (rp != null) {
                if (g_wl_client.fn_add_listener) |al| _ = al(rp, &g_zwp_relative_pointer_listener, null);
            }
        }
    }
}

fn wlSeatCapabilitiesCb(_: ?*anyopaque, seat: ?*anyopaque, caps: u32) callconv(.c) void {
    const ctor = g_wl_client.fn_marshal_ctor0 orelse return;
    const al = g_wl_client.fn_add_listener orelse return;
    if ((caps & 1) != 0 and g_wl_client.pointer == null) {
        if (g_wl_client.iface_pointer) |pi| {
            const ptr = ctor(seat, 0, pi, null); // wl_seat.get_pointer = opcode 0
            g_wl_client.pointer = ptr;
            if (ptr != null) {
                _ = al(ptr, &g_wl_pointer_listener, null);
                attachWaylandPointerExtensions();
            }
        }
    }
    if ((caps & 2) != 0 and g_wl_client.keyboard == null) {
        if (g_wl_client.iface_keyboard) |ki| {
            const kbd = ctor(seat, 1, ki, null); // wl_seat.get_keyboard = opcode 1
            g_wl_client.keyboard = kbd;
            if (kbd != null) _ = al(kbd, &g_wl_keyboard_listener, null);
        }
    }
}
fn wlSeatNameCb(_: ?*anyopaque, _: ?*anyopaque, _: [*:0]const u8) callconv(.c) void {}
const g_wl_seat_listener = WlSeatListener{
    .capabilities = wlSeatCapabilitiesCb,
    .name = wlSeatNameCb,
};

fn xdgWmBasePingCb(_: ?*anyopaque, wm_base: ?*anyopaque, serial: u32) callconv(.c) void {
    if (g_wl_client.fn_marshal_u32) |mu| mu(wm_base, 3, serial); // pong = opcode 3
}
const g_xdg_wm_base_listener = XdgWmBaseListener{ .ping = xdgWmBasePingCb };

fn xdgSurfaceConfigureCb(_: ?*anyopaque, xdg_surf: ?*anyopaque, serial: u32) callconv(.c) void {
    if (g_wl_client.fn_marshal_u32) |mu| mu(xdg_surf, 4, serial); // ack_configure = opcode 4
}
const g_xdg_surface_listener = XdgSurfaceListener{ .configure = xdgSurfaceConfigureCb };

fn xdgToplevelConfigureCb(data: ?*anyopaque, _: ?*anyopaque, w: i32, h: i32, _: ?*anyopaque) callconv(.c) void {
    if (data) |d| {
        const rec: *WindowRecord = @ptrCast(@alignCast(d));
        if (w > 0 and h > 0) {
            rec.wl_logical_w = w;
            rec.wl_logical_h = h;
            if (rec.presentation_mode == .opengl_drawable) {
                if (g_wl_opengl_resize_cb) |cb| cb(rec.hwnd, w, h);
                if (w != rec.width or h != rec.height) {
                    rec.width = w;
                    rec.height = h;
                    rec.pending_opengl_resize = true;
                    const cur_tid = os_thunks.thunkGetCurrentThreadId();
                    if (os_thunks.isMainThread() or rec.creator_tid == 0 or rec.creator_tid == cur_tid) {
                        dispatchOpenGlResizeNow(rec);
                    }
                }
            }
            if (rec.wl_viewport) |vp| {
                if (g_wl_client.fn_marshal_i32x2) |m2| {
                    if (w == rec.width and h == rec.height) {
                        m2(vp, 2, -1, -1); // unset destination for 1:1 native display
                        rec.wl_viewport_active = false;
                    } else {
                        m2(vp, 2, w, h); // wp_viewport.set_destination(w, h)
                        rec.wl_viewport_active = true;
                    }
                }
            }
            inputTrace("vodka-in: xdgToplevelConfigure hwnd=0x{x} logical={d}x{d} client={d}x{d} vp={d}\n", .{
                rec.hwnd, w, h, rec.width, rec.height, @as(u32, if (rec.wl_viewport_active) 1 else 0),
            });
        }
    }
}
fn xdgToplevelCloseCb(data: ?*anyopaque, _: ?*anyopaque) callconv(.c) void {
    if (data) |d| {
        const rec: *WindowRecord = @ptrCast(@alignCast(d));
        _ = thunkPostMessageW(rec.hwnd, 0x0010, 0, 0); // WM_CLOSE
    }
}
const g_xdg_toplevel_listener = XdgToplevelListener{
    .configure = xdgToplevelConfigureCb,
    .close = xdgToplevelCloseCb,
};

fn wlOutputGeometryCb(data: ?*anyopaque, _: ?*anyopaque, x: i32, y: i32, _: i32, _: i32, _: i32, _: [*:0]const u8, _: [*:0]const u8, _: i32) callconv(.c) void {
    const idx = @intFromPtr(data);
    if (idx < g_wl_client.monitors.len) {
        g_wl_client.monitors[idx].x = x;
        g_wl_client.monitors[idx].y = y;
    }
}
fn wlOutputModeCb(data: ?*anyopaque, _: ?*anyopaque, flags: u32, width: i32, height: i32, refresh_mhz: i32) callconv(.c) void {
    // WL_OUTPUT_MODE_CURRENT = 0x1
    if ((flags & 1) == 0 or width <= 0 or height <= 0) return;
    const w_u: u32 = @intCast(width);
    const h_u: u32 = @intCast(height);
    const idx = @intFromPtr(data);
    if (idx < g_wl_client.monitors.len) {
        g_wl_client.monitors[idx].phys_w = w_u;
        g_wl_client.monitors[idx].phys_h = h_u;
        g_wl_client.monitors[idx].x11_w = w_u;
        g_wl_client.monitors[idx].x11_h = h_u;
        g_wl_client.monitors[idx].primary = (idx == 0);
        if (idx + 1 > g_wl_client.monitor_count) g_wl_client.monitor_count = idx + 1;
    }
    const hz: u32 = if (refresh_mhz > 0) @max((@as(u32, @intCast(refresh_mhz)) + 500) / 1000, 24) else 60;
    if (hz > g_wl_client.primary_refresh_hz or g_wl_client.primary_refresh_hz == 0) {
        g_wl_client.primary_refresh_hz = hz;
        g_wl_client.primary_width = w_u;
        g_wl_client.primary_height = h_u;
    }
}
fn wlOutputDoneCb(_: ?*anyopaque, _: ?*anyopaque) callconv(.c) void {}
fn wlOutputScaleCb(_: ?*anyopaque, _: ?*anyopaque, _: i32) callconv(.c) void {}

const g_wl_output_listener = WlOutputListener{
    .geometry = wlOutputGeometryCb,
    .mode = wlOutputModeCb,
    .done = wlOutputDoneCb,
    .scale = wlOutputScaleCb,
};

const parseEnvRefreshHz = display_probe.parseEnvRefreshHz;
const envFlagEnabled = display_probe.envFlagEnabled;
const parseDrmModeLine = display_probe.parseDrmModeLine;
const queryDrmConnectorNativeMode = display_probe.queryDrmConnectorNativeMode;

fn x11Sym(h: *anyopaque, comptime T: type, name: [*:0]const u8) ?T {
    // Resolve via RTLD_DEFAULT (null) first so LD_PRELOAD interposers are hit before libX11 directly.
    const p = dlsym(null, name) orelse dlsym(h, name) orelse return null;
    return @ptrCast(@alignCast(p));
}

const multiarch_lib_dirs = switch (builtin.cpu.arch) {
    .x86 => [_][]const u8{
        "/usr/lib32/",
        "/usr/lib/i386-linux-gnu/",
        "/usr/lib/",
    },
    .aarch64 => [_][]const u8{
        "/usr/lib64/",
        "/usr/lib/aarch64-linux-gnu/",
        "/usr/lib/",
    },
    else => [_][]const u8{
        "/usr/lib64/", // Solus, Fedora, openSUSE
        "/usr/lib/x86_64-linux-gnu/", // Pop!_OS, Ubuntu, Debian
        "/usr/lib/", // Arch, Manjaro
    },
};

fn dlopenMultiarch(sonames: []const [*:0]const u8, flags: c_int) ?*anyopaque {
    for (sonames) |name| {
        if (dlopen(name, flags)) |h| return h;
    }
    var path_buf: [256]u8 = undefined;
    for (sonames) |name| {
        const span = std.mem.span(name);
        for (multiarch_lib_dirs) |dir| {
            const full = std.fmt.bufPrint(path_buf[0 .. path_buf.len - 1], "{s}{s}", .{ dir, span }) catch continue;
            path_buf[full.len] = 0;
            if (dlopen(@ptrCast(&path_buf), flags)) |h| return h;
        }
    }
    return null;
}

fn ensureX11Connected() bool {
    if (g_x11.probed) return g_x11.available;
    g_x11.probed = true;

    const h = dlopenMultiarch(&.{ "libX11.so.6", "libX11.so" }, RTLD_NOW | RTLD_GLOBAL) orelse return false;

    if (x11Sym(h, XInitThreadsFn, "XInitThreads")) |init_threads| {
        _ = init_threads();
    }

    const open_disp = x11Sym(h, XOpenDisplayFn, "XOpenDisplay") orelse return false;
    const def_screen = x11Sym(h, XDefaultScreenFn, "XDefaultScreen") orelse return false;
    const root_win = x11Sym(h, XRootWindowFn, "XRootWindow") orelse return false;
    const disp_w = x11Sym(h, XDisplayDimFn, "XDisplayWidth") orelse return false;
    const disp_h = x11Sym(h, XDisplayDimFn, "XDisplayHeight") orelse return false;
    const intern_atom = x11Sym(h, XInternAtomFn, "XInternAtom") orelse return false;
    const create_win = x11Sym(h, XCreateWindowFn, "XCreateWindow") orelse return false;
    const map_win = x11Sym(h, XMapWindowFn, "XMapWindow") orelse return false;
    const flush_fn = x11Sym(h, XFlushFn, "XFlush") orelse return false;
    const pending_fn = x11Sym(h, XPendingFn, "XPending") orelse return false;
    const next_ev_fn = x11Sym(h, XNextEventFn, "XNextEvent") orelse return false;

    const disp = open_disp(null) orelse return false;
    const scr = def_screen(disp);
    const root = root_win(disp, scr);
    const dw = disp_w(disp, scr);
    const dh = disp_h(disp, scr);

    g_x11.display = disp;
    g_x11.screen = scr;
    g_x11.root = root;
    g_x11.primary_width = if (dw > 0) @intCast(dw) else 1920;
    g_x11.primary_height = if (dh > 0) @intCast(dh) else 1080;
    g_x11.wm_delete_window = intern_atom(disp, "WM_DELETE_WINDOW", 0);
    g_x11.net_wm_state = intern_atom(disp, "_NET_WM_STATE", 0);
    g_x11.net_wm_state_fullscreen = intern_atom(disp, "_NET_WM_STATE_FULLSCREEN", 0);
    g_x11.wm_protocols = intern_atom(disp, "WM_PROTOCOLS", 0);
    g_x11.net_wm_icon = intern_atom(disp, "_NET_WM_ICON", 0);
    g_x11.net_wm_name = intern_atom(disp, "_NET_WM_NAME", 0);
    g_x11.net_wm_pid = intern_atom(disp, "_NET_WM_PID", 0);
    g_x11.utf8_string = intern_atom(disp, "UTF8_STRING", 0);
    g_x11.fn_create_window = create_win;
    g_x11.fn_select_input = x11Sym(h, XSelectInputFn, "XSelectInput");
    g_x11.fn_store_name = x11Sym(h, XStoreNameFn, "XStoreName");
    g_x11.fn_set_wm_protocols = x11Sym(h, XSetWMProtocolsFn, "XSetWMProtocols");
    g_x11.fn_change_property = x11Sym(h, XChangePropertyFn, "XChangeProperty");
    g_x11.fn_map_window = map_win;
    g_x11.fn_unmap_window = x11Sym(h, XUnmapWindowFn, "XUnmapWindow");
    g_x11.fn_move_window = x11Sym(h, XMoveWindowFn, "XMoveWindow");
    g_x11.fn_resize_window = x11Sym(h, XResizeWindowFn, "XResizeWindow");
    g_x11.fn_translate_coords = x11Sym(h, XTranslateCoordinatesFn, "XTranslateCoordinates");
    g_x11.fn_send_event = x11Sym(h, XSendEventFn, "XSendEvent");
    g_x11.fn_flush = flush_fn;
    g_x11.fn_pending = pending_fn;
    g_x11.fn_next_event = next_ev_fn;
    g_x11.fn_create_bitmap_from_data = x11Sym(h, XCreateBitmapFromDataFn, "XCreateBitmapFromData");
    g_x11.fn_create_pixmap_cursor = x11Sym(h, XCreatePixmapCursorFn, "XCreatePixmapCursor");
    g_x11.fn_create_font_cursor = x11Sym(h, XCreateFontCursorFn, "XCreateFontCursor");
    g_x11.fn_free_cursor = x11Sym(h, XFreeCursorFn, "XFreeCursor");
    g_x11.fn_define_cursor = x11Sym(h, XDefineCursorFn, "XDefineCursor");
    g_x11.fn_undefine_cursor = x11Sym(h, XUndefineCursorFn, "XUndefineCursor");
    g_x11.fn_free_pixmap = x11Sym(h, XFreePixmapFn, "XFreePixmap");
    g_x11.fn_get_geometry = x11Sym(h, XGetGeometryFn, "XGetGeometry");
    g_x11.fn_query_pointer = x11Sym(h, XQueryPointerFn, "XQueryPointer");
    g_x11.fn_warp_pointer = x11Sym(h, XWarpPointerFn, "XWarpPointer");
    g_x11.fn_grab_pointer = x11Sym(h, XGrabPointerFn, "XGrabPointer");
    g_x11.fn_ungrab_pointer = x11Sym(h, XUngrabPointerFn, "XUngrabPointer");
    g_x11.fn_change_active_pointer_grab = x11Sym(h, XChangeActivePointerGrabFn, "XChangeActivePointerGrab");
    g_x11.fn_get_event_data = x11Sym(h, XGetEventDataFn, "XGetEventData");
    g_x11.fn_free_event_data = x11Sym(h, XFreeEventDataFn, "XFreeEventData");

    if (dlopenMultiarch(&.{ "libXcursor.so.1", "libXcursor.so" }, RTLD_NOW)) |xch| {
        g_x11.fn_xcursor_create = x11Sym(xch, XcursorImageCreateFn, "XcursorImageCreate");
        g_x11.fn_xcursor_load = x11Sym(xch, XcursorImageLoadCursorFn, "XcursorImageLoadCursor");
        g_x11.fn_xcursor_destroy = x11Sym(xch, XcursorImageDestroyFn, "XcursorImageDestroy");
    }

    // Enable XInput2 XI_RawMotion for unbounded relative mouse deltas (FPS / 3D look on X11 & XWayland).
    if (g_x11.fn_get_event_data != null and g_x11.fn_free_event_data != null) {
        if (x11Sym(h, XQueryExtensionFn, "XQueryExtension")) |qext| {
            var xi_op: c_int = 0;
            var xi_ev: c_int = 0;
            var xi_err: c_int = 0;
            if (qext(disp, "XInputExtension", &xi_op, &xi_ev, &xi_err) != 0) {
                if (dlopenMultiarch(&.{ "libXi.so.6", "libXi.so" }, RTLD_NOW)) |xih| {
                    const xi_ver = x11Sym(xih, XIQueryVersionFn, "XIQueryVersion");
                    const xi_sel = x11Sym(xih, XISelectEventsFn, "XISelectEvents");
                    if (xi_ver != null and xi_sel != null) {
                        var maj: c_int = 2;
                        var min: c_int = 0;
                        if (xi_ver.?(disp, &maj, &min) == 0 and maj >= 2) {
                            var mask_bytes = [_]u8{ 0, 0, 0, 0 };
                            // XI_RawMotion = 17 -> byte 2, bit 1
                            mask_bytes[2] |= (1 << 1);
                            const em = XIEventMask{
                                .deviceid = 1, // XIAllMasterDevices
                                .mask_len = mask_bytes.len,
                                .mask = &mask_bytes,
                            };
                            if (xi_sel.?(disp, root, &em, 1) == 0) {
                                g_x11.xi_opcode = xi_op;
                                g_x11.xi_raw_active = true;
                            }
                        }
                    }
                }
            }
        }
    }

    // Query primary monitor dimensions & refresh rate via libXrandr when available.
    // On multi-monitor X11/XWayland desktops DisplayWidth returns the combined bounding box
    // (e.g. 7104x2160), and XWayland fractional scaling can inflate XRRMonitorInfo dimensions
    // (e.g. 3264x1836 on a physical 1920x1080 panel). Querying the primary connector's DRM
    // preferred mode yields the true physical hardware resolution without XWayland bloat.
    if (dlopenMultiarch(&.{ "libXrandr.so.2", "libXrandr.so" }, RTLD_NOW)) |rh| {
        if (x11Sym(rh, XRRGetMonitorsFn, "XRRGetMonitors")) |rr_mons| {
            const rr_free_mons = x11Sym(rh, XRRFreeMonitorsFn, "XRRFreeMonitors");
            const get_atom_name = x11Sym(h, XGetAtomNameFn, "XGetAtomName");
            const xfree_fn = x11Sym(h, XFreeFn, "XFree");
            var nmon: c_int = 0;
            if (rr_mons(disp, root, 1, &nmon)) |mons| {
                defer if (rr_free_mons) |fm| fm(mons);
                if (nmon > 0) {
                    const count: usize = @intCast(nmon);
                    const store_cnt = @min(count, g_x11.monitors.len);
                    g_x11.monitor_count = store_cnt;
                    var chosen: usize = 0;
                    var has_primary = false;
                    for (0..count) |mi| {
                        const x11_w: u32 = if (mons[mi].width > 0) @intCast(mons[mi].width) else 1920;
                        const x11_h: u32 = if (mons[mi].height > 0) @intCast(mons[mi].height) else 1080;
                        var mw_u: u32 = x11_w;
                        var mh_u: u32 = x11_h;
                        if (mons[mi].name != 0) {
                            if (get_atom_name) |gan| {
                                if (gan(disp, mons[mi].name)) |cname_z| {
                                    defer if (xfree_fn) |xf| {
                                        _ = xf(@ptrCast(cname_z));
                                    };
                                    if (queryDrmConnectorNativeMode(std.mem.span(cname_z))) |phys| {
                                        mw_u = phys.w;
                                        mh_u = phys.h;
                                    }
                                }
                            }
                        }
                        if (mi < store_cnt) {
                            g_x11.monitors[mi] = .{
                                .x = mons[mi].x,
                                .y = mons[mi].y,
                                .x11_w = x11_w,
                                .x11_h = x11_h,
                                .phys_w = mw_u,
                                .phys_h = mh_u,
                                .primary = mons[mi].primary != 0,
                            };
                        }
                        if (mw_u > g_x11.max_width) g_x11.max_width = mw_u;
                        if (mh_u > g_x11.max_height) g_x11.max_height = mh_u;
                        if (mons[mi].primary != 0 and !has_primary) {
                            chosen = mi;
                            has_primary = true;
                        }
                    }
                    // Ensure g_x11.monitors[0] is always the primary display (\\.\DISPLAY1) per Win32 convention.
                    if (chosen > 0 and chosen < store_cnt) {
                        const tmp = g_x11.monitors[0];
                        g_x11.monitors[0] = g_x11.monitors[chosen];
                        g_x11.monitors[chosen] = tmp;
                    }
                    if (store_cnt > 0) {
                        g_x11.monitors[0].primary = true;
                        for (1..store_cnt) |mi| g_x11.monitors[mi].primary = false;
                    }
                    // Track whichever monitor currently holds the cursor for default window placement.
                    g_x11.cursor_monitor_idx = 0;
                    if (g_x11.fn_query_pointer) |qp| {
                        var root_ret: u64 = 0;
                        var child_ret: u64 = 0;
                        var rx: c_int = 0;
                        var ry: c_int = 0;
                        var wx: c_int = 0;
                        var wy: c_int = 0;
                        var mask_ret: c_uint = 0;
                        if (qp(disp, root, &root_ret, &child_ret, &rx, &ry, &wx, &wy, &mask_ret) != 0) {
                            for (0..store_cnt) |mi| {
                                const m = g_x11.monitors[mi];
                                const mw_i: i32 = @intCast(m.x11_w);
                                const mh_i: i32 = @intCast(m.x11_h);
                                if (rx >= m.x and rx < m.x + mw_i and ry >= m.y and ry < m.y + mh_i) {
                                    g_x11.cursor_monitor_idx = mi;
                                    break;
                                }
                            }
                        }
                    }
                    if (store_cnt > 0) {
                        const pm = g_x11.monitors[0];
                        g_x11.primary_x = pm.x;
                        g_x11.primary_y = pm.y;
                        g_x11.primary_width = pm.phys_w;
                        g_x11.primary_height = pm.phys_h;
                    } else if (chosen < count) {
                        g_x11.primary_x = mons[chosen].x;
                        g_x11.primary_y = mons[chosen].y;
                        if (mons[chosen].width > 0 and mons[chosen].height > 0) {
                            g_x11.primary_width = @intCast(mons[chosen].width);
                            g_x11.primary_height = @intCast(mons[chosen].height);
                        }
                    }
                    if (g_x11.primary_width > g_x11.max_width) g_x11.max_width = g_x11.primary_width;
                    if (g_x11.primary_height > g_x11.max_height) g_x11.max_height = g_x11.primary_height;
                }
            }
        }
        const rr_get = x11Sym(rh, XRRGetScreenInfoFn, "XRRGetScreenInfo");
        const rr_rate = x11Sym(rh, XRRConfigCurrentRateFn, "XRRConfigCurrentRate");
        const rr_free = x11Sym(rh, XRRFreeScreenConfigInfoFn, "XRRFreeScreenConfigInfo");
        if (rr_get != null and rr_rate != null and rr_free != null) {
            if (rr_get.?(disp, root)) |sc| {
                defer rr_free.?(sc);
                const rate = rr_rate.?(sc);
                if (rate >= 24) {
                    g_x11.primary_refresh_hz = @intCast(rate);
                }
            }
        }
    }

    g_x11.available = true;
    return true;
}

pub const WaylandSyncState = struct {
    explicit_sync_requested: bool,
    explicit_sync_supported: bool,
    explicit_sync_active: bool,
    tearing_requested: bool,
    tearing_supported: bool,
    tearing_active: bool,
};

fn parseOptionalBoolSlice(raw: ?[]const u8) ?bool {
    const s = raw orelse return null;
    if (s.len == 0) return null;
    if (std.mem.eql(u8, s, "0") or
        std.ascii.eqlIgnoreCase(s, "false") or
        std.ascii.eqlIgnoreCase(s, "no") or
        std.ascii.eqlIgnoreCase(s, "off"))
    {
        return false;
    }
    return true;
}

fn getenvSlice(name: [*:0]const u8) ?[]const u8 {
    const raw = getenv(name) orelse return null;
    const s = std.mem.span(raw);
    return if (s.len > 0) s else null;
}

pub fn resolveWaylandSyncState(
    env_explicit_sync: ?[]const u8,
    env_allow_tearing: ?[]const u8,
    compositor_has_syncobj: bool,
    compositor_has_tearing: bool,
) WaylandSyncState {
    const explicit_req = parseOptionalBoolSlice(env_explicit_sync) orelse true;
    const tearing_req = parseOptionalBoolSlice(env_allow_tearing) orelse true;
    return .{
        .explicit_sync_requested = explicit_req,
        .explicit_sync_supported = compositor_has_syncobj,
        .explicit_sync_active = explicit_req and compositor_has_syncobj,
        .tearing_requested = tearing_req,
        .tearing_supported = compositor_has_tearing,
        .tearing_active = tearing_req and compositor_has_tearing,
    };
}

pub fn queryWaylandSyncState() WaylandSyncState {
    if (!builtin.is_test and !shouldUseX11()) {
        _ = ensureWlClientConnected();
    }
    const env_sync = getenvSlice("PISCO_WAYLAND_EXPLICIT_SYNC");
    const env_tear = getenvSlice("PISCO_WAYLAND_TEARING") orelse getenvSlice("VODKA_WAYLAND_TEARING");
    return resolveWaylandSyncState(
        env_sync,
        env_tear,
        g_wl_client.has_drm_syncobj,
        g_wl_client.has_tearing_control,
    );
}

pub fn isWaylandExplicitSyncActive() bool {
    return queryWaylandSyncState().explicit_sync_active;
}

pub fn isWaylandTearingAllowed() bool {
    return queryWaylandSyncState().tearing_active;
}

pub fn setTestWaylandProtocolCaps(has_syncobj: bool, has_tearing: bool) void {
    g_wl_client.has_drm_syncobj = has_syncobj;
    g_wl_client.has_tearing_control = has_tearing;
}

pub fn decidePreferWaylandOverX11(
    proton_enable_wayland: bool,
    vodka_force_wayland: bool,
    disable_legacy_x11: bool,
    has_wayland_display: bool,
    has_gamescope_wayland: bool,
) bool {
    if (proton_enable_wayland or vodka_force_wayland) return true;
    if (has_gamescope_wayland) return true;
    if (disable_legacy_x11 and has_wayland_display) return true;
    return false;
}

pub fn shouldUseX11() bool {
    if (builtin.is_test) return false;
    const force_wl = envFlagEnabled("PROTON_ENABLE_WAYLAND") or envFlagEnabled("VODKA_FORCE_WAYLAND");
    if (force_wl) return false;
    switch (game_fixes.activeFlags().display_backend) {
        .wayland => return false,
        .x11 => return ensureX11Connected(),
        .auto => {},
    }
    const has_gamescope = getenvSlice("GAMESCOPE_WAYLAND_DISPLAY") != null;
    const has_wl = getenvSlice("WAYLAND_DISPLAY") != null;
    if (decidePreferWaylandOverX11(false, false, envFlagEnabled("PISCO_DISABLE_LEGACY_X11"), has_wl, has_gamescope)) {
        return false;
    }
    const disp = getenv("DISPLAY") orelse return false;
    if (disp[0] == 0) return false;
    return ensureX11Connected();
}

pub const DisplaySize = display_probe.DisplaySize;

pub fn setDisplayModeOverrideForMonitor(mon_idx: usize, w: u32, h: u32, hz: u32) void {
    if (mon_idx < g_monitor_overrides.len) {
        g_monitor_overrides[mon_idx] = .{ .active = true, .w = w, .h = h, .hz = hz };
    }
    if (mon_idx == 0) display_probe.setDisplayModeOverride(w, h, hz);
}

pub fn resetDisplayModeOverrideForMonitor(mon_idx: usize) void {
    if (mon_idx < g_monitor_overrides.len) {
        g_monitor_overrides[mon_idx] = .{};
    }
    if (mon_idx == 0) display_probe.resetDisplayModeOverride();
}

pub fn setDisplayModeOverride(w: u32, h: u32, hz: u32) void {
    setDisplayModeOverrideForMonitor(0, w, h, hz);
}

pub fn resetDisplayModeOverride() void {
    g_monitor_overrides = @splat(.{});
    display_probe.resetDisplayModeOverride();
}

fn activeMonitorEntries() []const X11MonitorEntry {
    if (g_test_monitor_count > 0) return g_test_monitors[0..g_test_monitor_count];
    if (!builtin.is_test and shouldUseX11() and g_x11.available and g_x11.monitor_count > 0) {
        return g_x11.monitors[0..g_x11.monitor_count];
    }
    if (!builtin.is_test and !shouldUseX11() and ensureWlClientConnected() and g_wl_client.monitor_count > 0) {
        return g_wl_client.monitors[0..g_wl_client.monitor_count];
    }
    return &.{};
}

pub fn getMonitorCount() usize {
    const entries = activeMonitorEntries();
    return if (entries.len > 0) entries.len else 1;
}

pub fn getMonitorByIndex(idx: usize) ?MonitorDesc {
    const entries = activeMonitorEntries();
    const hz = getPrimaryRefreshHz();
    if (entries.len == 0) {
        if (idx != 0) return null;
        const prim = getPrimaryDisplaySize();
        return .{
            .index = 0,
            .x = 0,
            .y = 0,
            .w = prim.w,
            .h = prim.h,
            .hz = hz,
            .primary = true,
            .x11_x = 0,
            .x11_y = 0,
            .x11_w = prim.w,
            .x11_h = prim.h,
        };
    }
    if (idx >= entries.len) return null;
    const pm = entries[0];
    const m = entries[idx];
    const pm_phys_w: i32 = @intCast(if (pm.phys_w > 0) pm.phys_w else 1920);
    const pm_phys_h: i32 = @intCast(if (pm.phys_h > 0) pm.phys_h else 1080);
    const pm_x11_w: i32 = @intCast(if (pm.x11_w > 0) pm.x11_w else pm.phys_w);
    const pm_x11_h: i32 = @intCast(if (pm.x11_h > 0) pm.x11_h else pm.phys_h);
    const m_phys_w: i32 = @intCast(if (m.phys_w > 0) m.phys_w else 1920);
    const m_phys_h: i32 = @intCast(if (m.phys_h > 0) m.phys_h else 1080);
    const m_x11_w: i32 = @intCast(if (m.x11_w > 0) m.x11_w else m.phys_w);
    const m_x11_h: i32 = @intCast(if (m.x11_h > 0) m.x11_h else m.phys_h);

    // Pack secondary monitors contiguously in physical Win32 coordinates relative to
    // primary (0,0) so XWayland fractional scaling inflation (e.g. 3264x1836 on a 1080p
    // panel) never creates dead gaps or overlapping Win32 monitor rectangles.
    const win_x: i32 = if (idx == 0)
        0
    else if (m.x >= pm.x + pm_x11_w)
        pm_phys_w + (m.x - (pm.x + pm_x11_w))
    else if (m.x + m_x11_w <= pm.x)
        -m_phys_w - (pm.x - (m.x + m_x11_w))
    else
        m.x - pm.x;

    const win_y: i32 = if (idx == 0)
        0
    else if (m.y >= pm.y + pm_x11_h)
        pm_phys_h + (m.y - (pm.y + pm_x11_h))
    else if (m.y + m_x11_h <= pm.y)
        -m_phys_h - (pm.y - (m.y + m_x11_h))
    else
        m.y - pm.y;

    return .{
        .index = idx,
        .x = win_x,
        .y = win_y,
        .w = @intCast(m_phys_w),
        .h = @intCast(m_phys_h),
        .hz = hz,
        .primary = (idx == 0),
        .x11_x = m.x,
        .x11_y = m.y,
        .x11_w = @intCast(m_x11_w),
        .x11_h = @intCast(m_x11_h),
    };
}

pub fn getMonitorActiveSize(idx: usize) DisplaySize {
    if (idx < g_monitor_overrides.len and g_monitor_overrides[idx].active and g_monitor_overrides[idx].w >= 320 and g_monitor_overrides[idx].h >= 200) {
        return .{ .w = g_monitor_overrides[idx].w, .h = g_monitor_overrides[idx].h };
    }
    if (idx == 0) {
        if (display_probe.getModeOverrideSize()) |ov| return ov;
    }
    if (getMonitorByIndex(idx)) |m| return .{ .w = m.w, .h = m.h };
    return getPrimaryDisplaySize();
}

pub fn getMonitorActiveHz(idx: usize) u32 {
    if (idx < g_monitor_overrides.len and g_monitor_overrides[idx].active and g_monitor_overrides[idx].hz >= 24) {
        return g_monitor_overrides[idx].hz;
    }
    if (idx == 0) {
        if (display_probe.getModeOverrideHz()) |hz| return hz;
    }
    return getPrimaryRefreshHz();
}

pub fn parseDisplayDeviceIndexA(dev_opt: ?[*:0]const u8) usize {
    const dev_z = dev_opt orelse return 0;
    const s = std.mem.span(dev_z);
    return parseDisplayDeviceSlice(s);
}

pub fn parseDisplayDeviceIndexW(dev_opt: ?[*:0]const u16) usize {
    const dev_z = dev_opt orelse return 0;
    var buf: [64]u8 = undefined;
    var len: usize = 0;
    while (len < buf.len and dev_z[len] != 0) : (len += 1) {
        const ch = dev_z[len];
        buf[len] = if (ch < 128) @intCast(ch) else '?';
    }
    return parseDisplayDeviceSlice(buf[0..len]);
}

fn parseDisplayDeviceSlice(s: []const u8) usize {
    const marker = "display";
    if (s.len < marker.len + 1) return 0;
    var i: usize = 0;
    while (i + marker.len < s.len) : (i += 1) {
        var matched = true;
        for (marker, 0..) |mc, j| {
            if (std.ascii.toLower(s[i + j]) != mc) {
                matched = false;
                break;
            }
        }
        if (matched) {
            var pos = i + marker.len;
            var num: usize = 0;
            var digits: usize = 0;
            while (pos < s.len and s[pos] >= '0' and s[pos] <= '9') : (pos += 1) {
                num = num * 10 + (s[pos] - '0');
                digits += 1;
            }
            if (digits > 0 and num >= 1) {
                const idx = num - 1;
                if (idx < getMonitorCount()) return idx;
            }
            return 0;
        }
    }
    return 0;
}

pub fn findMonitorIndexForPoint(wx: i32, wy: i32) usize {
    const count = getMonitorCount();
    var best_idx: usize = 0;
    var best_dist: i64 = std.math.maxInt(i64);
    for (0..count) |i| {
        const m = getMonitorByIndex(i) orelse continue;
        const mw: i32 = @intCast(m.w);
        const mh: i32 = @intCast(m.h);
        if (wx >= m.x and wx < m.x + mw and wy >= m.y and wy < m.y + mh) {
            return i;
        }
        const cx: i64 = @as(i64, m.x) + @divTrunc(@as(i64, mw), 2);
        const cy: i64 = @as(i64, m.y) + @divTrunc(@as(i64, mh), 2);
        const dx = @as(i64, wx) - cx;
        const dy = @as(i64, wy) - cy;
        const dist = dx * dx + dy * dy;
        if (dist < best_dist) {
            best_dist = dist;
            best_idx = i;
        }
    }
    return best_idx;
}

pub fn findMonitorIndexForX11Point(rx: i32, ry: i32) usize {
    const count = getMonitorCount();
    var best_idx: usize = 0;
    var best_dist: i64 = std.math.maxInt(i64);
    for (0..count) |i| {
        const m = getMonitorByIndex(i) orelse continue;
        const mw: i32 = @intCast(m.x11_w);
        const mh: i32 = @intCast(m.x11_h);
        if (rx >= m.x11_x and rx < m.x11_x + mw and ry >= m.x11_y and ry < m.x11_y + mh) {
            return i;
        }
        const cx: i64 = @as(i64, m.x11_x) + @divTrunc(@as(i64, mw), 2);
        const cy: i64 = @as(i64, m.x11_y) + @divTrunc(@as(i64, mh), 2);
        const dx = @as(i64, rx) - cx;
        const dy = @as(i64, ry) - cy;
        const dist = dx * dx + dy * dy;
        if (dist < best_dist) {
            best_dist = dist;
            best_idx = i;
        }
    }
    return best_idx;
}

pub const X11Point = struct { x: i32, y: i32 };

pub fn winCoordsToX11(wx: i32, wy: i32) X11Point {
    const idx = findMonitorIndexForPoint(wx, wy);
    const m = getMonitorByIndex(idx) orelse return .{ .x = wx, .y = wy };
    const rel_x: i64 = wx - m.x;
    const rel_y: i64 = wy - m.y;
    const sx: i32 = if (m.w > 0 and m.x11_w > 0 and m.x11_w != m.w)
        @intCast(@divTrunc(rel_x * @as(i64, m.x11_w), @as(i64, m.w)))
    else
        @intCast(rel_x);
    const sy: i32 = if (m.h > 0 and m.x11_h > 0 and m.x11_h != m.h)
        @intCast(@divTrunc(rel_y * @as(i64, m.x11_h), @as(i64, m.h)))
    else
        @intCast(rel_y);
    return .{
        .x = m.x11_x + sx,
        .y = m.x11_y + sy,
    };
}

pub fn getVirtualScreenBounds() Rect {
    const count = getMonitorCount();
    var min_x: i32 = std.math.maxInt(i32);
    var min_y: i32 = std.math.maxInt(i32);
    var max_x: i32 = std.math.minInt(i32);
    var max_y: i32 = std.math.minInt(i32);
    for (0..count) |i| {
        const m = getMonitorByIndex(i) orelse continue;
        const r = m.x + @as(i32, @intCast(m.w));
        const b = m.y + @as(i32, @intCast(m.h));
        if (m.x < min_x) min_x = m.x;
        if (m.y < min_y) min_y = m.y;
        if (r > max_x) max_x = r;
        if (b > max_y) max_y = b;
    }
    if (min_x >= max_x or min_y >= max_y) {
        const d = getActiveDisplaySize();
        return .{ .left = 0, .top = 0, .right = @intCast(d.w), .bottom = @intCast(d.h) };
    }
    return .{ .left = min_x, .top = min_y, .right = max_x, .bottom = max_y };
}

pub fn getActiveDisplaySize() DisplaySize {
    return getMonitorActiveSize(0);
}

pub fn getActiveRefreshHz() u32 {
    return getMonitorActiveHz(0);
}

pub fn getMaxDisplaySize() DisplaySize {
    const prim = getPrimaryDisplaySize();
    if (builtin.is_test) return prim;
    if (shouldUseX11() and g_x11.available) {
        return .{
            .w = @max(prim.w, g_x11.max_width),
            .h = @max(prim.h, g_x11.max_height),
        };
    }
    return prim;
}

pub fn getPrimaryRefreshHz() u32 {
    if (parseEnvRefreshHz()) |hz| return hz;
    if (builtin.is_test) return 60;
    if (shouldUseX11() and g_x11.available) {
        return if (g_x11.primary_refresh_hz >= 24) g_x11.primary_refresh_hz else 60;
    }
    _ = ensureWlClientConnected();
    return if (g_wl_client.primary_refresh_hz >= 24) g_wl_client.primary_refresh_hz else 60;
}

pub fn getPrimaryDisplaySize() DisplaySize {
    if (builtin.is_test) return .{ .w = 1920, .h = 1080 };
    if (shouldUseX11() and g_x11.available) {
        return .{
            .w = if (g_x11.primary_width > 0) g_x11.primary_width else 1920,
            .h = if (g_x11.primary_height > 0) g_x11.primary_height else 1080,
        };
    }
    _ = ensureWlClientConnected();
    return .{
        .w = if (g_wl_client.primary_width > 0) g_wl_client.primary_width else 1920,
        .h = if (g_wl_client.primary_height > 0) g_wl_client.primary_height else 1080,
    };
}

fn wlRegistryGlobalCb(_: ?*anyopaque, reg: ?*anyopaque, name: u32, iface_c: [*:0]const u8, version: u32) callconv(.c) void {
    const iface = std.mem.span(iface_c);
    if (std.mem.eql(u8, iface, "wl_compositor") and g_wl_client.compositor == null) {
        if (g_wl_client.fn_marshal_bind) |bind_fn| {
            if (g_wl_client.iface_compositor) |ci| {
                const ver = @min(version, 4);
                g_wl_client.compositor = bind_fn(reg, 0, ci, ver, name, iface_c, ver, null);
            }
        }
    } else if (std.mem.eql(u8, iface, "xdg_wm_base") and g_wl_client.xdg_wm_base == null) {
        if (g_wl_client.fn_marshal_bind) |bind_fn| {
            const ver = @min(version, 2);
            const wm = bind_fn(reg, 0, &g_xdg_wm_base_interface, ver, name, iface_c, ver, null);
            g_wl_client.xdg_wm_base = wm;
            if (wm != null) {
                if (g_wl_client.fn_add_listener) |al| _ = al(wm, &g_xdg_wm_base_listener, null);
            }
        }
    } else if (std.mem.eql(u8, iface, "wp_viewporter") and g_wl_client.viewporter == null) {
        if (g_wl_client.fn_marshal_bind) |bind_fn| {
            g_wl_client.viewporter = bind_fn(reg, 0, &g_wp_viewporter_interface, 1, name, iface_c, 1, null);
        }
    } else if (std.mem.eql(u8, iface, "wp_cursor_shape_manager_v1") and g_wl_client.cursor_shape_mgr == null) {
        if (g_wl_client.fn_marshal_bind) |bind_fn| {
            g_wl_client.cursor_shape_mgr = bind_fn(reg, 0, &g_wp_cursor_shape_manager_interface, 1, name, iface_c, 1, null);
            attachWaylandPointerExtensions();
        }
    } else if (std.mem.eql(u8, iface, "zwp_relative_pointer_manager_v1") and g_wl_client.rel_pointer_mgr == null) {
        if (g_wl_client.fn_marshal_bind) |bind_fn| {
            g_wl_client.rel_pointer_mgr = bind_fn(reg, 0, &g_zwp_relative_pointer_manager_interface, 1, name, iface_c, 1, null);
            attachWaylandPointerExtensions();
        }
    } else if (std.mem.eql(u8, iface, "zwp_pointer_constraints_v1") and g_wl_client.pointer_constraints == null) {
        if (g_wl_client.fn_marshal_bind) |bind_fn| {
            g_wl_client.pointer_constraints = bind_fn(reg, 0, &g_zwp_pointer_constraints_interface, 1, name, iface_c, 1, null);
        }
    } else if (std.mem.eql(u8, iface, "wp_linux_drm_syncobj_manager_v1")) {
        g_wl_client.has_drm_syncobj = true;
    } else if (std.mem.eql(u8, iface, "wp_tearing_control_manager_v1")) {
        g_wl_client.has_tearing_control = true;
    } else if (std.mem.eql(u8, iface, "wl_seat") and g_wl_client.seat == null) {
        if (g_wl_client.fn_marshal_bind) |bind_fn| {
            if (g_wl_client.iface_seat) |si| {
                const ver = @min(version, 5);
                const seat = bind_fn(reg, 0, si, ver, name, iface_c, ver, null);
                g_wl_client.seat = seat;
                if (seat != null) {
                    if (g_wl_client.fn_add_listener) |al| _ = al(seat, &g_wl_seat_listener, null);
                }
            }
        }
    } else if (std.mem.eql(u8, iface, "wl_output")) {
        if (g_wl_client.fn_marshal_bind) |bind_fn| {
            if (g_wl_client.iface_output) |oi| {
                const ver = @min(version, 3);
                const out = bind_fn(reg, 0, oi, ver, name, iface_c, ver, null);
                if (out != null) {
                    const slot = g_wl_client.monitor_count;
                    if (slot < g_wl_client.monitors.len) {
                        g_wl_client.monitor_count = slot + 1;
                    }
                    if (g_wl_client.fn_add_listener) |al| _ = al(out, &g_wl_output_listener, @ptrFromInt(slot));
                }
            }
        }
    }
}

fn wlRegistryRemoveCb(_: ?*anyopaque, _: ?*anyopaque, _: u32) callconv(.c) void {}

const g_wl_reg_listener = WlRegistryListener{
    .global = wlRegistryGlobalCb,
    .global_remove = wlRegistryRemoveCb,
};

fn ensureWlClientConnected() bool {
    if (g_wl_client.probed) return g_wl_client.available;
    g_wl_client.probed = true;
    if (getenv("XDG_RUNTIME_DIR") == null or getenv("WAYLAND_DISPLAY") == null) return false;
    const h = dlopenMultiarch(&.{ "libwayland-client.so.0", "libwayland-client.so" }, RTLD_NOW) orelse return false;

    const connect: WlDisplayConnectFn = @ptrCast(@alignCast(dlsym(h, "wl_display_connect") orelse return false));
    const roundtrip: WlDisplayRoundtripFn = @ptrCast(@alignCast(dlsym(h, "wl_display_roundtrip") orelse return false));
    const dispatch_p: WlDisplayDispatchPendingFn = @ptrCast(@alignCast(dlsym(h, "wl_display_dispatch_pending") orelse return false));
    const flush_fn: WlDisplayFlushFn = @ptrCast(@alignCast(dlsym(h, "wl_display_flush") orelse return false));
    const add_listener: WlProxyAddListenerFn = @ptrCast(@alignCast(dlsym(h, "wl_proxy_add_listener") orelse return false));
    const proxy_destroy: WlProxyDestroyFn = @ptrCast(@alignCast(dlsym(h, "wl_proxy_destroy") orelse return false));
    const marshal_ctor_raw = dlsym(h, "wl_proxy_marshal_constructor") orelse return false;
    const marshal_ctor0: WlProxyMarshalCtor0Fn = @ptrCast(@alignCast(marshal_ctor_raw));
    const marshal_ctor_obj: WlProxyMarshalCtorObjFn = @ptrCast(@alignCast(marshal_ctor_raw));
    const marshal_ctor_lock: WlProxyMarshalCtorLockFn = @ptrCast(@alignCast(marshal_ctor_raw));
    const marshal_bind: WlProxyMarshalCtorBindFn = @ptrCast(@alignCast(dlsym(h, "wl_proxy_marshal_constructor_versioned") orelse return false));
    const marshal_raw = dlsym(h, "wl_proxy_marshal") orelse return false;
    const marshal0: WlProxyMarshal0Fn = @ptrCast(@alignCast(marshal_raw));
    const marshal_u32: WlProxyMarshalU32Fn = @ptrCast(@alignCast(marshal_raw));
    const marshal_u32x2: WlProxyMarshalU32x2Fn = @ptrCast(@alignCast(marshal_raw));
    const marshal_ptr: WlProxyMarshalPtrFn = @ptrCast(@alignCast(marshal_raw));
    const marshal_str: WlProxyMarshalStrFn = @ptrCast(@alignCast(marshal_raw));
    const marshal_i32x2: WlProxyMarshalI32x2Fn = @ptrCast(@alignCast(marshal_raw));
    const marshal_set_cursor: WlProxyMarshalSetCursorFn = @ptrCast(@alignCast(marshal_raw));

    const iface_reg = dlsym(h, "wl_registry_interface") orelse return false;
    const iface_comp = dlsym(h, "wl_compositor_interface") orelse return false;
    const iface_surf = dlsym(h, "wl_surface_interface") orelse return false;
    const iface_seat = dlsym(h, "wl_seat_interface");
    const iface_pointer = dlsym(h, "wl_pointer_interface");
    const iface_keyboard = dlsym(h, "wl_keyboard_interface");
    const iface_output = dlsym(h, "wl_output_interface");
    g_xdg_get_surf_types[1] = @ptrCast(@alignCast(iface_surf));
    g_wp_get_vp_types[1] = @ptrCast(@alignCast(iface_surf));
    if (iface_pointer) |pi| {
        g_wp_cursor_shape_get_ptr_types[1] = @ptrCast(@alignCast(pi));
        g_zwp_rel_ptr_get_types[1] = @ptrCast(@alignCast(pi));
        g_zwp_lock_ptr_types[2] = @ptrCast(@alignCast(pi));
    }
    g_zwp_lock_ptr_types[1] = @ptrCast(@alignCast(iface_surf));

    const disp = connect(null) orelse return false;
    g_wl_client.display = disp;
    g_wl_client.fn_roundtrip = roundtrip;
    g_wl_client.fn_dispatch_pending = dispatch_p;
    g_wl_client.fn_flush = flush_fn;
    g_wl_client.fn_get_fd = if (dlsym(h, "wl_display_get_fd")) |p| @ptrCast(@alignCast(p)) else null;
    g_wl_client.fn_prepare_read = if (dlsym(h, "wl_display_prepare_read")) |p| @ptrCast(@alignCast(p)) else null;
    g_wl_client.fn_cancel_read = if (dlsym(h, "wl_display_cancel_read")) |p| @ptrCast(@alignCast(p)) else null;
    g_wl_client.fn_read_events = if (dlsym(h, "wl_display_read_events")) |p| @ptrCast(@alignCast(p)) else null;
    g_wl_client.fn_add_listener = add_listener;
    g_wl_client.fn_proxy_destroy = proxy_destroy;
    g_wl_client.fn_marshal_ctor0 = marshal_ctor0;
    g_wl_client.fn_marshal_ctor_obj = marshal_ctor_obj;
    g_wl_client.fn_marshal_ctor_lock = marshal_ctor_lock;
    g_wl_client.fn_marshal_bind = marshal_bind;
    g_wl_client.fn_marshal0 = marshal0;
    g_wl_client.fn_marshal_u32 = marshal_u32;
    g_wl_client.fn_marshal_u32x2 = marshal_u32x2;
    g_wl_client.fn_marshal_ptr = marshal_ptr;
    g_wl_client.fn_marshal_str = marshal_str;
    g_wl_client.fn_marshal_i32x2 = marshal_i32x2;
    g_wl_client.fn_marshal_set_cursor = marshal_set_cursor;
    g_wl_client.iface_registry = iface_reg;
    g_wl_client.iface_compositor = iface_comp;
    g_wl_client.iface_surface = iface_surf;
    g_wl_client.iface_seat = iface_seat;
    g_wl_client.iface_pointer = iface_pointer;
    g_wl_client.iface_keyboard = iface_keyboard;
    g_wl_client.iface_output = iface_output;

    // wl_display_get_registry = opcode 1
    const reg = marshal_ctor0(disp, 1, iface_reg, null) orelse return false;
    g_wl_client.registry = reg;
    _ = add_listener(reg, &g_wl_reg_listener, null);
    _ = roundtrip(disp); // bind globals (compositor, xdg_wm_base, wl_seat)
    _ = roundtrip(disp); // receive wl_seat.capabilities -> create wl_pointer & wl_keyboard
    if (g_wl_client.compositor != null) {
        g_wl_client.available = true;
    }
    return g_wl_client.available;
}

fn pumpX11Events() void {
    if (!g_x11.available) return;
    if (g_wl_pump_lock.cmpxchgStrong(0, 1, .acquire, .monotonic) != null) return;
    defer g_wl_pump_lock.store(0, .release);

    const disp = g_x11.display orelse return;
    const xpending = g_x11.fn_pending orelse return;
    const xnext = g_x11.fn_next_event orelse return;

    while (xpending(disp) > 0) {
        var ev: XEventBuf = @splat(0);
        _ = xnext(disp, &ev);
        const ev_type = xevReadI32(&ev, 0);
        switch (ev_type) {
            2, 3 => { // KeyPress / KeyRelease
                const down = (ev_type == 2);
                const win = xevReadU64(&ev, 32);
                const hwnd = findHwndByX11Window(win);
                if (hwnd != 0 and g_foreground_hwnd == 0) g_foreground_hwnd = hwnd;
                const state = xevReadU32(&ev, 80);
                g_shift_down = (state & 1) != 0;
                g_key_state[0x10] = if ((state & 1) != 0) 0x80 else 0x00;
                g_key_state[0x11] = if ((state & 4) != 0) 0x80 else 0x00;
                g_key_state[0x12] = if ((state & 8) != 0) 0x80 else 0x00;
                const kc = xevReadU32(&ev, 84);
                const evdev_kc: u32 = if (kc >= 8) kc - 8 else 0;
                if (evdev_kc != 0) {
                    dispatchKeyEvent(hwnd, evdev_kc, down);
                }
            },
            4, 5 => { // ButtonPress / ButtonRelease
                const down = (ev_type == 4);
                const win = xevReadU64(&ev, 32);
                const hwnd = findHwndByX11Window(win);
                g_x11.pointer_inside = true;
                if (hwnd != 0) {
                    g_pointer_hwnd = hwnd;
                    if (findWin(hwnd)) |rec| {
                        if (!rec.x11_configured) syncX11WindowGeometry(hwnd);
                    }
                }
                const raw_x = xevReadI32(&ev, 64);
                const raw_y = xevReadI32(&ev, 68);
                g_x11.last_raw_x = raw_x;
                g_x11.last_raw_y = raw_y;
                g_x11.has_last_raw = true;
                const pt = mapX11PointerCoords(hwnd, raw_x, raw_y);
                const moved = (pt.x != g_cursor_x or pt.y != g_cursor_y);
                g_cursor_x = pt.x;
                g_cursor_y = pt.y;
                if (hwnd != 0 and moved and !(g_raw_mouse_registered and g_raw_mouse_nolegacy)) {
                    _ = thunkPostMessageW(hwnd, 0x0200, g_mouse_buttons_mask, packClientCoords(g_cursor_x, g_cursor_y));
                }
                const btn = xevReadU32(&ev, 84);
                switch (btn) {
                    1 => wlPtrButtonCb(null, null, 0, 0, 0x110, if (down) 1 else 0), // Left
                    2 => wlPtrButtonCb(null, null, 0, 0, 0x112, if (down) 1 else 0), // Middle
                    3 => wlPtrButtonCb(null, null, 0, 0, 0x111, if (down) 1 else 0), // Right
                    8 => wlPtrButtonCb(null, null, 0, 0, 0x113, if (down) 1 else 0), // Side
                    9 => wlPtrButtonCb(null, null, 0, 0, 0x114, if (down) 1 else 0), // Extra
                    4 => if (down) wlPtrAxisCb(null, null, 0, 0, -1), // Scroll up (+120)
                    5 => if (down) wlPtrAxisCb(null, null, 0, 0, 1), // Scroll down (-120)
                    6 => if (down) wlPtrAxisCb(null, null, 0, 1, 1), // Scroll left (-120)
                    7 => if (down) wlPtrAxisCb(null, null, 0, 1, -1), // Scroll right (+120)
                    else => {},
                }
                if (!down and !g_x11.pointer_grabbed and shouldConfineX11Pointer()) {
                    updateX11PointerGrab();
                }
            },
            6, 7 => { // MotionNotify / EnterNotify
                const win = xevReadU64(&ev, 32);
                const hwnd = findHwndByX11Window(win);
                g_pointer_hwnd = hwnd;
                g_x11.pointer_inside = true;
                if (ev_type == 6) g_x11.last_motion_ms = nowTickMs();
                if (hwnd != 0) {
                    if (ev_type == 7) {
                        syncX11WindowGeometry(hwnd);
                    } else if (findWin(hwnd)) |rec| {
                        if (!rec.x11_configured) syncX11WindowGeometry(hwnd);
                    }
                }
                const raw_x = xevReadI32(&ev, 64);
                const raw_y = xevReadI32(&ev, 68);
                if (ev_type == 6 and g_x11.warp_pending) {
                    const warp_age = nowTickMs() -% g_x11.warp_time_ms;
                    if (warp_age <= 60 and @abs(raw_x - g_x11.warp_x) <= 2 and @abs(raw_y - g_x11.warp_y) <= 2) {
                        g_x11.warp_pending = false;
                        g_x11.warp_miss_count = 0;
                        g_x11.last_raw_x = raw_x;
                        g_x11.last_raw_y = raw_y;
                        g_x11.has_last_raw = true;
                        continue;
                    }
                    g_x11.warp_miss_count +|= 1;
                    if (warp_age > 60 or g_x11.warp_miss_count >= 2) {
                        g_x11.warp_pending = false;
                        g_x11.warp_miss_count = 0;
                    }
                }
                const raw_dx: i32 = if (ev_type == 6 and g_x11.has_last_raw) raw_x - g_x11.last_raw_x else 0;
                const raw_dy: i32 = if (ev_type == 6 and g_x11.has_last_raw) raw_y - g_x11.last_raw_y else 0;
                g_x11.last_raw_x = raw_x;
                g_x11.last_raw_y = raw_y;
                g_x11.has_last_raw = true;
                const pt = mapX11PointerCoords(hwnd, raw_x, raw_y);
                g_cursor_x = pt.x;
                g_cursor_y = pt.y;
                if (hwnd != 0) {
                    if (ev_type == 7 or !g_app_active or g_foreground_hwnd == 0) {
                        if (!g_app_active or g_foreground_hwnd != hwnd) activateWindow(hwnd);
                    }
                    const target = effectiveMouseTargetHwnd(hwnd);
                    if (ev_type == 7 or (!g_x11.pointer_grabbed and shouldConfineX11Pointer())) {
                        updateX11PointerGrab();
                    }
                    if (g_capture_hwnd == 0) {
                        _ = thunkPostMessageW(target, 0x0020, target, @intCast((@as(usize, 0x0200) << 16) | 1)); // WM_SETCURSOR
                    }
                    if (!(g_raw_mouse_registered and g_raw_mouse_nolegacy)) {
                        _ = thunkPostMessageW(target, 0x0200, g_mouse_buttons_mask, packClientCoords(g_cursor_x, g_cursor_y));
                    }
                    if (g_mouse_in_pointer) {
                        const pflags = pointerMsgFlags();
                        g_pointer_frame_id +%= 1;
                        g_last_pointer_flags = @as(u32, pflags) | (if (ev_type == 7) @as(u32, 0x00020001) else @as(u32, 0x00020000));
                        g_last_button_change = 0;
                        const sp = cursorScreenPos(hwnd);
                        const lp = packClientCoords(sp.x, sp.y);
                        if (ev_type == 7) {
                            _ = thunkPostMessageW(target, 0x0249, packPointerWParam(pflags | 0x0001), lp); // WM_POINTERENTER
                        }
                        _ = thunkPostMessageW(target, 0x0245, packPointerWParam(pflags), lp); // WM_POINTERUPDATE
                    }
                    if (!g_x11.xi_raw_active and (raw_dx != 0 or raw_dy != 0)) {
                        pushRawMouse(hwnd, raw_dx, raw_dy, 0, 0);
                    }
                }
            },
            8 => { // LeaveNotify
                g_x11.has_last_raw = false;
                g_x11.pointer_inside = false;
                if (g_mouse_in_pointer) {
                    const win = xevReadU64(&ev, 32);
                    const hwnd = findHwndByX11Window(win);
                    if (hwnd != 0) {
                        g_pointer_frame_id +%= 1;
                        g_last_pointer_flags = 0x00022000; // PRIMARY | UPDATE (not INRANGE)
                        g_last_button_change = 0;
                        const sp = cursorScreenPos(hwnd);
                        _ = thunkPostMessageW(hwnd, 0x024A, packPointerWParam(0x2000), packClientCoords(sp.x, sp.y)); // WM_POINTERLEAVE
                    }
                }
            },
            9 => { // FocusIn
                const mode = xevReadI32(&ev, 40);
                const detail = xevReadI32(&ev, 44);
                if (mode != 1 and mode != 2 and detail != 2 and detail != 5 and detail != 7) {
                    const win = xevReadU64(&ev, 32);
                    const hwnd = findHwndByX11Window(win);
                    if (hwnd != 0) {
                        activateWindow(hwnd);
                        syncX11WindowGeometry(hwnd);
                        seedX11PointerPosition(hwnd);
                        updateX11PointerGrab();
                    }
                }
            },
            10 => { // FocusOut
                const mode = xevReadI32(&ev, 40);
                const detail = xevReadI32(&ev, 44);
                if (mode != 1 and mode != 2 and detail != 2 and detail != 5 and detail != 7) {
                    const win = xevReadU64(&ev, 32);
                    const hwnd = findHwndByX11Window(win);
                    if (hwnd != 0) deactivateWindow(hwnd);
                }
            },
            19 => { // MapNotify
                const win = xevReadU64(&ev, 40);
                const hwnd = findHwndByX11Window(win);
                if (hwnd != 0) {
                    syncX11WindowGeometry(hwnd);
                    seedX11PointerPosition(hwnd);
                    updateX11PointerGrab();
                }
            },
            22 => { // ConfigureNotify
                const win = xevReadU64(&ev, 40);
                const nw = xevReadI32(&ev, 56);
                const nh = xevReadI32(&ev, 60);
                if (win != 0 and nw > 0 and nh > 0) {
                    for (&g_windows) |*rec| {
                        if (rec.hwnd != 0 and rec.x11_window == win) {
                            rec.x11_w = nw;
                            rec.x11_h = nh;
                            rec.x11_configured = true;
                            if (g_x11.fn_translate_coords) |tc| {
                                var root_x: c_int = 0;
                                var root_y: c_int = 0;
                                var child: u64 = 0;
                                if (tc(disp, win, g_x11.root, 0, 0, &root_x, &root_y, &child) != 0) {
                                    rec.x11_x = root_x;
                                    rec.x11_y = root_y;
                                    rec.monitor_idx = findMonitorIndexForX11Point(
                                        root_x + @divTrunc(@max(nw, 1), 2),
                                        root_y + @divTrunc(@max(nh, 1), 2),
                                    );
                                }
                            }
                            syncOpenGlDrawableSize(rec);
                            break;
                        }
                    }
                }
            },
            33 => { // ClientMessage
                const win = xevReadU64(&ev, 32);
                const msg_type = xevReadU64(&ev, 40);
                const data0 = xevReadI64(&ev, 56);
                const proto_ok = (g_x11.wm_protocols == 0 or msg_type == g_x11.wm_protocols);
                if (proto_ok and g_x11.wm_delete_window != 0 and data0 == @as(i64, @bitCast(g_x11.wm_delete_window))) {
                    const hwnd = findHwndByX11Window(win);
                    if (hwnd != 0) _ = thunkPostMessageW(hwnd, 0x0010, 0, 0); // WM_CLOSE
                }
            },
            35 => { // GenericEvent (XInput2 XI_RawMotion)
                if (g_x11.xi_raw_active) {
                    if (g_x11.fn_get_event_data) |get_ed| {
                        const cookie: *XGenericEventCookie = @ptrCast(@alignCast(&ev));
                        if (get_ed(disp, cookie) != 0) {
                            defer if (g_x11.fn_free_event_data) |free_ed| free_ed(disp, cookie);
                            if (cookie.extension == g_x11.xi_opcode and cookie.evtype == 17) {
                                if (cookie.data) |raw_ptr| {
                                    const rev: *const XIRawEvent = @ptrCast(@alignCast(raw_ptr));
                                    const vals_opt = rev.raw_values orelse rev.valuators.values;
                                    if (rev.valuators.mask) |vmask| {
                                        if (vals_opt) |vals| {
                                            if (rev.valuators.mask_len > 0) {
                                                var vi: usize = 0;
                                                var dx_f: f64 = 0.0;
                                                var dy_f: f64 = 0.0;
                                                if ((vmask[0] & 0x01) != 0) {
                                                    dx_f = vals[vi];
                                                    vi += 1;
                                                }
                                                if ((vmask[0] & 0x02) != 0) {
                                                    dy_f = vals[vi];
                                                }
                                                if (g_app_active and (g_x11.pointer_grabbed or g_x11.pointer_inside)) {
                                                    const tx = dx_f + g_x11.xi_rem_x;
                                                    const ty = dy_f + g_x11.xi_rem_y;
                                                    const ix: i32 = @intFromFloat(@trunc(tx));
                                                    const iy: i32 = @intFromFloat(@trunc(ty));
                                                    g_x11.xi_rem_x = tx - @as(f64, @floatFromInt(ix));
                                                    g_x11.xi_rem_y = ty - @as(f64, @floatFromInt(iy));
                                                    if (ix != 0 or iy != 0) {
                                                        const hwnd = if (g_pointer_hwnd != 0 and findWin(g_pointer_hwnd) != null)
                                                            g_pointer_hwnd
                                                        else
                                                            findBestActiveHwnd();
                                                        if (hwnd != 0) {
                                                            // When XWayland pointer lock suppresses MotionNotify on a hidden
                                                            // grabbed cursor, keep virtual cursor position and legacy WM_MOUSEMOVE
                                                            // alive unless RIDEV_NOLEGACY is active.
                                                            if (g_x11.pointer_grabbed and g_x11.pointer_grab_hidden and
                                                                !(g_raw_mouse_registered and g_raw_mouse_nolegacy) and
                                                                (nowTickMs() -% g_x11.last_motion_ms) > 30)
                                                            {
                                                                if (findWin(hwnd)) |rec| {
                                                                    g_cursor_x = std.math.clamp(g_cursor_x + ix, 0, @max(rec.width - 1, 0));
                                                                    g_cursor_y = std.math.clamp(g_cursor_y + iy, 0, @max(rec.height - 1, 0));
                                                                } else {
                                                                    g_cursor_x += ix;
                                                                    g_cursor_y += iy;
                                                                }
                                                                const target = effectiveMouseTargetHwnd(hwnd);
                                                                _ = thunkPostMessageW(target, 0x0200, g_mouse_buttons_mask, packClientCoords(g_cursor_x, g_cursor_y));
                                                            }
                                                            pushRawMouse(hwnd, ix, iy, 0, 0);
                                                        }
                                                    }
                                                } else {
                                                    g_x11.xi_rem_x = 0.0;
                                                    g_x11.xi_rem_y = 0.0;
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            },
            else => {},
        }
    }
}

pub fn pumpWaylandEvents() void {
    if (g_x11.available) pumpX11Events();
    if (!g_wl_client.available) return;
    if (g_wl_pump_lock.cmpxchgStrong(0, 1, .acquire, .monotonic) != null) return;
    defer g_wl_pump_lock.store(0, .release);

    const d = g_wl_client.display orelse return;
    if (g_wl_client.fn_dispatch_pending) |dp| _ = dp(d);
    if (g_wl_client.fn_flush) |fl| _ = fl(d);

    if (g_wl_client.fn_prepare_read) |prep| {
        if (g_wl_client.fn_get_fd) |get_fd| {
            if (prep(d) == 0) {
                var pfd = [_]PollFd{.{ .fd = get_fd(d), .events = POLLIN, .revents = 0 }};
                if (poll(&pfd, 1, 0) > 0 and (pfd[0].revents & POLLIN) != 0) {
                    if (g_wl_client.fn_read_events) |re| _ = re(d);
                } else {
                    if (g_wl_client.fn_cancel_read) |cr| cr(d);
                }
            }
            if (g_wl_client.fn_dispatch_pending) |dp| _ = dp(d);
        }
    }
}

pub fn flushWaylandDisplay() void {
    pumpWaylandEvents();
}

const WaylandVTable = struct {
    loaded: bool = false,
    create_window: ?WlCreateWinFn = null,
    fill_rect: ?WlFillRectFn = null,
    present: ?WlPresentFn = null,
    destroy_window: ?WlDestroyWinFn = null,
};

var g_wl = WaylandVTable{};

fn ensureWaylandLoaded() void {
    if (g_wl.loaded) return;
    g_wl.loaded = true;
    const candidates = [_][*:0]const u8{
        "zig-out/lib/libvodkawayland.so",
        "./libvodkawayland.so",
        "libvodkawayland.so",
    };
    for (candidates) |cpath| {
        if (dlopen(cpath, RTLD_NOW)) |h| {
            g_wl.create_window = if (dlsym(h, "vodka_wl_create_window")) |p| @ptrCast(@alignCast(p)) else null;
            g_wl.fill_rect = if (dlsym(h, "vodka_wl_fill_rect")) |p| @ptrCast(@alignCast(p)) else null;
            g_wl.present = if (dlsym(h, "vodka_wl_present")) |p| @ptrCast(@alignCast(p)) else null;
            g_wl.destroy_window = if (dlsym(h, "vodka_wl_destroy_window")) |p| @ptrCast(@alignCast(p)) else null;
            return;
        }
    }
}

pub const Point = u32_types.Point;
pub const Rect = u32_types.Rect;
pub const Msg = u32_types.Msg;

pub const PaintStruct = extern struct {
    hdc: usize,
    fErase: i32,
    rcPaint: Rect,
    fRestore: i32,
    fIncUpdate: i32,
    rgbReserved: [32]u8,
};

pub const WndClassExW = extern struct {
    cbSize: u32,
    style: u32,
    lpfnWndProc: usize,
    cbClsExtra: i32,
    cbWndExtra: i32,
    hInstance: usize,
    hIcon: usize,
    hCursor: usize,
    hbrBackground: usize,
    lpszMenuName: ?[*:0]const u16,
    lpszClassName: ?[*:0]const u16,
    hIconSm: usize,
};

pub const WndClassExA = extern struct {
    cbSize: u32,
    style: u32,
    lpfnWndProc: usize,
    cbClsExtra: i32,
    cbWndExtra: i32,
    hInstance: usize,
    hIcon: usize,
    hCursor: usize,
    hbrBackground: usize,
    lpszMenuName: ?[*:0]const u8,
    lpszClassName: ?[*:0]const u8,
    hIconSm: usize,
};

const WM_CREATE: u32 = 0x0001;
const WM_DESTROY: u32 = 0x0002;
const WM_MOVE: u32 = 0x0003;
const WM_SIZE: u32 = 0x0005;
const WM_PAINT: u32 = 0x000F;
const WM_QUIT: u32 = 0x0012;
const WM_WINDOWPOSCHANGED: u32 = 0x0047;
const PM_REMOVE: u32 = 0x0001;

const GWLP_WNDPROC: i32 = -4;
const GWLP_HINSTANCE: i32 = -6;
const GWLP_USERDATA: i32 = -21;
const GWL_STYLE: i32 = -16;
const GWL_EXSTYLE: i32 = -20;

const BrushEntry = struct {
    handle: usize = 0,
    argb: u32 = 0,
};

const ClassRecord = struct {
    in_use: bool = false,
    atom: u16 = 0,
    wndproc: usize = 0,
    name: [128]u8 = @splat(0),
    name_len: usize = 0,
};

const WindowProp = struct {
    in_use: bool = false,
    name: [64]u8 = @splat(0),
    name_len: usize = 0,
    data: usize = 0,
};

const WindowRecord = struct {
    hwnd: usize = 0,
    wl_id: u32 = 0,
    wl_client_surface: ?*anyopaque = null,
    wl_xdg_surface: ?*anyopaque = null,
    wl_xdg_toplevel: ?*anyopaque = null,
    wl_viewport: ?*anyopaque = null,
    wl_viewport_active: bool = false,
    x: i32 = 0,
    y: i32 = 0,
    has_explicit_pos: bool = false,
    monitor_idx: usize = 0,
    width: i32 = 640,
    height: i32 = 400,
    wl_logical_w: i32 = 0,
    wl_logical_h: i32 = 0,
    x11_window: u64 = 0,
    x11_x: i32 = 0,
    x11_y: i32 = 0,
    x11_w: i32 = 0,
    x11_h: i32 = 0,
    x11_configured: bool = false,
    x11_mapped: bool = false,
    presentation_mode: PresentationMode = .none,
    has_presented: bool = false,
    close_requested: bool = false,
    lifecycle: u32_lifecycle.WindowLifecycle = .{},
    pending_opengl_resize: bool = false,
    wm_size_from_defproc: bool = false,
    is_message_only: bool = false,
    creator_tid: u32 = 0,
    style: u32 = 0,
    ex_style: u32 = 0,
    hinstance: usize = 0,
    wndproc: usize = 0,
    user_data: isize = 0,
    visible: bool = false,
    enabled: bool = true,
    needs_paint: bool = true,
    class_name: [128]u8 = @splat(0),
    class_name_len: usize = 0,
    title: [256]u8 = @splat(0),
    title_len: usize = 0,
    props: [16]WindowProp = @splat(.{}),
};

pub fn getWindowClassName(hwnd: usize) ?[]const u8 {
    const rec = findWin(hwnd) orelse return null;
    if (rec.class_name_len > 0) return rec.class_name[0..rec.class_name_len];
    return "VodkaWindow";
}

pub fn shouldX11FullscreenForMonitor(cw: i32, ch: i32, style: u32, mon_idx: usize) bool {
    switch (game_fixes.activeFlags().fullscreen_policy) {
        .force_fullscreen => return true,
        .windowed_only => return false,
        .auto => {},
    }
    const mon = getMonitorByIndex(mon_idx) orelse MonitorDesc{};
    const active = getMonitorActiveSize(mon.index);
    const mw: i32 = @intCast(mon.w);
    const mh: i32 = @intCast(mon.h);
    const aw: i32 = @intCast(active.w);
    const ah: i32 = @intCast(active.h);
    const is_borderless_popup = (style & 0x80000000) != 0 and (style & 0x00C00000) == 0;
    return (cw >= mw and ch >= mh) or
        (cw >= aw and ch >= ah) or
        (is_borderless_popup and cw >= 1280 and ch >= 720);
}

fn shouldX11Fullscreen(cw: i32, ch: i32, style: u32) bool {
    return shouldX11FullscreenForMonitor(cw, ch, style, 0);
}

fn sendX11FullscreenState(disp: *anyopaque, win: u64, add: bool) void {
    if (g_x11.net_wm_state == 0 or g_x11.net_wm_state_fullscreen == 0) return;
    if (g_x11.fn_send_event) |se| {
        var ev = std.mem.zeroes(XEventBuf);
        const ev_bytes: *[192]u8 = @ptrCast(&ev);
        std.mem.writeInt(i32, ev_bytes[0..4], 33, .little); // ClientMessage
        std.mem.writeInt(i32, ev_bytes[16..20], 1, .little); // send_event = True
        std.mem.writeInt(u64, ev_bytes[24..32], @intFromPtr(disp), .little);
        std.mem.writeInt(u64, ev_bytes[32..40], win, .little);
        std.mem.writeInt(u64, ev_bytes[40..48], g_x11.net_wm_state, .little);
        std.mem.writeInt(i32, ev_bytes[48..52], 32, .little); // format = 32
        std.mem.writeInt(i64, ev_bytes[56..64], if (add) 1 else 0, .little); // _NET_WM_STATE_ADD / _NET_WM_STATE_REMOVE
        std.mem.writeInt(u64, ev_bytes[64..72], g_x11.net_wm_state_fullscreen, .little);
        std.mem.writeInt(i64, ev_bytes[72..80], 0, .little);
        std.mem.writeInt(i64, ev_bytes[80..88], 1, .little); // source indication: normal application
        // SubstructureRedirectMask (0x100000) | SubstructureNotifyMask (0x80000)
        _ = se(disp, g_x11.root, 0, 0x180000, &ev);
        if (g_x11.fn_flush) |fl| _ = fl(disp);
    }
}

fn requestX11Fullscreen(disp: *anyopaque, win: u64, mapped: bool) void {
    if (g_x11.net_wm_state == 0 or g_x11.net_wm_state_fullscreen == 0) return;
    if (!mapped) {
        if (g_x11.fn_change_property) |cp| {
            const fs_atom: u64 = g_x11.net_wm_state_fullscreen;
            // type=4 (XA_ATOM), format=32, mode=0 (PropModeReplace), nelements=1
            _ = cp(disp, win, g_x11.net_wm_state, 4, 32, 0, std.mem.asBytes(&fs_atom).ptr, 1);
        }
        return;
    }
    sendX11FullscreenState(disp, win, true);
}

fn removeX11Fullscreen(disp: *anyopaque, win: u64) void {
    sendX11FullscreenState(disp, win, false);
}

pub fn getWindowX11Handles(hwnd: usize) ?X11WindowHandles {
    if (!shouldUseX11()) return null;
    const rec = findWin(hwnd) orelse return null;
    const disp = g_x11.display orelse return null;

    if (rec.x11_window == 0) {
        const create_win = g_x11.fn_create_window orelse return null;
        const w: u32 = @intCast(@max(rec.width, 1));
        const h: u32 = @intCast(@max(rec.height, 1));
        var attrs = XSetWindowAttributes{
            .background_pixel = 0,
            .event_mask = X11_EVENT_MASK,
        };
        const init_x11: X11Point = if (rec.has_explicit_pos)
            winCoordsToX11(rec.x, rec.y)
        else blk: {
            const cm = getMonitorByIndex(g_x11.cursor_monitor_idx) orelse MonitorDesc{};
            rec.monitor_idx = cm.index;
            break :blk .{ .x = cm.x11_x, .y = cm.x11_y };
        };
        const win = create_win(
            disp,
            g_x11.root,
            init_x11.x,
            init_x11.y,
            w,
            h,
            0,
            0, // CopyFromParent
            1, // InputOutput
            null,
            0x802, // CWBackPixel | CWEventMask
            &attrs,
        );
        if (win == 0) return null;
        rec.x11_window = win;
        rec.x11_x = init_x11.x;
        rec.x11_y = init_x11.y;
        rec.x11_w = @intCast(w);
        rec.x11_h = @intCast(h);

        if (g_x11.fn_select_input) |sel| _ = sel(disp, win, X11_EVENT_MASK);
        if (g_x11.fn_store_name) |sn| {
            var title_z: [256]u8 = @splat(0);
            const tlen = @min(rec.title_len, title_z.len - 1);
            if (tlen > 0) {
                @memcpy(title_z[0..tlen], rec.title[0..tlen]);
                _ = sn(disp, win, @ptrCast(&title_z));
                if (g_x11.fn_change_property) |cp| {
                    if (g_x11.net_wm_name != 0 and g_x11.utf8_string != 0) {
                        _ = cp(disp, win, g_x11.net_wm_name, g_x11.utf8_string, 8, 0, &title_z, @intCast(tlen));
                    }
                }
            } else {
                _ = sn(disp, win, "Vodka");
            }
        }
        // Set WM_CLASS ("steam_app_<AppID>"), _NET_WM_PID, and embedded PE RT_ICON (_NET_WM_ICON)
        // so desktop taskbars and Alt-Tab switchers show the game's actual icon.
        if (g_x11.fn_change_property) |cp| {
            var app_id_buf: [48]u8 = undefined;
            const app_id = window_icon.formatSteamAppId(&app_id_buf);
            var cls_buf: [128]u8 = undefined;
            const cls_payload = window_icon.formatWmClassPayload(app_id, &cls_buf);
            // WM_CLASS = atom 67, XA_STRING = atom 31, format = 8, PropModeReplace = 0
            _ = cp(disp, win, 67, 31, 8, 0, cls_payload.ptr, @intCast(cls_payload.len));

            if (g_x11.net_wm_pid != 0) {
                const pid_val: u64 = @intCast(@max(std.c.getpid(), 1));
                // XA_CARDINAL = atom 6, format = 32
                _ = cp(disp, win, g_x11.net_wm_pid, 6, 32, 0, std.mem.asBytes(&pid_val).ptr, 1);
            }
            if (g_x11.net_wm_icon != 0) {
                const img_base = os_thunks.getMainImageBase();
                if (window_icon.extractNetWmIconFromPeBase(std.heap.c_allocator, img_base)) |icon_data| {
                    defer std.heap.c_allocator.free(icon_data);
                    _ = cp(disp, win, g_x11.net_wm_icon, 6, 32, 0, std.mem.sliceAsBytes(icon_data).ptr, @intCast(icon_data.len));
                }
            }
        }
        if (g_x11.wm_delete_window != 0) {
            if (g_x11.fn_set_wm_protocols) |swp| {
                const protos = [_]u64{g_x11.wm_delete_window};
                _ = swp(disp, win, &protos, 1);
            }
        }

        const is_tiny_hidden_probe = (!rec.visible and rec.width < 64 and rec.height < 64);
        const was_visible = rec.visible;
        if (!is_tiny_hidden_probe) {
            const want_fs = shouldX11FullscreenForMonitor(rec.width, rec.height, rec.style, rec.monitor_idx);
            if (want_fs) {
                requestX11Fullscreen(disp, win, false);
            }
            if (g_x11.fn_map_window) |mw| _ = mw(disp, win);
            rec.x11_mapped = true;
            applyCursorVisibilityToX11Window(win);
            if (g_x11.fn_flush) |fl| _ = fl(disp);
            if (want_fs) {
                requestX11Fullscreen(disp, win, true);
            }
            rec.lifecycle.onSurfaceBound(was_visible, rec.width, rec.height);
            if (was_visible) activateWindow(rec.hwnd);
        } else {
            rec.lifecycle.onSurfaceBound(false, rec.width, rec.height);
            if (g_x11.fn_flush) |fl| _ = fl(disp);
        }
    }
    if (rec.presentation_mode == .none) rec.presentation_mode = .swapchain_scaled;

    return .{
        .display = disp,
        .window = rec.x11_window,
        .width = @intCast(@max(rec.width, 1)),
        .height = @intCast(@max(rec.height, 1)),
    };
}

pub fn getWindowWaylandHandles(hwnd: usize) ?WaylandSurfaceHandles {
    const rec = findWin(hwnd) orelse return null;
    if (rec.wl_client_surface == null and ensureWlClientConnected()) {
        if (g_wl_client.compositor) |comp| {
            if (g_wl_client.fn_marshal_ctor0) |ctor| {
                if (g_wl_client.iface_surface) |si| {
                    // wl_compositor_create_surface = opcode 0
                    rec.wl_client_surface = ctor(comp, 0, si, null);
                    if (rec.wl_client_surface) |s| {
                        // Attach wp_viewport if available so compositor scales game resolution cleanly to fullscreen logical size.
                        if (g_wl_client.viewporter) |vpr| {
                            if (g_wl_client.fn_marshal_ctor_obj) |ctor_obj| {
                                rec.wl_viewport = ctor_obj(vpr, 1, &g_wp_viewport_interface, null, s); // get_viewport
                            }
                        }
                        // Attach real xdg_surface + xdg_toplevel role so Wayland compositors display the window!
                        if (g_wl_client.xdg_wm_base) |wm| {
                            if (g_wl_client.fn_marshal_ctor_obj) |ctor_obj| {
                                const xs = ctor_obj(wm, 2, &g_xdg_surface_interface, null, s); // get_xdg_surface
                                rec.wl_xdg_surface = xs;
                                if (xs != null) {
                                    if (g_wl_client.fn_add_listener) |al| _ = al(xs, &g_xdg_surface_listener, rec);
                                    const xt = ctor(xs, 1, &g_xdg_toplevel_interface, null); // get_toplevel
                                    rec.wl_xdg_toplevel = xt;
                                    if (xt != null) {
                                        if (g_wl_client.fn_add_listener) |al| _ = al(xt, &g_xdg_toplevel_listener, rec);
                                        if (g_wl_client.fn_marshal_str) |ms| {
                                            var title_z: [256]u8 = @splat(0);
                                            const tlen = @min(rec.title_len, title_z.len - 1);
                                            if (tlen > 0) {
                                                @memcpy(title_z[0..tlen], rec.title[0..tlen]);
                                                ms(xt, 2, @ptrCast(&title_z)); // set_title
                                            } else {
                                                ms(xt, 2, "Vodka");
                                            }
                                            var app_id_buf: [48]u8 = @splat(0);
                                            const app_id = window_icon.formatSteamAppId(app_id_buf[0 .. app_id_buf.len - 1]);
                                            app_id_buf[app_id.len] = 0;
                                            ms(xt, 3, @ptrCast(&app_id_buf)); // set_app_id ("steam_app_<AppID>")
                                        }
                                        // Request Wayland fullscreen for fullscreen/borderless game windows.
                                        const disp_sz = getPrimaryDisplaySize();
                                        const is_fs = (rec.width >= @as(i32, @intCast(disp_sz.w)) and rec.height >= @as(i32, @intCast(disp_sz.h))) or
                                            (rec.width >= 1920 and rec.height >= 1080) or
                                            ((rec.style & 0x80000000) != 0 and rec.width >= 1280);
                                        if (is_fs) {
                                            if (g_wl_client.fn_marshal_ptr) |mp| mp(xt, 11, null); // xdg_toplevel.set_fullscreen(NULL)
                                        }
                                    }
                                }
                            }
                        }
                        // wl_surface_commit = opcode 6, followed by roundtrip so initial xdg_surface.configure is acked
                        if (g_wl_client.fn_marshal0) |m0| m0(s, 6);
                        if (g_wl_client.fn_roundtrip) |rt| {
                            if (g_wl_client.display) |d| _ = rt(d);
                        }
                        rec.lifecycle.onSurfaceBound(rec.visible, rec.width, rec.height);
                        if (rec.visible) activateWindow(rec.hwnd);
                        flushWaylandDisplay();
                    }
                }
            }
        }
    }
    const disp = g_wl_client.display orelse return null;
    const surf = rec.wl_client_surface orelse return null;
    return .{
        .wl_display = disp,
        .wl_surface = surf,
        .width = @intCast(@max(rec.width, 1)),
        .height = @intCast(@max(rec.height, 1)),
    };
}

pub fn getWindowExtent(hwnd: usize) struct { width: u32, height: u32 } {
    if (findWin(hwnd)) |rec| {
        return .{
            .width = @intCast(@max(rec.width, 1)),
            .height = @intCast(@max(rec.height, 1)),
        };
    }
    return .{ .width = 1280, .height = 720 };
}

pub fn setWindowPresentationMode(hwnd: usize, mode: PresentationMode) void {
    const rec = findWin(hwnd) orelse return;
    rec.presentation_mode = mode;
    if (mode == .opengl_drawable) {
        syncX11WindowGeometry(hwnd);
    }
}

pub fn noteWindowPresented(hwnd: usize, mode: PresentationMode) void {
    const rec = findWin(hwnd) orelse return;
    if (mode != .none) rec.presentation_mode = mode;
    rec.has_presented = true;
    rec.lifecycle.onPresented(rec.width, rec.height);
    if (rec.presentation_mode == .opengl_drawable) {
        syncX11WindowGeometry(hwnd);
    }
}

pub fn setMockX11SurfaceForTest(hwnd: usize, mock_xid: u64, x11_w: i32, x11_h: i32) void {
    const rec = findWin(hwnd) orelse return;
    rec.x11_window = mock_xid;
    rec.x11_w = x11_w;
    rec.x11_h = x11_h;
    rec.x11_configured = (x11_w > 0 and x11_h > 0);
    rec.lifecycle.onSurfaceBound(rec.visible, rec.width, rec.height);
    syncOpenGlDrawableSize(rec);
}

pub fn resetWindowStateForTest() void {
    for (&g_windows) |*rec| rec.* = .{};
    g_foreground_hwnd = 0;
    g_focus_hwnd = 0;
    g_capture_hwnd = 0;
    g_pointer_hwnd = 0;
    g_clip_active = false;
    g_raw_mouse_registered = false;
    g_raw_mouse_nolegacy = false;
    g_raw_kbd_registered = false;
    g_cursor_show_count = 0;
    g_current_cursor = u32_cursor.HCURSOR_ARROW;
    g_x11.last_set_cursor_pos_ms = 0;
    g_x11.warp_burst_count = 0;
    msg_queue.resetForTesting();
    os_thunks.resetShuttingDownForTest();
}

fn hasRemainingPrimarySurfaceWindow() bool {
    for (&g_windows) |*rec| {
        if (rec.hwnd == 0) continue;
        if (rec.lifecycle.isInteractivePrimary()) {
            return true;
        }
    }
    return false;
}

fn hasOtherPrimarySurfaceWindow(exclude_hwnd: usize) bool {
    for (&g_windows) |*rec| {
        if (rec.hwnd == 0 or rec.hwnd == exclude_hwnd) continue;
        if (rec.lifecycle.isInteractivePrimary()) {
            return true;
        }
    }
    return false;
}

fn ownsPrimarySurfaceWindow(tid: u32) bool {
    if (tid == 0) return false;
    for (&g_windows) |*rec| {
        if (rec.hwnd == 0) continue;
        if (rec.creator_tid == tid and rec.lifecycle.isInteractivePrimary()) {
            return true;
        }
    }
    return false;
}

var g_brushes: [64]BrushEntry = @splat(.{});
var g_next_brush: usize = 0x4000;
var g_classes: [64]ClassRecord = @splat(.{});
var g_next_atom: u16 = 0xC001;
var g_windows: [64]WindowRecord = @splat(.{});
var g_next_hwnd: usize = 0x10000;
var g_last_wndproc: usize = 0;
var g_foreground_hwnd: usize = 0;
var g_focus_hwnd: usize = 0;
var g_capture_hwnd: usize = 0;
var g_current_cursor: usize = 0x3001;
var g_cursor_x: i32 = 0;
var g_cursor_y: i32 = 0;
var g_last_msg_time: u32 = 1;

fn lookupWindowOwnerTid(hwnd: usize) u32 {
    if (findWin(hwnd)) |rec| return rec.creator_tid;
    return 0;
}

fn ensureShutdownHookRegistered() void {
    const S = struct { var done: bool = false; };
    if (!S.done) {
        S.done = true;
        os_thunks.setShutdownWakeCallback(&msg_queue.wakeAllThreads);
    }
}

pub fn hasQueuedMessages() bool {
    return msg_queue.hasQueuedMessages(os_thunks.thunkGetCurrentThreadId(), os_thunks.isMainThread());
}

fn pushMessage(m: Msg) bool {
    ensureShutdownHookRegistered();
    const target_tid: u32 = if (m.hwnd != 0) lookupWindowOwnerTid(m.hwnd) else 0;
    return msg_queue.pushForThread(target_tid, m);
}

fn pushMessageForThread(target_tid: u32, m: Msg) bool {
    ensureShutdownHookRegistered();
    return msg_queue.pushForThread(target_tid, m);
}

fn popMatchingMessage(hwnd_filter: usize, msg_min: u32, msg_max: u32, remove: bool) ?Msg {
    return msg_queue.popMatching(
        os_thunks.thunkGetCurrentThreadId(),
        os_thunks.isMainThread(),
        hwnd_filter,
        msg_min,
        msg_max,
        remove,
        &lookupWindowOwnerTid,
    );
}

fn rgbToArgb(colorref: u32) u32 {
    const r = colorref & 0xff;
    const g = (colorref >> 8) & 0xff;
    const b = (colorref >> 16) & 0xff;
    return 0xff000000 | (r << 16) | (g << 8) | b;
}

fn asciiEqlIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        if (std.ascii.toLower(ca) != std.ascii.toLower(cb)) return false;
    }
    return true;
}

fn registerClassInternal(name: []const u8, wndproc: usize) u16 {
    g_last_wndproc = wndproc;
    for (&g_classes) |*c| {
        if (c.in_use and asciiEqlIgnoreCase(c.name[0..c.name_len], name)) {
            c.wndproc = wndproc;
            return c.atom;
        }
    }
    for (&g_classes) |*c| {
        if (!c.in_use) {
            const atom = g_next_atom;
            g_next_atom +%= 1;
            const n = @min(name.len, c.name.len - 1);
            c.* = .{ .in_use = true, .atom = atom, .wndproc = wndproc, .name_len = n };
            @memcpy(c.name[0..n], name[0..n]);
            return atom;
        }
    }
    return 0xC001;
}

fn findClassWndProc(class_name: []const u8) usize {
    for (&g_classes) |*c| {
        if (c.in_use and asciiEqlIgnoreCase(c.name[0..c.name_len], class_name)) return c.wndproc;
    }
    return g_last_wndproc;
}

const CreateStruct = extern struct {
    lpCreateParams: ?*anyopaque = null,
    hInstance: usize = 0,
    hMenu: usize = 0,
    hwndParent: usize = 0,
    cy: i32 = 0,
    cx: i32 = 0,
    y: i32 = 0,
    x: i32 = 0,
    style: i32 = 0,
    lpszName: ?*const anyopaque = null,
    lpszClass: ?*const anyopaque = null,
    dwExStyle: u32 = 0,
};

fn createWindowInternal(class_name: []const u8, title: []const u8, ex_style: u32, style: u32, x: i32, y: i32, width: i32, height: i32, hwnd_parent: usize, hmenu: usize, hinst: usize, lp_param: ?*anyopaque, raw_name: ?*const anyopaque, raw_class: ?*const anyopaque) usize {
    ensureWaylandLoaded();
    const HWND_MESSAGE: usize = @bitCast(@as(isize, -3));
    const is_msg_only = (hwnd_parent == HWND_MESSAGE);
    var info = game_fixes.WindowCreateInfo{
        .class_name = class_name,
        .title = title,
        .ex_style = ex_style,
        .style = style,
        .x = x,
        .y = y,
        .width = if (width > 0) width else 640,
        .height = if (height > 0) height else 400,
        .wndproc = findClassWndProc(class_name),
    };
    game_fixes.onWindowCreate(&info);
    const bd = windowBorderDelta(info.style, info.ex_style);
    const bw = bd.left + bd.right;
    const bh = bd.top + bd.bottom;
    const raw_w = if (info.width > 0) info.width else 640;
    const raw_h = if (info.height > 0) info.height else 400;
    const w = if (!is_msg_only and raw_w > bw) raw_w - bw else raw_w;
    const h = if (!is_msg_only and raw_h > bh) raw_h - bh else raw_h;

    var wl_id: u32 = 0;
    if (!is_msg_only) {
        if (g_wl.create_window) |create_fn| {
            const z = std.heap.c_allocator.dupeSentinel(u8, if (info.title.len > 0) info.title else "Vodka", 0) catch null;
            defer if (z) |zs| std.heap.c_allocator.free(zs);
            wl_id = create_fn(if (z) |zs| zs.ptr else "Vodka", @intCast(w), @intCast(h));
        }
    }

    const wndproc = info.wndproc;
    for (&g_windows) |*rec| {
        if (rec.hwnd == 0) {
            const hwnd = g_next_hwnd;
            g_next_hwnd += 0x10;
            const tlen = @min(info.title.len, rec.title.len - 1);
            const clen = @min(info.class_name.len, rec.class_name.len - 1);
            const init_vis = !is_msg_only and (info.style & 0x10000000) != 0;
            const cw_use_default: i32 = @bitCast(@as(u32, 0x80000000));
            const explicit_pos = (info.x != cw_use_default and info.y != cw_use_default);
            const init_x: i32 = if (info.x == cw_use_default) 0 else info.x;
            const init_y: i32 = if (info.y == cw_use_default) 0 else info.y;
            const init_mon: usize = if (explicit_pos)
                findMonitorIndexForPoint(init_x + @divTrunc(@max(w, 1), 2), init_y + @divTrunc(@max(h, 1), 2))
            else
                g_x11.cursor_monitor_idx;
            rec.* = .{
                .hwnd = hwnd,
                .wl_id = wl_id,
                .x = init_x,
                .y = init_y,
                .has_explicit_pos = explicit_pos,
                .monitor_idx = init_mon,
                .width = w,
                .height = h,
                .lifecycle = u32_lifecycle.WindowLifecycle.onCreate(is_msg_only, init_vis, w, h),
                .is_message_only = is_msg_only,
                .creator_tid = os_thunks.thunkGetCurrentThreadId(),
                .style = info.style,
                .ex_style = info.ex_style,
                .hinstance = hinst,
                .wndproc = wndproc,
                .visible = init_vis,
                .enabled = true,
                .needs_paint = !is_msg_only,
                .class_name_len = clen,
                .title_len = tlen,
            };
            @memcpy(rec.class_name[0..clen], info.class_name[0..clen]);
            @memcpy(rec.title[0..tlen], info.title[0..tlen]);
            inputTrace("vodka-in: CreateWin hwnd=0x{x} cls='{s}' title='{s}' {d}x{d} msg_only={d} wndproc=0x{x}\n", .{ hwnd, class_name, title, w, h, @as(u32, if (is_msg_only) 1 else 0), wndproc });
            if (!is_msg_only) {
                const fg_valid = if (findWin(g_foreground_hwnd)) |fg| (!fg.is_message_only and fg.wndproc != 0) else false;
                if (g_foreground_hwnd == 0 or (!fg_valid and wndproc != 0)) {
                    g_foreground_hwnd = hwnd;
                    g_focus_hwnd = hwnd;
                }
                if (g_focus_hwnd == 0) g_focus_hwnd = hwnd;
            }
            if (wndproc != 0) {
                var cs = CreateStruct{
                    .lpCreateParams = lp_param,
                    .hInstance = hinst,
                    .hMenu = hmenu,
                    .hwndParent = hwnd_parent,
                    .cy = h,
                    .cx = w,
                    .y = init_y,
                    .x = init_x,
                    .style = @bitCast(info.style),
                    .lpszName = raw_name,
                    .lpszClass = raw_class,
                    .dwExStyle = info.ex_style,
                };
                const Fn = *const fn (usize, u32, usize, isize) callconv(win64_cc) isize;
                const f: Fn = @ptrFromInt(wndproc);
                _ = f(hwnd, WM_CREATE, 0, @bitCast(@intFromPtr(&cs)));
            }
            return hwnd;
        }
    }
    return 0;
}

fn findWin(hwnd: usize) ?*WindowRecord {
    for (&g_windows) |*rec| {
        if (rec.hwnd == hwnd) return rec;
    }
    return null;
}

pub fn thunkCreateSolidBrush(colorref: u32) callconv(win64_cc) usize {
    const argb = rgbToArgb(colorref);
    for (&g_brushes) |*b| {
        if (b.handle == 0) {
            const h = g_next_brush;
            g_next_brush += 4;
            b.* = .{ .handle = h, .argb = argb };
            return h;
        }
    }
    return 0;
}

pub fn deleteBrushObject(h: usize) i32 {
    for (&g_brushes) |*b| {
        if (b.handle == h) {
            b.handle = 0;
            return 1;
        }
    }
    return 1;
}

pub fn thunkDeleteObject(h: usize) callconv(win64_cc) i32 {
    return deleteBrushObject(h);
}

pub fn thunkRegisterClassExW(wc: ?*const WndClassExW) callconv(win64_cc) u16 {
    const w = wc orelse return 0;
    if (w.lpszClassName) |cn| {
        if (@intFromPtr(cn) >= 0x10000) {
            const utf8 = path_mod.utf16ZToUtf8Alloc(std.heap.c_allocator, cn) catch return registerClassInternal("VodkaWindow", w.lpfnWndProc);
            defer std.heap.c_allocator.free(utf8);
            return registerClassInternal(utf8, w.lpfnWndProc);
        }
    }
    return registerClassInternal("VodkaWindow", w.lpfnWndProc);
}

pub fn thunkRegisterClassExA(wc: ?*const WndClassExA) callconv(win64_cc) u16 {
    const w = wc orelse return 0;
    if (w.lpszClassName) |cn| {
        if (@intFromPtr(cn) >= 0x10000) return registerClassInternal(std.mem.span(cn), w.lpfnWndProc);
    }
    return registerClassInternal("VodkaWindow", w.lpfnWndProc);
}

pub fn thunkCreateWindowExW(
    ex_style: u32,
    class_w: ?[*:0]const u16,
    title_w: ?[*:0]const u16,
    style: u32,
    x: i32,
    y: i32,
    width: i32,
    height: i32,
    hwnd_parent: usize,
    hmenu: usize,
    hinst: usize,
    lp_param: ?*anyopaque,
) callconv(win64_cc) usize {
    const allocator = std.heap.c_allocator;
    const cname: []u8 = if (class_w != null and @intFromPtr(class_w.?) >= 0x10000)
        (path_mod.utf16ZToUtf8Alloc(allocator, class_w.?) catch allocator.dupe(u8, "VodkaWindow") catch return 0)
    else
        (allocator.dupe(u8, "VodkaWindow") catch return 0);
    defer allocator.free(cname);

    const title: []u8 = if (title_w) |tw|
        (path_mod.utf16ZToUtf8Alloc(allocator, tw) catch allocator.dupe(u8, "Vodka") catch return 0)
    else
        (allocator.dupe(u8, "Vodka") catch return 0);
    defer allocator.free(title);

    return createWindowInternal(cname, title, ex_style, style, x, y, width, height, hwnd_parent, hmenu, hinst, lp_param, @ptrCast(title_w), @ptrCast(class_w));
}

pub fn thunkCreateWindowExA(
    ex_style: u32,
    class_a: ?[*:0]const u8,
    title_a: ?[*:0]const u8,
    style: u32,
    x: i32,
    y: i32,
    width: i32,
    height: i32,
    hwnd_parent: usize,
    hmenu: usize,
    hinst: usize,
    lp_param: ?*anyopaque,
) callconv(win64_cc) usize {
    const cname: []const u8 = if (class_a != null and @intFromPtr(class_a.?) >= 0x10000) std.mem.span(class_a.?) else "VodkaWindow";
    const title: []const u8 = if (title_a) |ta| std.mem.span(ta) else "Vodka";
    return createWindowInternal(cname, title, ex_style, style, x, y, width, height, hwnd_parent, hmenu, hinst, lp_param, @ptrCast(title_a), @ptrCast(class_a));
}

pub fn thunkShowWindow(hwnd: usize, cmd: i32) callconv(win64_cc) i32 {
    const rec = findWin(hwnd) orelse return 0;
    inputTrace("vodka-in: ShowWindow hwnd=0x{x} cmd={d}\n", .{ hwnd, cmd });
    const was_vis: i32 = if (rec.visible) 1 else 0;
    rec.visible = (cmd != 0);
    rec.lifecycle.onShow(rec.visible);
    if (rec.visible) {
        rec.style |= 0x10000000; // WS_VISIBLE
        if (rec.x11_window != 0 and !rec.x11_mapped) {
            if (g_x11.display) |d| {
                const want_fs = shouldX11FullscreenForMonitor(rec.width, rec.height, rec.style, rec.monitor_idx);
                if (want_fs) {
                    requestX11Fullscreen(d, rec.x11_window, false);
                }
                if (g_x11.fn_map_window) |mw| _ = mw(d, rec.x11_window);
                rec.x11_mapped = true;
                applyCursorVisibilityToX11Window(rec.x11_window);
                if (g_x11.fn_flush) |fl| _ = fl(d);
                if (want_fs) {
                    requestX11Fullscreen(d, rec.x11_window, true);
                }
            }
        }
        activateWindow(hwnd);
    } else {
        rec.style &= ~@as(u32, 0x10000000);
    }
    return was_vis;
}

pub fn thunkUpdateWindow(hwnd: usize) callconv(win64_cc) i32 {
    const rec = findWin(hwnd) orelse return 0;
    if (rec.needs_paint and rec.wndproc != 0) {
        rec.needs_paint = false;
        _ = teb.callWin64_3(rec.wndproc, hwnd, WM_PAINT, 0);
    }
    return 1;
}

pub fn thunkDestroyWindow(hwnd: usize) callconv(win64_cc) i32 {
    const rec = findWin(hwnd) orelse return 0;
    if (std.c.getenv("BITTERS_TRACE") != null or std.c.getenv("VODKA_TRACE_THUNK") != null) {
        std.debug.print("vodka-shutdown: DestroyWindow(0x{x}) tid={d}\n", .{ hwnd, os_thunks.thunkGetCurrentThreadId() });
    }
    // Signal process shutdown and wake blocked worker message loops BEFORE invoking WM_DESTROY
    // only when this primary presented window was explicitly closed (WM_CLOSE) or the active
    // engine policy requires shutdown-on-destroy (e.g. Unity Application.Quit joining STA/audio
    // threads inside WM_DESTROY before PostQuitMessage). Engines that destroy and recreate
    // windows during startup or display-mode switches (SDL2/LOVE2D, UE4/UE5) must keep
    // background OpenAL/WASAPI message loops alive.
    const allow_destroy_shutdown = rec.close_requested or game_fixes.activePolicy().shutdown_on_last_window_destroy;
    const had_presented = rec.lifecycle.has_presented;
    const is_last_primary = allow_destroy_shutdown and had_presented and rec.lifecycle.isInteractivePrimary() and !hasOtherPrimarySurfaceWindow(hwnd);
    if (is_last_primary) {
        ensureShutdownHookRegistered();
        os_thunks.markShuttingDown();
        msg_queue.wakeAllThreads();
    }
    if (rec.wndproc != 0) _ = teb.callWin64_3(rec.wndproc, hwnd, WM_DESTROY, 0);
    if (rec.wl_viewport) |vp| {
        if (g_wl_client.fn_marshal0) |m0| m0(vp, 0); // wp_viewport.destroy
        if (g_wl_client.fn_proxy_destroy) |pd| pd(vp);
        rec.wl_viewport = null;
        rec.wl_viewport_active = false;
    }
    // Keep wl_client_surface alive until vkDestroySurfaceKHR / process exit so destroying a
    // window before IDXGISwapChain::Release cannot deadlock Mesa Wayland WSI teardown.
    if (rec.wl_client_surface != null) {
        flushWaylandDisplay();
    }
    // Unmap X11 window while keeping its XID alive for safe Vulkan WSI teardown.
    if (rec.x11_window != 0) {
        if (g_x11.grab_window == rec.x11_window) releaseX11PointerGrab();
        if (g_x11.display) |d| {
            if (g_x11.fn_unmap_window) |uw| _ = uw(d, rec.x11_window);
            if (g_x11.fn_flush) |fl| _ = fl(d);
        }
    }
    if (rec.wl_id != 0) {
        if (g_wl.destroy_window) |dfn| _ = dfn(rec.wl_id);
    }
    const was_primary_surface = rec.lifecycle.onDestroy();
    rec.hwnd = 0;
    const next_active = findBestActiveHwnd();
    // Mark process shutdown as soon as the last closed/teardown primary surface window is destroyed.
    if (allow_destroy_shutdown and had_presented and was_primary_surface and !hasRemainingPrimarySurfaceWindow()) {
        os_thunks.markShuttingDown();
        msg_queue.wakeAllThreads();
    }
    if (g_foreground_hwnd == hwnd) g_foreground_hwnd = next_active;
    if (g_focus_hwnd == hwnd) g_focus_hwnd = next_active;
    if (g_pointer_hwnd == hwnd) g_pointer_hwnd = next_active;
    if (g_capture_hwnd == hwnd) g_capture_hwnd = 0;
    return 1;
}

pub fn thunkBeginPaint(hwnd: usize, ps: ?*PaintStruct) callconv(win64_cc) usize {
    const rec = findWin(hwnd) orelse return 0;
    if (ps) |p| {
        p.hdc = hwnd;
        p.fErase = 1;
        p.rcPaint = .{ .left = 0, .top = 0, .right = rec.width, .bottom = rec.height };
    }
    return hwnd;
}

pub fn thunkFillRect(hdc: usize, rect: ?*const Rect, hbrush: usize) callconv(win64_cc) i32 {
    const rec = findWin(hdc) orelse return 0;
    const r = rect orelse return 0;
    var argb: u32 = 0xff0d1117;
    for (g_brushes) |b| {
        if (b.handle == hbrush) {
            argb = b.argb;
            break;
        }
    }
    if (rec.wl_id != 0) {
        if (g_wl.fill_rect) |ffn| {
            return ffn(rec.wl_id, r.left, r.top, r.right - r.left, r.bottom - r.top, argb);
        }
    }
    return 1;
}

pub fn thunkEndPaint(hwnd: usize, _: ?*const PaintStruct) callconv(win64_cc) i32 {
    const rec = findWin(hwnd) orelse return 0;
    if (rec.wl_id != 0) {
        if (g_wl.present) |pfn| _ = pfn(rec.wl_id);
    }
    return 1;
}

pub fn thunkGetClientRect(hwnd: usize, rect: ?*Rect) callconv(win64_cc) i32 {
    const rec = findWin(hwnd) orelse return 0;
    if (rect) |r| {
        r.* = .{ .left = 0, .top = 0, .right = rec.width, .bottom = rec.height };
        const S = struct { var n: u32 = 0; };
        if (S.n < 8) {
            S.n += 1;
            inputTrace("vodka-in: GetClientRect #{d} hwnd=0x{x} -> {d}x{d}\n", .{ S.n, hwnd, rec.width, rec.height });
        }
        return 1;
    }
    return 0;
}

const WindowBorders = u32_types.WindowBorders;
const windowBorderDelta = u32_types.windowBorderDelta;

pub fn thunkGetWindowRect(hwnd: usize, rect: ?*Rect) callconv(win64_cc) i32 {
    const rec = findWin(hwnd) orelse return 0;
    if (rect) |r| {
        const bd = windowBorderDelta(rec.style, rec.ex_style);
        r.* = .{
            .left = rec.x - bd.left,
            .top = rec.y - bd.top,
            .right = rec.x + rec.width + bd.right,
            .bottom = rec.y + rec.height + bd.bottom,
        };
        return 1;
    }
    return 0;
}

pub fn thunkMoveWindow(hwnd: usize, x: i32, y: i32, w: i32, h: i32, repaint: i32) callconv(win64_cc) i32 {
    const rec = findWin(hwnd) orelse return 0;
    const bd = windowBorderDelta(rec.style, rec.ex_style);
    const bw = bd.left + bd.right;
    const bh = bd.top + bd.bottom;
    rec.x = x + bd.left;
    rec.y = y + bd.top;
    rec.has_explicit_pos = true;
    const cw = @max(if (w > bw) w - bw else w, 1);
    const ch = @max(if (h > bh) h - bh else h, 1);
    rec.width = cw;
    rec.height = ch;
    rec.monitor_idx = findMonitorIndexForPoint(rec.x + @divTrunc(cw, 2), rec.y + @divTrunc(ch, 2));
    rec.lifecycle.onResize(cw, ch);
    if (repaint != 0) rec.needs_paint = true;
    const lp: isize = @intCast((@as(usize, @intCast(rec.height & 0xFFFF)) << 16) | @as(usize, @intCast(rec.width & 0xFFFF)));
    _ = pushMessage(.{ .hwnd = hwnd, .message = WM_SIZE, ._pad0 = 0, .wParam = 0, .lParam = lp, .time = nowTickMs(), .pt_x = 0, .pt_y = 0, .lPrivate = 0 });
    if (rec.x11_window != 0) {
        const want_fs = shouldX11FullscreenForMonitor(cw, ch, rec.style, rec.monitor_idx);
        const target_x11 = winCoordsToX11(rec.x, rec.y);
        if (g_x11.display) |d| {
            removeX11Fullscreen(d, rec.x11_window);
            if (g_x11.fn_resize_window) |rw| _ = rw(d, rec.x11_window, @intCast(@max(cw, 1)), @intCast(@max(ch, 1)));
            rec.x11_w = cw;
            rec.x11_h = ch;
            rec.x11_configured = false;
            if (g_x11.fn_move_window) |mw| _ = mw(d, rec.x11_window, target_x11.x, target_x11.y);
            rec.x11_x = target_x11.x;
            rec.x11_y = target_x11.y;
            if (want_fs) {
                requestX11Fullscreen(d, rec.x11_window, true);
            }
            if (g_x11.fn_flush) |fl| _ = fl(d);
        }
        if (want_fs and rec.presentation_mode == .opengl_drawable) {
            syncX11WindowGeometry(hwnd);
        }
    }
    dispatchWindowPosChanged(rec, 0x0014); // SWP_NOZORDER | SWP_NOACTIVATE
    return 1;
}

var g_swp_notify_depth: u32 = 0;

fn dispatchWindowPosChanged(rec: *WindowRecord, flags: u32) void {
    if (rec.is_message_only or rec.wndproc == 0) return;
    if (g_swp_notify_depth >= 4) return;
    g_swp_notify_depth += 1;
    defer g_swp_notify_depth -= 1;
    const bd = windowBorderDelta(rec.style, rec.ex_style);
    var wp = u32_types.WindowPos{
        .hwnd = rec.hwnd,
        .hwndInsertAfter = 0,
        .x = rec.x - bd.left,
        .y = rec.y - bd.top,
        .cx = rec.width + bd.left + bd.right,
        .cy = rec.height + bd.top + bd.bottom,
        .flags = flags,
    };
    const Fn = *const fn (usize, u32, usize, isize) callconv(win64_cc) isize;
    const f: Fn = @ptrFromInt(rec.wndproc);
    _ = f(rec.hwnd, WM_WINDOWPOSCHANGED, 0, @bitCast(@intFromPtr(&wp)));
}

pub fn thunkSetWindowPos(hwnd: usize, _: usize, x: i32, y: i32, cx: i32, cy: i32, flags: u32) callconv(win64_cc) i32 {
    const rec = findWin(hwnd) orelse return 0;
    const bd = windowBorderDelta(rec.style, rec.ex_style);
    if ((flags & 0x0040) != 0) { // SWP_SHOWWINDOW
        rec.visible = true;
        rec.lifecycle.onShow(true);
        rec.style |= 0x10000000; // WS_VISIBLE
        if (rec.x11_window != 0 and !rec.x11_mapped) {
            if (g_x11.display) |d| {
                const want_fs = shouldX11FullscreenForMonitor(rec.width, rec.height, rec.style, rec.monitor_idx);
                if (want_fs) {
                    requestX11Fullscreen(d, rec.x11_window, false);
                }
                if (g_x11.fn_map_window) |mw| _ = mw(d, rec.x11_window);
                rec.x11_mapped = true;
                applyCursorVisibilityToX11Window(rec.x11_window);
                if (g_x11.fn_flush) |fl| _ = fl(d);
                if (want_fs) {
                    requestX11Fullscreen(d, rec.x11_window, true);
                }
            }
        }
        if ((flags & 0x0010) == 0) activateWindow(hwnd); // !SWP_NOACTIVATE
    } else if ((flags & 0x0080) != 0) { // SWP_HIDEWINDOW
        rec.visible = false;
        rec.lifecycle.onShow(false);
        rec.style &= ~@as(u32, 0x10000000);
    }
    var moved = false;
    if ((flags & 0x0002) == 0) { // !SWP_NOMOVE
        const nx = x + bd.left;
        const ny = y + bd.top;
        moved = (nx != rec.x or ny != rec.y);
        rec.x = nx;
        rec.y = ny;
        rec.has_explicit_pos = true;
    }
    if ((flags & 0x0001) == 0 and cx > 0 and cy > 0) { // !SWP_NOSIZE
        const bw = bd.left + bd.right;
        const bh = bd.top + bd.bottom;
        const cw = if (cx > bw) cx - bw else cx;
        const ch = if (cy > bh) cy - bh else cy;
        const changed = (cw != rec.width or ch != rec.height);
        rec.width = cw;
        rec.height = ch;
        rec.monitor_idx = findMonitorIndexForPoint(rec.x + @divTrunc(@max(cw, 1), 2), rec.y + @divTrunc(@max(ch, 1), 2));
        rec.lifecycle.onResize(cw, ch);
        inputTrace("vodka-in: SetWindowPos hwnd=0x{x} pos=({d},{d}) win={d}x{d} client={d}x{d} mon={d} flags=0x{x} style=0x{x}\n", .{
            hwnd, rec.x, rec.y, cx, cy, cw, ch, rec.monitor_idx, flags, rec.style,
        });
        if (rec.wl_viewport) |vp| {
            if (g_wl_client.fn_marshal_i32x2) |m2| {
                if (rec.wl_logical_w > 0 and rec.wl_logical_h > 0) {
                    if (rec.wl_logical_w == cw and rec.wl_logical_h == ch) {
                        m2(vp, 2, -1, -1);
                        rec.wl_viewport_active = false;
                    } else {
                        m2(vp, 2, rec.wl_logical_w, rec.wl_logical_h);
                        rec.wl_viewport_active = true;
                    }
                }
            }
        }
        const want_fs = shouldX11FullscreenForMonitor(cw, ch, rec.style, rec.monitor_idx);
        if (rec.x11_window != 0) {
            if (g_x11.display) |d| {
                if (moved) {
                    const target_x11 = winCoordsToX11(rec.x, rec.y);
                    removeX11Fullscreen(d, rec.x11_window);
                    if (g_x11.fn_resize_window) |rw| _ = rw(d, rec.x11_window, @intCast(@max(cw, 1)), @intCast(@max(ch, 1)));
                    rec.x11_w = cw;
                    rec.x11_h = ch;
                    rec.x11_configured = false;
                    if (g_x11.fn_move_window) |mw| _ = mw(d, rec.x11_window, target_x11.x, target_x11.y);
                    rec.x11_x = target_x11.x;
                    rec.x11_y = target_x11.y;
                }
                if (changed and !want_fs) {
                    removeX11Fullscreen(d, rec.x11_window);
                    if (g_x11.fn_resize_window) |rw| _ = rw(d, rec.x11_window, @intCast(@max(cw, 1)), @intCast(@max(ch, 1)));
                    rec.x11_w = cw;
                    rec.x11_h = ch;
                    rec.x11_configured = false;
                } else if (want_fs) {
                    requestX11Fullscreen(d, rec.x11_window, true);
                    rec.x11_configured = false;
                }
                if (g_x11.fn_flush) |fl| _ = fl(d);
            }
            if (want_fs and rec.presentation_mode == .opengl_drawable) {
                syncX11WindowGeometry(hwnd);
            }
        }
        if (changed) {
            const lp: isize = @intCast((@as(usize, @intCast(ch & 0xFFFF)) << 16) | @as(usize, @intCast(cw & 0xFFFF)));
            _ = pushMessage(.{ .hwnd = hwnd, .message = WM_SIZE, ._pad0 = 0, .wParam = 0, .lParam = lp, .time = nowTickMs(), .pt_x = 0, .pt_y = 0, .lPrivate = 0 });
        }
        if (rec.wl_xdg_toplevel) |xt| {
            const disp_sz = getPrimaryDisplaySize();
            if ((cw >= @as(i32, @intCast(disp_sz.w)) and ch >= @as(i32, @intCast(disp_sz.h))) or (cw >= 1920 and ch >= 1080)) {
                if (g_wl_client.fn_marshal_ptr) |mp| mp(xt, 11, null); // xdg_toplevel.set_fullscreen(NULL)
                flushWaylandDisplay();
            }
        }
    } else if (moved) {
        rec.monitor_idx = findMonitorIndexForPoint(rec.x + @divTrunc(@max(rec.width, 1), 2), rec.y + @divTrunc(@max(rec.height, 1), 2));
        if (rec.x11_window != 0) {
            if (g_x11.display) |d| {
                const target_x11 = winCoordsToX11(rec.x, rec.y);
                if (g_x11.fn_move_window) |mw| _ = mw(d, rec.x11_window, target_x11.x, target_x11.y);
                if (g_x11.fn_flush) |fl| _ = fl(d);
                rec.x11_x = target_x11.x;
                rec.x11_y = target_x11.y;
            }
        }
    }
    if ((flags & 0x0001) == 0 or (flags & 0x0002) == 0 or (flags & 0x0060) != 0) {
        dispatchWindowPosChanged(rec, flags);
    }
    return 1;
}

pub fn thunkInvalidateRect(hwnd: usize, _: ?*const Rect, _: i32) callconv(win64_cc) i32 {
    if (findWin(hwnd)) |rec| rec.needs_paint = true;
    return 1;
}

pub fn thunkSetWindowTextW(hwnd: usize, text_w: ?[*:0]const u16) callconv(win64_cc) i32 {
    const rec = findWin(hwnd) orelse return 0;
    const tw = text_w orelse return 1;
    const utf8 = path_mod.utf16ZToUtf8Alloc(std.heap.c_allocator, tw) catch return 0;
    defer std.heap.c_allocator.free(utf8);
    const n = @min(utf8.len, rec.title.len - 1);
    @memcpy(rec.title[0..n], utf8[0..n]);
    rec.title[n] = 0;
    rec.title_len = n;
    if (rec.x11_window != 0) {
        if (g_x11.display) |d| {
            if (g_x11.fn_store_name) |sn| _ = sn(d, rec.x11_window, @ptrCast(&rec.title));
            if (g_x11.fn_change_property) |cp| {
                if (g_x11.net_wm_name != 0 and g_x11.utf8_string != 0) {
                    _ = cp(d, rec.x11_window, g_x11.net_wm_name, g_x11.utf8_string, 8, 0, &rec.title, @intCast(n));
                }
            }
            if (g_x11.fn_flush) |fl| _ = fl(d);
        }
    }
    if (rec.wl_xdg_toplevel) |xt| {
        if (g_wl_client.fn_marshal_str) |ms| ms(xt, 2, @ptrCast(&rec.title));
    }
    return 1;
}

pub fn thunkGetWindowTextW(hwnd: usize, buf: ?[*]u16, max_cnt: i32) callconv(win64_cc) i32 {
    const rec = findWin(hwnd) orelse return 0;
    const dst = buf orelse return 0;
    if (max_cnt <= 0) return 0;
    const n = @min(rec.title_len, @as(usize, @intCast(max_cnt)) - 1);
    for (0..n) |i| dst[i] = rec.title[i];
    dst[n] = 0;
    return @intCast(n);
}

pub fn thunkGetWindowLongPtrW(hwnd: usize, idx: i32) callconv(win64_cc) isize {
    const rec = findWin(hwnd) orelse return 0;
    return switch (idx) {
        GWLP_WNDPROC => @bitCast(rec.wndproc),
        GWLP_HINSTANCE => @bitCast(rec.hinstance),
        GWLP_USERDATA => rec.user_data,
        GWL_STYLE => @intCast(rec.style | (if (rec.visible) @as(u32, 0x10000000) else 0)),
        GWL_EXSTYLE => @intCast(rec.ex_style),
        else => 0,
    };
}

pub fn thunkSetWindowLongPtrW(hwnd: usize, idx: i32, val: isize) callconv(win64_cc) isize {
    const rec = findWin(hwnd) orelse return 0;
    const old = thunkGetWindowLongPtrW(hwnd, idx);
    switch (idx) {
        GWLP_WNDPROC => {
            rec.wndproc = @bitCast(val);
            inputTrace("vodka-in: SetWndProc hwnd=0x{x} proc=0x{x}\n", .{ hwnd, rec.wndproc });
        },
        GWLP_HINSTANCE => rec.hinstance = @bitCast(val),
        GWLP_USERDATA => rec.user_data = val,
        GWL_STYLE => rec.style = @truncate(@as(usize, @bitCast(val))),
        GWL_EXSTYLE => rec.ex_style = @truncate(@as(usize, @bitCast(val))),
        else => {},
    }
    return old;
}

pub fn thunkPostMessageW(hwnd: usize, message: u32, wparam: usize, lparam: isize) callconv(win64_cc) i32 {
    if (message == 0x0010) {
        if (findWin(hwnd)) |rec| rec.close_requested = true;
    }
    const sp = cursorScreenPos(hwnd);
    return if (pushMessage(.{
        .hwnd = hwnd,
        .message = message,
        ._pad0 = 0,
        .wParam = wparam,
        .lParam = lparam,
        .time = nowTickMs(),
        .pt_x = sp.x,
        .pt_y = sp.y,
        .lPrivate = 0,
    })) 1 else 0;
}

pub fn thunkPostThreadMessage(tid: u32, message: u32, wparam: usize, lparam: isize) callconv(win64_cc) i32 {
    const sp = cursorScreenPos(0);
    return if (pushMessageForThread(tid, .{
        .hwnd = 0,
        .message = message,
        ._pad0 = 0,
        .wParam = wparam,
        .lParam = lparam,
        .time = nowTickMs(),
        .pt_x = sp.x,
        .pt_y = sp.y,
        .lPrivate = 0,
    })) 1 else 0;
}

pub fn thunkSendMessageW(hwnd: usize, message: u32, wparam: usize, lparam: isize) callconv(win64_cc) isize {
    const rec = findWin(hwnd) orelse return 0;
    if (rec.wndproc != 0) {
        const Fn = *const fn (usize, u32, usize, isize) callconv(win64_cc) isize;
        const f: Fn = @ptrFromInt(rec.wndproc);
        return f(hwnd, message, wparam, lparam);
    }
    return 0;
}

pub fn thunkPostQuitMessage(code: i32) callconv(win64_cc) void {
    ensureShutdownHookRegistered();
    const cur_tid = os_thunks.thunkGetCurrentThreadId();
    const is_main = os_thunks.isMainThread();
    const trigger_shutdown = is_main or ownsPrimarySurfaceWindow(cur_tid) or !hasRemainingPrimarySurfaceWindow();
    if (trigger_shutdown) os_thunks.markShuttingDown();
    if (std.c.getenv("BITTERS_TRACE") != null or std.c.getenv("VODKA_TRACE_THUNK") != null) {
        std.debug.print("vodka-shutdown: PostQuitMessage({d}) tid={d}\n", .{ code, cur_tid });
    }
    msg_queue.postQuit(cur_tid, trigger_shutdown, code);
}

pub fn thunkPeekMessageW(msg: ?*Msg, hwnd: usize, msg_min: u32, msg_max: u32, remove_flags: u32) callconv(win64_cc) i32 {
    const is_main = os_thunks.isMainThread();
    const cur_tid = os_thunks.thunkGetCurrentThreadId();
    if (is_main) os_thunks.noteMainLoopProgress();
    pumpWaylandEvents();
    flushPendingOpenGlResizesForCurrentThread();
    const m = msg orelse return 0;
    const do_remove = (remove_flags & PM_REMOVE) != 0;
    if (popMatchingMessage(hwnd, msg_min, msg_max, do_remove)) |queued| {
        m.* = queued;
        if (queued.time != 0) g_last_msg_time = queued.time;
        return 1;
    }
    if (msg_queue.popQuit(cur_tid, is_main, do_remove)) |qcode| {
        m.* = std.mem.zeroes(Msg);
        m.message = WM_QUIT;
        m.wParam = qcode;
        return 1;
    }
    const paint_in_range = (msg_min == 0 and msg_max == 0) or (WM_PAINT >= msg_min and WM_PAINT <= msg_max);
    if (paint_in_range) {
        for (&g_windows) |*rec| {
            if (rec.hwnd != 0 and (hwnd == 0 or rec.hwnd == hwnd) and
                (rec.creator_tid == 0 or rec.creator_tid == cur_tid) and rec.needs_paint)
            {
                if (do_remove) rec.needs_paint = false;
                m.* = std.mem.zeroes(Msg);
                m.hwnd = rec.hwnd;
                m.message = WM_PAINT;
                return 1;
            }
        }
    }
    return 0;
}

pub fn thunkGetMessageW(msg: ?*Msg, hwnd: usize, msg_min: u32, msg_max: u32) callconv(win64_cc) i32 {
    ensureShutdownHookRegistered();
    const m = msg orelse return -1;
    if (thunkPeekMessageW(m, hwnd, msg_min, msg_max, PM_REMOVE) != 0) {
        return if (m.message == WM_QUIT) 0 else 1;
    }
    const is_main = os_thunks.isMainThread();
    const cur_tid = os_thunks.thunkGetCurrentThreadId();
    // Block on futex-backed per-thread queue while process is live:
    // - Main thread blocks only while a primary interactive surface window exists (ignores Unity/COM hidden helper windows).
    // - Worker threads block for posted thread/window messages and wake immediately on post, WM_QUIT, or shutdown.
    if (!os_thunks.isShuttingDown() and (!is_main or (!builtin.is_test and hasRemainingPrimarySurfaceWindow()))) {
        while (!os_thunks.isShuttingDown()) {
            if (is_main and !hasRemainingPrimarySurfaceWindow()) break;
            msg_queue.waitForWake(cur_tid, 2_000_000); // 2ms poll window for host X11/Wayland events
            if (thunkPeekMessageW(m, hwnd, msg_min, msg_max, PM_REMOVE) != 0) {
                return if (m.message == WM_QUIT) 0 else 1;
            }
        }
    }
    m.* = std.mem.zeroes(Msg);
    m.message = WM_QUIT;
    return 0;
}

pub fn thunkTranslateMessage(_: ?*const Msg) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkDispatchMessageW(msg: ?*const Msg) callconv(win64_cc) isize {
    const m = msg orelse return 0;
    const rec = findWin(m.hwnd) orelse return 0;
    if (m.message == 0x0010) rec.close_requested = true; // WM_CLOSE
    const hook_res = game_fixes.onWindowMessage(m.hwnd, m.message, m.wParam, m.lParam);
    if (hook_res.handled) return hook_res.result;
    const S = struct { var n: u32 = 0; };
    if (S.n < 30 or m.message == 0x00FF or m.message == 0x0201 or m.message == 0x0202 or m.message == 0x0100) {
        S.n += 1;
        inputTrace("vodka-in: Dispatch #{d} hwnd=0x{x} msg=0x{x} wp=0x{x} lp=0x{x} proc=0x{x}\n", .{
            S.n, m.hwnd, m.message, m.wParam, @as(usize, @bitCast(m.lParam)), rec.wndproc,
        });
    }
    if (rec.wndproc != 0) {
        const Fn = *const fn (usize, u32, usize, isize) callconv(win64_cc) isize;
        const f: Fn = @ptrFromInt(rec.wndproc);
        const r = f(m.hwnd, m.message, m.wParam, m.lParam);
        if (m.message == 0x00FF or m.message == 0x0201 or m.message == 0x0202 or m.message == 0x0100) {
            inputTrace("vodka-in: DispatchRet msg=0x{x} ret=0x{x}\n", .{ m.message, @as(usize, @bitCast(r)) });
        }
        return r;
    }
    return 0;
}

pub fn thunkDefWindowProcW(hwnd: usize, msg: u32, _: usize, lparam: isize) callconv(win64_cc) isize {
    return switch (msg) {
        0x0010 => blk: { // WM_CLOSE -> DestroyWindow
            if (findWin(hwnd)) |rec| rec.close_requested = true;
            _ = thunkDestroyWindow(hwnd);
            break :blk 0;
        },
        WM_WINDOWPOSCHANGED => blk: {
            if (lparam != 0) {
                const wp: *const u32_types.WindowPos = @ptrFromInt(@as(usize, @bitCast(lparam)));
                if (findWin(hwnd)) |rec| {
                    if (rec.wndproc != 0) {
                        const Fn = *const fn (usize, u32, usize, isize) callconv(win64_cc) isize;
                        const f: Fn = @ptrFromInt(rec.wndproc);
                        if ((wp.flags & 0x0002) == 0) { // !SWP_NOMOVE
                            const mlp: isize = packClientCoords(rec.x, rec.y);
                            _ = f(hwnd, WM_MOVE, 0, mlp);
                        }
                        if ((wp.flags & 0x0001) == 0) { // !SWP_NOSIZE
                            rec.wm_size_from_defproc = true;
                            const slp: isize = @intCast((@as(usize, @intCast(rec.height & 0xFFFF)) << 16) | @as(usize, @intCast(rec.width & 0xFFFF)));
                            _ = f(hwnd, WM_SIZE, 0, slp);
                        }
                    }
                }
            }
            break :blk 0;
        },
        0x0084 => 1, // WM_NCHITTEST -> HTCLIENT
        0x0021 => 1, // WM_MOUSEACTIVATE -> MA_ACTIVATE
        0x0020 => 1, // WM_SETCURSOR
        0x0014 => 1, // WM_ERASEBKGND
        0x0086 => 1, // WM_NCACTIVATE
        else => 0,
    };
}
pub fn thunkGetDpiForWindow(_: usize) callconv(win64_cc) u32 {
    return 96;
}

pub fn thunkGetDesktopWindow() callconv(win64_cc) usize {
    return 0x1000;
}
pub fn thunkGetForegroundWindow() callconv(win64_cc) usize {
    return if (g_foreground_hwnd != 0) g_foreground_hwnd else if (g_app_active) findBestActiveHwnd() else 0;
}
pub fn thunkSetForegroundWindow(hwnd: usize) callconv(win64_cc) i32 {
    if (hwnd != 0 and findWin(hwnd) != null) {
        activateWindow(hwnd);
    } else {
        g_foreground_hwnd = hwnd;
    }
    return 1;
}
pub fn thunkSetActiveWindow(hwnd: usize) callconv(win64_cc) usize {
    const prev = g_foreground_hwnd;
    if (hwnd != 0 and findWin(hwnd) != null) {
        activateWindow(hwnd);
    }
    return prev;
}
pub fn thunkGetTopWindow(hwnd: usize) callconv(win64_cc) usize {
    if (hwnd != 0) return 0;
    return findBestActiveHwnd();
}
pub fn thunkGetFocus() callconv(win64_cc) usize {
    return g_focus_hwnd;
}
pub fn thunkSetFocus(hwnd: usize) callconv(win64_cc) usize {
    const prev = g_focus_hwnd;
    g_focus_hwnd = hwnd;
    return prev;
}
pub fn thunkGetCursorPos(pt: ?*Point) callconv(win64_cc) i32 {
    pumpWaylandEvents();
    const p = pt orelse return 0;
    if (g_x11.available and !g_x11.has_last_raw) {
        const hwnd = if (g_pointer_hwnd != 0) g_pointer_hwnd else findBestActiveHwnd();
        if (hwnd != 0) seedX11PointerPosition(hwnd);
    }
    p.* = cursorScreenPos(g_pointer_hwnd);
    const S = struct { var n: u32 = 0; var lx: i32 = -99999; var ly: i32 = -99999; };
    if (S.n < 30 and (S.n < 5 or p.x != S.lx or p.y != S.ly)) {
        S.n += 1;
        S.lx = p.x;
        S.ly = p.y;
        inputTrace("vodka-in: GetCursorPos #{d} -> ({d},{d})\n", .{ S.n, p.x, p.y });
    }
    return 1;
}
pub fn thunkScreenToClient(hwnd: usize, pt: ?*Point) callconv(win64_cc) i32 {
    const p = pt orelse return 0;
    if (findWin(hwnd)) |rec| {
        p.x -= rec.x;
        p.y -= rec.y;
    }
    return 1;
}
pub fn thunkClientToScreen(hwnd: usize, pt: ?*Point) callconv(win64_cc) i32 {
    const p = pt orelse return 0;
    if (findWin(hwnd)) |rec| {
        p.x += rec.x;
        p.y += rec.y;
    }
    return 1;
}
pub fn thunkGetKeyState(vk_raw: i32) callconv(win64_cc) i16 {
    pumpWaylandEvents();
    if (vk_raw < 0 or vk_raw >= 256) return 0;
    const st = g_key_state[@intCast(vk_raw)];
    return if ((st & 0x80) != 0) @bitCast(@as(u16, 0x8001)) else 0;
}
pub fn thunkGetAsyncKeyState(vk_raw: i32) callconv(win64_cc) i16 {
    pumpWaylandEvents();
    if (vk_raw < 0 or vk_raw >= 256) return 0;
    const idx: usize = @intCast(vk_raw);
    const down = (g_key_state[idx] & 0x80) != 0;
    const sticky = g_key_pressed_since[idx] != 0;
    g_key_pressed_since[idx] = 0;
    var res: u16 = 0;
    if (down) res |= 0x8000;
    if (sticky or down) res |= 0x0001;
    return @bitCast(res);
}
pub fn thunkGetKeyboardState(buf: ?[*]u8) callconv(win64_cc) i32 {
    pumpWaylandEvents();
    const dst = buf orelse return 0;
    @memcpy(dst[0..256], &g_key_state);
    return 1;
}
pub fn thunkWindowFromPoint(pt_packed: u64) callconv(win64_cc) usize {
    pumpWaylandEvents();
    const px: i32 = @bitCast(@as(u32, @truncate(pt_packed)));
    const py: i32 = @bitCast(@as(u32, @truncate(pt_packed >> 32)));
    var hit: usize = 0;
    for (&g_windows) |*rec| {
        if (rec.hwnd != 0 and rec.visible and !rec.is_message_only) {
            if (px >= rec.x and px < rec.x + rec.width and py >= rec.y and py < rec.y + rec.height) {
                hit = rec.hwnd;
                break;
            }
        }
    }
    if (hit == 0) hit = findHwndByWlSurface(null);
    const S = struct { var n: u32 = 0; };
    if (S.n < 20) {
        S.n += 1;
        inputTrace("vodka-in: WindowFromPoint({d},{d}) -> 0x{x}\n", .{ px, py, hit });
    }
    return hit;
}
pub fn thunkGetMessagePos() callconv(win64_cc) u32 {
    pumpWaylandEvents();
    const sp = cursorScreenPos(g_pointer_hwnd);
    const ux: u32 = @bitCast(sp.x);
    const uy: u32 = @bitCast(sp.y);
    return ((uy & 0xFFFF) << 16) | (ux & 0xFFFF);
}
pub fn thunkGetMessageTime() callconv(win64_cc) i32 {
    return @bitCast(g_last_msg_time);
}
pub fn thunkGetSystemMetrics(idx: i32) callconv(win64_cc) i32 {
    const disp = getActiveDisplaySize();
    return switch (idx) {
        0 => @intCast(disp.w), // SM_CXSCREEN
        1 => @intCast(disp.h), // SM_CYSCREEN
        11, 12, 13, 14 => 32, // SM_CXICON / SM_CYICON / SM_CXCURSOR / SM_CYCURSOR
        19 => 1, // SM_MOUSEPRESENT
        36, 37, 68, 69 => 4, // SM_CXDOUBLECLK / SM_CYDOUBLECLK / SM_CXDRAG / SM_CYDRAG
        43 => 5, // SM_CMOUSEBUTTONS
        49, 50 => 16, // SM_CXSMICON / SM_CYSMICON
        75 => 1, // SM_MOUSEWHEELPRESENT
        76 => getVirtualScreenBounds().left, // SM_XVIRTUALSCREEN
        77 => getVirtualScreenBounds().top, // SM_YVIRTUALSCREEN
        78 => blk: { // SM_CXVIRTUALSCREEN
            const v = getVirtualScreenBounds();
            break :blk @max(v.right - v.left, @as(i32, @intCast(disp.w)));
        },
        79 => blk: { // SM_CYVIRTUALSCREEN
            const v = getVirtualScreenBounds();
            break :blk @max(v.bottom - v.top, @as(i32, @intCast(disp.h)));
        },
        80 => @intCast(getMonitorCount()), // SM_CMONITORS
        else => 0,
    };
}

pub fn thunkAdjustWindowRect(rect: ?*Rect, style: u32, _: i32) callconv(win64_cc) i32 {
    return thunkAdjustWindowRectEx(rect, style, 0, 0);
}
pub fn thunkAdjustWindowRectEx(rect: ?*Rect, style: u32, _: i32, ex_style: u32) callconv(win64_cc) i32 {
    const r = rect orelse return 0;
    const bd = windowBorderDelta(style, ex_style);
    r.left -= bd.left;
    r.top -= bd.top;
    r.right += bd.right;
    r.bottom += bd.bottom;
    return 1;
}
pub fn thunkLoadCursor(_: usize, name: ?*const anyopaque) callconv(win64_cc) usize {
    const raw = @intFromPtr(name);
    if (raw > 0 and raw < 0x10000) {
        return u32_cursor.cursorHandleFromResourceId(raw);
    }
    return u32_cursor.HCURSOR_ARROW;
}
pub fn thunkGetCursor() callconv(win64_cc) usize {
    return g_current_cursor;
}
pub fn thunkCreateCursor(
    _: usize,
    x_hot: i32,
    y_hot: i32,
    width: i32,
    height: i32,
    and_plane: ?[*]const u8,
    xor_plane: ?[*]const u8,
) callconv(win64_cc) usize {
    const ap = and_plane orelse return u32_cursor.HCURSOR_ARROW;
    const xp = xor_plane orelse return u32_cursor.HCURSOR_ARROW;
    const img = u32_cursor.parseMonochromeCursor(std.heap.c_allocator, width, height, x_hot, y_hot, ap, xp) orelse return u32_cursor.HCURSOR_ARROW;
    return registerCustomCursorFromImage(img);
}
pub fn thunkLoadIcon(_: usize, _: ?*const anyopaque) callconv(win64_cc) usize {
    return 0x3002;
}
pub fn thunkGetStockObject(i: i32) callconv(win64_cc) usize {
    return 0x3100 + @as(usize, @intCast(@max(i, 0)));
}
pub fn thunkGetDC(hwnd: usize) callconv(win64_cc) usize {
    return if (hwnd != 0) hwnd else 0x1000;
}
pub fn thunkReleaseDC(_: usize, _: usize) callconv(win64_cc) i32 {
    return 1;
}
pub fn thunkIsWindow(hwnd: usize) callconv(win64_cc) i32 {
    return if (findWin(hwnd) != null) 1 else 0;
}
pub fn thunkIsWindowVisible(hwnd: usize) callconv(win64_cc) i32 {
    if (findWin(hwnd)) |rec| return if (rec.visible) 1 else 0;
    return 0;
}
pub fn thunkSetWindowTextA(hwnd: usize, text_a: ?[*:0]const u8) callconv(win64_cc) i32 {
    const rec = findWin(hwnd) orelse return 0;
    const ta = text_a orelse return 1;
    const s = std.mem.span(ta);
    const n = @min(s.len, rec.title.len - 1);
    @memcpy(rec.title[0..n], s[0..n]);
    rec.title[n] = 0;
    rec.title_len = n;
    if (rec.x11_window != 0) {
        if (g_x11.display) |d| {
            if (g_x11.fn_store_name) |sn| _ = sn(d, rec.x11_window, @ptrCast(&rec.title));
            if (g_x11.fn_change_property) |cp| {
                if (g_x11.net_wm_name != 0 and g_x11.utf8_string != 0) {
                    _ = cp(d, rec.x11_window, g_x11.net_wm_name, g_x11.utf8_string, 8, 0, &rec.title, @intCast(n));
                }
            }
            if (g_x11.fn_flush) |fl| _ = fl(d);
        }
    }
    if (rec.wl_xdg_toplevel) |xt| {
        if (g_wl_client.fn_marshal_str) |ms| ms(xt, 2, @ptrCast(&rec.title));
    }
    return 1;
}
pub fn thunkGetWindowTextA(hwnd: usize, buf: ?[*]u8, max_cnt: i32) callconv(win64_cc) i32 {
    const rec = findWin(hwnd) orelse return 0;
    const dst = buf orelse return 0;
    if (max_cnt <= 0) return 0;
    const n = @min(rec.title_len, @as(usize, @intCast(max_cnt)) - 1);
    @memcpy(dst[0..n], rec.title[0..n]);
    dst[n] = 0;
    return @intCast(n);
}
pub fn thunkGetWindowTextLength(hwnd: usize) callconv(win64_cc) i32 {
    const rec = findWin(hwnd) orelse return 0;
    return @intCast(rec.title_len);
}
pub fn thunkUnregisterClass(_: ?*const anyopaque, _: usize) callconv(win64_cc) i32 {
    return 1;
}
pub fn thunkSetCursor(h: usize) callconv(win64_cc) usize {
    const prev = g_current_cursor;
    const was_vis = isCursorVisible();
    g_current_cursor = h;
    const now_vis = isCursorVisible();
    if (was_vis != now_vis or prev != h) {
        applyCursorVisibility();
        if (was_vis != now_vis) updateX11PointerGrab();
    }
    return prev;
}
pub fn thunkShowCursor(b_show: i32) callconv(win64_cc) i32 {
    const was_vis = isCursorVisible();
    if (b_show != 0) {
        g_cursor_show_count +|= 1;
    } else {
        g_cursor_show_count -|= 1;
    }
    if (was_vis != isCursorVisible()) {
        applyCursorVisibility();
        updateX11PointerGrab();
    }
    return g_cursor_show_count;
}
pub fn thunkClipCursor(lp_rect: ?*const Rect) callconv(win64_cc) i32 {
    if (lp_rect) |r| {
        g_clip_rect = r.*;
        g_clip_active = true;
        inputTrace("vodka-in: ClipCursor ({d},{d})-({d},{d})\n", .{ r.left, r.top, r.right, r.bottom });
    } else {
        g_clip_active = false;
        inputTrace("vodka-in: ClipCursor NULL\n", .{});
    }
    updateX11PointerGrab();
    return 1;
}
pub fn thunkGetClipCursor(lp_rect: ?*Rect) callconv(win64_cc) i32 {
    const r = lp_rect orelse return 0;
    if (g_clip_active) {
        r.* = g_clip_rect;
        return 1;
    }
    if (findWin(findHwndByWlSurface(null))) |rec| {
        r.* = .{ .left = rec.x, .top = rec.y, .right = rec.x + rec.width, .bottom = rec.y + rec.height };
    } else {
        const disp = getPrimaryDisplaySize();
        r.* = .{ .left = 0, .top = 0, .right = @intCast(disp.w), .bottom = @intCast(disp.h) };
    }
    return 1;
}
pub fn thunkSetCursorPos(x: i32, y: i32) callconv(win64_cc) i32 {
    const now_ms = nowTickMs();
    if (g_x11.last_set_cursor_pos_ms != 0 and (now_ms -% g_x11.last_set_cursor_pos_ms) <= 250) {
        g_x11.warp_burst_count +|= 1;
    } else {
        g_x11.warp_burst_count = 1;
    }
    g_x11.last_set_cursor_pos_ms = now_ms;
    const target_hwnd = if (g_pointer_hwnd != 0 and findWin(g_pointer_hwnd) != null) g_pointer_hwnd else findBestActiveHwnd();
    if (findWin(target_hwnd)) |rec| {
        g_cursor_x = x - rec.x;
        g_cursor_y = y - rec.y;
        if (!isCursorVisible()) updateX11PointerGrab();
        if (g_x11.available and rec.x11_window != 0) {
            if (!rec.x11_configured) syncX11WindowGeometry(target_hwnd);
            if (g_x11.display) |disp| {
                if (g_x11.fn_warp_pointer) |warp| {
                    const surf_pt = u32_types.mapClientToSurfaceCoords(
                        g_cursor_x,
                        g_cursor_y,
                        rec.width,
                        rec.height,
                        rec.x11_w,
                        rec.x11_h,
                        rec.presentation_mode,
                    );
                    const wx = surf_pt.x;
                    const wy = surf_pt.y;
                    g_x11.warp_pending = g_x11.pointer_grabbed or g_x11.pointer_inside;
                    g_x11.warp_x = wx;
                    g_x11.warp_y = wy;
                    g_x11.warp_time_ms = now_ms;
                    g_x11.warp_miss_count = 0;
                    g_x11.last_raw_x = wx;
                    g_x11.last_raw_y = wy;
                    g_x11.has_last_raw = true;
                    _ = warp(disp, 0, rec.x11_window, 0, 0, 0, 0, wx, wy);
                    if (g_x11.fn_flush) |fl| _ = fl(disp);
                }
            }
        }
    } else {
        g_cursor_x = x;
        g_cursor_y = y;
    }
    return 1;
}
pub fn thunkGetCapture() callconv(win64_cc) usize {
    return g_capture_hwnd;
}
pub fn thunkSetCapture(hwnd: usize) callconv(win64_cc) usize {
    inputTrace("vodka-in: SetCapture hwnd=0x{x}\n", .{hwnd});
    const prev = g_capture_hwnd;
    g_capture_hwnd = hwnd;
    return prev;
}
pub fn thunkReleaseCapture() callconv(win64_cc) i32 {
    g_capture_hwnd = 0;
    return 1;
}
pub fn thunkIsWindowEnabled(hwnd: usize) callconv(win64_cc) i32 {
    if (findWin(hwnd)) |rec| return if (rec.enabled) 1 else 0;
    return 0;
}
pub fn thunkEnableWindow(hwnd: usize, enable: i32) callconv(win64_cc) i32 {
    const rec = findWin(hwnd) orelse return 0;
    const was_disabled: i32 = if (!rec.enabled) 1 else 0;
    rec.enabled = (enable != 0);
    return was_disabled;
}
pub fn thunkGetAncestor(hwnd: usize, flags: u32) callconv(win64_cc) usize {
    if (findWin(hwnd) == null) return 0;
    return switch (flags) {
        1 => 0, // GA_PARENT
        2, 3 => hwnd, // GA_ROOT / GA_ROOTOWNER
        else => 0,
    };
}
pub fn thunkChildWindowFromPoint(hwnd: usize, _: u64) callconv(win64_cc) usize {
    return if (findWin(hwnd) != null) hwnd else 0;
}
pub fn thunkChildWindowFromPointEx(hwnd: usize, _: u64, _: u32) callconv(win64_cc) usize {
    return if (findWin(hwnd) != null) hwnd else 0;
}
pub fn thunkMapWindowPoints(hwnd_from: usize, hwnd_to: usize, lp_pts: ?[*]Point, c_pts: u32) callconv(win64_cc) i32 {
    const pts = lp_pts orelse return 0;
    var dx: i32 = 0;
    var dy: i32 = 0;
    if (hwnd_from != 0) {
        if (findWin(hwnd_from)) |rf| {
            dx += rf.x;
            dy += rf.y;
        }
    }
    if (hwnd_to != 0) {
        if (findWin(hwnd_to)) |rt| {
            dx -= rt.x;
            dy -= rt.y;
        }
    }
    for (0..c_pts) |i| {
        pts[i].x +%= dx;
        pts[i].y +%= dy;
    }
    const ux: u32 = @bitCast(dx);
    const uy: u32 = @bitCast(dy);
    return @bitCast(((uy & 0xFFFF) << 16) | (ux & 0xFFFF));
}
const CursorInfo = extern struct {
    cbSize: u32,
    flags: u32,
    hCursor: usize,
    ptScreenPos: Point,
};
pub fn thunkGetCursorInfo(pci: ?*CursorInfo) callconv(win64_cc) i32 {
    pumpWaylandEvents();
    const ci = pci orelse return 0;
    ci.flags = if (isCursorVisible()) 1 else 0; // CURSOR_SHOWING
    ci.hCursor = g_current_cursor;
    ci.ptScreenPos = cursorScreenPos(g_pointer_hwnd);
    return 1;
}
const WindowInfo = extern struct {
    cbSize: u32,
    rcWindow: Rect,
    rcClient: Rect,
    dwStyle: u32,
    dwExStyle: u32,
    dwWindowStatus: u32,
    cxWindowBorders: u32,
    cyWindowBorders: u32,
    atomWindowType: u16,
    wCreatorVersion: u16,
};
pub fn thunkGetWindowInfo(hwnd: usize, pwi: ?*WindowInfo) callconv(win64_cc) i32 {
    const rec = findWin(hwnd) orelse return 0;
    const wi = pwi orelse return 0;
    const bd = windowBorderDelta(rec.style, rec.ex_style);
    wi.* = .{
        .cbSize = @sizeOf(WindowInfo),
        .rcWindow = .{ .left = rec.x - bd.left, .top = rec.y - bd.top, .right = rec.x + rec.width + bd.right, .bottom = rec.y + rec.height + bd.bottom },
        .rcClient = .{ .left = rec.x, .top = rec.y, .right = rec.x + rec.width, .bottom = rec.y + rec.height },
        .dwStyle = rec.style | (if (rec.visible) @as(u32, 0x10000000) else 0),
        .dwExStyle = rec.ex_style,
        .dwWindowStatus = if (g_foreground_hwnd == hwnd) 1 else 0, // WS_ACTIVECAPTION
        .cxWindowBorders = @intCast(@max(bd.left, 0)),
        .cyWindowBorders = @intCast(@max(bd.bottom, 0)),
        .atomWindowType = 0xC001,
        .wCreatorVersion = 0x0A00,
    };
    return 1;
}
pub fn thunkGetQueueStatus(flags: u32) callconv(win64_cc) u32 {
    pumpWaylandEvents();
    if (!hasQueuedMessages()) return 0;
    const active = flags & 0x04FF;
    return (active << 16) | active;
}
pub fn thunkDefRawInputProc(_: ?*const anyopaque, _: i32, _: u32) callconv(win64_cc) isize {
    return 0;
}
fn formatAtomKey(ptr: usize, buf: *[20]u8) []const u8 {
    return std.fmt.bufPrint(buf, "#{d}", .{ptr & 0xFFFF}) catch "#0";
}
fn getPropInternal(hwnd: usize, name: []const u8) usize {
    const rec = findWin(hwnd) orelse return 0;
    for (rec.props) |p| {
        if (p.in_use and asciiEqlIgnoreCase(p.name[0..p.name_len], name)) return p.data;
    }
    return 0;
}
fn setPropInternal(hwnd: usize, name: []const u8, data: usize) i32 {
    const rec = findWin(hwnd) orelse return 0;
    for (&rec.props) |*p| {
        if (p.in_use and asciiEqlIgnoreCase(p.name[0..p.name_len], name)) {
            p.data = data;
            return 1;
        }
    }
    for (&rec.props) |*p| {
        if (!p.in_use) {
            const n = @min(name.len, p.name.len - 1);
            p.* = .{ .in_use = true, .name_len = n, .data = data };
            @memcpy(p.name[0..n], name[0..n]);
            return 1;
        }
    }
    return 0;
}
fn removePropInternal(hwnd: usize, name: []const u8) usize {
    const rec = findWin(hwnd) orelse return 0;
    for (&rec.props) |*p| {
        if (p.in_use and asciiEqlIgnoreCase(p.name[0..p.name_len], name)) {
            const old = p.data;
            p.in_use = false;
            return old;
        }
    }
    return 0;
}
pub fn thunkGetPropA(hwnd: usize, name: ?[*:0]const u8) callconv(win64_cc) usize {
    const ptr = @intFromPtr(name);
    if (ptr == 0) return 0;
    if (ptr < 0x10000) {
        var abuf: [20]u8 = undefined;
        return getPropInternal(hwnd, formatAtomKey(ptr, &abuf));
    }
    return getPropInternal(hwnd, std.mem.span(name.?));
}
pub fn thunkGetPropW(hwnd: usize, name: ?[*:0]const u16) callconv(win64_cc) usize {
    const ptr = @intFromPtr(name);
    if (ptr == 0) return 0;
    if (ptr < 0x10000) {
        var abuf: [20]u8 = undefined;
        return getPropInternal(hwnd, formatAtomKey(ptr, &abuf));
    }
    const utf8 = path_mod.utf16ZToUtf8Alloc(std.heap.c_allocator, name.?) catch return 0;
    defer std.heap.c_allocator.free(utf8);
    return getPropInternal(hwnd, utf8);
}
pub fn thunkSetPropA(hwnd: usize, name: ?[*:0]const u8, data: usize) callconv(win64_cc) i32 {
    const ptr = @intFromPtr(name);
    if (ptr == 0) return 0;
    if (ptr < 0x10000) {
        var abuf: [20]u8 = undefined;
        return setPropInternal(hwnd, formatAtomKey(ptr, &abuf), data);
    }
    return setPropInternal(hwnd, std.mem.span(name.?), data);
}
pub fn thunkSetPropW(hwnd: usize, name: ?[*:0]const u16, data: usize) callconv(win64_cc) i32 {
    const ptr = @intFromPtr(name);
    if (ptr == 0) return 0;
    if (ptr < 0x10000) {
        var abuf: [20]u8 = undefined;
        return setPropInternal(hwnd, formatAtomKey(ptr, &abuf), data);
    }
    const utf8 = path_mod.utf16ZToUtf8Alloc(std.heap.c_allocator, name.?) catch return 0;
    defer std.heap.c_allocator.free(utf8);
    return setPropInternal(hwnd, utf8, data);
}
pub fn thunkRemovePropA(hwnd: usize, name: ?[*:0]const u8) callconv(win64_cc) usize {
    const ptr = @intFromPtr(name);
    if (ptr == 0) return 0;
    if (ptr < 0x10000) {
        var abuf: [20]u8 = undefined;
        return removePropInternal(hwnd, formatAtomKey(ptr, &abuf));
    }
    return removePropInternal(hwnd, std.mem.span(name.?));
}
pub fn thunkRemovePropW(hwnd: usize, name: ?[*:0]const u16) callconv(win64_cc) usize {
    const ptr = @intFromPtr(name);
    if (ptr == 0) return 0;
    if (ptr < 0x10000) {
        var abuf: [20]u8 = undefined;
        return removePropInternal(hwnd, formatAtomKey(ptr, &abuf));
    }
    const utf8 = path_mod.utf16ZToUtf8Alloc(std.heap.c_allocator, name.?) catch return 0;
    defer std.heap.c_allocator.free(utf8);
    return removePropInternal(hwnd, utf8);
}
fn findWindowMatch(cls_opt: ?[]const u8, title_opt: ?[]const u8) usize {
    for (&g_windows) |*rec| {
        if (rec.hwnd == 0) continue;
        if (cls_opt) |c| {
            if (!asciiEqlIgnoreCase(rec.class_name[0..rec.class_name_len], c)) continue;
        }
        if (title_opt) |t| {
            if (!asciiEqlIgnoreCase(rec.title[0..rec.title_len], t)) continue;
        }
        return rec.hwnd;
    }
    return 0;
}
pub fn thunkFindWindowA(cls_a: ?[*:0]const u8, title_a: ?[*:0]const u8) callconv(win64_cc) usize {
    const c_opt: ?[]const u8 = if (cls_a != null and @intFromPtr(cls_a.?) >= 0x10000) std.mem.span(cls_a.?) else null;
    const t_opt: ?[]const u8 = if (title_a != null) std.mem.span(title_a.?) else null;
    return findWindowMatch(c_opt, t_opt);
}
pub fn thunkFindWindowW(cls_w: ?[*:0]const u16, title_w: ?[*:0]const u16) callconv(win64_cc) usize {
    const c_opt: ?[]u8 = if (cls_w != null and @intFromPtr(cls_w.?) >= 0x10000)
        (path_mod.utf16ZToUtf8Alloc(std.heap.c_allocator, cls_w.?) catch null)
    else
        null;
    defer if (c_opt) |c| std.heap.c_allocator.free(c);
    const t_opt: ?[]u8 = if (title_w != null)
        (path_mod.utf16ZToUtf8Alloc(std.heap.c_allocator, title_w.?) catch null)
    else
        null;
    defer if (t_opt) |t| std.heap.c_allocator.free(t);
    return findWindowMatch(c_opt, t_opt);
}
pub fn thunkGetClassNameA(hwnd: usize, buf: ?[*]u8, max_cnt: i32) callconv(win64_cc) i32 {
    const dst = buf orelse return 0;
    if (max_cnt <= 0) return 0;
    const cls = getWindowClassName(hwnd) orelse return 0;
    const n = @min(cls.len, @as(usize, @intCast(max_cnt)) - 1);
    @memcpy(dst[0..n], cls[0..n]);
    dst[n] = 0;
    return @intCast(n);
}
pub fn thunkGetWindowThreadProcessId(hwnd: usize, out_pid: ?*u32) callconv(win64_cc) u32 {
    if (hwnd == 0) {
        if (out_pid) |p| p.* = 0;
        return 0;
    }
    if (out_pid) |p| p.* = os_thunks.thunkGetCurrentProcessId();
    if (findWin(hwnd)) |rec| {
        if (rec.creator_tid != 0) return rec.creator_tid;
    }
    return os_thunks.thunkGetCurrentThreadId();
}
pub const HMONITOR_BASE: usize = 0x10001;

pub fn hmonitorForIndex(idx: usize) usize {
    return HMONITOR_BASE + idx;
}

pub fn thunkMonitorFromWindow(hwnd: usize, _: u32) callconv(win64_cc) usize {
    if (hwnd != 0) {
        if (findWin(hwnd)) |rec| {
            if (rec.x11_window != 0) syncX11WindowGeometry(hwnd);
            if (rec.monitor_idx < getMonitorCount()) {
                return hmonitorForIndex(rec.monitor_idx);
            }
        }
    }
    return HMONITOR_BASE;
}
const MonitorInfo = extern struct {
    cbSize: u32,
    rcMonitor: Rect,
    rcWork: Rect,
    dwFlags: u32,
};
const MonitorInfoExA = extern struct {
    base: MonitorInfo,
    szDevice: [32]u8,
};
const MonitorInfoExW = extern struct {
    base: MonitorInfo,
    szDevice: [32]u16,
};
fn resolveMonitorForHandle(hmon: usize) MonitorDesc {
    const count = getMonitorCount();
    if (hmon >= HMONITOR_BASE and hmon < HMONITOR_BASE + count) {
        if (getMonitorByIndex(hmon - HMONITOR_BASE)) |m| return m;
    }
    if ((hmon & 0x20000000) != 0) {
        const hwnd = hmon & ~@as(usize, 0x20000000);
        if (findWin(hwnd)) |rec| {
            if (getMonitorByIndex(rec.monitor_idx)) |m| return m;
        }
    }
    return getMonitorByIndex(0) orelse MonitorDesc{};
}
pub fn thunkGetMonitorInfoA(hmon: usize, lpmi: ?*MonitorInfo) callconv(win64_cc) i32 {
    const mi = lpmi orelse return 0;
    const mon = resolveMonitorForHandle(hmon);
    const dw: i32 = @intCast(mon.w);
    const dh: i32 = @intCast(mon.h);
    mi.rcMonitor = .{ .left = mon.x, .top = mon.y, .right = mon.x + dw, .bottom = mon.y + dh };
    mi.rcWork = mi.rcMonitor;
    mi.dwFlags = if (mon.primary) 1 else 0; // MONITORINFOF_PRIMARY
    if (mi.cbSize >= @sizeOf(MonitorInfoExA)) {
        const ex: *MonitorInfoExA = @ptrCast(mi);
        @memset(&ex.szDevice, 0);
        var name_buf: [32]u8 = @splat(0);
        const dev = std.fmt.bufPrint(&name_buf, "\\\\.\\DISPLAY{d}", .{mon.index + 1}) catch "\\\\.\\DISPLAY1";
        @memcpy(ex.szDevice[0..dev.len], dev);
    }
    return 1;
}
pub fn thunkGetMonitorInfoW(hmon: usize, lpmi: ?*MonitorInfo) callconv(win64_cc) i32 {
    const mi = lpmi orelse return 0;
    const mon = resolveMonitorForHandle(hmon);
    const dw: i32 = @intCast(mon.w);
    const dh: i32 = @intCast(mon.h);
    mi.rcMonitor = .{ .left = mon.x, .top = mon.y, .right = mon.x + dw, .bottom = mon.y + dh };
    mi.rcWork = mi.rcMonitor;
    mi.dwFlags = if (mon.primary) 1 else 0; // MONITORINFOF_PRIMARY
    if (mi.cbSize >= @sizeOf(MonitorInfoExW)) {
        const ex: *MonitorInfoExW = @ptrCast(mi);
        @memset(&ex.szDevice, 0);
        var name_buf: [32]u8 = @splat(0);
        const dev = std.fmt.bufPrint(&name_buf, "\\\\.\\DISPLAY{d}", .{mon.index + 1}) catch "\\\\.\\DISPLAY1";
        for (dev, 0..) |c, i| ex.szDevice[i] = c;
    }
    return 1;
}
pub const thunkMessageBox = thunkMessageBoxA;
pub fn thunkMessageBoxA(_: usize, text_opt: ?[*:0]const u8, cap_opt: ?[*:0]const u8, u_type: u32) callconv(win64_cc) i32 {
    if (getenv("VODKA_TRACE_API") != null or getenv("VODKA_TRACE_STEAM") != null) {
        const cap = if (cap_opt) |c| std.mem.span(c) else "";
        const txt = if (text_opt) |t| std.mem.span(t) else "";
        std.debug.print("vodka-api: MessageBoxA(\"{s}\", \"{s}\", 0x{x})\n", .{ cap, txt, u_type });
    }
    return 1; // IDOK
}
pub fn thunkMessageBoxW(_: usize, text_opt: ?[*:0]const u16, cap_opt: ?[*:0]const u16, u_type: u32) callconv(win64_cc) i32 {
    if (getenv("VODKA_TRACE_API") != null or getenv("VODKA_TRACE_STEAM") != null) {
        var cap_buf: [128]u8 = undefined;
        var txt_buf: [256]u8 = undefined;
        var cl: usize = 0;
        var tl: usize = 0;
        if (cap_opt) |c| {
            while (cl < cap_buf.len and c[cl] != 0) : (cl += 1) cap_buf[cl] = if (c[cl] < 128) @intCast(c[cl]) else '?';
        }
        if (text_opt) |t| {
            while (tl < txt_buf.len and t[tl] != 0) : (tl += 1) txt_buf[tl] = if (t[tl] < 128) @intCast(t[tl]) else '?';
        }
        std.debug.print("vodka-api: MessageBoxW(\"{s}\", \"{s}\", 0x{x})\n", .{ cap_buf[0..cl], txt_buf[0..tl], u_type });
    }
    return 1; // IDOK
}
pub fn thunkSystemParametersInfo(ui_action: u32, _: u32, pv_param: ?*anyopaque, _: u32) callconv(win64_cc) i32 {
    if (pv_param) |p| {
        switch (ui_action) {
            0x0030 => { // SPI_GETWORKAREA
                const disp = getPrimaryDisplaySize();
                const rc: *Rect = @ptrCast(@alignCast(p));
                rc.* = .{ .left = 0, .top = 0, .right = @intCast(disp.w), .bottom = @intCast(disp.h) };
            },
            0x0001, 0x0010, 0x005E => { // SPI_GETBEEP, SPI_GETSCREENSAVEACTIVE, SPI_GETMOUSETRAILS
                const out: *i32 = @ptrCast(@alignCast(p));
                out.* = 0;
            },
            0x0016 => { // SPI_GETKEYBOARDDELAY
                const out: *u32 = @ptrCast(@alignCast(p));
                out.* = 1;
            },
            0x000A => { // SPI_GETKEYBOARDSPEED
                const out: *u32 = @ptrCast(@alignCast(p));
                out.* = 31;
            },
            0x0026 => { // SPI_GETDRAGFULLWINDOWS
                const out: *i32 = @ptrCast(@alignCast(p));
                out.* = 1;
            },
            0x0062, 0x0064 => { // SPI_GETMOUSEHOVERWIDTH, SPI_GETMOUSEHOVERHEIGHT
                const out: *u32 = @ptrCast(@alignCast(p));
                out.* = 4;
            },
            0x0068 => { // SPI_GETWHEELSCROLLLINES
                const out: *u32 = @ptrCast(@alignCast(p));
                out.* = 3;
            },
            else => {},
        }
    }
    return 1;
}

const dll_domain = @import("dll_domain.zig");

pub fn resolveForDomain(domain: dll_domain.DllDomain, func_name: []const u8) ?usize {
    const is_gdi = std.mem.eql(u8, func_name, "CreateSolidBrush") or
        std.mem.eql(u8, func_name, "GetStockObject");
    return switch (domain) {
        .gdi_dwm => if (is_gdi) resolveGuiThunk(func_name) else null,
        .user_imm_uia => if (!is_gdi and !std.mem.eql(u8, func_name, "DeleteObject")) resolveGuiThunk(func_name) else null,
        else => null,
    };
}

pub fn resolveGuiThunk(func_name: []const u8) ?usize {
    const map = .{
        .{ "CreateSolidBrush", @intFromPtr(&thunkCreateSolidBrush) },
        .{ "DeleteObject", @intFromPtr(&thunkDeleteObject) },
        .{ "RegisterClassExW", @intFromPtr(&thunkRegisterClassExW) },
        .{ "RegisterClassExA", @intFromPtr(&thunkRegisterClassExA) },
        .{ "RegisterClassW", @intFromPtr(&thunkRegisterClassExW) },
        .{ "RegisterClassA", @intFromPtr(&thunkRegisterClassExA) },
        .{ "UnregisterClassW", @intFromPtr(&thunkUnregisterClass) },
        .{ "UnregisterClassA", @intFromPtr(&thunkUnregisterClass) },
        .{ "CreateWindowExW", @intFromPtr(&thunkCreateWindowExW) },
        .{ "CreateWindowExA", @intFromPtr(&thunkCreateWindowExA) },
        .{ "ShowWindow", @intFromPtr(&thunkShowWindow) },
        .{ "UpdateWindow", @intFromPtr(&thunkUpdateWindow) },
        .{ "DestroyWindow", @intFromPtr(&thunkDestroyWindow) },
        .{ "BeginPaint", @intFromPtr(&thunkBeginPaint) },
        .{ "FillRect", @intFromPtr(&thunkFillRect) },
        .{ "EndPaint", @intFromPtr(&thunkEndPaint) },
        .{ "GetClientRect", @intFromPtr(&thunkGetClientRect) },
        .{ "GetWindowRect", @intFromPtr(&thunkGetWindowRect) },
        .{ "AdjustWindowRect", @intFromPtr(&thunkAdjustWindowRect) },
        .{ "AdjustWindowRectEx", @intFromPtr(&thunkAdjustWindowRectEx) },
        .{ "MoveWindow", @intFromPtr(&thunkMoveWindow) },
        .{ "SetWindowPos", @intFromPtr(&thunkSetWindowPos) },
        .{ "InvalidateRect", @intFromPtr(&thunkInvalidateRect) },
        .{ "SetWindowTextW", @intFromPtr(&thunkSetWindowTextW) },
        .{ "SetWindowTextA", @intFromPtr(&thunkSetWindowTextA) },
        .{ "GetWindowTextW", @intFromPtr(&thunkGetWindowTextW) },
        .{ "GetWindowTextA", @intFromPtr(&thunkGetWindowTextA) },
        .{ "GetWindowTextLengthW", @intFromPtr(&thunkGetWindowTextLength) },
        .{ "GetWindowTextLengthA", @intFromPtr(&thunkGetWindowTextLength) },
        .{ "GetWindowLongPtrW", @intFromPtr(&thunkGetWindowLongPtrW) },
        .{ "GetWindowLongPtrA", @intFromPtr(&thunkGetWindowLongPtrW) },
        .{ "GetWindowLongW", @intFromPtr(&thunkGetWindowLongPtrW) },
        .{ "GetWindowLongA", @intFromPtr(&thunkGetWindowLongPtrW) },
        .{ "SetWindowLongPtrW", @intFromPtr(&thunkSetWindowLongPtrW) },
        .{ "SetWindowLongPtrA", @intFromPtr(&thunkSetWindowLongPtrW) },
        .{ "SetWindowLongW", @intFromPtr(&thunkSetWindowLongPtrW) },
        .{ "SetWindowLongA", @intFromPtr(&thunkSetWindowLongPtrW) },
        .{ "PostMessageW", @intFromPtr(&thunkPostMessageW) },
        .{ "PostMessageA", @intFromPtr(&thunkPostMessageW) },
        .{ "PostThreadMessageW", @intFromPtr(&thunkPostThreadMessage) },
        .{ "PostThreadMessageA", @intFromPtr(&thunkPostThreadMessage) },
        .{ "SendMessageW", @intFromPtr(&thunkSendMessageW) },
        .{ "SendMessageA", @intFromPtr(&thunkSendMessageW) },
        .{ "PostQuitMessage", @intFromPtr(&thunkPostQuitMessage) },
        .{ "PeekMessageW", @intFromPtr(&thunkPeekMessageW) },
        .{ "PeekMessageA", @intFromPtr(&thunkPeekMessageW) },
        .{ "GetMessageW", @intFromPtr(&thunkGetMessageW) },
        .{ "GetMessageA", @intFromPtr(&thunkGetMessageW) },
        .{ "TranslateMessage", @intFromPtr(&thunkTranslateMessage) },
        .{ "DispatchMessageW", @intFromPtr(&thunkDispatchMessageW) },
        .{ "DispatchMessageA", @intFromPtr(&thunkDispatchMessageW) },
        .{ "DefWindowProcW", @intFromPtr(&thunkDefWindowProcW) },
        .{ "DefWindowProcA", @intFromPtr(&thunkDefWindowProcW) },
        .{ "GetDesktopWindow", @intFromPtr(&thunkGetDesktopWindow) },
        .{ "GetForegroundWindow", @intFromPtr(&thunkGetForegroundWindow) },
        .{ "SetForegroundWindow", @intFromPtr(&thunkSetForegroundWindow) },
        .{ "SetActiveWindow", @intFromPtr(&thunkSetActiveWindow) },
        .{ "GetTopWindow", @intFromPtr(&thunkGetTopWindow) },
        .{ "GetFocus", @intFromPtr(&thunkGetFocus) },
        .{ "SetFocus", @intFromPtr(&thunkSetFocus) },
        .{ "GetCursorPos", @intFromPtr(&thunkGetCursorPos) },
        .{ "GetPhysicalCursorPos", @intFromPtr(&thunkGetCursorPos) },
        .{ "ScreenToClient", @intFromPtr(&thunkScreenToClient) },
        .{ "ClientToScreen", @intFromPtr(&thunkClientToScreen) },
        .{ "GetKeyState", @intFromPtr(&thunkGetKeyState) },
        .{ "GetAsyncKeyState", @intFromPtr(&thunkGetAsyncKeyState) },
        .{ "GetKeyboardState", @intFromPtr(&thunkGetKeyboardState) },
        .{ "WindowFromPoint", @intFromPtr(&thunkWindowFromPoint) },
        .{ "GetMessagePos", @intFromPtr(&thunkGetMessagePos) },
        .{ "GetMessageTime", @intFromPtr(&thunkGetMessageTime) },
        .{ "GetRawInputData", @intFromPtr(&thunkGetRawInputData) },
        .{ "GetRawInputDeviceList", @intFromPtr(&thunkGetRawInputDeviceList) },
        .{ "GetRawInputDeviceInfoW", @intFromPtr(&thunkGetRawInputDeviceInfoW) },
        .{ "GetRawInputDeviceInfoA", @intFromPtr(&thunkGetRawInputDeviceInfoA) },
        .{ "GetDpiForWindow", @intFromPtr(&thunkGetDpiForWindow) },
        .{ "GetSystemMetrics", @intFromPtr(&thunkGetSystemMetrics) },
        .{ "LoadCursorW", @intFromPtr(&thunkLoadCursor) },
        .{ "LoadCursorA", @intFromPtr(&thunkLoadCursor) },
        .{ "CreateCursor", @intFromPtr(&thunkCreateCursor) },
        .{ "GetCursor", @intFromPtr(&thunkGetCursor) },
        .{ "LoadIconW", @intFromPtr(&thunkLoadIcon) },
        .{ "LoadIconA", @intFromPtr(&thunkLoadIcon) },
        .{ "GetStockObject", @intFromPtr(&thunkGetStockObject) },
        .{ "GetDC", @intFromPtr(&thunkGetDC) },
        .{ "ReleaseDC", @intFromPtr(&thunkReleaseDC) },
        .{ "IsWindow", @intFromPtr(&thunkIsWindow) },
        .{ "IsWindowVisible", @intFromPtr(&thunkIsWindowVisible) },
        .{ "IsWindowEnabled", @intFromPtr(&thunkIsWindowEnabled) },
        .{ "EnableWindow", @intFromPtr(&thunkEnableWindow) },
        .{ "GetCapture", @intFromPtr(&thunkGetCapture) },
        .{ "SetCapture", @intFromPtr(&thunkSetCapture) },
        .{ "ReleaseCapture", @intFromPtr(&thunkReleaseCapture) },
        .{ "SetCursorPos", @intFromPtr(&thunkSetCursorPos) },
        .{ "SetPhysicalCursorPos", @intFromPtr(&thunkSetCursorPos) },
        .{ "SetCursor", @intFromPtr(&thunkSetCursor) },
        .{ "ShowCursor", @intFromPtr(&thunkShowCursor) },
        .{ "ClipCursor", @intFromPtr(&thunkClipCursor) },
        .{ "GetClipCursor", @intFromPtr(&thunkGetClipCursor) },
        .{ "GetCursorInfo", @intFromPtr(&thunkGetCursorInfo) },
        .{ "GetWindowInfo", @intFromPtr(&thunkGetWindowInfo) },
        .{ "GetAncestor", @intFromPtr(&thunkGetAncestor) },
        .{ "ChildWindowFromPoint", @intFromPtr(&thunkChildWindowFromPoint) },
        .{ "ChildWindowFromPointEx", @intFromPtr(&thunkChildWindowFromPointEx) },
        .{ "RealChildWindowFromPoint", @intFromPtr(&thunkChildWindowFromPoint) },
        .{ "MapWindowPoints", @intFromPtr(&thunkMapWindowPoints) },
        .{ "GetQueueStatus", @intFromPtr(&thunkGetQueueStatus) },
        .{ "DefRawInputProc", @intFromPtr(&thunkDefRawInputProc) },
        .{ "GetPropA", @intFromPtr(&thunkGetPropA) },
        .{ "GetPropW", @intFromPtr(&thunkGetPropW) },
        .{ "SetPropA", @intFromPtr(&thunkSetPropA) },
        .{ "SetPropW", @intFromPtr(&thunkSetPropW) },
        .{ "RemovePropA", @intFromPtr(&thunkRemovePropA) },
        .{ "RemovePropW", @intFromPtr(&thunkRemovePropW) },
        .{ "FindWindowA", @intFromPtr(&thunkFindWindowA) },
        .{ "FindWindowW", @intFromPtr(&thunkFindWindowW) },
        .{ "GetClassNameA", @intFromPtr(&thunkGetClassNameA) },
        .{ "GetWindowThreadProcessId", @intFromPtr(&thunkGetWindowThreadProcessId) },
        .{ "MonitorFromWindow", @intFromPtr(&thunkMonitorFromWindow) },
        .{ "GetMonitorInfoW", @intFromPtr(&thunkGetMonitorInfoW) },
        .{ "GetMonitorInfoA", @intFromPtr(&thunkGetMonitorInfoA) },
        .{ "MessageBoxW", @intFromPtr(&thunkMessageBoxW) },
        .{ "MessageBoxA", @intFromPtr(&thunkMessageBoxA) },
        .{ "SystemParametersInfoW", @intFromPtr(&thunkSystemParametersInfo) },
        .{ "SystemParametersInfoA", @intFromPtr(&thunkSystemParametersInfo) },
    };
    inline for (map) |entry| {
        if (std.mem.eql(u8, func_name, entry[0])) return entry[1];
    }
    return null;
}

var g_test_msg_received: u32 = 0;
fn testWndProc(_: usize, msg: u32, wp: usize, _: isize) callconv(win64_cc) isize {
    if (msg == 0x0401) {
        g_test_msg_received = @truncate(wp);
        return 99;
    }
    return 0;
}

test "GUI thunks window class, PostMessage/SendMessage ring buffer, geometry, and COLORREF" {
    try std.testing.expectEqual(@as(u32, 0xff38bdf8), rgbToArgb(0x00f8bd38));
    const wc = WndClassExA{
        .cbSize = @sizeOf(WndClassExA),
        .style = 0,
        .lpfnWndProc = @intFromPtr(&testWndProc),
        .cbClsExtra = 0,
        .cbWndExtra = 0,
        .hInstance = 0,
        .hIcon = 0,
        .hCursor = 0,
        .hbrBackground = 0,
        .lpszMenuName = null,
        .lpszClassName = "VodkaTestCls",
        .hIconSm = 0,
    };
    try std.testing.expect(thunkRegisterClassExA(&wc) != 0);
    const hwnd = thunkCreateWindowExA(0, "VodkaTestCls", "TestWin", 0, 10, 20, 800, 600, 0, 0, 0, null);
    try std.testing.expect(hwnd != 0);
    try std.testing.expectEqual(@as(isize, 99), thunkSendMessageW(hwnd, 0x0401, 777, 0));
    try std.testing.expectEqual(@as(u32, 777), g_test_msg_received);

    try std.testing.expectEqual(@as(i32, 1), thunkPostMessageW(hwnd, 0x0401, 888, 0));
    var m: Msg = undefined;
    try std.testing.expectEqual(@as(i32, 1), thunkPeekMessageW(&m, hwnd, 0x0401, 0x0401, PM_REMOVE));
    try std.testing.expectEqual(@as(isize, 99), thunkDispatchMessageW(&m));
    try std.testing.expectEqual(@as(u32, 888), g_test_msg_received);

    // X11 backend gating, XID lookup, and pointer scaling helpers
    try std.testing.expect(!shouldUseX11());
    try std.testing.expect(getWindowX11Handles(hwnd) == null);
    if (findWin(hwnd)) |rec| {
        rec.x11_window = 0x420001;
        rec.x11_w = 1600;
        rec.x11_h = 1200;
        try std.testing.expectEqual(hwnd, findHwndByX11Window(0x420001));
        const scaled = mapX11PointerCoords(hwnd, 800, 600);
        try std.testing.expectEqual(@as(i32, 400), scaled.x);
        try std.testing.expectEqual(@as(i32, 300), scaled.y);
        rec.x11_window = 0;
    }

    // ShowCursor / SetCursor / GetCursorInfo / SystemParametersInfo(SPI_GETWORKAREA)
    var ci: CursorInfo = undefined;
    try std.testing.expectEqual(@as(i32, 1), thunkGetCursorInfo(&ci));
    try std.testing.expectEqual(@as(u32, 1), ci.flags);
    try std.testing.expectEqual(@as(i32, -1), thunkShowCursor(0));
    try std.testing.expectEqual(@as(i32, 1), thunkGetCursorInfo(&ci));
    try std.testing.expectEqual(@as(u32, 0), ci.flags);
    try std.testing.expectEqual(@as(i32, 0), thunkShowCursor(1));
    try std.testing.expectEqual(@as(i32, 1), thunkGetCursorInfo(&ci));
    try std.testing.expectEqual(@as(u32, 1), ci.flags);
    _ = thunkSetCursor(0);
    try std.testing.expectEqual(@as(i32, 1), thunkGetCursorInfo(&ci));
    try std.testing.expectEqual(@as(u32, 0), ci.flags);
    _ = thunkSetCursor(0x3001);
    try std.testing.expectEqual(@as(i32, 1), thunkGetCursorInfo(&ci));
    try std.testing.expectEqual(@as(u32, 1), ci.flags);

    var work_rc: Rect = .{ .left = 999, .top = 999, .right = 999, .bottom = 999 };
    try std.testing.expectEqual(@as(i32, 1), thunkSystemParametersInfo(0x0030, 0, &work_rc, 0));
    try std.testing.expectEqual(@as(i32, 0), work_rc.left);
    try std.testing.expectEqual(@as(i32, 1920), work_rc.right);
    try std.testing.expectEqual(@as(i32, 1080), work_rc.bottom);

    // DRM physical mode parser & dynamic mode override
    const m1 = parseDrmModeLine("1920x1080\n").?;
    try std.testing.expectEqual(@as(u32, 1920), m1.w);
    try std.testing.expectEqual(@as(u32, 1080), m1.h);
    const m2 = parseDrmModeLine("3840x2160").?;
    try std.testing.expectEqual(@as(u32, 3840), m2.w);
    try std.testing.expectEqual(@as(u32, 2160), m2.h);
    setDisplayModeOverride(2560, 1440, 144);
    try std.testing.expectEqual(@as(i32, 2560), thunkGetSystemMetrics(0));
    try std.testing.expectEqual(@as(i32, 1440), thunkGetSystemMetrics(1));
    try std.testing.expectEqual(@as(u32, 144), getActiveRefreshHz());
    resetDisplayModeOverride();
    try std.testing.expectEqual(@as(i32, 1920), thunkGetSystemMetrics(0));
    try std.testing.expectEqual(@as(i32, 1), thunkGetSystemMetrics(19)); // SM_MOUSEPRESENT
    try std.testing.expectEqual(@as(i32, 5), thunkGetSystemMetrics(43)); // SM_CMOUSEBUTTONS
    try std.testing.expectEqual(@as(i32, 1), thunkGetSystemMetrics(75)); // SM_MOUSEWHEELPRESENT
    try std.testing.expectEqual(@as(i32, 4), thunkGetSystemMetrics(68)); // SM_CXDRAG
    try std.testing.expectEqual(@as(i32, 7), thunkGetWindowTextLength(hwnd));

    // HWND_MESSAGE window must not hijack foreground or active window selection
    const HWND_MESSAGE: usize = @bitCast(@as(isize, -3));
    const msg_hwnd = thunkCreateWindowExA(0, "VodkaTestCls", "MsgOnly", 0, 0, 0, 1, 1, HWND_MESSAGE, 0, 0, null);
    try std.testing.expect(msg_hwnd != 0);
    _ = thunkShowWindow(msg_hwnd, 5);
    try std.testing.expectEqual(hwnd, thunkGetForegroundWindow());
    try std.testing.expectEqual(hwnd, findBestActiveHwnd());
    try std.testing.expectEqual(@as(i32, 1), thunkDestroyWindow(msg_hwnd));

    // ClipCursor / GetClipCursor & RawInput registration/removal
    const clip_in = Rect{ .left = 100, .top = 200, .right = 500, .bottom = 600 };
    try std.testing.expectEqual(@as(i32, 1), thunkClipCursor(&clip_in));
    var clip_out: Rect = .{ .left = 0, .top = 0, .right = 0, .bottom = 0 };
    try std.testing.expectEqual(@as(i32, 1), thunkGetClipCursor(&clip_out));
    try std.testing.expectEqual(@as(i32, 100), clip_out.left);
    try std.testing.expectEqual(@as(i32, 600), clip_out.bottom);
    try std.testing.expectEqual(@as(i32, 1), thunkClipCursor(null));

    registerRawInputDevice(1, 2, 0, hwnd);
    try std.testing.expect(g_raw_mouse_registered);
    try std.testing.expectEqual(hwnd, g_raw_mouse_target);
    registerRawInputDevice(1, 2, 1, 0); // RIDEV_REMOVE
    try std.testing.expect(!g_raw_mouse_registered);

    try std.testing.expectEqual(@as(i32, 1), thunkDestroyWindow(hwnd));
}

test "GUI Wayland preference honors PISCO_DISABLE_LEGACY_X11 and syncobj/tearing state" {
    // PISCO_DISABLE_LEGACY_X11=1 prefers Wayland only when WAYLAND_DISPLAY is present
    try std.testing.expect(decidePreferWaylandOverX11(false, false, true, true, false));
    try std.testing.expect(!decidePreferWaylandOverX11(false, false, true, false, false));
    try std.testing.expect(!decidePreferWaylandOverX11(false, false, false, true, false));
    try std.testing.expect(decidePreferWaylandOverX11(true, false, false, false, false));
    try std.testing.expect(decidePreferWaylandOverX11(false, true, false, false, false));
    try std.testing.expect(decidePreferWaylandOverX11(false, false, false, false, true));

    // Explicit sync & tearing policy resolution
    const both_on = resolveWaylandSyncState("1", "1", true, true);
    try std.testing.expect(both_on.explicit_sync_active);
    try std.testing.expect(both_on.tearing_active);

    const env_disabled = resolveWaylandSyncState("0", "0", true, true);
    try std.testing.expect(!env_disabled.explicit_sync_active);
    try std.testing.expect(!env_disabled.tearing_active);

    const no_compositor = resolveWaylandSyncState("1", "1", false, false);
    try std.testing.expect(!no_compositor.explicit_sync_active);
    try std.testing.expect(!no_compositor.tearing_active);

    setTestWaylandProtocolCaps(true, false);
    defer setTestWaylandProtocolCaps(false, false);
    const live_state = queryWaylandSyncState();
    try std.testing.expect(live_state.explicit_sync_supported);
    try std.testing.expect(!live_state.tearing_supported);

    // High-refresh monitors (240Hz / 360Hz / 480Hz) must never be capped to 60Hz
    for ([_]u32{ 240, 360, 480 }) |hz| {
        setDisplayModeOverride(2560, 1440, hz);
        try std.testing.expectEqual(hz, getActiveRefreshHz());
    }
    resetDisplayModeOverride();
}
