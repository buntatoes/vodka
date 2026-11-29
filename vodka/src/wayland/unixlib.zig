// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka Wayland Unixlib shared-library entry point (libvodkawayland.so).
// Exports vodka_unix_call_funcs and vodka_unix_call_wow64_funcs (init, read_events, init_clipboard).

const std = @import("std");
pub const wire = @import("wire.zig");
pub const protocol = @import("protocol.zig");
pub const display = @import("display.zig");
pub const display_config = @import("display_config.zig");
pub const shm = @import("shm.zig");
pub const window = @import("window.zig");
pub const input = @import("input.zig");
pub const vulkan = @import("vulkan.zig");
pub const gui_bridge = @import("gui_bridge.zig");

const STATUS_SUCCESS: u32 = 0x00000000;
const STATUS_UNSUCCESSFUL: u32 = 0xc0000001;

pub const UnixlibEntry = *const fn (arg: ?*anyopaque) callconv(.c) u32;

const DriverContext = struct {
    initialized: bool = false,
    conn: ?wire.Connection = null,
    state: ?protocol.ClientState = null,
    outputs: std.ArrayList(display.OutputState) = .empty,
    windows: ?window.WindowTable = null,
    has_wlr_data_control: bool = false,
};

var g_driver: DriverContext = .{};

fn waylandUnixInit(_: ?*anyopaque) callconv(.c) u32 {
    if (g_driver.initialized) return STATUS_SUCCESS;
    const allocator = std.heap.c_allocator;

    var conn = wire.Connection.connectDefault(allocator) catch return STATUS_UNSUCCESSFUL;
    errdefer conn.deinit();

    var state = protocol.ClientState.init(allocator);
    errdefer state.deinit();

    var builder = wire.MessageBuilder.init(allocator);
    defer builder.deinit();

    const reg_id = state.allocId();
    state.registry_id = reg_id;
    const sync_id = state.allocId();
    protocol.encodeGetRegistry(&builder, reg_id) catch return STATUS_UNSUCCESSFUL;
    protocol.encodeSync(&builder, sync_id) catch return STATUS_UNSUCCESSFUL;
    conn.send(builder.buf.items, &.{}) catch return STATUS_UNSUCCESSFUL;

    g_driver.conn = conn;
    g_driver.state = state;
    g_driver.windows = window.WindowTable.init(allocator);
    g_driver.initialized = true;
    return STATUS_SUCCESS;
}

fn waylandUnixReadEvents(_: ?*anyopaque) callconv(.c) u32 {
    const conn = &(g_driver.conn orelse return STATUS_UNSUCCESSFUL);
    const state = &(g_driver.state orelse return STATUS_UNSUCCESSFUL);

    var buf: [8192]u8 = undefined;
    while (true) {
        const n = conn.recv(&buf, false) catch return STATUS_UNSUCCESSFUL;
        if (n == 0) return STATUS_UNSUCCESSFUL;

        var off: usize = 0;
        while (off + 8 <= n) {
            const hdr: *const align(1) wire.Header = @ptrCast(&buf[off]);
            const sz: usize = hdr.size();
            if (sz < 8 or off + sz > n) break;
            const payload = buf[off + 8 .. off + sz];
            var reader = wire.MessageReader.init(payload);

            if (hdr.object_id == state.registry_id and hdr.opcode() == protocol.RegistryEvent.global) {
                const name = reader.readU32() catch break;
                const iface = reader.readString() catch break;
                const ver = reader.readU32() catch break;
                state.recordGlobal(name, iface, ver) catch {};
                if (std.mem.eql(u8, iface, "zwlr_data_control_manager_v1")) {
                    g_driver.has_wlr_data_control = true;
                }
            } else if (hdr.object_id == state.xdg_wm_base_id and hdr.opcode() == protocol.XdgWmBaseEvent.ping) {
                if (reader.readU32()) |serial| {
                    var b = wire.MessageBuilder.init(std.heap.c_allocator);
                    defer b.deinit();
                    protocol.encodeXdgPong(&b, state.xdg_wm_base_id, serial) catch {};
                    conn.send(b.buf.items, &.{}) catch {};
                } else |_| {}
            } else if (g_driver.windows) |*win_table| {
                if (hdr.opcode() == protocol.FractionalScaleEvent.preferred_scale) {
                    if (win_table.findByFractionalScaleId(hdr.object_id)) |win| {
                        if (protocol.decodePreferredScale(payload)) |scale_120| {
                            if (win.onPreferredScale(scale_120) != null) {
                                var b = wire.MessageBuilder.init(std.heap.c_allocator);
                                defer b.deinit();
                                win.encodeApplyScaleAndViewport(&b) catch {};
                                if (b.buf.items.len > 0) conn.send(b.buf.items, &.{}) catch {};
                            }
                        } else |_| {}
                    }
                } else if (hdr.opcode() == protocol.SurfaceEvent.enter or hdr.opcode() == protocol.SurfaceEvent.leave) {
                    if (win_table.findBySurfaceId(hdr.object_id)) |win| {
                        if (protocol.decodeSurfaceOutputEvent(payload)) |out_id| {
                            const changed = if (hdr.opcode() == protocol.SurfaceEvent.enter)
                                win.onOutputEnter(out_id, g_driver.outputs.items)
                            else
                                win.onOutputLeave(out_id, g_driver.outputs.items);
                            if (changed != null) {
                                var b = wire.MessageBuilder.init(std.heap.c_allocator);
                                defer b.deinit();
                                win.encodeApplyScaleAndViewport(&b) catch {};
                                if (b.buf.items.len > 0) conn.send(b.buf.items, &.{}) catch {};
                            }
                        } else |_| {}
                    }
                }
            }
            off += sz;
        }
    }
}

fn waylandUnixInitClipboard(_: ?*anyopaque) callconv(.c) u32 {
    if (g_driver.has_wlr_data_control) return STATUS_UNSUCCESSFUL;
    return STATUS_SUCCESS;
}

pub export const vodka_unix_call_funcs: [3]UnixlibEntry = .{
    &waylandUnixInit,
    &waylandUnixReadEvents,
    &waylandUnixInitClipboard,
};

pub export const vodka_unix_call_wow64_funcs: [3]UnixlibEntry = .{
    &waylandUnixInit,
    &waylandUnixReadEvents,
    &waylandUnixInitClipboard,
};

test "Unixlib export tables have exact 3-entry Vodka Wayland ABI layout" {
    try std.testing.expectEqual(@as(usize, 3), vodka_unix_call_funcs.len);
    try std.testing.expectEqual(@as(usize, 3), vodka_unix_call_wow64_funcs.len);
    try std.testing.expectEqual(STATUS_SUCCESS, vodka_unix_call_funcs[2](null));
    std.testing.refAllDecls(display_config);
    std.testing.refAllDecls(window);
    std.testing.refAllDecls(input);
    std.testing.refAllDecls(vulkan);
    std.testing.refAllDecls(gui_bridge);
}
