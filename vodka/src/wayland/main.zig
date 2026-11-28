// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 3: Vodka native pure-Zig Wayland display driver & compositor probe (`vodka-wayland`).
// Speaks the Linux Wayland binary wire protocol directly over AF_UNIX sockets with zero
// libwayland-client dependency, supporting xdg-shell, wp_fractional_scale_v1, wp_viewporter,
// multi-monitor topology, and memfd-backed wl_shm surfaces.
// Cutting through the Brookhaven fog straight to the Wayland compositor socket.

const std = @import("std");
pub const wire = @import("wire.zig");
pub const protocol = @import("protocol.zig");
pub const display = @import("display.zig");
pub const shm = @import("shm.zig");
pub const clipboard = @import("clipboard.zig");
pub const pointer_constraints = @import("pointer_constraints.zig");
pub const xkb = @import("xkb.zig");
pub const display_config = @import("display_config.zig");
pub const cursor = @import("cursor.zig");
pub const surface_pool = @import("surface_pool.zig");

extern "c" fn write(fd: c_int, buf: [*]const u8, count: usize) isize;

fn writeFd(fd: c_int, s: []const u8) void {
    _ = write(fd, s.ptr, s.len);
}

/// Connect to the active Wayland compositor, perform a wl_display.get_registry + sync roundtrip,
/// and populate ClientState with all advertised compositor globals.
pub fn discoverCompositorGlobals(allocator: std.mem.Allocator) !protocol.ClientState {
    var conn = try wire.Connection.connectDefault(allocator);
    defer conn.deinit();

    var state = protocol.ClientState.init(allocator);
    errdefer state.deinit();

    var builder = wire.MessageBuilder.init(allocator);
    defer builder.deinit();

    const registry_id = state.allocId();
    state.registry_id = registry_id;
    const sync_cb_id = state.allocId();

    try protocol.encodeGetRegistry(&builder, registry_id);
    try protocol.encodeSync(&builder, sync_cb_id);
    try conn.send(builder.buf.items, &.{});

    var recv_buf: [8192]u8 = undefined;
    var pending: std.ArrayList(u8) = .empty;
    defer pending.deinit(allocator);

    var synced = false;
    while (!synced) {
        const n = try conn.recv(&recv_buf, false);
        if (n == 0) break;
        try pending.appendSlice(allocator, recv_buf[0..n]);

        var offset: usize = 0;
        while (offset + 8 <= pending.items.len) {
            const hdr: *const align(1) wire.Header = @ptrCast(&pending.items[offset]);
            const msg_size: usize = hdr.size();
            if (msg_size < 8 or offset + msg_size > pending.items.len) break;

            const payload = pending.items[offset + 8 .. offset + msg_size];
            var reader = wire.MessageReader.init(payload);

            if (hdr.object_id == registry_id and hdr.opcode() == protocol.RegistryEvent.global) {
                const name = try reader.readU32();
                const iface = try reader.readString();
                const version = try reader.readU32();
                try state.recordGlobal(name, iface, version);
            } else if (hdr.object_id == registry_id and hdr.opcode() == protocol.RegistryEvent.global_remove) {
                const name = try reader.readU32();
                state.removeGlobal(name);
            } else if (hdr.object_id == sync_cb_id and hdr.opcode() == protocol.CallbackEvent.done) {
                synced = true;
            } else if (hdr.object_id == wire.DISPLAY_ID and hdr.opcode() == protocol.DisplayEvent.@"error") {
                return error.WaylandProtocolError;
            }
            offset += msg_size;
        }
        if (offset > 0) {
            const rem = pending.items.len - offset;
            std.mem.copyForwards(u8, pending.items[0..rem], pending.items[offset..]);
            pending.items.len = rem;
        }
    }

    return state;
}

pub fn main(_: std.process.Init) !u8 {
    const allocator = std.heap.c_allocator;
    var state = discoverCompositorGlobals(allocator) catch |err| {
        const msg = try std.fmt.allocPrint(allocator, "vodka-wayland: compositor unavailable ({s})\n", .{@errorName(err)});
        defer allocator.free(msg);
        writeFd(2, msg);
        return 1;
    };
    defer state.deinit();

    const summary = try std.fmt.allocPrint(
        allocator,
        "vodka-wayland: connected ({d} globals; compositor={s}, xdg_wm_base={s}, fractional_scale={s}, viewporter={s})\n",
        .{
            state.globals.items.len,
            if (state.findGlobal("wl_compositor") != null) "yes" else "no",
            if (state.findGlobal("xdg_wm_base") != null) "yes" else "no",
            if (state.findGlobal("wp_fractional_scale_manager_v1") != null) "yes" else "no",
            if (state.findGlobal("wp_viewporter") != null) "yes" else "no",
        },
    );
    defer allocator.free(summary);
    writeFd(1, summary);
    return 0;
}

test "import all Wave 3 vodka-wayland subsystem unit tests" {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(wire);
    std.testing.refAllDecls(protocol);
    std.testing.refAllDecls(display);
    std.testing.refAllDecls(shm);
    std.testing.refAllDecls(clipboard);
    std.testing.refAllDecls(pointer_constraints);
    std.testing.refAllDecls(xkb);
    std.testing.refAllDecls(display_config);
    std.testing.refAllDecls(cursor);
    std.testing.refAllDecls(surface_pool);
}
