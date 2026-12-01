// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Wayland protocol registry, object ID allocator, and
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
    pub const frame: u16 = 3;
    pub const set_opaque_region: u16 = 4;
    pub const set_input_region: u16 = 5;
    pub const commit: u16 = 6;
    pub const set_buffer_transform: u16 = 7;
    pub const set_buffer_scale: u16 = 8;
    pub const damage_buffer: u16 = 9;
};

pub const SurfaceEvent = struct {
    pub const enter: u16 = 0;
    pub const leave: u16 = 1;
    pub const preferred_buffer_scale: u16 = 2;
    pub const preferred_buffer_transform: u16 = 3;
};

pub const OutputOp = struct {
    pub const release: u16 = 0;
};

pub const OutputEvent = struct {
    pub const geometry: u16 = 0;
    pub const mode: u16 = 1;
    pub const done: u16 = 2;
    pub const scale: u16 = 3;
    pub const name: u16 = 4;
    pub const description: u16 = 5;
};

pub const OutputModeFlags = struct {
    pub const current: u32 = 0x1;
    pub const preferred: u32 = 0x2;
};

pub const OutputTransform = struct {
    pub const normal: i32 = 0;
    pub const rot_90: i32 = 1;
    pub const rot_180: i32 = 2;
    pub const rot_270: i32 = 3;
    pub const flipped: i32 = 4;
    pub const flipped_90: i32 = 5;
    pub const flipped_180: i32 = 6;
    pub const flipped_270: i32 = 7;

    pub inline fn swapsDimensions(transform: i32) bool {
        return transform == rot_90 or transform == rot_270 or
            transform == flipped_90 or transform == flipped_270;
    }
};

pub const XdgOutputManagerOp = struct {
    pub const destroy: u16 = 0;
    pub const get_xdg_output: u16 = 1;
};

pub const XdgOutputOp = struct {
    pub const destroy: u16 = 0;
};

pub const XdgOutputEvent = struct {
    pub const logical_position: u16 = 0;
    pub const logical_size: u16 = 1;
    pub const done: u16 = 2;
    pub const name: u16 = 3;
    pub const description: u16 = 4;
};

pub const SeatOp = struct {
    pub const get_pointer: u16 = 0;
    pub const get_keyboard: u16 = 1;
    pub const get_touch: u16 = 2;
    pub const release: u16 = 3;
};

pub const PointerEvent = struct {
    pub const enter: u16 = 0;
    pub const leave: u16 = 1;
    pub const motion: u16 = 2;
    pub const button: u16 = 3;
    pub const axis: u16 = 4;
    pub const frame: u16 = 5;
};

pub const TouchEvent = struct {
    pub const down: u16 = 0;
    pub const up: u16 = 1;
    pub const motion: u16 = 2;
    pub const frame: u16 = 3;
    pub const cancel: u16 = 4;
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

pub const XdgSurfaceEvent = struct {
    pub const configure: u16 = 0;
};

pub const XdgToplevelOp = struct {
    pub const destroy: u16 = 0;
    pub const set_title: u16 = 2;
    pub const set_app_id: u16 = 3;
};

pub const XdgToplevelEvent = struct {
    pub const configure: u16 = 0;
    pub const close: u16 = 1;
};

pub const FractionalScaleManagerOp = struct {
    pub const destroy: u16 = 0;
    pub const get_fractional_scale: u16 = 1;
};

pub const FractionalScaleOp = struct {
    pub const destroy: u16 = 0;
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

pub const LinuxDrmSyncobjManagerOp = struct {
    pub const destroy: u16 = 0;
    pub const get_surface: u16 = 1;
    pub const import_timeline: u16 = 2;
};

pub const LinuxDrmSyncobjManagerError = struct {
    pub const surface_exists: u32 = 0;
    pub const invalid_timeline: u32 = 1;
};

pub const LinuxDrmSyncobjTimelineOp = struct {
    pub const destroy: u16 = 0;
};

pub const LinuxDrmSyncobjSurfaceOp = struct {
    pub const destroy: u16 = 0;
    pub const set_acquire_point: u16 = 1;
    pub const set_release_point: u16 = 2;
};

pub const LinuxDrmSyncobjSurfaceError = struct {
    pub const no_surface: u32 = 1;
    pub const unsupported_buffer: u32 = 2;
    pub const no_buffer: u32 = 3;
    pub const no_acquire_point: u32 = 4;
    pub const no_release_point: u32 = 5;
    pub const conflicting_points: u32 = 6;
};

pub const TearingControlManagerOp = struct {
    pub const destroy: u16 = 0;
    pub const get_tearing_control: u16 = 1;
};

pub const TearingControlManagerError = struct {
    pub const tearing_control_exists: u32 = 0;
};

pub const TearingControlOp = struct {
    pub const set_presentation_hint: u16 = 0;
    pub const destroy: u16 = 1;
};

pub const TearingPresentationHint = struct {
    pub const vsync: u32 = 0;
    pub const @"async": u32 = 1;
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
    drm_syncobj_mgr_id: wire.ObjectId = 0,
    tearing_control_mgr_id: wire.ObjectId = 0,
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

pub fn encodeFractionalScaleManagerDestroy(
    b: *wire.MessageBuilder,
    mgr_id: wire.ObjectId,
) !void {
    const s = try b.begin(mgr_id, FractionalScaleManagerOp.destroy);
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

pub fn encodeFractionalScaleDestroy(
    b: *wire.MessageBuilder,
    scale_id: wire.ObjectId,
) !void {
    const s = try b.begin(scale_id, FractionalScaleOp.destroy);
    try b.finish(s);
}

pub fn decodePreferredScale(payload: []const u8) !u32 {
    var r = wire.MessageReader.init(payload);
    return try r.readU32();
}

pub fn encodeViewporterDestroy(
    b: *wire.MessageBuilder,
    viewporter_id: wire.ObjectId,
) !void {
    const s = try b.begin(viewporter_id, ViewporterOp.destroy);
    try b.finish(s);
}

pub fn encodeGetViewport(
    b: *wire.MessageBuilder,
    viewporter_id: wire.ObjectId,
    new_viewport_id: wire.NewId,
    surface_id: wire.ObjectId,
) !void {
    const s = try b.begin(viewporter_id, ViewporterOp.get_viewport);
    try b.putU32(new_viewport_id);
    try b.putU32(surface_id);
    try b.finish(s);
}

pub fn encodeViewportDestroy(
    b: *wire.MessageBuilder,
    viewport_id: wire.ObjectId,
) !void {
    const s = try b.begin(viewport_id, ViewportOp.destroy);
    try b.finish(s);
}

pub fn encodeViewportSetSource(
    b: *wire.MessageBuilder,
    viewport_id: wire.ObjectId,
    x: wire.Fixed,
    y: wire.Fixed,
    width: wire.Fixed,
    height: wire.Fixed,
) !void {
    const s = try b.begin(viewport_id, ViewportOp.set_source);
    try b.putFixed(x);
    try b.putFixed(y);
    try b.putFixed(width);
    try b.putFixed(height);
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

pub fn encodeSurfaceDestroy(b: *wire.MessageBuilder, surface_id: wire.ObjectId) !void {
    const s = try b.begin(surface_id, SurfaceOp.destroy);
    try b.finish(s);
}

pub fn encodeSurfaceAttach(
    b: *wire.MessageBuilder,
    surface_id: wire.ObjectId,
    buffer_id: wire.ObjectId,
    x: i32,
    y: i32,
) !void {
    const s = try b.begin(surface_id, SurfaceOp.attach);
    try b.putU32(buffer_id);
    try b.putI32(x);
    try b.putI32(y);
    try b.finish(s);
}

pub fn encodeSurfaceDamageBuffer(
    b: *wire.MessageBuilder,
    surface_id: wire.ObjectId,
    x: i32,
    y: i32,
    width: i32,
    height: i32,
) !void {
    const s = try b.begin(surface_id, SurfaceOp.damage_buffer);
    try b.putI32(x);
    try b.putI32(y);
    try b.putI32(width);
    try b.putI32(height);
    try b.finish(s);
}

pub fn encodeSurfaceCommit(b: *wire.MessageBuilder, surface_id: wire.ObjectId) !void {
    const s = try b.begin(surface_id, SurfaceOp.commit);
    try b.finish(s);
}

pub fn encodeSurfaceSetBufferScale(
    b: *wire.MessageBuilder,
    surface_id: wire.ObjectId,
    scale: i32,
) !void {
    const s = try b.begin(surface_id, SurfaceOp.set_buffer_scale);
    try b.putI32(scale);
    try b.finish(s);
}

pub fn decodeSurfaceOutputEvent(payload: []const u8) !wire.ObjectId {
    var r = wire.MessageReader.init(payload);
    return try r.readU32();
}

pub fn decodeSurfacePreferredBufferScale(payload: []const u8) !i32 {
    var r = wire.MessageReader.init(payload);
    return try r.readI32();
}

pub fn encodeXdgOutputManagerDestroy(
    b: *wire.MessageBuilder,
    mgr_id: wire.ObjectId,
) !void {
    const s = try b.begin(mgr_id, XdgOutputManagerOp.destroy);
    try b.finish(s);
}

pub fn encodeGetXdgOutput(
    b: *wire.MessageBuilder,
    mgr_id: wire.ObjectId,
    new_xdg_output_id: wire.NewId,
    output_id: wire.ObjectId,
) !void {
    const s = try b.begin(mgr_id, XdgOutputManagerOp.get_xdg_output);
    try b.putU32(new_xdg_output_id);
    try b.putU32(output_id);
    try b.finish(s);
}

pub fn encodeXdgOutputDestroy(
    b: *wire.MessageBuilder,
    xdg_output_id: wire.ObjectId,
) !void {
    const s = try b.begin(xdg_output_id, XdgOutputOp.destroy);
    try b.finish(s);
}

pub fn encodeOutputRelease(
    b: *wire.MessageBuilder,
    output_id: wire.ObjectId,
) !void {
    const s = try b.begin(output_id, OutputOp.release);
    try b.finish(s);
}

pub const OutputGeometryEvent = struct {
    x: i32,
    y: i32,
    physical_width_mm: i32,
    physical_height_mm: i32,
    subpixel: i32,
    make: []const u8,
    model: []const u8,
    transform: i32,
};

pub const OutputModeEvent = struct {
    flags: u32,
    width: i32,
    height: i32,
    refresh_mhz: i32,

    pub inline fn isCurrent(self: OutputModeEvent) bool {
        return (self.flags & OutputModeFlags.current) != 0;
    }

    pub inline fn isPreferred(self: OutputModeEvent) bool {
        return (self.flags & OutputModeFlags.preferred) != 0;
    }
};

pub const XdgOutputPosition = struct {
    x: i32,
    y: i32,
};

pub const XdgOutputSize = struct {
    width: i32,
    height: i32,
};

pub fn decodeOutputGeometry(payload: []const u8) !OutputGeometryEvent {
    var r = wire.MessageReader.init(payload);
    return .{
        .x = try r.readI32(),
        .y = try r.readI32(),
        .physical_width_mm = try r.readI32(),
        .physical_height_mm = try r.readI32(),
        .subpixel = try r.readI32(),
        .make = try r.readString(),
        .model = try r.readString(),
        .transform = try r.readI32(),
    };
}

pub fn decodeOutputMode(payload: []const u8) !OutputModeEvent {
    var r = wire.MessageReader.init(payload);
    return .{
        .flags = try r.readU32(),
        .width = try r.readI32(),
        .height = try r.readI32(),
        .refresh_mhz = try r.readI32(),
    };
}

pub fn decodeOutputScale(payload: []const u8) !i32 {
    var r = wire.MessageReader.init(payload);
    return try r.readI32();
}

pub fn decodeOutputString(payload: []const u8) ![]const u8 {
    var r = wire.MessageReader.init(payload);
    return try r.readString();
}

pub fn decodeXdgOutputPosition(payload: []const u8) !XdgOutputPosition {
    var r = wire.MessageReader.init(payload);
    return .{
        .x = try r.readI32(),
        .y = try r.readI32(),
    };
}

pub fn decodeXdgOutputSize(payload: []const u8) !XdgOutputSize {
    var r = wire.MessageReader.init(payload);
    return .{
        .width = try r.readI32(),
        .height = try r.readI32(),
    };
}

pub fn decodeXdgOutputString(payload: []const u8) ![]const u8 {
    var r = wire.MessageReader.init(payload);
    return try r.readString();
}

pub fn encodeXdgPong(b: *wire.MessageBuilder, wm_base_id: wire.ObjectId, serial: u32) !void {
    const s = try b.begin(wm_base_id, XdgWmBaseOp.pong);
    try b.putU32(serial);
    try b.finish(s);
}

// Explicit DRM syncobj timelines exist so Wayland compositors and NVIDIA drivers stop passively-aggressively guessing when a frame is done like two divorced ghosts sharing a toaster.
pub fn encodeLinuxDrmSyncobjManagerDestroy(
    b: *wire.MessageBuilder,
    mgr_id: wire.ObjectId,
) !void {
    const s = try b.begin(mgr_id, LinuxDrmSyncobjManagerOp.destroy);
    try b.finish(s);
}

pub fn encodeLinuxDrmSyncobjGetSurface(
    b: *wire.MessageBuilder,
    mgr_id: wire.ObjectId,
    new_syncobj_surface_id: wire.NewId,
    surface_id: wire.ObjectId,
) !void {
    const s = try b.begin(mgr_id, LinuxDrmSyncobjManagerOp.get_surface);
    try b.putU32(new_syncobj_surface_id);
    try b.putU32(surface_id);
    try b.finish(s);
}

pub fn encodeLinuxDrmSyncobjImportTimeline(
    b: *wire.MessageBuilder,
    mgr_id: wire.ObjectId,
    new_timeline_id: wire.NewId,
    syncobj_fd: c_int,
) !void {
    const s = try b.begin(mgr_id, LinuxDrmSyncobjManagerOp.import_timeline);
    try b.putU32(new_timeline_id);
    try b.putFd(syncobj_fd);
    try b.finish(s);
}

pub fn encodeLinuxDrmSyncobjTimelineDestroy(
    b: *wire.MessageBuilder,
    timeline_id: wire.ObjectId,
) !void {
    const s = try b.begin(timeline_id, LinuxDrmSyncobjTimelineOp.destroy);
    try b.finish(s);
}

pub fn encodeLinuxDrmSyncobjSurfaceDestroy(
    b: *wire.MessageBuilder,
    syncobj_surface_id: wire.ObjectId,
) !void {
    const s = try b.begin(syncobj_surface_id, LinuxDrmSyncobjSurfaceOp.destroy);
    try b.finish(s);
}

pub fn encodeLinuxDrmSyncobjSetAcquirePoint(
    b: *wire.MessageBuilder,
    syncobj_surface_id: wire.ObjectId,
    timeline_id: wire.ObjectId,
    point: u64,
) !void {
    const s = try b.begin(syncobj_surface_id, LinuxDrmSyncobjSurfaceOp.set_acquire_point);
    try b.putU32(timeline_id);
    try b.putU32(@truncate(point >> 32));
    try b.putU32(@truncate(point));
    try b.finish(s);
}

pub fn encodeLinuxDrmSyncobjSetReleasePoint(
    b: *wire.MessageBuilder,
    syncobj_surface_id: wire.ObjectId,
    timeline_id: wire.ObjectId,
    point: u64,
) !void {
    const s = try b.begin(syncobj_surface_id, LinuxDrmSyncobjSurfaceOp.set_release_point);
    try b.putU32(timeline_id);
    try b.putU32(@truncate(point >> 32));
    try b.putU32(@truncate(point));
    try b.finish(s);
}

pub fn encodeTearingControlManagerDestroy(
    b: *wire.MessageBuilder,
    mgr_id: wire.ObjectId,
) !void {
    const s = try b.begin(mgr_id, TearingControlManagerOp.destroy);
    try b.finish(s);
}

pub fn encodeGetTearingControl(
    b: *wire.MessageBuilder,
    mgr_id: wire.ObjectId,
    new_tearing_id: wire.NewId,
    surface_id: wire.ObjectId,
) !void {
    const s = try b.begin(mgr_id, TearingControlManagerOp.get_tearing_control);
    try b.putU32(new_tearing_id);
    try b.putU32(surface_id);
    try b.finish(s);
}

pub fn encodeTearingControlSetPresentationHint(
    b: *wire.MessageBuilder,
    tearing_id: wire.ObjectId,
    hint: u32,
) !void {
    const s = try b.begin(tearing_id, TearingControlOp.set_presentation_hint);
    try b.putU32(hint);
    try b.finish(s);
}

pub fn encodeTearingControlDestroy(
    b: *wire.MessageBuilder,
    tearing_id: wire.ObjectId,
) !void {
    const s = try b.begin(tearing_id, TearingControlOp.destroy);
    try b.finish(s);
}

test "ClientState global registry tracking and request encoding" {
    const allocator = std.testing.allocator;
    var state = ClientState.init(allocator);
    defer state.deinit();

    try state.recordGlobal(1, "wl_compositor", 6);
    try state.recordGlobal(2, "wp_fractional_scale_manager_v1", 1);
    try state.recordGlobal(3, "wp_viewporter", 1);
    try state.recordGlobal(4, "zxdg_output_manager_v1", 3);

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

test "Fractional scale, viewporter, wl_output, and zxdg_output wire encoding and decoding" {
    const allocator = std.testing.allocator;
    var b = wire.MessageBuilder.init(allocator);
    defer b.deinit();

    // wp_fractional_scale_manager_v1.get_fractional_scale + wp_viewporter.get_viewport
    try encodeGetFractionalScale(&b, 10, 11, 20);
    try encodeGetViewport(&b, 12, 13, 20);
    try encodeSurfaceSetBufferScale(&b, 20, 1);
    try encodeViewportSetSource(&b, 13, wire.f64ToFixed(0.0), wire.f64ToFixed(0.0), wire.f64ToFixed(3840.0), wire.f64ToFixed(2160.0));
    try encodeViewportSetDestination(&b, 13, 2560, 1440);
    try encodeGetXdgOutput(&b, 14, 15, 30);

    // Verify wire headers and payloads sequentially
    var off: usize = 0;
    const h0: *const align(1) wire.Header = @ptrCast(&b.buf.items[off]);
    try std.testing.expectEqual(@as(u32, 10), h0.object_id);
    try std.testing.expectEqual(FractionalScaleManagerOp.get_fractional_scale, h0.opcode());
    off += h0.size();

    const h1: *const align(1) wire.Header = @ptrCast(&b.buf.items[off]);
    try std.testing.expectEqual(@as(u32, 12), h1.object_id);
    try std.testing.expectEqual(ViewporterOp.get_viewport, h1.opcode());
    off += h1.size();

    const h2: *const align(1) wire.Header = @ptrCast(&b.buf.items[off]);
    try std.testing.expectEqual(@as(u32, 20), h2.object_id);
    try std.testing.expectEqual(SurfaceOp.set_buffer_scale, h2.opcode());
    {
        var r = wire.MessageReader.init(b.buf.items[off + 8 .. off + h2.size()]);
        try std.testing.expectEqual(@as(i32, 1), try r.readI32());
    }
    off += h2.size();

    const h3: *const align(1) wire.Header = @ptrCast(&b.buf.items[off]);
    try std.testing.expectEqual(@as(u32, 13), h3.object_id);
    try std.testing.expectEqual(ViewportOp.set_source, h3.opcode());
    off += h3.size();

    const h4: *const align(1) wire.Header = @ptrCast(&b.buf.items[off]);
    try std.testing.expectEqual(@as(u32, 13), h4.object_id);
    try std.testing.expectEqual(ViewportOp.set_destination, h4.opcode());
    {
        var r = wire.MessageReader.init(b.buf.items[off + 8 .. off + h4.size()]);
        try std.testing.expectEqual(@as(i32, 2560), try r.readI32());
        try std.testing.expectEqual(@as(i32, 1440), try r.readI32());
    }
    off += h4.size();

    const h5: *const align(1) wire.Header = @ptrCast(&b.buf.items[off]);
    try std.testing.expectEqual(@as(u32, 14), h5.object_id);
    try std.testing.expectEqual(XdgOutputManagerOp.get_xdg_output, h5.opcode());
    off += h5.size();
    try std.testing.expectEqual(b.buf.items.len, off);

    // Decode wp_fractional_scale_v1.preferred_scale(180)
    b.reset();
    try b.putU32(180);
    try std.testing.expectEqual(@as(u32, 180), try decodePreferredScale(b.buf.items));

    // Decode wl_output.mode (3840x2160 @ 144Hz current)
    b.reset();
    try b.putU32(OutputModeFlags.current | OutputModeFlags.preferred);
    try b.putI32(3840);
    try b.putI32(2160);
    try b.putI32(144000);
    const mode = try decodeOutputMode(b.buf.items);
    try std.testing.expect(mode.isCurrent());
    try std.testing.expectEqual(@as(i32, 3840), mode.width);
    try std.testing.expectEqual(@as(i32, 2160), mode.height);
    try std.testing.expectEqual(@as(i32, 144000), mode.refresh_mhz);

    // Decode wl_output.geometry
    b.reset();
    try b.putI32(0);
    try b.putI32(0);
    try b.putI32(600);
    try b.putI32(340);
    try b.putI32(0);
    try b.putString("LG");
    try b.putString("UltraGear 4K");
    try b.putI32(OutputTransform.normal);
    const geom = try decodeOutputGeometry(b.buf.items);
    try std.testing.expectEqualStrings("LG", geom.make);
    try std.testing.expectEqualStrings("UltraGear 4K", geom.model);
    try std.testing.expectEqual(OutputTransform.normal, geom.transform);

    // Decode zxdg_output_v1.logical_position & logical_size
    b.reset();
    try b.putI32(2560);
    try b.putI32(0);
    const pos = try decodeXdgOutputPosition(b.buf.items);
    try std.testing.expectEqual(@as(i32, 2560), pos.x);
    try std.testing.expectEqual(@as(i32, 0), pos.y);

    b.reset();
    try b.putI32(2560);
    try b.putI32(1440);
    const sz = try decodeXdgOutputSize(b.buf.items);
    try std.testing.expectEqual(@as(i32, 2560), sz.width);
    try std.testing.expectEqual(@as(i32, 1440), sz.height);
}

test "wp_linux_drm_syncobj_manager_v1 and wp_tearing_control_manager_v1 wire encoding" {
    const allocator = std.testing.allocator;
    var b = wire.MessageBuilder.init(allocator);
    defer b.deinit();

    const sync_mgr_id: wire.ObjectId = 40;
    const sync_surf_id: wire.NewId = 41;
    const timeline_id: wire.NewId = 42;
    const surface_id: wire.ObjectId = 20;
    const tear_mgr_id: wire.ObjectId = 50;
    const tear_ctrl_id: wire.NewId = 51;

    try encodeLinuxDrmSyncobjGetSurface(&b, sync_mgr_id, sync_surf_id, surface_id);
    try encodeLinuxDrmSyncobjImportTimeline(&b, sync_mgr_id, timeline_id, 17);
    try encodeLinuxDrmSyncobjSetAcquirePoint(&b, sync_surf_id, timeline_id, 0x0000_0002_0000_000A);
    try encodeLinuxDrmSyncobjSetReleasePoint(&b, sync_surf_id, timeline_id, 0x0000_0002_0000_000B);
    try encodeLinuxDrmSyncobjTimelineDestroy(&b, timeline_id);
    try encodeLinuxDrmSyncobjSurfaceDestroy(&b, sync_surf_id);
    try encodeLinuxDrmSyncobjManagerDestroy(&b, sync_mgr_id);

    try encodeGetTearingControl(&b, tear_mgr_id, tear_ctrl_id, surface_id);
    try encodeTearingControlSetPresentationHint(&b, tear_ctrl_id, TearingPresentationHint.@"async");
    try encodeTearingControlDestroy(&b, tear_ctrl_id);
    try encodeTearingControlManagerDestroy(&b, tear_mgr_id);

    // Verify SCM_RIGHTS fd recorded for import_timeline
    try std.testing.expectEqual(@as(usize, 1), b.fds.items.len);
    try std.testing.expectEqual(@as(c_int, 17), b.fds.items[0]);

    var off: usize = 0;

    // 1. get_surface
    const h0: *const align(1) wire.Header = @ptrCast(&b.buf.items[off]);
    try std.testing.expectEqual(sync_mgr_id, h0.object_id);
    try std.testing.expectEqual(LinuxDrmSyncobjManagerOp.get_surface, h0.opcode());
    {
        var r = wire.MessageReader.init(b.buf.items[off + 8 .. off + h0.size()]);
        try std.testing.expectEqual(sync_surf_id, try r.readU32());
        try std.testing.expectEqual(surface_id, try r.readU32());
    }
    off += h0.size();

    // 2. import_timeline
    const h1: *const align(1) wire.Header = @ptrCast(&b.buf.items[off]);
    try std.testing.expectEqual(sync_mgr_id, h1.object_id);
    try std.testing.expectEqual(LinuxDrmSyncobjManagerOp.import_timeline, h1.opcode());
    {
        var r = wire.MessageReader.init(b.buf.items[off + 8 .. off + h1.size()]);
        try std.testing.expectEqual(timeline_id, try r.readU32());
    }
    off += h1.size();

    // 3. set_acquire_point (timeline, point_hi, point_lo)
    const h2: *const align(1) wire.Header = @ptrCast(&b.buf.items[off]);
    try std.testing.expectEqual(sync_surf_id, h2.object_id);
    try std.testing.expectEqual(LinuxDrmSyncobjSurfaceOp.set_acquire_point, h2.opcode());
    {
        var r = wire.MessageReader.init(b.buf.items[off + 8 .. off + h2.size()]);
        try std.testing.expectEqual(timeline_id, try r.readU32());
        try std.testing.expectEqual(@as(u32, 2), try r.readU32());
        try std.testing.expectEqual(@as(u32, 0xA), try r.readU32());
    }
    off += h2.size();

    // 4. set_release_point
    const h3: *const align(1) wire.Header = @ptrCast(&b.buf.items[off]);
    try std.testing.expectEqual(sync_surf_id, h3.object_id);
    try std.testing.expectEqual(LinuxDrmSyncobjSurfaceOp.set_release_point, h3.opcode());
    {
        var r = wire.MessageReader.init(b.buf.items[off + 8 .. off + h3.size()]);
        try std.testing.expectEqual(timeline_id, try r.readU32());
        try std.testing.expectEqual(@as(u32, 2), try r.readU32());
        try std.testing.expectEqual(@as(u32, 0xB), try r.readU32());
    }
    off += h3.size();

    // 5..7. destroy timeline, surface, manager
    const h4: *const align(1) wire.Header = @ptrCast(&b.buf.items[off]);
    try std.testing.expectEqual(LinuxDrmSyncobjTimelineOp.destroy, h4.opcode());
    off += h4.size();
    const h5: *const align(1) wire.Header = @ptrCast(&b.buf.items[off]);
    try std.testing.expectEqual(LinuxDrmSyncobjSurfaceOp.destroy, h5.opcode());
    off += h5.size();
    const h6: *const align(1) wire.Header = @ptrCast(&b.buf.items[off]);
    try std.testing.expectEqual(LinuxDrmSyncobjManagerOp.destroy, h6.opcode());
    off += h6.size();

    // 8. get_tearing_control
    const h7: *const align(1) wire.Header = @ptrCast(&b.buf.items[off]);
    try std.testing.expectEqual(tear_mgr_id, h7.object_id);
    try std.testing.expectEqual(TearingControlManagerOp.get_tearing_control, h7.opcode());
    {
        var r = wire.MessageReader.init(b.buf.items[off + 8 .. off + h7.size()]);
        try std.testing.expectEqual(tear_ctrl_id, try r.readU32());
        try std.testing.expectEqual(surface_id, try r.readU32());
    }
    off += h7.size();

    // 9. set_presentation_hint(async)
    const h8: *const align(1) wire.Header = @ptrCast(&b.buf.items[off]);
    try std.testing.expectEqual(tear_ctrl_id, h8.object_id);
    try std.testing.expectEqual(TearingControlOp.set_presentation_hint, h8.opcode());
    {
        var r = wire.MessageReader.init(b.buf.items[off + 8 .. off + h8.size()]);
        try std.testing.expectEqual(TearingPresentationHint.@"async", try r.readU32());
    }
    off += h8.size();

    // 10..11. destroy tearing control & manager
    const h9: *const align(1) wire.Header = @ptrCast(&b.buf.items[off]);
    try std.testing.expectEqual(TearingControlOp.destroy, h9.opcode());
    off += h9.size();
    const h10: *const align(1) wire.Header = @ptrCast(&b.buf.items[off]);
    try std.testing.expectEqual(TearingControlManagerOp.destroy, h10.opcode());
    off += h10.size();

    try std.testing.expectEqual(b.buf.items.len, off);
}
