// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Track 3: Vodka Wayland GUI C-ABI bridge exported from libvodkawayland.so.
// Manages native Wayland windows (wl_compositor, xdg_wm_base, wp_fractional_scale_v1,
// wp_viewporter, wl_shm memfd buffers) with graceful headless fallback when no compositor
// socket is present.

const std = @import("std");
const wire = @import("wire.zig");
const protocol = @import("protocol.zig");
const display = @import("display.zig");
const shm = @import("shm.zig");
const window = @import("window.zig");

const GuiWindow = struct {
    id: u32,
    width: u32,
    height: u32,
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
    windows: std.ArrayList(GuiWindow) = .empty,
    next_win_id: u32 = 1,
};

var g_gui: GuiBackend = .{};

fn bindCoreGlobals(conn: *wire.Connection, state: *protocol.ClientState, allocator: std.mem.Allocator) !void {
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
    if (b.buf.items.len > 0) try conn.send(b.buf.items, &.{});
}

pub export fn vodka_wl_init() callconv(.c) i32 {
    if (g_gui.initialized) return if (g_gui.headless) 0 else 1;
    const allocator = std.heap.c_allocator;

    if (wire.Connection.connectDefault(allocator)) |conn_val| {
        var conn = conn_val;
        var state = protocol.ClientState.init(allocator);
        if (bindCoreGlobals(&conn, &state, allocator)) |_| {
            g_gui.conn = conn;
            g_gui.state = state;
            g_gui.headless = false;
            g_gui.initialized = true;
            return 1;
        } else |_| {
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

    var surf = window.WindowSurface{
        .hwnd = id,
        .window_rect = .{ .x = 0, .y = 0, .width = @intCast(w), .height = @intCast(h) },
        .client_rect = .{ .x = 0, .y = 0, .width = @intCast(w), .height = @intCast(h) },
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
        if (g_gui.headless) return 1;

        const conn = &(g_gui.conn orelse return 1);
        const state = &(g_gui.state orelse return 1);
        const buf = &(win.surface.buffer orelse return 0);
        if (state.shm_id == 0 or win.surface.wl_surface_id == 0) return 1;

        var b = wire.MessageBuilder.init(std.heap.c_allocator);
        defer b.deinit();

        if (win.shm_pool_id == 0) {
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
        }

        const sa = b.begin(win.surface.wl_surface_id, protocol.SurfaceOp.attach) catch return 0;
        b.putU32(win.wl_buffer_id) catch return 0;
        b.putI32(0) catch return 0;
        b.putI32(0) catch return 0;
        b.finish(sa) catch return 0;

        const sd = b.begin(win.surface.wl_surface_id, protocol.SurfaceOp.damage_buffer) catch return 0;
        b.putI32(0) catch return 0;
        b.putI32(0) catch return 0;
        b.putI32(@intCast(buf.width)) catch return 0;
        b.putI32(@intCast(buf.height)) catch return 0;
        b.finish(sd) catch return 0;

        const sc = b.begin(win.surface.wl_surface_id, protocol.SurfaceOp.commit) catch return 0;
        b.finish(sc) catch return 0;

        conn.send(b.buf.items, &.{}) catch return 0;
        return 1;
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

test "Wayland GUI bridge creates, paints, presents, and destroys headless surface" {
    const id = vodka_wl_create_window("Vodka Test", 320, 200);
    try std.testing.expect(id != 0);
    try std.testing.expectEqual(@as(i32, 1), vodka_wl_fill_rect(id, 0, 0, 320, 200, 0xff0d1117));
    try std.testing.expectEqual(@as(i32, 1), vodka_wl_fill_rect(id, 20, 20, 100, 40, 0xff38bdf8));
    try std.testing.expectEqual(@as(i32, 1), vodka_wl_present(id));
    try std.testing.expectEqual(@as(i32, 1), vodka_wl_destroy_window(id));
}
