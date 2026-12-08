// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// X11, XRandR, and XInput2 LP64 ABI types, event masks, and headless mock hooks for unit testing.

const std = @import("std");
const builtin = @import("builtin");

pub const XEventBuf = [24]u64;

pub const XSetWindowAttributes = extern struct {
    background_pixmap: u64 = 0,
    background_pixel: u64 = 0,
    border_pixmap: u64 = 0,
    border_pixel: u64 = 0,
    bit_gravity: c_int = 0,
    win_gravity: c_int = 0,
    backing_store: c_int = 0,
    backing_planes: u64 = 0,
    backing_pixel: u64 = 0,
    save_under: c_int = 0,
    event_mask: isize = 0,
    do_not_propagate_mask: isize = 0,
    override_redirect: c_int = 0,
    colormap: u64 = 0,
    cursor: u64 = 0,
};

pub const XColor = extern struct {
    pixel: c_ulong = 0,
    red: c_ushort = 0,
    green: c_ushort = 0,
    blue: c_ushort = 0,
    flags: u8 = 0,
    pad: u8 = 0,
};

pub const XRRMonitorInfo = extern struct {
    name: u64,
    primary: c_int,
    automatic: c_int,
    noutput: c_int,
    x: c_int,
    y: c_int,
    width: c_int,
    height: c_int,
    mwidth: c_int,
    mheight: c_int,
    outputs: ?[*]u64,
};

pub const XGenericEventCookie = extern struct {
    type: c_int = 0,
    serial: c_ulong = 0,
    send_event: c_int = 0,
    display: ?*anyopaque = null,
    extension: c_int = 0,
    evtype: c_int = 0,
    cookie: c_uint = 0,
    data: ?*anyopaque = null,
};

pub const XIEventMask = extern struct {
    deviceid: c_int = 0,
    mask_len: c_int = 0,
    mask: [*]u8,
};

pub const XIValuatorState = extern struct {
    mask_len: c_int = 0,
    mask: ?[*]u8 = null,
    values: ?[*]f64 = null,
};

pub const XIRawEvent = extern struct {
    type: c_int = 0,
    serial: c_ulong = 0,
    send_event: c_int = 0,
    display: ?*anyopaque = null,
    extension: c_int = 0,
    evtype: c_int = 0,
    time: c_ulong = 0,
    deviceid: c_int = 0,
    sourceid: c_int = 0,
    detail: c_int = 0,
    flags: c_int = 0,
    valuators: XIValuatorState = .{},
    raw_values: ?[*]f64 = null,
};

pub const X11_EVENT_MASK: c_long = 0x22807F; // KeyPress|KeyRelease|ButtonPress|ButtonRelease|EnterWindow|LeaveWindow|PointerMotion|Exposure|StructureNotify|FocusChange

comptime {
    if (@sizeOf(XSetWindowAttributes) != 112) @compileError("XSetWindowAttributes must be 112 bytes on LP64");
    if (@offsetOf(XSetWindowAttributes, "event_mask") != 72) @compileError("XSetWindowAttributes.event_mask must be at offset 72");
    if (@offsetOf(XSetWindowAttributes, "override_redirect") != 88) @compileError("XSetWindowAttributes.override_redirect must be at offset 88");
    if (@sizeOf(XEventBuf) != 192) @compileError("XEventBuf must be 192 bytes");
    if (@sizeOf(XColor) != 16) @compileError("XColor must be 16 bytes on LP64");
    if (@sizeOf(XGenericEventCookie) != 56) @compileError("XGenericEventCookie size mismatch on LP64");
    if (@sizeOf(XIEventMask) != 16) @compileError("XIEventMask size mismatch on LP64");
    if (@sizeOf(XIValuatorState) != 24) @compileError("XIValuatorState size mismatch on LP64");
    if (@sizeOf(XIRawEvent) != 96) @compileError("XIRawEvent size mismatch on LP64");
}

pub const XInitThreadsFn = *const fn () callconv(.c) c_int;
pub const XOpenDisplayFn = *const fn (?[*:0]const u8) callconv(.c) ?*anyopaque;
pub const XDefaultScreenFn = *const fn (*anyopaque) callconv(.c) c_int;
pub const XRootWindowFn = *const fn (*anyopaque, c_int) callconv(.c) u64;
pub const XDisplayDimFn = *const fn (*anyopaque, c_int) callconv(.c) c_int;
pub const XInternAtomFn = *const fn (*anyopaque, [*:0]const u8, c_int) callconv(.c) u64;
pub const XCreateWindowFn = *const fn (*anyopaque, u64, c_int, c_int, c_uint, c_uint, c_uint, c_int, c_uint, ?*anyopaque, c_ulong, ?*const XSetWindowAttributes) callconv(.c) u64;
pub const XSelectInputFn = *const fn (*anyopaque, u64, isize) callconv(.c) c_int;
pub const XStoreNameFn = *const fn (*anyopaque, u64, [*:0]const u8) callconv(.c) c_int;
pub const XSetWMProtocolsFn = *const fn (*anyopaque, u64, [*]const u64, c_int) callconv(.c) c_int;
pub const XChangePropertyFn = *const fn (*anyopaque, u64, u64, u64, c_int, c_int, [*]const u8, c_int) callconv(.c) c_int;
pub const XMapWindowFn = *const fn (*anyopaque, u64) callconv(.c) c_int;
pub const XUnmapWindowFn = *const fn (*anyopaque, u64) callconv(.c) c_int;
pub const XMoveWindowFn = *const fn (*anyopaque, u64, c_int, c_int) callconv(.c) c_int;
pub const XResizeWindowFn = *const fn (*anyopaque, u64, c_uint, c_uint) callconv(.c) c_int;
pub const XTranslateCoordinatesFn = *const fn (*anyopaque, u64, u64, c_int, c_int, *c_int, *c_int, *u64) callconv(.c) c_int;
pub const XSendEventFn = *const fn (*anyopaque, u64, c_int, c_long, *XEventBuf) callconv(.c) c_int;
pub const XFlushFn = *const fn (*anyopaque) callconv(.c) c_int;
pub const XPendingFn = *const fn (*anyopaque) callconv(.c) c_int;
pub const XNextEventFn = *const fn (*anyopaque, *XEventBuf) callconv(.c) c_int;
pub const XCreateBitmapFromDataFn = *const fn (*anyopaque, u64, [*]const u8, c_uint, c_uint) callconv(.c) u64;
pub const XCreatePixmapCursorFn = *const fn (*anyopaque, u64, u64, *const XColor, *const XColor, c_uint, c_uint) callconv(.c) u64;
pub const XCreateFontCursorFn = *const fn (*anyopaque, c_uint) callconv(.c) u64;
pub const XFreeCursorFn = *const fn (*anyopaque, u64) callconv(.c) c_int;
pub const XDefineCursorFn = *const fn (*anyopaque, u64, u64) callconv(.c) c_int;
pub const XUndefineCursorFn = *const fn (*anyopaque, u64) callconv(.c) c_int;
pub const XFreePixmapFn = *const fn (*anyopaque, u64) callconv(.c) c_int;
pub const XGetGeometryFn = *const fn (*anyopaque, u64, *u64, *c_int, *c_int, *c_uint, *c_uint, *c_uint, *c_uint) callconv(.c) c_int;
pub const XQueryPointerFn = *const fn (*anyopaque, u64, *u64, *u64, *c_int, *c_int, *c_int, *c_int, *c_uint) callconv(.c) c_int;
pub const XWarpPointerFn = *const fn (*anyopaque, u64, u64, c_int, c_int, c_uint, c_uint, c_int, c_int) callconv(.c) c_int;
pub const XGrabPointerFn = *const fn (*anyopaque, u64, c_int, c_uint, c_int, c_int, u64, u64, u64) callconv(.c) c_int;
pub const XUngrabPointerFn = *const fn (*anyopaque, u64) callconv(.c) c_int;
pub const XChangeActivePointerGrabFn = *const fn (*anyopaque, c_uint, u64, u64) callconv(.c) c_int;

pub const XcursorImage = extern struct {
    version: u32 = 1,
    size: u32 = 0,
    width: u32 = 0,
    height: u32 = 0,
    xhot: u32 = 0,
    yhot: u32 = 0,
    delay: u32 = 0,
    pixels: ?[*]u32 = null,
};
pub const XcursorImageCreateFn = *const fn (c_int, c_int) callconv(.c) ?*XcursorImage;
pub const XcursorImageLoadCursorFn = *const fn (*anyopaque, *const XcursorImage) callconv(.c) u64;
pub const XcursorImageDestroyFn = *const fn (*XcursorImage) callconv(.c) void;
pub const XQueryExtensionFn = *const fn (*anyopaque, [*:0]const u8, *c_int, *c_int, *c_int) callconv(.c) c_int;
pub const XGetEventDataFn = *const fn (*anyopaque, *XGenericEventCookie) callconv(.c) c_int;
pub const XFreeEventDataFn = *const fn (*anyopaque, *XGenericEventCookie) callconv(.c) void;
pub const XGetAtomNameFn = *const fn (*anyopaque, u64) callconv(.c) ?[*:0]u8;
pub const XFreeFn = *const fn (*anyopaque) callconv(.c) c_int;

pub const XIQueryVersionFn = *const fn (*anyopaque, *c_int, *c_int) callconv(.c) c_int;
pub const XISelectEventsFn = *const fn (*anyopaque, u64, *const XIEventMask, c_int) callconv(.c) c_int;

pub const XRRGetMonitorsFn = *const fn (*anyopaque, u64, c_int, *c_int) callconv(.c) ?[*]XRRMonitorInfo;
pub const XRRFreeMonitorsFn = *const fn ([*]XRRMonitorInfo) callconv(.c) void;
pub const XRRGetScreenInfoFn = *const fn (*anyopaque, u64) callconv(.c) ?*anyopaque;
pub const XRRConfigCurrentRateFn = *const fn (*anyopaque) callconv(.c) i16;
pub const XRRFreeScreenConfigInfoFn = *const fn (*anyopaque) callconv(.c) void;

pub fn xevReadI32(ev: *const XEventBuf, off: usize) i32 {
    const b = std.mem.asBytes(ev);
    return std.mem.readInt(i32, b[off..][0..4], builtin.cpu.arch.endian());
}

pub fn xevReadU32(ev: *const XEventBuf, off: usize) u32 {
    const b = std.mem.asBytes(ev);
    return std.mem.readInt(u32, b[off..][0..4], builtin.cpu.arch.endian());
}

pub fn xevReadU64(ev: *const XEventBuf, off: usize) u64 {
    const b = std.mem.asBytes(ev);
    return std.mem.readInt(u64, b[off..][0..8], builtin.cpu.arch.endian());
}

pub fn xevReadI64(ev: *const XEventBuf, off: usize) i64 {
    const b = std.mem.asBytes(ev);
    return std.mem.readInt(i64, b[off..][0..8], builtin.cpu.arch.endian());
}
