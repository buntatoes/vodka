// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka Wayland GUI C-ABI bridge exported from libvodkawayland.so.
// Manages native Wayland windows (wl_compositor, xdg_wm_base, wp_fractional_scale_v1,
// wp_viewporter, wl_shm memfd buffers) with graceful headless fallback when no compositor
// socket is present.

const std = @import("std");
const wire = @import("wire.zig");
const protocol = @import("protocol.zig");
const display = @import("display.zig");
const display_config = @import("display_config.zig");
const shm = @import("shm.zig");
const window = @import("window.zig");

const GuiWindow = struct {
    id: u32,
    width: u32,
    height: u32,
    buffer_width: u32 = 0,
    buffer_height: u32 = 0,
    surface: window.WindowSurface,
    shm_pool_id: wire.ObjectId = 0,
    wl_buffer_id: wire.ObjectId = 0,
    closed: bool = false,
};

const GuiBackend = struct {
    initialized: bool = false,
    headless: bool = true,
    conn: ?wire.Connection = null,
    state: ?protocol.ClientState = null,
    outputs: std.ArrayList(display.OutputState) = .empty,
    topology: ?display_config.MonitorTopology = null,
    windows: std.ArrayList(GuiWindow) = .empty,
    next_win_id: u32 = 1,
};

var g_gui: GuiBackend = .{};

fn rebuildTopology(allocator: std.mem.Allocator) void {
    if (g_gui.topology) |*old| {
        old.deinit();
        g_gui.topology = null;
    }
    if (g_gui.outputs.items.len == 0) return;
    g_gui.topology = display_config.MonitorTopology.buildFromOutputs(
        allocator,
        g_gui.outputs.items,
        &.{},
        0,
    ) catch null;
}

/// Dispatch a single decoded Wayland event against outputs and managed GUI windows.
/// Returns true if an output topology or window scale/configure event was handled.
pub fn dispatchEventMessage(
    state: *protocol.ClientState,
    outputs: []display.OutputState,
    windows: []GuiWindow,
    b: *wire.MessageBuilder,
    object_id: wire.ObjectId,
    opcode: u16,
    payload: []const u8,
) !bool {
    if (object_id == state.xdg_wm_base_id and state.xdg_wm_base_id != 0 and opcode == protocol.XdgWmBaseEvent.ping) {
        var r = wire.MessageReader.init(payload);
        const serial = try r.readU32();
        try protocol.encodeXdgPong(b, state.xdg_wm_base_id, serial);
        return true;
    }

    for (outputs) |*out| {
        if (out.wl_output_id != 0 and object_id == out.wl_output_id) {
            switch (opcode) {
                protocol.OutputEvent.geometry => out.applyGeometry(try protocol.decodeOutputGeometry(payload)),
                protocol.OutputEvent.mode => out.applyMode(try protocol.decodeOutputMode(payload)),
                protocol.OutputEvent.scale => out.applyScale(try protocol.decodeOutputScale(payload)),
                protocol.OutputEvent.name => out.applyName(try protocol.decodeOutputString(payload)),
                protocol.OutputEvent.description => out.applyDescription(try protocol.decodeOutputString(payload)),
                protocol.OutputEvent.done => out.markDone(),
                else => {},
            }
            return true;
        }
        if (out.xdg_output_id != 0 and object_id == out.xdg_output_id) {
            switch (opcode) {
                protocol.XdgOutputEvent.logical_position => out.applyXdgLogicalPosition(try protocol.decodeXdgOutputPosition(payload)),
                protocol.XdgOutputEvent.logical_size => out.applyXdgLogicalSize(try protocol.decodeXdgOutputSize(payload)),
                protocol.XdgOutputEvent.name => out.applyName(try protocol.decodeXdgOutputString(payload)),
                protocol.XdgOutputEvent.description => out.applyDescription(try protocol.decodeXdgOutputString(payload)),
                protocol.XdgOutputEvent.done => out.markDone(),
                else => {},
            }
            return true;
        }
    }

    for (windows) |*win| {
        if (win.surface.wp_fractional_scale_id != 0 and object_id == win.surface.wp_fractional_scale_id and opcode == protocol.FractionalScaleEvent.preferred_scale) {
            const scale_120 = try protocol.decodePreferredScale(payload);
            if (win.surface.onPreferredScale(scale_120) != null) {
                _ = win.surface.ensureBuffer() catch {};
                try win.surface.encodeApplyScaleAndViewport(b);
            }
            return true;
        }
        if (win.surface.wl_surface_id != 0 and object_id == win.surface.wl_surface_id) {
            if (opcode == protocol.SurfaceEvent.enter) {
                const output_id = try protocol.decodeSurfaceOutputEvent(payload);
                if (win.surface.onOutputEnter(output_id, outputs) != null) {
                    _ = win.surface.ensureBuffer() catch {};
                    try win.surface.encodeApplyScaleAndViewport(b);
                }
                return true;
            } else if (opcode == protocol.SurfaceEvent.leave) {
                const output_id = try protocol.decodeSurfaceOutputEvent(payload);
                if (win.surface.onOutputLeave(output_id, outputs) != null) {
                    _ = win.surface.ensureBuffer() catch {};
                    try win.surface.encodeApplyScaleAndViewport(b);
                }
                return true;
            }
        }
        if (win.surface.xdg_surface_id != 0 and object_id == win.surface.xdg_surface_id and opcode == protocol.XdgSurfaceEvent.configure) {
            var r = wire.MessageReader.init(payload);
            const serial = try r.readU32();
            try win.surface.encodeAckAndViewport(b, serial);
            return true;
        }
        if (win.surface.xdg_toplevel_id != 0 and object_id == win.surface.xdg_toplevel_id and opcode == protocol.XdgToplevelEvent.close) {
            win.closed = true;
            return true;
        }
    }

    return false;
}

pub fn encodeBindOptionalSyncGlobals(
    state: *protocol.ClientState,
    reg_id: wire.ObjectId,
    b: *wire.MessageBuilder,
) !void {
    if (state.findGlobal("wp_linux_drm_syncobj_manager_v1")) |g| {
        state.drm_syncobj_mgr_id = state.allocId();
        try protocol.encodeRegistryBind(b, reg_id, g.name, "wp_linux_drm_syncobj_manager_v1", @min(g.version, 1), state.drm_syncobj_mgr_id);
    }
    if (state.findGlobal("wp_tearing_control_manager_v1")) |g| {
        state.tearing_control_mgr_id = state.allocId();
        try protocol.encodeRegistryBind(b, reg_id, g.name, "wp_tearing_control_manager_v1", @min(g.version, 1), state.tearing_control_mgr_id);
    }
}

fn bindCoreGlobals(
    conn: *wire.Connection,
    state: *protocol.ClientState,
    outputs: *std.ArrayList(display.OutputState),
    allocator: std.mem.Allocator,
) !void {
    var b = wire.MessageBuilder.init(allocator);
    defer b.deinit();

    const reg_id = state.allocId();
    state.registry_id = reg_id;
    const sync_id = state.allocId();
    try protocol.encodeGetRegistry(&b, reg_id);
    try protocol.encodeSync(&b, sync_id);
    try conn.send(b.buf.items, &.{});

    var buf: [8192]u8 = undefined;
    var pending: std.ArrayList(u8) = .empty;
    defer pending.deinit(allocator);

    var synced = false;
    while (!synced) {
        const n = try conn.recv(&buf, false);
        if (n == 0) break;
        try pending.appendSlice(allocator, buf[0..n]);

        var off: usize = 0;
        while (off + 8 <= pending.items.len) {
            const hdr: *const align(1) wire.Header = @ptrCast(&pending.items[off]);
            const sz: usize = hdr.size();
            if (sz < 8 or off + sz > pending.items.len) break;
            var r = wire.MessageReader.init(pending.items[off + 8 .. off + sz]);
            if (hdr.object_id == reg_id and hdr.opcode() == protocol.RegistryEvent.global) {
                const name = try r.readU32();
                const iface = try r.readString();
                const ver = try r.readU32();
                try state.recordGlobal(name, iface, ver);
            } else if (hdr.object_id == sync_id and hdr.opcode() == protocol.CallbackEvent.done) {
                synced = true;
            }
            off += sz;
        }
        if (off > 0) {
            const rem = pending.items.len - off;
            std.mem.copyForwards(u8, pending.items[0..rem], pending.items[off..]);
            pending.items.len = rem;
        }
    }

    b.reset();
    if (state.findGlobal("wl_compositor")) |g| {
        state.compositor_id = state.allocId();
        try protocol.encodeRegistryBind(&b, reg_id, g.name, "wl_compositor", @min(g.version, 4), state.compositor_id);
    }
    if (state.findGlobal("wl_shm")) |g| {
        state.shm_id = state.allocId();
        try protocol.encodeRegistryBind(&b, reg_id, g.name, "wl_shm", 1, state.shm_id);
    }
    if (state.findGlobal("xdg_wm_base")) |g| {
        state.xdg_wm_base_id = state.allocId();
        try protocol.encodeRegistryBind(&b, reg_id, g.name, "xdg_wm_base", @min(g.version, 2), state.xdg_wm_base_id);
    }
    if (state.findGlobal("wp_viewporter")) |g| {
        state.viewporter_id = state.allocId();
        try protocol.encodeRegistryBind(&b, reg_id, g.name, "wp_viewporter", 1, state.viewporter_id);
    }
    if (state.findGlobal("wp_fractional_scale_manager_v1")) |g| {
        state.fractional_scale_mgr_id = state.allocId();
        try protocol.encodeRegistryBind(&b, reg_id, g.name, "wp_fractional_scale_manager_v1", 1, state.fractional_scale_mgr_id);
    }
    if (state.findGlobal("zxdg_output_manager_v1")) |g| {
        state.xdg_output_mgr_id = state.allocId();
        try protocol.encodeRegistryBind(&b, reg_id, g.name, "zxdg_output_manager_v1", @min(g.version, 3), state.xdg_output_mgr_id);
    }
    try encodeBindOptionalSyncGlobals(state, reg_id, &b);

    // Bind every advertised wl_output and pair it with zxdg_output_v1 for exact logical topology.
    for (state.globals.items) |g| {
        if (!std.mem.eql(u8, g.interface, "wl_output")) continue;
        const wl_out_id = state.allocId();
        try protocol.encodeRegistryBind(&b, reg_id, g.name, "wl_output", @min(g.version, 4), wl_out_id);
        var xdg_out_id: wire.ObjectId = 0;
        if (state.xdg_output_mgr_id != 0) {
            xdg_out_id = state.allocId();
            try protocol.encodeGetXdgOutput(&b, state.xdg_output_mgr_id, xdg_out_id, wl_out_id);
        }
        try outputs.append(allocator, .{
            .global_id = g.name,
            .wl_output_id = wl_out_id,
            .xdg_output_id = xdg_out_id,
        });
    }

    if (outputs.items.len > 0) {
        const out_sync_id = state.allocId();
        try protocol.encodeSync(&b, out_sync_id);
        try conn.send(b.buf.items, &.{});

        var out_synced = false;
        while (!out_synced) {
            const n = try conn.recv(&buf, false);
            if (n == 0) break;
            try pending.appendSlice(allocator, buf[0..n]);

            var off: usize = 0;
            while (off + 8 <= pending.items.len) {
                const hdr: *const align(1) wire.Header = @ptrCast(&pending.items[off]);
                const sz: usize = hdr.size();
                if (sz < 8 or off + sz > pending.items.len) break;
                const payload = pending.items[off + 8 .. off + sz];
                if (hdr.object_id == out_sync_id and hdr.opcode() == protocol.CallbackEvent.done) {
                    out_synced = true;
                } else {
                    b.reset();
                    _ = dispatchEventMessage(state, outputs.items, &.{}, &b, hdr.object_id, hdr.opcode(), payload) catch {};
                }
                off += sz;
            }
            if (off > 0) {
                const rem = pending.items.len - off;
                std.mem.copyForwards(u8, pending.items[0..rem], pending.items[off..]);
                pending.items.len = rem;
            }
        }
    } else if (b.buf.items.len > 0) {
        try conn.send(b.buf.items, &.{});
    }
}

pub export fn vodka_wl_init() callconv(.c) i32 {
    if (g_gui.initialized) return if (g_gui.headless) 0 else 1;
    const allocator = std.heap.c_allocator;

    if (wire.Connection.connectDefault(allocator)) |conn_val| {
        var conn = conn_val;
        var state = protocol.ClientState.init(allocator);
        if (bindCoreGlobals(&conn, &state, &g_gui.outputs, allocator)) |_| {
            g_gui.conn = conn;
            g_gui.state = state;
            rebuildTopology(allocator);
            g_gui.headless = false;
            g_gui.initialized = true;
            return 1;
        } else |_| {
            g_gui.outputs.clearRetainingCapacity();
            state.deinit();
            conn.deinit();
        }
    } else |_| {}

    g_gui.headless = true;
    g_gui.initialized = true;
    return 0;
}

pub export fn vodka_wl_create_window(title_ptr: ?[*:0]const u8, width: u32, height: u32) callconv(.c) u32 {
    _ = vodka_wl_init();
    const allocator = std.heap.c_allocator;
    const w = @max(width, 1);
    const h = @max(height, 1);
    const title = if (title_ptr) |p| std.mem.span(p) else "Vodka";

    const id = g_gui.next_win_id;
    g_gui.next_win_id += 1;

    const initial_scale: u32 = if (g_gui.outputs.items.len > 0)
        g_gui.outputs.items[0].effectiveScale120()
    else
        display.FRACTIONAL_SCALE_DENOM;

    var surf = window.WindowSurface{
        .hwnd = id,
        .window_rect = .{ .x = 0, .y = 0, .width = @intCast(w), .height = @intCast(h) },
        .client_rect = .{ .x = 0, .y = 0, .width = @intCast(w), .height = @intCast(h) },
        .scale_120 = initial_scale,
        .dpi = display.scale120ToDpi(initial_scale),
    };
    _ = surf.ensureBuffer() catch return 0;

    var win = GuiWindow{
        .id = id,
        .width = w,
        .height = h,
        .surface = surf,
    };

    if (!g_gui.headless) {
        if (g_gui.conn) |*conn| {
            if (g_gui.state) |*state| {
                var b = wire.MessageBuilder.init(allocator);
                defer b.deinit();
                win.surface.encodeCreateToplevel(state, &b, title, "vodka") catch {};
                if (b.buf.items.len > 0) conn.send(b.buf.items, &.{}) catch {};
            }
        }
    }

    g_gui.windows.append(allocator, win) catch return 0;
    return id;
}

pub export fn vodka_wl_fill_rect(win_id: u32, x: i32, y: i32, w: i32, h: i32, argb: u32) callconv(.c) i32 {
    for (g_gui.windows.items) |*win| {
        if (win.id != win_id) continue;
        const buf = &(win.surface.buffer orelse return 0);
        const bw: i32 = @intCast(buf.width);
        const bh: i32 = @intCast(buf.height);
        const x0 = @max(0, x);
        const y0 = @max(0, y);
        const x1 = @min(bw, x + w);
        const y1 = @min(bh, y + h);
        if (x1 <= x0 or y1 <= y0) return 1;

        const px: [*]u32 = @ptrCast(@alignCast(buf.pixels));
        var row: i32 = y0;
        while (row < y1) : (row += 1) {
            const row_off: usize = @intCast(row * bw);
            var col: i32 = x0;
            while (col < x1) : (col += 1) {
                px[row_off + @as(usize, @intCast(col))] = argb;
            }
        }
        return 1;
    }
    return 0;
}

pub export fn vodka_wl_present(win_id: u32) callconv(.c) i32 {
    for (g_gui.windows.items) |*win| {
        if (win.id != win_id) continue;
        const buf = win.surface.ensureBuffer() catch return 0;
        if (g_gui.headless) return 1;

        const conn = &(g_gui.conn orelse return 1);
        const state = &(g_gui.state orelse return 1);
        if (state.shm_id == 0 or win.surface.wl_surface_id == 0) return 1;

        var b = wire.MessageBuilder.init(std.heap.c_allocator);
        defer b.deinit();

        const needs_new_buffer = win.shm_pool_id == 0 or
            win.buffer_width != buf.width or
            win.buffer_height != buf.height;

        if (needs_new_buffer) {
            if (win.wl_buffer_id != 0) {
                const sd_buf = b.begin(win.wl_buffer_id, 0) catch return 0; // wl_buffer.destroy
                b.finish(sd_buf) catch return 0;
                win.wl_buffer_id = 0;
            }
            if (win.shm_pool_id != 0) {
                const sd_pool = b.begin(win.shm_pool_id, protocol.ShmPoolOp.destroy) catch return 0;
                b.finish(sd_pool) catch return 0;
                win.shm_pool_id = 0;
            }
            if (b.buf.items.len > 0) {
                conn.send(b.buf.items, &.{}) catch return 0;
                b.reset();
            }

            win.shm_pool_id = state.allocId();
            const s1 = b.begin(state.shm_id, protocol.ShmOp.create_pool) catch return 0;
            b.putU32(win.shm_pool_id) catch return 0;
            b.putI32(@intCast(buf.byte_len)) catch return 0;
            b.putFd(buf.fd) catch return 0;
            b.finish(s1) catch return 0;
            conn.send(b.buf.items, b.fds.items) catch return 0;
            b.reset();

            win.wl_buffer_id = state.allocId();
            const s2 = b.begin(win.shm_pool_id, protocol.ShmPoolOp.create_buffer) catch return 0;
            b.putU32(win.wl_buffer_id) catch return 0;
            b.putI32(0) catch return 0;
            b.putI32(@intCast(buf.width)) catch return 0;
            b.putI32(@intCast(buf.height)) catch return 0;
            b.putI32(@intCast(buf.stride)) catch return 0;
            b.putU32(protocol.ShmFormat.xrgb8888) catch return 0;
            b.finish(s2) catch return 0;
            win.buffer_width = buf.width;
            win.buffer_height = buf.height;
        }

        // Apply wp_viewport.set_destination(logical) + wl_surface.set_buffer_scale(1) (or integer fallback).
        win.surface.encodeApplyScaleAndViewport(&b) catch return 0;

        protocol.encodeSurfaceAttach(&b, win.surface.wl_surface_id, win.wl_buffer_id, 0, 0) catch return 0;
        protocol.encodeSurfaceDamageBuffer(&b, win.surface.wl_surface_id, 0, 0, @intCast(buf.width), @intCast(buf.height)) catch return 0;
        protocol.encodeSurfaceCommit(&b, win.surface.wl_surface_id) catch return 0;

        conn.send(b.buf.items, &.{}) catch return 0;
        return 1;
    }
    return 0;
}

pub export fn vodka_wl_get_window_dpi(win_id: u32) callconv(.c) u32 {
    for (g_gui.windows.items) |*win| {
        if (win.id == win_id) return win.surface.effectiveDpi();
    }
    return display.BASE_DPI;
}

pub export fn vodka_wl_get_window_scale_120(win_id: u32) callconv(.c) u32 {
    for (g_gui.windows.items) |*win| {
        if (win.id == win_id) return win.surface.scale_120;
    }
    return display.FRACTIONAL_SCALE_DENOM;
}

pub export fn vodka_wl_get_window_physical_size(win_id: u32, out_w: ?*u32, out_h: ?*u32) callconv(.c) i32 {
    for (g_gui.windows.items) |*win| {
        if (win.id == win_id) {
            if (out_w) |pw| pw.* = win.surface.physicalWidth();
            if (out_h) |ph| ph.* = win.surface.physicalHeight();
            return 1;
        }
    }
    return 0;
}

pub export fn vodka_wl_set_window_scale_120(win_id: u32, scale_120: u32) callconv(.c) i32 {
    if (scale_120 == 0) return 0;
    for (g_gui.windows.items) |*win| {
        if (win.id != win_id) continue;
        _ = win.surface.onPreferredScale(scale_120);
        _ = win.surface.ensureBuffer() catch return 0;
        return 1;
    }
    return 0;
}

pub export fn vodka_wl_has_explicit_sync() callconv(.c) i32 {
    if (g_gui.state) |state| {
        return if (state.drm_syncobj_mgr_id != 0) 1 else 0;
    }
    return 0;
}

pub export fn vodka_wl_has_tearing_control() callconv(.c) i32 {
    if (g_gui.state) |state| {
        return if (state.tearing_control_mgr_id != 0) 1 else 0;
    }
    return 0;
}

pub export fn vodka_wl_destroy_window(win_id: u32) callconv(.c) i32 {
    for (g_gui.windows.items, 0..) |*win, idx| {
        if (win.id == win_id) {
            win.surface.deinit();
            _ = g_gui.windows.swapRemove(idx);
            return 1;
        }
    }
    return 0;
}

test "Wayland GUI bridge creates, paints, scales, presents, and destroys headless surface" {
    const id = vodka_wl_create_window("Vodka Test", 320, 200);
    try std.testing.expect(id != 0);
    try std.testing.expectEqual(@as(i32, 1), vodka_wl_fill_rect(id, 0, 0, 320, 200, 0xff0d1117));
    try std.testing.expectEqual(@as(i32, 1), vodka_wl_fill_rect(id, 20, 20, 100, 40, 0xff38bdf8));

    // Switch window to 150% fractional scale (4K monitor) -> 480x300 physical backing buffer, 144 DPI
    try std.testing.expectEqual(@as(i32, 1), vodka_wl_set_window_scale_120(id, 180));
    try std.testing.expectEqual(@as(u32, 144), vodka_wl_get_window_dpi(id));
    try std.testing.expectEqual(@as(u32, 180), vodka_wl_get_window_scale_120(id));
    var pw: u32 = 0;
    var ph: u32 = 0;
    try std.testing.expectEqual(@as(i32, 1), vodka_wl_get_window_physical_size(id, &pw, &ph));
    try std.testing.expectEqual(@as(u32, 480), pw);
    try std.testing.expectEqual(@as(u32, 300), ph);

    // Move window back to 100% (1080p monitor) -> 320x200 physical backing buffer, 96 DPI
    try std.testing.expectEqual(@as(i32, 1), vodka_wl_set_window_scale_120(id, 120));
    try std.testing.expectEqual(@as(u32, 96), vodka_wl_get_window_dpi(id));
    try std.testing.expectEqual(@as(i32, 1), vodka_wl_get_window_physical_size(id, &pw, &ph));
    try std.testing.expectEqual(@as(u32, 320), pw);
    try std.testing.expectEqual(@as(u32, 200), ph);

    try std.testing.expectEqual(@as(i32, 1), vodka_wl_present(id));
    try std.testing.expectEqual(@as(i32, 1), vodka_wl_destroy_window(id));
}

test "GUI bridge event dispatch processes wl_output, zxdg_output_v1, and preferred_scale events" {
    const allocator = std.testing.allocator;
    var state = protocol.ClientState.init(allocator);
    defer state.deinit();
    state.compositor_id = state.allocId();
    state.xdg_wm_base_id = state.allocId();
    state.fractional_scale_mgr_id = state.allocId();
    state.viewporter_id = state.allocId();

    var outputs = [_]display.OutputState{
        .{ .global_id = 1, .wl_output_id = 50, .xdg_output_id = 60 },
        .{ .global_id = 2, .wl_output_id = 51, .xdg_output_id = 61 },
    };

    var wins = [_]GuiWindow{.{
        .id = 1,
        .width = 1280,
        .height = 720,
        .surface = .{
            .hwnd = 1,
            .window_rect = .{ .x = 0, .y = 0, .width = 1280, .height = 720 },
            .client_rect = .{ .x = 0, .y = 0, .width = 1280, .height = 720 },
        },
    }};
    defer wins[0].surface.deinit();

    var out_b = wire.MessageBuilder.init(allocator);
    defer out_b.deinit();
    try wins[0].surface.encodeCreateToplevel(&state, &out_b, "Bridge Test", "vodka.test");

    // Feed wl_output.mode (3840x2160) + zxdg_output_v1.logical_size (2560x1440) for output 0
    var ev_b = wire.MessageBuilder.init(allocator);
    defer ev_b.deinit();

    try ev_b.putU32(protocol.OutputModeFlags.current);
    try ev_b.putI32(3840);
    try ev_b.putI32(2160);
    try ev_b.putI32(144000);
    out_b.reset();
    try std.testing.expect(try dispatchEventMessage(&state, &outputs, &wins, &out_b, 50, protocol.OutputEvent.mode, ev_b.buf.items));

    ev_b.reset();
    try ev_b.putI32(2560);
    try ev_b.putI32(1440);
    try std.testing.expect(try dispatchEventMessage(&state, &outputs, &wins, &out_b, 60, protocol.XdgOutputEvent.logical_size, ev_b.buf.items));
    try std.testing.expectEqual(@as(u32, 180), outputs[0].effectiveScale120());
    try std.testing.expectEqual(@as(u32, 144), outputs[0].dpi());

    // Feed wp_fractional_scale_v1.preferred_scale(150) (125%) -> 1600x900 physical buffer + viewport update emitted
    ev_b.reset();
    try ev_b.putU32(150);
    out_b.reset();
    try std.testing.expect(try dispatchEventMessage(&state, &outputs, &wins, &out_b, wins[0].surface.wp_fractional_scale_id, protocol.FractionalScaleEvent.preferred_scale, ev_b.buf.items));
    try std.testing.expectEqual(@as(u32, 150), wins[0].surface.scale_120);
    try std.testing.expectEqual(@as(u32, 120), wins[0].surface.dpi);
    try std.testing.expectEqual(@as(u32, 1600), wins[0].surface.physicalWidth());
    try std.testing.expectEqual(@as(u32, 900), wins[0].surface.physicalHeight());
    try std.testing.expect(out_b.buf.items.len > 0);
}

test "GUI bridge binds wp_linux_drm_syncobj_manager_v1 and wp_tearing_control_manager_v1 globals" {
    const allocator = std.testing.allocator;
    var state = protocol.ClientState.init(allocator);
    defer state.deinit();

    try state.recordGlobal(11, "wp_linux_drm_syncobj_manager_v1", 1);
    try state.recordGlobal(12, "wp_tearing_control_manager_v1", 1);

    var b = wire.MessageBuilder.init(allocator);
    defer b.deinit();
    const reg_id = state.allocId();
    try encodeBindOptionalSyncGlobals(&state, reg_id, &b);

    try std.testing.expect(state.drm_syncobj_mgr_id != 0);
    try std.testing.expect(state.tearing_control_mgr_id != 0);
    try std.testing.expect(b.buf.items.len > 0);
}
