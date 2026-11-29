// SPDX-License-Identifier: Apache-2.0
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

const win64_cc: std.builtin.CallingConvention = if (builtin.cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;

const RTLD_NOW: c_int = 2;
extern "c" fn dlopen(filename: ?[*:0]const u8, flags: c_int) ?*anyopaque;
extern "c" fn dlsym(handle: ?*anyopaque, symbol: [*:0]const u8) ?*anyopaque;
extern "c" fn getenv(name: [*:0]const u8) ?[*:0]const u8;

const WlCreateWinFn = *const fn (?[*:0]const u8, u32, u32) callconv(.c) u32;
const WlFillRectFn = *const fn (u32, i32, i32, i32, i32, u32) callconv(.c) i32;
const WlPresentFn = *const fn (u32) callconv(.c) i32;
const WlDestroyWinFn = *const fn (u32) callconv(.c) i32;

// Dynamic libwayland-client.so.0 ABI for live Vulkan VK_KHR_wayland_surface handles
const WlDisplayConnectFn = *const fn (?[*:0]const u8) callconv(.c) ?*anyopaque;
const WlDisplayRoundtripFn = *const fn (?*anyopaque) callconv(.c) c_int;
const WlDisplayDispatchPendingFn = *const fn (?*anyopaque) callconv(.c) c_int;
const WlDisplayFlushFn = *const fn (?*anyopaque) callconv(.c) c_int;
const WlProxyAddListenerFn = *const fn (?*anyopaque, *const anyopaque, ?*anyopaque) callconv(.c) c_int;
const WlProxyDestroyFn = *const fn (?*anyopaque) callconv(.c) void;
const WlProxyMarshalCtor0Fn = *const fn (?*anyopaque, u32, *const anyopaque, ?*anyopaque) callconv(.c) ?*anyopaque;
const WlProxyMarshalCtorObjFn = *const fn (?*anyopaque, u32, *const anyopaque, ?*anyopaque, ?*anyopaque) callconv(.c) ?*anyopaque;
const WlProxyMarshalCtorBindFn = *const fn (?*anyopaque, u32, *const anyopaque, u32, u32, [*:0]const u8, u32, ?*anyopaque) callconv(.c) ?*anyopaque;
const WlProxyMarshal0Fn = *const fn (?*anyopaque, u32) callconv(.c) void;
const WlProxyMarshalU32Fn = *const fn (?*anyopaque, u32, u32) callconv(.c) void;
const WlProxyMarshalStrFn = *const fn (?*anyopaque, u32, [*:0]const u8) callconv(.c) void;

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

var g_wl_null_types = [_]?*const WlInterface{ null, null, null, null };
var g_xdg_get_surf_types = [_]?*const WlInterface{ &g_xdg_surface_interface, null };
var g_xdg_get_top_types = [_]?*const WlInterface{&g_xdg_toplevel_interface};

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

pub const WaylandSurfaceHandles = struct {
    wl_display: *anyopaque,
    wl_surface: *anyopaque,
    width: u32,
    height: u32,
};

const WlClientState = struct {
    probed: bool = false,
    available: bool = false,
    display: ?*anyopaque = null,
    registry: ?*anyopaque = null,
    compositor: ?*anyopaque = null,
    xdg_wm_base: ?*anyopaque = null,
    fn_roundtrip: ?WlDisplayRoundtripFn = null,
    fn_dispatch_pending: ?WlDisplayDispatchPendingFn = null,
    fn_flush: ?WlDisplayFlushFn = null,
    fn_add_listener: ?WlProxyAddListenerFn = null,
    fn_proxy_destroy: ?WlProxyDestroyFn = null,
    fn_marshal_ctor0: ?WlProxyMarshalCtor0Fn = null,
    fn_marshal_ctor_obj: ?WlProxyMarshalCtorObjFn = null,
    fn_marshal_bind: ?WlProxyMarshalCtorBindFn = null,
    fn_marshal0: ?WlProxyMarshal0Fn = null,
    fn_marshal_u32: ?WlProxyMarshalU32Fn = null,
    fn_marshal_str: ?WlProxyMarshalStrFn = null,
    iface_registry: ?*const anyopaque = null,
    iface_compositor: ?*const anyopaque = null,
    iface_surface: ?*const anyopaque = null,
};

var g_wl_client = WlClientState{};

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
            rec.width = w;
            rec.height = h;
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
    const h = dlopen("libwayland-client.so.0", RTLD_NOW) orelse
        dlopen("libwayland-client.so", RTLD_NOW) orelse return false;

    const connect: WlDisplayConnectFn = @ptrCast(@alignCast(dlsym(h, "wl_display_connect") orelse return false));
    const roundtrip: WlDisplayRoundtripFn = @ptrCast(@alignCast(dlsym(h, "wl_display_roundtrip") orelse return false));
    const dispatch_p: WlDisplayDispatchPendingFn = @ptrCast(@alignCast(dlsym(h, "wl_display_dispatch_pending") orelse return false));
    const flush_fn: WlDisplayFlushFn = @ptrCast(@alignCast(dlsym(h, "wl_display_flush") orelse return false));
    const add_listener: WlProxyAddListenerFn = @ptrCast(@alignCast(dlsym(h, "wl_proxy_add_listener") orelse return false));
    const proxy_destroy: WlProxyDestroyFn = @ptrCast(@alignCast(dlsym(h, "wl_proxy_destroy") orelse return false));
    const marshal_ctor_raw = dlsym(h, "wl_proxy_marshal_constructor") orelse return false;
    const marshal_ctor0: WlProxyMarshalCtor0Fn = @ptrCast(@alignCast(marshal_ctor_raw));
    const marshal_ctor_obj: WlProxyMarshalCtorObjFn = @ptrCast(@alignCast(marshal_ctor_raw));
    const marshal_bind: WlProxyMarshalCtorBindFn = @ptrCast(@alignCast(dlsym(h, "wl_proxy_marshal_constructor_versioned") orelse return false));
    const marshal_raw = dlsym(h, "wl_proxy_marshal") orelse return false;
    const marshal0: WlProxyMarshal0Fn = @ptrCast(@alignCast(marshal_raw));
    const marshal_u32: WlProxyMarshalU32Fn = @ptrCast(@alignCast(marshal_raw));
    const marshal_str: WlProxyMarshalStrFn = @ptrCast(@alignCast(marshal_raw));

    const iface_reg = dlsym(h, "wl_registry_interface") orelse return false;
    const iface_comp = dlsym(h, "wl_compositor_interface") orelse return false;
    const iface_surf = dlsym(h, "wl_surface_interface") orelse return false;
    g_xdg_get_surf_types[1] = @ptrCast(@alignCast(iface_surf));

    const disp = connect(null) orelse return false;
    g_wl_client.display = disp;
    g_wl_client.fn_roundtrip = roundtrip;
    g_wl_client.fn_dispatch_pending = dispatch_p;
    g_wl_client.fn_flush = flush_fn;
    g_wl_client.fn_add_listener = add_listener;
    g_wl_client.fn_proxy_destroy = proxy_destroy;
    g_wl_client.fn_marshal_ctor0 = marshal_ctor0;
    g_wl_client.fn_marshal_ctor_obj = marshal_ctor_obj;
    g_wl_client.fn_marshal_bind = marshal_bind;
    g_wl_client.fn_marshal0 = marshal0;
    g_wl_client.fn_marshal_u32 = marshal_u32;
    g_wl_client.fn_marshal_str = marshal_str;
    g_wl_client.iface_registry = iface_reg;
    g_wl_client.iface_compositor = iface_comp;
    g_wl_client.iface_surface = iface_surf;

    // wl_display_get_registry = opcode 1
    const reg = marshal_ctor0(disp, 1, iface_reg, null) orelse return false;
    g_wl_client.registry = reg;
    _ = add_listener(reg, &g_wl_reg_listener, null);
    _ = roundtrip(disp);
    if (g_wl_client.compositor != null) {
        g_wl_client.available = true;
    }
    return g_wl_client.available;
}

pub fn flushWaylandDisplay() void {
    if (!g_wl_client.available) return;
    if (g_wl_client.display) |d| {
        if (g_wl_client.fn_dispatch_pending) |dp| _ = dp(d);
        if (g_wl_client.fn_flush) |fl| _ = fl(d);
    }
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

pub const Point = extern struct {
    x: i32,
    y: i32,
};

pub const Rect = extern struct {
    left: i32,
    top: i32,
    right: i32,
    bottom: i32,
};

pub const Msg = extern struct {
    hwnd: usize,
    message: u32,
    _pad0: u32,
    wParam: usize,
    lParam: isize,
    time: u32,
    pt_x: i32,
    pt_y: i32,
    lPrivate: u32,
};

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
const WM_SIZE: u32 = 0x0005;
const WM_PAINT: u32 = 0x000F;
const WM_QUIT: u32 = 0x0012;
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

const WindowRecord = struct {
    hwnd: usize = 0,
    wl_id: u32 = 0,
    wl_client_surface: ?*anyopaque = null,
    wl_xdg_surface: ?*anyopaque = null,
    wl_xdg_toplevel: ?*anyopaque = null,
    x: i32 = 0,
    y: i32 = 0,
    width: i32 = 640,
    height: i32 = 400,
    style: u32 = 0,
    ex_style: u32 = 0,
    hinstance: usize = 0,
    wndproc: usize = 0,
    user_data: isize = 0,
    visible: bool = false,
    needs_paint: bool = true,
    title: [256]u8 = @splat(0),
    title_len: usize = 0,
};

pub fn getWindowWaylandHandles(hwnd: usize) ?WaylandSurfaceHandles {
    const rec = findWin(hwnd) orelse return null;
    if (rec.wl_client_surface == null and ensureWlClientConnected()) {
        if (g_wl_client.compositor) |comp| {
            if (g_wl_client.fn_marshal_ctor0) |ctor| {
                if (g_wl_client.iface_surface) |si| {
                    // wl_compositor_create_surface = opcode 0
                    rec.wl_client_surface = ctor(comp, 0, si, null);
                    if (rec.wl_client_surface) |s| {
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
                                            ms(xt, 3, "vodka"); // set_app_id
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

const MSG_QUEUE_CAP: usize = 128;

var g_brushes: [64]BrushEntry = @splat(.{});
var g_next_brush: usize = 0x4000;
var g_classes: [64]ClassRecord = @splat(.{});
var g_next_atom: u16 = 0xC001;
var g_windows: [64]WindowRecord = @splat(.{});
var g_next_hwnd: usize = 0x10000;
var g_last_wndproc: usize = 0;
var g_foreground_hwnd: usize = 0;
var g_focus_hwnd: usize = 0;
var g_cursor_x: i32 = 0;
var g_cursor_y: i32 = 0;

// Ring-buffer Win32 message queue
var g_msg_queue: [MSG_QUEUE_CAP]Msg = undefined;
var g_msg_head: usize = 0;
var g_msg_tail: usize = 0;
var g_msg_count: usize = 0;
var g_quit_posted: bool = false;
var g_quit_code: usize = 0;

fn pushMessage(m: Msg) bool {
    if (g_msg_count >= MSG_QUEUE_CAP) return false;
    g_msg_queue[g_msg_tail] = m;
    g_msg_tail = (g_msg_tail + 1) % MSG_QUEUE_CAP;
    g_msg_count += 1;
    return true;
}

fn popMatchingMessage(hwnd_filter: usize, msg_min: u32, msg_max: u32, remove: bool) ?Msg {
    var i: usize = 0;
    while (i < g_msg_count) : (i += 1) {
        const idx = (g_msg_head + i) % MSG_QUEUE_CAP;
        const m = g_msg_queue[idx];
        const hwnd_ok = (hwnd_filter == 0 or m.hwnd == hwnd_filter);
        const range_ok = (msg_min == 0 and msg_max == 0) or (m.message >= msg_min and m.message <= msg_max);
        if (hwnd_ok and range_ok) {
            if (remove) {
                var j = i;
                while (j + 1 < g_msg_count) : (j += 1) {
                    const dst = (g_msg_head + j) % MSG_QUEUE_CAP;
                    const src = (g_msg_head + j + 1) % MSG_QUEUE_CAP;
                    g_msg_queue[dst] = g_msg_queue[src];
                }
                g_msg_count -= 1;
                g_msg_tail = (g_msg_head + g_msg_count) % MSG_QUEUE_CAP;
            }
            return m;
        }
    }
    return null;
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

fn createWindowInternal(class_name: []const u8, title: []const u8, ex_style: u32, style: u32, x: i32, y: i32, width: i32, height: i32, hinst: usize) usize {
    ensureWaylandLoaded();
    const w = if (width > 0) width else 640;
    const h = if (height > 0) height else 400;

    var wl_id: u32 = 0;
    if (g_wl.create_window) |create_fn| {
        const z = std.heap.c_allocator.dupeSentinel(u8, if (title.len > 0) title else "Vodka", 0) catch null;
        defer if (z) |zs| std.heap.c_allocator.free(zs);
        wl_id = create_fn(if (z) |zs| zs.ptr else "Vodka", @intCast(w), @intCast(h));
    }

    const wndproc = findClassWndProc(class_name);
    for (&g_windows) |*rec| {
        if (rec.hwnd == 0) {
            const hwnd = g_next_hwnd;
            g_next_hwnd += 0x10;
            const tlen = @min(title.len, rec.title.len - 1);
            rec.* = .{
                .hwnd = hwnd,
                .wl_id = wl_id,
                .x = if (x == @as(i32, @bitCast(@as(u32, 0x80000000)))) 0 else x,
                .y = if (y == @as(i32, @bitCast(@as(u32, 0x80000000)))) 0 else y,
                .width = w,
                .height = h,
                .style = style,
                .ex_style = ex_style,
                .hinstance = hinst,
                .wndproc = wndproc,
                .visible = (style & 0x10000000) != 0,
                .needs_paint = true,
                .title_len = tlen,
            };
            @memcpy(rec.title[0..tlen], title[0..tlen]);
            if (g_foreground_hwnd == 0) g_foreground_hwnd = hwnd;
            if (g_focus_hwnd == 0) g_focus_hwnd = hwnd;
            if (wndproc != 0) {
                _ = teb.callWin64_3(wndproc, hwnd, WM_CREATE, 0);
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

pub fn thunkDeleteObject(h: usize) callconv(win64_cc) i32 {
    for (&g_brushes) |*b| {
        if (b.handle == h) {
            b.handle = 0;
            return 1;
        }
    }
    return 1;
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
    _: usize,
    _: usize,
    hinst: usize,
    _: ?*anyopaque,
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

    return createWindowInternal(cname, title, ex_style, style, x, y, width, height, hinst);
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
    _: usize,
    _: usize,
    hinst: usize,
    _: ?*anyopaque,
) callconv(win64_cc) usize {
    const cname: []const u8 = if (class_a != null and @intFromPtr(class_a.?) >= 0x10000) std.mem.span(class_a.?) else "VodkaWindow";
    const title: []const u8 = if (title_a) |ta| std.mem.span(ta) else "Vodka";
    return createWindowInternal(cname, title, ex_style, style, x, y, width, height, hinst);
}

pub fn thunkShowWindow(hwnd: usize, cmd: i32) callconv(win64_cc) i32 {
    const rec = findWin(hwnd) orelse return 0;
    const was_vis: i32 = if (rec.visible) 1 else 0;
    rec.visible = (cmd != 0);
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
    if (rec.wndproc != 0) _ = teb.callWin64_3(rec.wndproc, hwnd, WM_DESTROY, 0);
    if (rec.wl_client_surface) |s| {
        if (g_wl_client.fn_proxy_destroy) |pd| pd(s);
        rec.wl_client_surface = null;
        flushWaylandDisplay();
    }
    if (rec.wl_id != 0) {
        if (g_wl.destroy_window) |dfn| _ = dfn(rec.wl_id);
    }
    rec.hwnd = 0;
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
        return 1;
    }
    return 0;
}

pub fn thunkGetWindowRect(hwnd: usize, rect: ?*Rect) callconv(win64_cc) i32 {
    const rec = findWin(hwnd) orelse return 0;
    if (rect) |r| {
        r.* = .{ .left = rec.x, .top = rec.y, .right = rec.x + rec.width, .bottom = rec.y + rec.height };
        return 1;
    }
    return 0;
}

pub fn thunkMoveWindow(hwnd: usize, x: i32, y: i32, w: i32, h: i32, repaint: i32) callconv(win64_cc) i32 {
    const rec = findWin(hwnd) orelse return 0;
    rec.x = x;
    rec.y = y;
    rec.width = @max(w, 1);
    rec.height = @max(h, 1);
    if (repaint != 0) rec.needs_paint = true;
    const lp: isize = @intCast((@as(usize, @intCast(rec.height & 0xFFFF)) << 16) | @as(usize, @intCast(rec.width & 0xFFFF)));
    _ = pushMessage(.{ .hwnd = hwnd, .message = WM_SIZE, ._pad0 = 0, .wParam = 0, .lParam = lp, .time = 0, .pt_x = 0, .pt_y = 0, .lPrivate = 0 });
    return 1;
}

pub fn thunkSetWindowPos(hwnd: usize, _: usize, x: i32, y: i32, cx: i32, cy: i32, flags: u32) callconv(win64_cc) i32 {
    const rec = findWin(hwnd) orelse return 0;
    if ((flags & 0x0002) == 0) { // !SWP_NOMOVE
        rec.x = x;
        rec.y = y;
    }
    if ((flags & 0x0001) == 0 and cx > 0 and cy > 0) { // !SWP_NOSIZE
        rec.width = cx;
        rec.height = cy;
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
        GWL_STYLE => @intCast(rec.style),
        GWL_EXSTYLE => @intCast(rec.ex_style),
        else => 0,
    };
}

pub fn thunkSetWindowLongPtrW(hwnd: usize, idx: i32, val: isize) callconv(win64_cc) isize {
    const rec = findWin(hwnd) orelse return 0;
    const old = thunkGetWindowLongPtrW(hwnd, idx);
    switch (idx) {
        GWLP_WNDPROC => rec.wndproc = @bitCast(val),
        GWLP_HINSTANCE => rec.hinstance = @bitCast(val),
        GWLP_USERDATA => rec.user_data = val,
        GWL_STYLE => rec.style = @truncate(@as(usize, @bitCast(val))),
        GWL_EXSTYLE => rec.ex_style = @truncate(@as(usize, @bitCast(val))),
        else => {},
    }
    return old;
}

pub fn thunkPostMessageW(hwnd: usize, message: u32, wparam: usize, lparam: isize) callconv(win64_cc) i32 {
    return if (pushMessage(.{
        .hwnd = hwnd,
        .message = message,
        ._pad0 = 0,
        .wParam = wparam,
        .lParam = lparam,
        .time = 0,
        .pt_x = g_cursor_x,
        .pt_y = g_cursor_y,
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
    g_quit_posted = true;
    g_quit_code = @bitCast(@as(isize, code));
}

pub fn thunkPeekMessageW(msg: ?*Msg, hwnd: usize, msg_min: u32, msg_max: u32, remove_flags: u32) callconv(win64_cc) i32 {
    const m = msg orelse return 0;
    const do_remove = (remove_flags & PM_REMOVE) != 0;
    if (popMatchingMessage(hwnd, msg_min, msg_max, do_remove)) |queued| {
        m.* = queued;
        return 1;
    }
    if (g_quit_posted) {
        m.* = std.mem.zeroes(Msg);
        m.message = WM_QUIT;
        m.wParam = g_quit_code;
        if (do_remove) g_quit_posted = false;
        return 1;
    }
    for (&g_windows) |*rec| {
        if (rec.hwnd != 0 and (hwnd == 0 or rec.hwnd == hwnd) and rec.needs_paint) {
            if (do_remove) rec.needs_paint = false;
            m.* = std.mem.zeroes(Msg);
            m.hwnd = rec.hwnd;
            m.message = WM_PAINT;
            return 1;
        }
    }
    return 0;
}

pub fn thunkGetMessageW(msg: ?*Msg, hwnd: usize, msg_min: u32, msg_max: u32) callconv(win64_cc) i32 {
    const m = msg orelse return -1;
    if (thunkPeekMessageW(m, hwnd, msg_min, msg_max, PM_REMOVE) != 0) {
        return if (m.message == WM_QUIT) 0 else 1;
    }
    // No queued messages: return 0 (WM_QUIT) instead of deadlocking headless/non-interactive threads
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
    if (rec.wndproc != 0) {
        const Fn = *const fn (usize, u32, usize, isize) callconv(win64_cc) isize;
        const f: Fn = @ptrFromInt(rec.wndproc);
        return f(m.hwnd, m.message, m.wParam, m.lParam);
    }
    return 0;
}

pub fn thunkDefWindowProcW(_: usize, _: u32, _: usize, _: isize) callconv(win64_cc) isize {
    return 0;
}

pub fn thunkGetDesktopWindow() callconv(win64_cc) usize {
    return 0x1000;
}
pub fn thunkGetForegroundWindow() callconv(win64_cc) usize {
    return g_foreground_hwnd;
}
pub fn thunkSetForegroundWindow(hwnd: usize) callconv(win64_cc) i32 {
    g_foreground_hwnd = hwnd;
    return 1;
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
    const p = pt orelse return 0;
    p.* = .{ .x = g_cursor_x, .y = g_cursor_y };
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
pub fn thunkGetKeyState(_: i32) callconv(win64_cc) i16 {
    return 0;
}
pub fn thunkGetSystemMetrics(idx: i32) callconv(win64_cc) i32 {
    return switch (idx) {
        0, 78 => 1920, // SM_CXSCREEN / SM_CXVIRTUALSCREEN
        1, 79 => 1080, // SM_CYSCREEN / SM_CYVIRTUALSCREEN
        80 => 1, // SM_CMONITORS
        else => 0,
    };
}

pub fn thunkAdjustWindowRect(rect: ?*Rect, _: u32, _: i32) callconv(win64_cc) i32 {
    return if (rect != null) 1 else 0;
}
pub fn thunkAdjustWindowRectEx(rect: ?*Rect, _: u32, _: i32, _: u32) callconv(win64_cc) i32 {
    return if (rect != null) 1 else 0;
}
pub fn thunkLoadCursor(_: usize, _: ?*const anyopaque) callconv(win64_cc) usize {
    return 0x3001;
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
pub fn thunkUnregisterClass(_: ?*const anyopaque, _: usize) callconv(win64_cc) i32 {
    return 1;
}
pub fn thunkSetCursor(h: usize) callconv(win64_cc) usize {
    return h;
}
pub fn thunkShowCursor(_: i32) callconv(win64_cc) i32 {
    return 0;
}
pub fn thunkClipCursor(_: ?*const Rect) callconv(win64_cc) i32 {
    return 1;
}
pub fn thunkGetWindowThreadProcessId(_: usize, out_pid: ?*u32) callconv(win64_cc) u32 {
    if (out_pid) |p| p.* = 1000;
    return 1000;
}
pub fn thunkMonitorFromWindow(_: usize, _: u32) callconv(win64_cc) usize {
    return 0x7001;
}
const MonitorInfo = extern struct {
    cbSize: u32,
    rcMonitor: Rect,
    rcWork: Rect,
    dwFlags: u32,
};
pub fn thunkGetMonitorInfo(_: usize, lpmi: ?*MonitorInfo) callconv(win64_cc) i32 {
    const mi = lpmi orelse return 0;
    mi.rcMonitor = .{ .left = 0, .top = 0, .right = 1920, .bottom = 1080 };
    mi.rcWork = .{ .left = 0, .top = 0, .right = 1920, .bottom = 1080 };
    mi.dwFlags = 1; // MONITORINFOF_PRIMARY
    return 1;
}
pub fn thunkMessageBox(_: usize, _: ?*const anyopaque, _: ?*const anyopaque, _: u32) callconv(win64_cc) i32 {
    return 1; // IDOK
}
pub fn thunkSystemParametersInfo(_: u32, _: u32, _: ?*anyopaque, _: u32) callconv(win64_cc) i32 {
    return 1;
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
        .{ "GetFocus", @intFromPtr(&thunkGetFocus) },
        .{ "SetFocus", @intFromPtr(&thunkSetFocus) },
        .{ "GetCursorPos", @intFromPtr(&thunkGetCursorPos) },
        .{ "ScreenToClient", @intFromPtr(&thunkScreenToClient) },
        .{ "ClientToScreen", @intFromPtr(&thunkClientToScreen) },
        .{ "GetKeyState", @intFromPtr(&thunkGetKeyState) },
        .{ "GetAsyncKeyState", @intFromPtr(&thunkGetKeyState) },
        .{ "GetSystemMetrics", @intFromPtr(&thunkGetSystemMetrics) },
        .{ "LoadCursorW", @intFromPtr(&thunkLoadCursor) },
        .{ "LoadCursorA", @intFromPtr(&thunkLoadCursor) },
        .{ "LoadIconW", @intFromPtr(&thunkLoadIcon) },
        .{ "LoadIconA", @intFromPtr(&thunkLoadIcon) },
        .{ "GetStockObject", @intFromPtr(&thunkGetStockObject) },
        .{ "GetDC", @intFromPtr(&thunkGetDC) },
        .{ "ReleaseDC", @intFromPtr(&thunkReleaseDC) },
        .{ "IsWindow", @intFromPtr(&thunkIsWindow) },
        .{ "IsWindowVisible", @intFromPtr(&thunkIsWindowVisible) },
        .{ "SetCursor", @intFromPtr(&thunkSetCursor) },
        .{ "ShowCursor", @intFromPtr(&thunkShowCursor) },
        .{ "ClipCursor", @intFromPtr(&thunkClipCursor) },
        .{ "GetWindowThreadProcessId", @intFromPtr(&thunkGetWindowThreadProcessId) },
        .{ "MonitorFromWindow", @intFromPtr(&thunkMonitorFromWindow) },
        .{ "GetMonitorInfoW", @intFromPtr(&thunkGetMonitorInfo) },
        .{ "GetMonitorInfoA", @intFromPtr(&thunkGetMonitorInfo) },
        .{ "MessageBoxW", @intFromPtr(&thunkMessageBox) },
        .{ "MessageBoxA", @intFromPtr(&thunkMessageBox) },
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
    try std.testing.expectEqual(@as(i32, 1), thunkDestroyWindow(hwnd));
}
