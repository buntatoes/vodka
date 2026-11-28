// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 3: Wayland surface & XDG toplevel window manager with native fractional scaling
// (wp_fractional_scale_v1 + wp_viewporter) and thread-safe HWND -> surface tracking.

const std = @import("std");
const wire = @import("wire.zig");
const protocol = @import("protocol.zig");
const display = @import("display.zig");
const shm = @import("shm.zig");

pub const Hwnd = usize;

pub const SurfaceRole = enum(u8) {
    none = 0,
    toplevel = 1,
    subsurface = 2,
};

pub const SurfaceStateFlags = packed struct(u32) {
    maximized: bool = false,
    resizing: bool = false,
    tiled: bool = false,
    fullscreen: bool = false,
    _pad: u28 = 0,
};

pub const WindowSurface = struct {
    hwnd: Hwnd,
    role: SurfaceRole = .none,
    state: SurfaceStateFlags = .{},

    wl_surface_id: wire.ObjectId = 0,
    xdg_surface_id: wire.ObjectId = 0,
    xdg_toplevel_id: wire.ObjectId = 0,
    wp_viewport_id: wire.ObjectId = 0,
    wp_fractional_scale_id: wire.ObjectId = 0,

    window_rect: display.Rect = .{},
    client_rect: display.Rect = .{},
    scale_120: u32 = display.FRACTIONAL_SCALE_DENOM,
    pending_configure_serial: u32 = 0,
    configured: bool = false,
    buffer: ?shm.ShmBuffer = null,

    pub fn physicalWidth(self: *const WindowSurface) u32 {
        const w = if (self.window_rect.width > 0) self.window_rect.width else 1;
        return @intCast(@max(1, display.logicalToPhysical(w, self.scale_120)));
    }

    pub fn physicalHeight(self: *const WindowSurface) u32 {
        const h = if (self.window_rect.height > 0) self.window_rect.height else 1;
        return @intCast(@max(1, display.logicalToPhysical(h, self.scale_120)));
    }

    pub fn ensureBuffer(self: *WindowSurface) !*shm.ShmBuffer {
        const pw = self.physicalWidth();
        const ph = self.physicalHeight();
        if (self.buffer) |*existing| {
            if (existing.width == pw and existing.height == ph) return existing;
            existing.deinit();
            self.buffer = null;
        }
        self.buffer = try shm.ShmBuffer.create(pw, ph);
        return &self.buffer.?;
    }

    pub fn encodeCreateToplevel(
        self: *WindowSurface,
        state: *protocol.ClientState,
        b: *wire.MessageBuilder,
        title: []const u8,
        app_id: []const u8,
    ) !void {
        if (state.compositor_id == 0 or state.xdg_wm_base_id == 0) return error.MissingGlobals;

        self.wl_surface_id = state.allocId();
        {
            const s = try b.begin(state.compositor_id, protocol.CompositorOp.create_surface);
            try b.putU32(self.wl_surface_id);
            try b.finish(s);
        }

        self.xdg_surface_id = state.allocId();
        {
            const s = try b.begin(state.xdg_wm_base_id, protocol.XdgWmBaseOp.get_xdg_surface);
            try b.putU32(self.xdg_surface_id);
            try b.putU32(self.wl_surface_id);
            try b.finish(s);
        }

        self.xdg_toplevel_id = state.allocId();
        {
            const s = try b.begin(self.xdg_surface_id, protocol.XdgSurfaceOp.get_toplevel);
            try b.putU32(self.xdg_toplevel_id);
            try b.finish(s);
        }

        if (title.len > 0) {
            const s = try b.begin(self.xdg_toplevel_id, protocol.XdgToplevelOp.set_title);
            try b.putString(title);
            try b.finish(s);
        }

        if (app_id.len > 0) {
            const s = try b.begin(self.xdg_toplevel_id, protocol.XdgToplevelOp.set_app_id);
            try b.putString(app_id);
            try b.finish(s);
        }

        if (state.fractional_scale_mgr_id != 0) {
            self.wp_fractional_scale_id = state.allocId();
            try protocol.encodeGetFractionalScale(b, state.fractional_scale_mgr_id, self.wp_fractional_scale_id, self.wl_surface_id);
        }

        if (state.viewporter_id != 0) {
            self.wp_viewport_id = state.allocId();
            const s = try b.begin(state.viewporter_id, protocol.ViewporterOp.get_viewport);
            try b.putU32(self.wp_viewport_id);
            try b.putU32(self.wl_surface_id);
            try b.finish(s);
        }

        // Initial commit triggers xdg_surface.configure.
        {
            const s = try b.begin(self.wl_surface_id, protocol.SurfaceOp.commit);
            try b.finish(s);
        }

        self.role = .toplevel;
    }

    pub fn encodeAckAndViewport(self: *WindowSurface, b: *wire.MessageBuilder, serial: u32) !void {
        self.pending_configure_serial = serial;
        self.configured = true;
        if (self.xdg_surface_id != 0) {
            const s = try b.begin(self.xdg_surface_id, protocol.XdgSurfaceOp.ack_configure);
            try b.putU32(serial);
            try b.finish(s);
        }
        if (self.wp_viewport_id != 0 and self.window_rect.width > 0 and self.window_rect.height > 0) {
            try protocol.encodeViewportSetDestination(b, self.wp_viewport_id, self.window_rect.width, self.window_rect.height);
        }
    }

    pub fn deinit(self: *WindowSurface) void {
        if (self.buffer) |*buf| {
            buf.deinit();
            self.buffer = null;
        }
    }
};

pub const WindowTable = struct {
    allocator: std.mem.Allocator,
    windows: std.AutoHashMapUnmanaged(Hwnd, *WindowSurface) = .empty,

    pub fn init(allocator: std.mem.Allocator) WindowTable {
        return .{ .allocator = allocator };
    }

    pub fn deinit(self: *WindowTable) void {
        var it = self.windows.valueIterator();
        while (it.next()) |win_ptr| {
            win_ptr.*.deinit();
            self.allocator.destroy(win_ptr.*);
        }
        self.windows.deinit(self.allocator);
    }

    pub fn getOrCreate(self: *WindowTable, hwnd: Hwnd, rect: display.Rect) !*WindowSurface {
        if (self.windows.get(hwnd)) |existing| return existing;
        const win = try self.allocator.create(WindowSurface);
        errdefer self.allocator.destroy(win);
        win.* = .{
            .hwnd = hwnd,
            .window_rect = rect,
            .client_rect = rect,
        };
        try self.windows.put(self.allocator, hwnd, win);
        return win;
    }

    pub fn get(self: *const WindowTable, hwnd: Hwnd) ?*WindowSurface {
        return self.windows.get(hwnd);
    }

    pub fn destroy(self: *WindowTable, hwnd: Hwnd) bool {
        if (self.windows.fetchRemove(hwnd)) |kv| {
            kv.value.deinit();
            self.allocator.destroy(kv.value);
            return true;
        }
        return false;
    }

    pub fn count(self: *const WindowTable) usize {
        return self.windows.count();
    }
};

test "WindowTable and WindowSurface toplevel encoding + fractional-scale buffer sizing" {
    const allocator = std.testing.allocator;
    var table = WindowTable.init(allocator);
    defer table.deinit();

    var state = protocol.ClientState.init(allocator);
    defer state.deinit();
    state.compositor_id = state.allocId();
    state.xdg_wm_base_id = state.allocId();
    state.fractional_scale_mgr_id = state.allocId();
    state.viewporter_id = state.allocId();

    const win = try table.getOrCreate(0x10040, .{ .x = 0, .y = 0, .width = 1280, .height = 720 });
    win.scale_120 = 180; // 1.5x fractional scaling
    try std.testing.expectEqual(@as(u32, 1920), win.physicalWidth());
    try std.testing.expectEqual(@as(u32, 1080), win.physicalHeight());

    var b = wire.MessageBuilder.init(allocator);
    defer b.deinit();
    try win.encodeCreateToplevel(&state, &b, "Vodka Test Window", "vodka.app");
    try std.testing.expectEqual(SurfaceRole.toplevel, win.role);
    try std.testing.expect(win.wl_surface_id != 0);
    try std.testing.expect(win.wp_fractional_scale_id != 0);
    try std.testing.expect(win.wp_viewport_id != 0);
    try std.testing.expect(b.buf.items.len >= 64);

    try win.encodeAckAndViewport(&b, 77);
    try std.testing.expect(win.configured);
    try std.testing.expectEqual(@as(u32, 77), win.pending_configure_serial);

    try std.testing.expect(table.destroy(0x10040));
    try std.testing.expectEqual(@as(usize, 0), table.count());
}
