// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 3: Vodka native Wayland protocol registry, object ID allocator, and
// core + XDG + fractional-scale + viewporter request encoders / event decoders.

const std = @import("std");
const wire = @import("wire.zig");

pub const DisplayOp = struct {
    pub const sync: u16 = 0;
    pub const get_registry: u16 = 1;
};

pub const DisplayEvent = struct {
    pub const @"error": u16 = 0;
    pub const delete_id: u16 = 1;
};

pub const CallbackEvent = struct {
    pub const done: u16 = 0;
};

pub const RegistryOp = struct {
    pub const bind: u16 = 0;
};

pub const RegistryEvent = struct {
    pub const global: u16 = 0;
    pub const global_remove: u16 = 1;
};

pub const CompositorOp = struct {
    pub const create_surface: u16 = 0;
};

pub const SurfaceOp = struct {
    pub const destroy: u16 = 0;
    pub const attach: u16 = 1;
    pub const damage: u16 = 2;
    pub const commit: u16 = 6;
    pub const set_buffer_scale: u16 = 8;
    pub const damage_buffer: u16 = 9;
};

pub const ShmOp = struct {
    pub const create_pool: u16 = 0;
};

pub const ShmPoolOp = struct {
    pub const create_buffer: u16 = 0;
    pub const destroy: u16 = 1;
    pub const resize: u16 = 2;
};

pub const ShmFormat = struct {
    pub const argb8888: u32 = 0;
    pub const xrgb8888: u32 = 1;
};

pub const XdgWmBaseOp = struct {
    pub const destroy: u16 = 0;
    pub const get_xdg_surface: u16 = 2;
    pub const pong: u16 = 3;
};

pub const XdgWmBaseEvent = struct {
    pub const ping: u16 = 0;
};

pub const XdgSurfaceOp = struct {
    pub const destroy: u16 = 0;
    pub const get_toplevel: u16 = 1;
    pub const ack_configure: u16 = 4;
};

pub const XdgToplevelOp = struct {
    pub const destroy: u16 = 0;
    pub const set_title: u16 = 2;
    pub const set_app_id: u16 = 3;
};

pub const FractionalScaleManagerOp = struct {
    pub const destroy: u16 = 0;
    pub const get_fractional_scale: u16 = 1;
};

pub const FractionalScaleEvent = struct {
    pub const preferred_scale: u16 = 0;
};

pub const ViewporterOp = struct {
    pub const destroy: u16 = 0;
    pub const get_viewport: u16 = 1;
};

pub const ViewportOp = struct {
    pub const destroy: u16 = 0;
    pub const set_source: u16 = 1;
    pub const set_destination: u16 = 2;
};

pub const GlobalEntry = struct {
    name: u32,
    interface: []u8,
    version: u32,
};

pub const ClientState = struct {
    allocator: std.mem.Allocator,
    next_id: wire.ObjectId = 2, // 1 is reserved for wl_display
    globals: std.ArrayList(GlobalEntry) = .empty,

    // Bound protocol IDs
    registry_id: wire.ObjectId = 0,
    compositor_id: wire.ObjectId = 0,
    shm_id: wire.ObjectId = 0,
    xdg_wm_base_id: wire.ObjectId = 0,
    viewporter_id: wire.ObjectId = 0,
    fractional_scale_mgr_id: wire.ObjectId = 0,
    xdg_output_mgr_id: wire.ObjectId = 0,
    seat_id: wire.ObjectId = 0,

    pub fn init(allocator: std.mem.Allocator) ClientState {
        return .{ .allocator = allocator };
    }

    pub fn deinit(self: *ClientState) void {
        for (self.globals.items) |g| self.allocator.free(g.interface);
        self.globals.deinit(self.allocator);
    }

    pub fn allocId(self: *ClientState) wire.ObjectId {
        const id = self.next_id;
        self.next_id += 1;
        return id;
    }

    pub fn recordGlobal(self: *ClientState, name: u32, iface: []const u8, version: u32) !void {
        const dup = try self.allocator.dupe(u8, iface);
        try self.globals.append(self.allocator, .{
            .name = name,
            .interface = dup,
            .version = version,
        });
    }

    pub fn removeGlobal(self: *ClientState, name: u32) void {
        for (self.globals.items, 0..) |g, idx| {
            if (g.name == name) {
                self.allocator.free(g.interface);
                _ = self.globals.swapRemove(idx);
                return;
            }
        }
    }

    pub fn findGlobal(self: *const ClientState, iface: []const u8) ?GlobalEntry {
        for (self.globals.items) |g| {
            if (std.mem.eql(u8, g.interface, iface)) return g;
        }
        return null;
    }
};

pub fn encodeGetRegistry(b: *wire.MessageBuilder, new_registry_id: wire.NewId) !void {
    const s = try b.begin(wire.DISPLAY_ID, DisplayOp.get_registry);
    try b.putU32(new_registry_id);
    try b.finish(s);
}

pub fn encodeSync(b: *wire.MessageBuilder, new_callback_id: wire.NewId) !void {
    const s = try b.begin(wire.DISPLAY_ID, DisplayOp.sync);
    try b.putU32(new_callback_id);
    try b.finish(s);
}

pub fn encodeRegistryBind(
    b: *wire.MessageBuilder,
    registry_id: wire.ObjectId,
    global_name: u32,
    interface: []const u8,
    version: u32,
    new_id: wire.NewId,
) !void {
    const s = try b.begin(registry_id, RegistryOp.bind);
    try b.putU32(global_name);
    try b.putString(interface);
    try b.putU32(version);
    try b.putU32(new_id);
    try b.finish(s);
}

pub fn encodeGetFractionalScale(
    b: *wire.MessageBuilder,
    mgr_id: wire.ObjectId,
    new_scale_id: wire.NewId,
    surface_id: wire.ObjectId,
) !void {
    const s = try b.begin(mgr_id, FractionalScaleManagerOp.get_fractional_scale);
    try b.putU32(new_scale_id);
    try b.putU32(surface_id);
    try b.finish(s);
}

pub fn encodeViewportSetDestination(
    b: *wire.MessageBuilder,
    viewport_id: wire.ObjectId,
    width: i32,
    height: i32,
) !void {
    const s = try b.begin(viewport_id, ViewportOp.set_destination);
    try b.putI32(width);
    try b.putI32(height);
    try b.finish(s);
}

pub fn encodeXdgPong(b: *wire.MessageBuilder, wm_base_id: wire.ObjectId, serial: u32) !void {
    const s = try b.begin(wm_base_id, XdgWmBaseOp.pong);
    try b.putU32(serial);
    try b.finish(s);
}

test "ClientState global registry tracking and request encoding" {
    const allocator = std.testing.allocator;
    var state = ClientState.init(allocator);
    defer state.deinit();

    try state.recordGlobal(1, "wl_compositor", 6);
    try state.recordGlobal(2, "wp_fractional_scale_manager_v1", 1);
    try state.recordGlobal(3, "wp_viewporter", 1);

    const fs = state.findGlobal("wp_fractional_scale_manager_v1").?;
    try std.testing.expectEqual(@as(u32, 2), fs.name);
    try std.testing.expectEqual(@as(u32, 1), fs.version);

    var b = wire.MessageBuilder.init(allocator);
    defer b.deinit();
    const reg_id = state.allocId();
    try encodeGetRegistry(&b, reg_id);
    const cb_id = state.allocId();
    try encodeSync(&b, cb_id);
    try std.testing.expectEqual(@as(usize, 24), b.buf.items.len);

    state.removeGlobal(2);
    try std.testing.expect(state.findGlobal("wp_fractional_scale_manager_v1") == null);
}
