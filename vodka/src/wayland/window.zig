// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wayland surface & XDG toplevel window manager with native fractional scaling
// (wp_fractional_scale_v1 + wp_viewporter) and thread-safe HWND -> surface tracking.

const std = @import("std");
const wire = @import("wire.zig");
const protocol = @import("protocol.zig");
const display = @import("display.zig");
const shm = @import("shm.zig");

pub const Hwnd = usize;
pub const WM_DPICHANGED: u32 = 0x02E0;
pub const MAX_SURFACE_OUTPUTS: usize = 16;

pub const SurfaceRole = enum(u8) {
    none = 0,
    toplevel = 1,
    subsurface = 2,
};

pub const DpiAwareness = enum(u8) {
    unaware = 0,
    system_aware = 1,
    per_monitor_v2 = 2,
};

pub const DpiChangedEvent = struct {
    hwnd: Hwnd,
    old_dpi: u32,
    new_dpi: u32,
    old_scale_120: u32,
    new_scale_120: u32,
    suggested_rect: display.Rect,
    logical_rect: display.Rect,
    physical_width: u32,
    physical_height: u32,

    /// Pack Win32 WM_DPICHANGED wParam (LOWORD = dpi_x, HIWORD = dpi_y).
    pub inline fn wParam(self: DpiChangedEvent) usize {
        const d: usize = self.new_dpi & 0xFFFF;
        return d | (d << 16);
    }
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
    dpi_awareness: DpiAwareness = .per_monitor_v2,

    wl_surface_id: wire.ObjectId = 0,
    xdg_surface_id: wire.ObjectId = 0,
    xdg_toplevel_id: wire.ObjectId = 0,
    wp_viewport_id: wire.ObjectId = 0,
    wp_fractional_scale_id: wire.ObjectId = 0,

    window_rect: display.Rect = .{},
    client_rect: display.Rect = .{},
    scale_120: u32 = display.FRACTIONAL_SCALE_DENOM,
    dpi: u32 = display.BASE_DPI,
    has_preferred_fractional_scale: bool = false,
    use_integer_scale_fallback: bool = false,
    last_buffer_scale: i32 = 1,
    needs_viewport_update: bool = false,

    entered_outputs: [MAX_SURFACE_OUTPUTS]wire.ObjectId = @splat(0),
    entered_output_count: usize = 0,
    pending_dpi_change: ?DpiChangedEvent = null,

    pending_configure_serial: u32 = 0,
    configured: bool = false,
    buffer: ?shm.ShmBuffer = null,

    /// Integer wl_surface.set_buffer_scale fallback factor: ceil(scale_120 / 120), clamped >= 1.
    pub fn integerBufferScale(self: *const WindowSurface) u32 {
        if (self.dpi_awareness == .unaware) return 1;
        const s = if (self.scale_120 == 0) display.FRACTIONAL_SCALE_DENOM else self.scale_120;
        return @max(@as(u32, 1), (s + display.FRACTIONAL_SCALE_DENOM - 1) / display.FRACTIONAL_SCALE_DENOM);
    }

    /// Effective 120ths scale used to size the backing SHM buffer / Vulkan swapchain.
    pub fn effectiveBackingScale120(self: *const WindowSurface) u32 {
        if (self.dpi_awareness == .unaware) return display.FRACTIONAL_SCALE_DENOM;
        if (self.use_integer_scale_fallback) {
            return self.integerBufferScale() * display.FRACTIONAL_SCALE_DENOM;
        }
        return if (self.scale_120 == 0) display.FRACTIONAL_SCALE_DENOM else self.scale_120;
    }

    pub fn effectiveDpi(self: *const WindowSurface) u32 {
        return display.scale120ToDpi(self.scale_120);
    }

    pub fn physicalWidth(self: *const WindowSurface) u32 {
        const w = if (self.window_rect.width > 0) self.window_rect.width else 1;
        return display.logicalSizeToPhysicalCeil(w, self.effectiveBackingScale120());
    }

    pub fn physicalHeight(self: *const WindowSurface) u32 {
        const h = if (self.window_rect.height > 0) self.window_rect.height else 1;
        return display.logicalSizeToPhysicalCeil(h, self.effectiveBackingScale120());
    }

    pub fn setLogicalSize(self: *WindowSurface, width: i32, height: i32) void {
        const w = @max(@as(i32, 1), width);
        const h = @max(@as(i32, 1), height);
        if (self.window_rect.width != w or self.window_rect.height != h) {
            self.window_rect.width = w;
            self.window_rect.height = h;
            self.client_rect.width = w;
            self.client_rect.height = h;
            self.needs_viewport_update = true;
        }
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

    fn applyScaleTransition(self: *WindowSurface, new_scale_120: u32) ?DpiChangedEvent {
        if (new_scale_120 == 0) return null;
        const old_scale = if (self.scale_120 == 0) display.FRACTIONAL_SCALE_DENOM else self.scale_120;
        const old_dpi = display.scale120ToDpi(old_scale);
        const new_dpi = display.scale120ToDpi(new_scale_120);

        self.scale_120 = new_scale_120;
        self.dpi = new_dpi;
        self.needs_viewport_update = true;

        if (old_scale == new_scale_120 and old_dpi == new_dpi) return null;

        const new_pw = self.physicalWidth();
        const new_ph = self.physicalHeight();
        const ev = DpiChangedEvent{
            .hwnd = self.hwnd,
            .old_dpi = old_dpi,
            .new_dpi = new_dpi,
            .old_scale_120 = old_scale,
            .new_scale_120 = new_scale_120,
            .suggested_rect = .{
                .x = self.window_rect.x,
                .y = self.window_rect.y,
                .width = @intCast(new_pw),
                .height = @intCast(new_ph),
            },
            .logical_rect = self.window_rect,
            .physical_width = new_pw,
            .physical_height = new_ph,
        };
        self.pending_dpi_change = ev;
        return ev;
    }

    /// Process a wp_fractional_scale_v1.preferred_scale(scale_120) event from the compositor.
    /// Updates scale_120, DPI, marks viewport dirty, and produces a WM_DPICHANGED payload if changed.
    pub fn onPreferredScale(self: *WindowSurface, scale_120: u32) ?DpiChangedEvent {
        if (scale_120 == 0) return null;
        self.has_preferred_fractional_scale = true;
        return self.applyScaleTransition(scale_120);
    }

    /// Process wl_surface.enter(wl_output_id). Tracks entered outputs and updates scale
    /// dynamically when wp_fractional_scale_v1 is not active.
    pub fn onOutputEnter(
        self: *WindowSurface,
        wl_output_id: wire.ObjectId,
        outputs: []const display.OutputState,
    ) ?DpiChangedEvent {
        if (wl_output_id == 0) return null;
        var present = false;
        for (self.entered_outputs[0..self.entered_output_count]) |oid| {
            if (oid == wl_output_id) {
                present = true;
                break;
            }
        }
        if (!present and self.entered_output_count < MAX_SURFACE_OUTPUTS) {
            self.entered_outputs[self.entered_output_count] = wl_output_id;
            self.entered_output_count += 1;
        }
        if (self.has_preferred_fractional_scale and self.wp_fractional_scale_id != 0) {
            return null;
        }
        return self.recomputeScaleFromEnteredOutputs(outputs);
    }

    /// Process wl_surface.leave(wl_output_id). Removes the output from the entered set and
    /// transitions scale to the remaining entered output(s) when wp_fractional_scale_v1 is absent.
    pub fn onOutputLeave(
        self: *WindowSurface,
        wl_output_id: wire.ObjectId,
        outputs: []const display.OutputState,
    ) ?DpiChangedEvent {
        var i: usize = 0;
        while (i < self.entered_output_count) : (i += 1) {
            if (self.entered_outputs[i] == wl_output_id) {
                self.entered_output_count -= 1;
                self.entered_outputs[i] = self.entered_outputs[self.entered_output_count];
                self.entered_outputs[self.entered_output_count] = 0;
                break;
            }
        }
        if (self.has_preferred_fractional_scale and self.wp_fractional_scale_id != 0) {
            return null;
        }
        return self.recomputeScaleFromEnteredOutputs(outputs);
    }

    fn recomputeScaleFromEnteredOutputs(
        self: *WindowSurface,
        outputs: []const display.OutputState,
    ) ?DpiChangedEvent {
        if (self.entered_output_count == 0) return null;
        var max_scale: u32 = 0;
        for (self.entered_outputs[0..self.entered_output_count]) |oid| {
            for (outputs) |out| {
                if (out.wl_output_id == oid or (out.wl_output_id == 0 and out.global_id == oid)) {
                    const s = out.effectiveScale120();
                    if (s > max_scale) max_scale = s;
                }
            }
        }
        if (max_scale == 0) return null;
        return self.applyScaleTransition(max_scale);
    }

    pub fn takePendingDpiChange(self: *WindowSurface) ?DpiChangedEvent {
        const ev = self.pending_dpi_change;
        self.pending_dpi_change = null;
        return ev;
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
            try protocol.encodeGetViewport(b, state.viewporter_id, self.wp_viewport_id, self.wl_surface_id);
            self.use_integer_scale_fallback = false;
        } else {
            self.use_integer_scale_fallback = true;
        }

        // Initial commit triggers xdg_surface.configure.
        try protocol.encodeSurfaceCommit(b, self.wl_surface_id);
        self.role = .toplevel;
        self.needs_viewport_update = true;
    }

    /// Encode surface buffer scale and wp_viewport destination for crisp fractional presentation:
    /// - When wp_viewporter is bound: keeps wl_surface.set_buffer_scale(1) and emits
    ///   wp_viewport.set_destination(logical_w, logical_h) so native physical backing buffers
    ///   (e.g. 3840x2160 on 4K@150%) display at exact fractional logical size without upscaling blur.
    /// - When wp_viewporter is absent: falls back to integer wl_surface.set_buffer_scale(ceil(scale)).
    pub fn encodeApplyScaleAndViewport(self: *WindowSurface, b: *wire.MessageBuilder) !void {
        if (self.wl_surface_id == 0) return;

        if (self.wp_viewport_id != 0) {
            try protocol.encodeSurfaceSetBufferScale(b, self.wl_surface_id, 1);
            self.last_buffer_scale = 1;
            if (self.window_rect.width > 0 and self.window_rect.height > 0) {
                try protocol.encodeViewportSetDestination(
                    b,
                    self.wp_viewport_id,
                    self.window_rect.width,
                    self.window_rect.height,
                );
            }
        } else {
            const int_scale: i32 = @intCast(self.integerBufferScale());
            try protocol.encodeSurfaceSetBufferScale(b, self.wl_surface_id, int_scale);
            self.last_buffer_scale = int_scale;
        }
        self.needs_viewport_update = false;
    }

    pub fn encodeAckAndViewport(self: *WindowSurface, b: *wire.MessageBuilder, serial: u32) !void {
        self.pending_configure_serial = serial;
        self.configured = true;
        if (self.xdg_surface_id != 0) {
            const s = try b.begin(self.xdg_surface_id, protocol.XdgSurfaceOp.ack_configure);
            try b.putU32(serial);
            try b.finish(s);
        }
        try self.encodeApplyScaleAndViewport(b);
    }

    pub fn encodeDestroy(self: *WindowSurface, b: *wire.MessageBuilder) !void {
        if (self.wp_viewport_id != 0) {
            try protocol.encodeViewportDestroy(b, self.wp_viewport_id);
            self.wp_viewport_id = 0;
        }
        if (self.wp_fractional_scale_id != 0) {
            try protocol.encodeFractionalScaleDestroy(b, self.wp_fractional_scale_id);
            self.wp_fractional_scale_id = 0;
        }
        if (self.xdg_toplevel_id != 0) {
            const s = try b.begin(self.xdg_toplevel_id, protocol.XdgToplevelOp.destroy);
            try b.finish(s);
            self.xdg_toplevel_id = 0;
        }
        if (self.xdg_surface_id != 0) {
            const s = try b.begin(self.xdg_surface_id, protocol.XdgSurfaceOp.destroy);
            try b.finish(s);
            self.xdg_surface_id = 0;
        }
        if (self.wl_surface_id != 0) {
            try protocol.encodeSurfaceDestroy(b, self.wl_surface_id);
            self.wl_surface_id = 0;
        }
        self.role = .none;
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

    pub fn findBySurfaceId(self: *const WindowTable, wl_surface_id: wire.ObjectId) ?*WindowSurface {
        if (wl_surface_id == 0) return null;
        var it = self.windows.valueIterator();
        while (it.next()) |win_ptr| {
            if (win_ptr.*.wl_surface_id == wl_surface_id) return win_ptr.*;
        }
        return null;
    }

    pub fn findByFractionalScaleId(self: *const WindowTable, scale_id: wire.ObjectId) ?*WindowSurface {
        if (scale_id == 0) return null;
        var it = self.windows.valueIterator();
        while (it.next()) |win_ptr| {
            if (win_ptr.*.wp_fractional_scale_id == scale_id) return win_ptr.*;
        }
        return null;
    }

    pub fn findByXdgSurfaceId(self: *const WindowTable, xdg_surface_id: wire.ObjectId) ?*WindowSurface {
        if (xdg_surface_id == 0) return null;
        var it = self.windows.valueIterator();
        while (it.next()) |win_ptr| {
            if (win_ptr.*.xdg_surface_id == xdg_surface_id) return win_ptr.*;
        }
        return null;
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
    try std.testing.expect(!win.use_integer_scale_fallback);
    try std.testing.expectEqual(win, table.findBySurfaceId(win.wl_surface_id).?);
    try std.testing.expectEqual(win, table.findByFractionalScaleId(win.wp_fractional_scale_id).?);
    try std.testing.expect(b.buf.items.len >= 64);

    b.reset();
    try win.encodeAckAndViewport(&b, 77);
    try std.testing.expect(win.configured);
    try std.testing.expectEqual(@as(u32, 77), win.pending_configure_serial);
    try std.testing.expectEqual(@as(i32, 1), win.last_buffer_scale);

    // Verify exact wire sequence: ack_configure -> wl_surface.set_buffer_scale(1) -> wp_viewport.set_destination(1280, 720)
    var off: usize = 0;
    const h_ack: *const align(1) wire.Header = @ptrCast(&b.buf.items[off]);
    try std.testing.expectEqual(win.xdg_surface_id, h_ack.object_id);
    try std.testing.expectEqual(protocol.XdgSurfaceOp.ack_configure, h_ack.opcode());
    off += h_ack.size();

    const h_scale: *const align(1) wire.Header = @ptrCast(&b.buf.items[off]);
    try std.testing.expectEqual(win.wl_surface_id, h_scale.object_id);
    try std.testing.expectEqual(protocol.SurfaceOp.set_buffer_scale, h_scale.opcode());
    {
        var r = wire.MessageReader.init(b.buf.items[off + 8 .. off + h_scale.size()]);
        try std.testing.expectEqual(@as(i32, 1), try r.readI32());
    }
    off += h_scale.size();

    const h_vp: *const align(1) wire.Header = @ptrCast(&b.buf.items[off]);
    try std.testing.expectEqual(win.wp_viewport_id, h_vp.object_id);
    try std.testing.expectEqual(protocol.ViewportOp.set_destination, h_vp.opcode());
    {
        var r = wire.MessageReader.init(b.buf.items[off + 8 .. off + h_vp.size()]);
        try std.testing.expectEqual(@as(i32, 1280), try r.readI32());
        try std.testing.expectEqual(@as(i32, 720), try r.readI32());
    }
    off += h_vp.size();
    try std.testing.expectEqual(b.buf.items.len, off);

    try std.testing.expect(table.destroy(0x10040));
    try std.testing.expectEqual(@as(usize, 0), table.count());
}

test "Window drag from 4K @ 150% to 1080p @ 100% updates DPI, backing buffer, viewport, and WM_DPICHANGED" {
    const allocator = std.testing.allocator;
    var state = protocol.ClientState.init(allocator);
    defer state.deinit();
    state.compositor_id = state.allocId();
    state.xdg_wm_base_id = state.allocId();
    state.fractional_scale_mgr_id = state.allocId();
    state.viewporter_id = state.allocId();

    const outputs = [_]display.OutputState{
        .{
            .global_id = 1,
            .wl_output_id = 100,
            .logical_x = 0,
            .logical_y = 0,
            .logical_w = 2560,
            .logical_h = 1440,
            .physical_w = 3840,
            .physical_h = 2160,
            .fractional_scale_120 = 180,
        },
        .{
            .global_id = 2,
            .wl_output_id = 101,
            .logical_x = 2560,
            .logical_y = 0,
            .logical_w = 1920,
            .logical_h = 1080,
            .physical_w = 1920,
            .physical_h = 1080,
            .fractional_scale_120 = 120,
        },
    };

    var win = WindowSurface{
        .hwnd = 0x20080,
        .window_rect = .{ .x = 0, .y = 0, .width = 2560, .height = 1440 },
        .client_rect = .{ .x = 0, .y = 0, .width = 2560, .height = 1440 },
    };
    defer win.deinit();

    var b = wire.MessageBuilder.init(allocator);
    defer b.deinit();
    try win.encodeCreateToplevel(&state, &b, "4K Game", "vodka.game");

    // Window starts on 4K @ 150% display: compositor sends enter(100) + preferred_scale(180)
    _ = win.onOutputEnter(100, &outputs);
    const dpi_up = win.onPreferredScale(180);
    // Note: onOutputEnter already raised scale to 180 before preferred_scale was set, so scale is 180
    try std.testing.expect(dpi_up == null);
    try std.testing.expectEqual(@as(u32, 180), win.scale_120);
    try std.testing.expectEqual(@as(u32, 144), win.dpi);
    try std.testing.expectEqual(@as(u32, 3840), win.physicalWidth());
    try std.testing.expectEqual(@as(u32, 2160), win.physicalHeight());
    const initial_change = win.takePendingDpiChange().?;
    try std.testing.expectEqual(@as(u32, 96), initial_change.old_dpi);
    try std.testing.expectEqual(@as(u32, 144), initial_change.new_dpi);
    try std.testing.expectEqual(@as(usize, (144 << 16) | 144), initial_change.wParam());

    // Drag window from 4K @ 150% onto 1080p @ 100%: enter(101), leave(100), preferred_scale(120)
    _ = win.onOutputEnter(101, &outputs);
    _ = win.onOutputLeave(100, &outputs);
    const dpi_down = win.onPreferredScale(120).?;
    try std.testing.expectEqual(@as(u32, 144), dpi_down.old_dpi);
    try std.testing.expectEqual(@as(u32, 96), dpi_down.new_dpi);
    try std.testing.expectEqual(@as(u32, 180), dpi_down.old_scale_120);
    try std.testing.expectEqual(@as(u32, 120), dpi_down.new_scale_120);
    try std.testing.expectEqual(@as(u32, 2560), dpi_down.physical_width);
    try std.testing.expectEqual(@as(u32, 1440), dpi_down.physical_height);
    try std.testing.expectEqual(@as(i32, 2560), dpi_down.suggested_rect.width);
    try std.testing.expectEqual(@as(i32, 1440), dpi_down.suggested_rect.height);
    try std.testing.expectEqual(@as(usize, (96 << 16) | 96), dpi_down.wParam());
    try std.testing.expect(win.needs_viewport_update);

    // Apply updated viewport & verify buffer_scale stays 1
    b.reset();
    try win.encodeApplyScaleAndViewport(&b);
    try std.testing.expectEqual(@as(i32, 1), win.last_buffer_scale);
    try std.testing.expect(!win.needs_viewport_update);

    // Fallback path when wp_viewporter is absent: uses integer wl_surface.set_buffer_scale(2) for 150%
    var state_no_vp = protocol.ClientState.init(allocator);
    defer state_no_vp.deinit();
    state_no_vp.compositor_id = state_no_vp.allocId();
    state_no_vp.xdg_wm_base_id = state_no_vp.allocId();

    var fallback_win = WindowSurface{
        .hwnd = 0x20081,
        .window_rect = .{ .x = 0, .y = 0, .width = 1280, .height = 720 },
        .client_rect = .{ .x = 0, .y = 0, .width = 1280, .height = 720 },
    };
    defer fallback_win.deinit();

    b.reset();
    try fallback_win.encodeCreateToplevel(&state_no_vp, &b, "Fallback", "vodka.fb");
    try std.testing.expect(fallback_win.use_integer_scale_fallback);
    try std.testing.expectEqual(@as(wire.ObjectId, 0), fallback_win.wp_viewport_id);

    const fb_ev = fallback_win.onOutputEnter(100, &outputs).?;
    try std.testing.expectEqual(@as(u32, 180), fb_ev.new_scale_120);
    try std.testing.expectEqual(@as(u32, 2), fallback_win.integerBufferScale());
    try std.testing.expectEqual(@as(u32, 2560), fallback_win.physicalWidth());
    try std.testing.expectEqual(@as(u32, 1440), fallback_win.physicalHeight());

    b.reset();
    try fallback_win.encodeApplyScaleAndViewport(&b);
    try std.testing.expectEqual(@as(i32, 2), fallback_win.last_buffer_scale);
    const h_fb: *const align(1) wire.Header = @ptrCast(&b.buf.items[0]);
    try std.testing.expectEqual(protocol.SurfaceOp.set_buffer_scale, h_fb.opcode());
    var r_fb = wire.MessageReader.init(b.buf.items[8..h_fb.size()]);
    try std.testing.expectEqual(@as(i32, 2), try r_fb.readI32());

    // Leaving 4K monitor and entering 1080p monitor without wp_fractional_scale_v1 drops scale back to 120 (1x)
    _ = fallback_win.onOutputEnter(101, &outputs);
    const leave_ev = fallback_win.onOutputLeave(100, &outputs).?;
    try std.testing.expectEqual(@as(u32, 120), leave_ev.new_scale_120);
    try std.testing.expectEqual(@as(u32, 1), fallback_win.integerBufferScale());
}
