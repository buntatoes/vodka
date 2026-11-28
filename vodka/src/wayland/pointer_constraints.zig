// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 3: Wayland zwp_pointer_constraints_v1 (locked & confined pointer) and
// zwp_relative_pointer_v1 (raw unaccelerated mouse deltas for FPS games)
// wire protocol encoders, event decoders, and state machine.

const std = @import("std");
const wire = @import("wire.zig");
const protocol = @import("protocol.zig");
const display = @import("display.zig");

pub const PointerConstraintsOp = struct {
    pub const destroy: u16 = 0;
    pub const lock_pointer: u16 = 1;
    pub const confine_pointer: u16 = 2;
};

pub const ConstraintLifetime = enum(u32) {
    oneshot = 1,
    persistent = 2,
};

pub const LockedPointerOp = struct {
    pub const destroy: u16 = 0;
    pub const set_cursor_position_hint: u16 = 1;
    pub const set_region: u16 = 2;
};

pub const LockedPointerEvent = struct {
    pub const locked: u16 = 0;
    pub const unlocked: u16 = 1;
};

pub const ConfinedPointerOp = struct {
    pub const destroy: u16 = 0;
    pub const set_region: u16 = 1;
};

pub const ConfinedPointerEvent = struct {
    pub const confined: u16 = 0;
    pub const unconfined: u16 = 1;
};

pub const RelativePointerManagerOp = struct {
    pub const destroy: u16 = 0;
    pub const get_relative_pointer: u16 = 1;
};

pub const RelativePointerOp = struct {
    pub const destroy: u16 = 0;
};

pub const RelativePointerEvent = struct {
    pub const relative_motion: u16 = 0;
};

pub const ConstraintMode = enum(u8) {
    none = 0,
    locked = 1,
    confined = 2,
};

pub const RelativeMotionEvent = struct {
    timestamp_us: u64,
    dx: f64,
    dy: f64,
    dx_unaccel: f64,
    dy_unaccel: f64,
};

pub fn decodeRelativeMotion(payload: []const u8) !RelativeMotionEvent {
    var r = wire.MessageReader.init(payload);
    const utime_hi = try r.readU32();
    const utime_lo = try r.readU32();
    const dx = try r.readFixed();
    const dy = try r.readFixed();
    const dx_unaccel = try r.readFixed();
    const dy_unaccel = try r.readFixed();
    return .{
        .timestamp_us = (@as(u64, utime_hi) << 32) | @as(u64, utime_lo),
        .dx = wire.fixedToF64(dx),
        .dy = wire.fixedToF64(dy),
        .dx_unaccel = wire.fixedToF64(dx_unaccel),
        .dy_unaccel = wire.fixedToF64(dy_unaccel),
    };
}

pub const PointerConstraintState = struct {
    constraints_mgr_id: wire.ObjectId = 0,
    relative_mgr_id: wire.ObjectId = 0,
    wl_pointer_id: wire.ObjectId = 0,

    relative_pointer_id: wire.ObjectId = 0,
    constraint_obj_id: wire.ObjectId = 0,
    target_surface_id: wire.ObjectId = 0,
    mode: ConstraintMode = .none,
    active: bool = false,
    confine_rect: ?display.Rect = null,

    // Sub-pixel raw delta accumulators (unaccelerated)
    raw_accum_x: f64 = 0,
    raw_accum_y: f64 = 0,
    last_timestamp_us: u64 = 0,

    pub fn encodeBindRelativePointer(
        self: *PointerConstraintState,
        state: *protocol.ClientState,
        b: *wire.MessageBuilder,
    ) !wire.ObjectId {
        if (self.relative_mgr_id == 0 or self.wl_pointer_id == 0) return error.MissingGlobals;
        if (self.relative_pointer_id != 0) return self.relative_pointer_id;

        const id = state.allocId();
        const s = try b.begin(self.relative_mgr_id, RelativePointerManagerOp.get_relative_pointer);
        try b.putU32(id);
        try b.putU32(self.wl_pointer_id);
        try b.finish(s);
        self.relative_pointer_id = id;
        return id;
    }

    pub fn encodeLockPointer(
        self: *PointerConstraintState,
        state: *protocol.ClientState,
        b: *wire.MessageBuilder,
        surface_id: wire.ObjectId,
        region_id: wire.ObjectId,
        lifetime: ConstraintLifetime,
    ) !wire.ObjectId {
        if (self.constraints_mgr_id == 0 or self.wl_pointer_id == 0) return error.MissingGlobals;
        if (self.constraint_obj_id != 0) {
            try self.encodeReleaseConstraint(b);
        }

        const lock_id = state.allocId();
        const s = try b.begin(self.constraints_mgr_id, PointerConstraintsOp.lock_pointer);
        try b.putU32(lock_id);
        try b.putU32(surface_id);
        try b.putU32(self.wl_pointer_id);
        try b.putU32(region_id);
        try b.putU32(@intFromEnum(lifetime));
        try b.finish(s);

        self.constraint_obj_id = lock_id;
        self.target_surface_id = surface_id;
        self.mode = .locked;
        self.active = false;
        self.confine_rect = null;
        return lock_id;
    }

    pub fn encodeConfinePointer(
        self: *PointerConstraintState,
        state: *protocol.ClientState,
        b: *wire.MessageBuilder,
        surface_id: wire.ObjectId,
        region_id: wire.ObjectId,
        rect: ?display.Rect,
        lifetime: ConstraintLifetime,
    ) !wire.ObjectId {
        if (self.constraints_mgr_id == 0 or self.wl_pointer_id == 0) return error.MissingGlobals;
        if (self.constraint_obj_id != 0) {
            try self.encodeReleaseConstraint(b);
        }

        const conf_id = state.allocId();
        const s = try b.begin(self.constraints_mgr_id, PointerConstraintsOp.confine_pointer);
        try b.putU32(conf_id);
        try b.putU32(surface_id);
        try b.putU32(self.wl_pointer_id);
        try b.putU32(region_id);
        try b.putU32(@intFromEnum(lifetime));
        try b.finish(s);

        self.constraint_obj_id = conf_id;
        self.target_surface_id = surface_id;
        self.mode = .confined;
        self.active = false;
        self.confine_rect = rect;
        return conf_id;
    }

    pub fn encodeSetCursorPositionHint(self: *const PointerConstraintState, b: *wire.MessageBuilder, x: f64, y: f64) !void {
        if (self.mode != .locked or self.constraint_obj_id == 0) return error.NotLocked;
        const s = try b.begin(self.constraint_obj_id, LockedPointerOp.set_cursor_position_hint);
        try b.putFixed(wire.f64ToFixed(x));
        try b.putFixed(wire.f64ToFixed(y));
        try b.finish(s);
    }

    pub fn encodeReleaseConstraint(self: *PointerConstraintState, b: *wire.MessageBuilder) !void {
        if (self.constraint_obj_id == 0) return;
        const op: u16 = switch (self.mode) {
            .locked => LockedPointerOp.destroy,
            .confined => ConfinedPointerOp.destroy,
            .none => return,
        };
        const s = try b.begin(self.constraint_obj_id, op);
        try b.finish(s);
        self.constraint_obj_id = 0;
        self.target_surface_id = 0;
        self.mode = .none;
        self.active = false;
        self.confine_rect = null;
    }

    pub fn onConstraintEvent(self: *PointerConstraintState, object_id: wire.ObjectId, opcode: u16) bool {
        if (object_id != self.constraint_obj_id or object_id == 0) return false;
        switch (self.mode) {
            .locked => {
                if (opcode == LockedPointerEvent.locked) {
                    self.active = true;
                    return true;
                } else if (opcode == LockedPointerEvent.unlocked) {
                    self.active = false;
                    return true;
                }
            },
            .confined => {
                if (opcode == ConfinedPointerEvent.confined) {
                    self.active = true;
                    return true;
                } else if (opcode == ConfinedPointerEvent.unconfined) {
                    self.active = false;
                    return true;
                }
            },
            .none => {},
        }
        return false;
    }

    /// Consume a zwp_relative_pointer_v1.relative_motion event and emit integer Win32 RAWMOUSE deltas
    /// while preserving sub-pixel fractional remainder for smooth high-DPI aiming.
    pub fn consumeRelativeMotion(self: *PointerConstraintState, ev: RelativeMotionEvent) struct { dx: i32, dy: i32 } {
        self.last_timestamp_us = ev.timestamp_us;
        self.raw_accum_x += ev.dx_unaccel;
        self.raw_accum_y += ev.dy_unaccel;
        const ix: i32 = @intFromFloat(@trunc(self.raw_accum_x));
        const iy: i32 = @intFromFloat(@trunc(self.raw_accum_y));
        self.raw_accum_x -= @floatFromInt(ix);
        self.raw_accum_y -= @floatFromInt(iy);
        return .{ .dx = ix, .dy = iy };
    }
};

test "PointerConstraintState lock/confine encoding, events, and raw relative motion decoding" {
    const allocator = std.testing.allocator;
    var state = protocol.ClientState.init(allocator);
    defer state.deinit();

    var pc = PointerConstraintState{
        .constraints_mgr_id = state.allocId(),
        .relative_mgr_id = state.allocId(),
        .wl_pointer_id = state.allocId(),
    };
    const surf_id = state.allocId();

    var b = wire.MessageBuilder.init(allocator);
    defer b.deinit();

    const rel_id = try pc.encodeBindRelativePointer(&state, &b);
    try std.testing.expect(rel_id != 0);

    const lock_id = try pc.encodeLockPointer(&state, &b, surf_id, 0, .persistent);
    try std.testing.expectEqual(ConstraintMode.locked, pc.mode);
    try std.testing.expect(!pc.active);
    try std.testing.expect(pc.onConstraintEvent(lock_id, LockedPointerEvent.locked));
    try std.testing.expect(pc.active);

    try pc.encodeSetCursorPositionHint(&b, 640.0, 360.0);

    // Switching to confined automatically encodes destroy on the previous lock
    const conf_id = try pc.encodeConfinePointer(&state, &b, surf_id, 0, .{ .x = 0, .y = 0, .width = 1280, .height = 720 }, .oneshot);
    try std.testing.expectEqual(ConstraintMode.confined, pc.mode);
    try std.testing.expect(pc.onConstraintEvent(conf_id, ConfinedPointerEvent.confined));
    try std.testing.expect(pc.active);

    // Encode and decode a relative_motion event payload
    var ev_b = wire.MessageBuilder.init(allocator);
    defer ev_b.deinit();
    try ev_b.putU32(0x0000_0001); // utime_hi
    try ev_b.putU32(0x0000_0020); // utime_lo
    try ev_b.putFixed(wire.f64ToFixed(1.5));
    try ev_b.putFixed(wire.f64ToFixed(-2.25));
    try ev_b.putFixed(wire.f64ToFixed(1.75));
    try ev_b.putFixed(wire.f64ToFixed(-2.5));

    const ev = try decodeRelativeMotion(ev_b.buf.items);
    try std.testing.expectEqual(@as(u64, 0x0000_0001_0000_0020), ev.timestamp_us);
    try std.testing.expectApproxEqAbs(@as(f64, 1.75), ev.dx_unaccel, 0.01);

    const d1 = pc.consumeRelativeMotion(ev);
    try std.testing.expectEqual(@as(i32, 1), d1.dx);
    try std.testing.expectEqual(@as(i32, -2), d1.dy);
    const d2 = pc.consumeRelativeMotion(ev);
    try std.testing.expectEqual(@as(i32, 2), d2.dx); // 0.75 + 1.75 = 2.5 -> 2
    try std.testing.expectEqual(@as(i32, -3), d2.dy); // -0.5 + -2.5 = -3.0 -> -3

    try pc.encodeReleaseConstraint(&b);
    try std.testing.expectEqual(ConstraintMode.none, pc.mode);
}
