// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 3: Wayland cursor surface & Win32 IDC_* standard cursor shape mapper.
// Implements wp_cursor_shape_v1 protocol encoding, wl_pointer.set_cursor for
// custom RGBA cursor buffers, hotspot tracking, and cursor hiding.

const std = @import("std");
const wire = @import("wire.zig");
const protocol = @import("protocol.zig");
const shm = @import("shm.zig");

// Win32 standard cursor resource IDs (IDC_*)
pub const IDC_ARROW: u32 = 32512;
pub const IDC_IBEAM: u32 = 32513;
pub const IDC_WAIT: u32 = 32514;
pub const IDC_CROSS: u32 = 32515;
pub const IDC_UPARROW: u32 = 32516;
pub const IDC_SIZENWSE: u32 = 32642;
pub const IDC_SIZENESW: u32 = 32643;
pub const IDC_SIZEWE: u32 = 32644;
pub const IDC_SIZENS: u32 = 32645;
pub const IDC_SIZEALL: u32 = 32646;
pub const IDC_NO: u32 = 32648;
pub const IDC_HAND: u32 = 32649;
pub const IDC_APPSTARTING: u32 = 32650;
pub const IDC_HELP: u32 = 32651;

// Wayland wp_cursor_shape_v1 opcodes & shape enum
pub const CursorShapeManagerOp = struct {
    pub const destroy: u16 = 0;
    pub const get_pointer: u16 = 1;
};

pub const CursorShapeDeviceOp = struct {
    pub const destroy: u16 = 0;
    pub const set_shape: u16 = 1;
};

pub const PointerOp = struct {
    pub const set_cursor: u16 = 0;
};

pub const CursorShape = enum(u32) {
    default = 1,
    context_menu = 2,
    help = 3,
    pointer = 4,
    progress = 5,
    wait = 6,
    cell = 7,
    crosshair = 8,
    text = 9,
    vertical_text = 10,
    alias = 11,
    copy = 12,
    move = 13,
    no_drop = 14,
    not_allowed = 15,
    grab = 16,
    grabbing = 17,
    e_resize = 18,
    n_resize = 19,
    ne_resize = 20,
    nw_resize = 21,
    s_resize = 22,
    se_resize = 23,
    sw_resize = 24,
    w_resize = 25,
    ew_resize = 26,
    ns_resize = 27,
    nesw_resize = 28,
    nwse_resize = 29,
    col_resize = 30,
    row_resize = 31,
    all_scroll = 32,
    zoom_in = 33,
    zoom_out = 34,
};

pub fn win32IdcToCursorShape(idc: u32) CursorShape {
    return switch (idc) {
        IDC_ARROW => .default,
        IDC_IBEAM => .text,
        IDC_WAIT => .wait,
        IDC_CROSS => .crosshair,
        IDC_SIZENWSE => .nwse_resize,
        IDC_SIZENESW => .nesw_resize,
        IDC_SIZEWE => .ew_resize,
        IDC_SIZENS => .ns_resize,
        IDC_SIZEALL => .move,
        IDC_NO => .not_allowed,
        IDC_HAND => .pointer,
        IDC_APPSTARTING => .progress,
        IDC_HELP => .help,
        else => .default,
    };
}

/// Custom RGBA cursor buffer (premultiplied ARGB8888 memfd-backed wl_shm buffer + hotspot).
pub const CustomCursorBuffer = struct {
    shm_buf: shm.ShmBuffer,
    hotspot_x: i32,
    hotspot_y: i32,

    /// Build a premultiplied ARGB8888 wl_shm cursor buffer from straight RGBA8888 pixels.
    pub fn fromRgba(width: u32, height: u32, hotspot_x: i32, hotspot_y: i32, rgba: []const u8) !CustomCursorBuffer {
        const expected = @as(usize, width) * @as(usize, height) * 4;
        if (width == 0 or height == 0 or rgba.len < expected) return error.InvalidCursorBitmap;

        var buf = try shm.ShmBuffer.create(width, height);
        errdefer buf.deinit();

        const dst = buf.slice();
        var i: usize = 0;
        while (i < expected) : (i += 4) {
            const r: u32 = rgba[i];
            const g: u32 = rgba[i + 1];
            const b: u32 = rgba[i + 2];
            const a: u32 = rgba[i + 3];
            // Wayland WL_SHM_FORMAT_ARGB8888 expects premultiplied alpha in little-endian BGRA byte order.
            const pr: u8 = @intCast((r * a + 127) / 255);
            const pg: u8 = @intCast((g * a + 127) / 255);
            const pb: u8 = @intCast((b * a + 127) / 255);
            dst[i + 0] = pb;
            dst[i + 1] = pg;
            dst[i + 2] = pr;
            dst[i + 3] = @intCast(a);
        }

        return .{
            .shm_buf = buf,
            .hotspot_x = hotspot_x,
            .hotspot_y = hotspot_y,
        };
    }

    pub fn deinit(self: *CustomCursorBuffer) void {
        self.shm_buf.deinit();
    }
};

pub const CursorManager = struct {
    cursor_shape_mgr_id: wire.ObjectId = 0,
    cursor_shape_dev_id: wire.ObjectId = 0,
    wl_pointer_id: wire.ObjectId = 0,
    cursor_surface_id: wire.ObjectId = 0,
    current_shape: ?CursorShape = .default,
    hidden: bool = false,
    custom_cursor: ?CustomCursorBuffer = null,

    pub fn deinit(self: *CursorManager) void {
        if (self.custom_cursor) |*cc| {
            cc.deinit();
            self.custom_cursor = null;
        }
    }

    pub fn encodeInitShapeDevice(
        self: *CursorManager,
        state: *protocol.ClientState,
        b: *wire.MessageBuilder,
    ) !wire.ObjectId {
        if (self.cursor_shape_mgr_id == 0 or self.wl_pointer_id == 0) return error.MissingGlobals;
        if (self.cursor_shape_dev_id != 0) return self.cursor_shape_dev_id;

        const dev_id = state.allocId();
        const s = try b.begin(self.cursor_shape_mgr_id, CursorShapeManagerOp.get_pointer);
        try b.putU32(dev_id);
        try b.putU32(self.wl_pointer_id);
        try b.finish(s);
        self.cursor_shape_dev_id = dev_id;
        return dev_id;
    }

    pub fn encodeSetStandardCursor(
        self: *CursorManager,
        b: *wire.MessageBuilder,
        enter_serial: u32,
        idc: u32,
    ) !CursorShape {
        if (self.cursor_shape_dev_id == 0) return error.MissingShapeDevice;
        const shape = win32IdcToCursorShape(idc);
        const s = try b.begin(self.cursor_shape_dev_id, CursorShapeDeviceOp.set_shape);
        try b.putU32(enter_serial);
        try b.putU32(@intFromEnum(shape));
        try b.finish(s);
        self.current_shape = shape;
        self.hidden = false;
        return shape;
    }

    pub fn encodeHideCursor(self: *CursorManager, b: *wire.MessageBuilder, enter_serial: u32) !void {
        if (self.wl_pointer_id == 0) return error.MissingGlobals;
        const s = try b.begin(self.wl_pointer_id, PointerOp.set_cursor);
        try b.putU32(enter_serial);
        try b.putU32(0); // null surface hides cursor
        try b.putI32(0);
        try b.putI32(0);
        try b.finish(s);
        self.hidden = true;
    }

    /// Upload a custom RGBA cursor and encode wl_shm_pool + wl_buffer + wl_surface + wl_pointer.set_cursor.
    pub fn encodeSetCustomCursor(
        self: *CursorManager,
        state: *protocol.ClientState,
        b: *wire.MessageBuilder,
        enter_serial: u32,
        width: u32,
        height: u32,
        hotspot_x: i32,
        hotspot_y: i32,
        rgba: []const u8,
    ) !void {
        if (self.wl_pointer_id == 0 or state.compositor_id == 0 or state.shm_id == 0) {
            return error.MissingGlobals;
        }
        var next_buf = try CustomCursorBuffer.fromRgba(width, height, hotspot_x, hotspot_y, rgba);
        errdefer next_buf.deinit();

        if (self.cursor_surface_id == 0) {
            self.cursor_surface_id = state.allocId();
            const s = try b.begin(state.compositor_id, protocol.CompositorOp.create_surface);
            try b.putU32(self.cursor_surface_id);
            try b.finish(s);
        }

        const pool_id = state.allocId();
        {
            const s = try b.begin(state.shm_id, protocol.ShmOp.create_pool);
            try b.putU32(pool_id);
            try b.putFd(next_buf.shm_buf.fd);
            try b.putI32(@intCast(next_buf.shm_buf.byte_len));
            try b.finish(s);
        }

        const buf_id = state.allocId();
        {
            const s = try b.begin(pool_id, protocol.ShmPoolOp.create_buffer);
            try b.putU32(buf_id);
            try b.putI32(0);
            try b.putI32(@intCast(width));
            try b.putI32(@intCast(height));
            try b.putI32(@intCast(next_buf.shm_buf.stride));
            try b.putU32(protocol.ShmFormat.argb8888);
            try b.finish(s);
        }

        {
            const s = try b.begin(pool_id, protocol.ShmPoolOp.destroy);
            try b.finish(s);
        }

        {
            const s = try b.begin(self.cursor_surface_id, protocol.SurfaceOp.attach);
            try b.putU32(buf_id);
            try b.putI32(0);
            try b.putI32(0);
            try b.finish(s);
        }

        {
            const s = try b.begin(self.cursor_surface_id, protocol.SurfaceOp.damage_buffer);
            try b.putI32(0);
            try b.putI32(0);
            try b.putI32(@intCast(width));
            try b.putI32(@intCast(height));
            try b.finish(s);
        }

        {
            const s = try b.begin(self.cursor_surface_id, protocol.SurfaceOp.commit);
            try b.finish(s);
        }

        {
            const s = try b.begin(self.wl_pointer_id, PointerOp.set_cursor);
            try b.putU32(enter_serial);
            try b.putU32(self.cursor_surface_id);
            try b.putI32(hotspot_x);
            try b.putI32(hotspot_y);
            try b.finish(s);
        }

        if (self.custom_cursor) |*old| old.deinit();
        self.custom_cursor = next_buf;
        self.current_shape = null;
        self.hidden = false;
    }
};

test "CursorManager IDC mapping, wp_cursor_shape_v1 encoding, and custom RGBA premultiplication" {
    const allocator = std.testing.allocator;
    var state = protocol.ClientState.init(allocator);
    defer state.deinit();
    state.compositor_id = state.allocId();
    state.shm_id = state.allocId();

    var mgr = CursorManager{
        .cursor_shape_mgr_id = state.allocId(),
        .wl_pointer_id = state.allocId(),
    };
    defer mgr.deinit();

    try std.testing.expectEqual(CursorShape.text, win32IdcToCursorShape(IDC_IBEAM));
    try std.testing.expectEqual(CursorShape.pointer, win32IdcToCursorShape(IDC_HAND));
    try std.testing.expectEqual(CursorShape.nwse_resize, win32IdcToCursorShape(IDC_SIZENWSE));

    var b = wire.MessageBuilder.init(allocator);
    defer b.deinit();

    const dev_id = try mgr.encodeInitShapeDevice(&state, &b);
    try std.testing.expect(dev_id != 0);
    const shape = try mgr.encodeSetStandardCursor(&b, 55, IDC_CROSS);
    try std.testing.expectEqual(CursorShape.crosshair, shape);

    // Custom 2x2 RGBA cursor with 50% alpha red pixel (255, 0, 0, 128) -> premultiplied BGRA (0, 0, 128, 128)
    const rgba = [_]u8{
        255, 0,   0,   128, 0, 255, 0, 255,
        0,   0,   255, 255, 0, 0,   0, 0,
    };
    b.reset();
    try mgr.encodeSetCustomCursor(&state, &b, 56, 2, 2, 1, 1, &rgba);
    try std.testing.expectEqual(@as(usize, 1), b.fds.items.len);
    const px0 = mgr.custom_cursor.?.shm_buf.slice()[0..4];
    try std.testing.expectEqual(@as(u8, 0), px0[0]); // B
    try std.testing.expectEqual(@as(u8, 0), px0[1]); // G
    try std.testing.expectEqual(@as(u8, 128), px0[2]); // R premultiplied
    try std.testing.expectEqual(@as(u8, 128), px0[3]); // A

    try mgr.encodeHideCursor(&b, 57);
    try std.testing.expect(mgr.hidden);
}
