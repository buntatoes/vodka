// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 3: Double/triple-buffered Wayland wl_shm swap-buffer pool with
// damage-rect accumulation, wl_buffer.release tracking, resize handling,
// and zero-tear frame presentation encoding.
// Ordis has triple-buffered the Orbiter viewport — everything is in OR-DER, Operator.

const std = @import("std");
const wire = @import("wire.zig");
const protocol = @import("protocol.zig");
const display = @import("display.zig");
const shm = @import("shm.zig");

pub const MAX_SWAP_BUFFERS: usize = 3;
pub const MAX_DAMAGE_RECTS: usize = 16;

pub const BufferOp = struct {
    pub const destroy: u16 = 0;
};

pub const BufferEvent = struct {
    pub const release: u16 = 0;
};

pub const DamageTracker = struct {
    rects: [MAX_DAMAGE_RECTS]display.Rect = undefined,
    count: usize = 0,
    full_damage: bool = false,

    pub fn addRect(self: *DamageTracker, rect: display.Rect) void {
        if (rect.width <= 0 or rect.height <= 0) return;
        if (self.full_damage) return;

        // Try to merge with an overlapping/identical existing rect
        for (self.rects[0..self.count]) |*r| {
            if (rectsOverlapOrTouch(r.*, rect)) {
                r.* = unionRect(r.*, rect);
                return;
            }
        }

        if (self.count < MAX_DAMAGE_RECTS) {
            self.rects[self.count] = rect;
            self.count += 1;
        } else {
            // Collapse all tracked rects into a single bounding rect
            var merged = self.rects[0];
            for (self.rects[1..self.count]) |r| merged = unionRect(merged, r);
            merged = unionRect(merged, rect);
            self.rects[0] = merged;
            self.count = 1;
        }
    }

    pub fn markFull(self: *DamageTracker) void {
        self.full_damage = true;
        self.count = 0;
    }

    pub fn reset(self: *DamageTracker) void {
        self.count = 0;
        self.full_damage = false;
    }

    pub fn isEmpty(self: *const DamageTracker) bool {
        return !self.full_damage and self.count == 0;
    }
};

fn rectsOverlapOrTouch(a: display.Rect, b: display.Rect) bool {
    const a_r = a.x + a.width;
    const a_b = a.y + a.height;
    const b_r = b.x + b.width;
    const b_b = b.y + b.height;
    return a.x <= b_r and b.x <= a_r and a.y <= b_b and b.y <= a_b;
}

fn unionRect(a: display.Rect, b: display.Rect) display.Rect {
    const x1 = @min(a.x, b.x);
    const y1 = @min(a.y, b.y);
    const x2 = @max(a.x + a.width, b.x + b.width);
    const y2 = @max(a.y + a.height, b.y + b.height);
    return .{ .x = x1, .y = y1, .width = x2 - x1, .height = y2 - y1 };
}

pub const SwapSlot = struct {
    shm_buf: shm.ShmBuffer,
    wl_buffer_id: wire.ObjectId = 0,
    busy: bool = false, // true while compositor owns the buffer (until wl_buffer.release)
    age: u32 = 0,
    pixel_format: u32 = protocol.ShmFormat.argb8888,

    pub fn deinit(self: *SwapSlot) void {
        self.shm_buf.deinit();
    }
};

pub const SurfacePool = struct {
    allocator: std.mem.Allocator,
    buffer_count: usize,
    width: u32 = 0,
    height: u32 = 0,
    pixel_format: u32 = protocol.ShmFormat.argb8888,
    slots: [MAX_SWAP_BUFFERS]?SwapSlot = .{ null, null, null },
    damage: DamageTracker = .{},
    frame_number: u64 = 0,
    last_presented_slot: ?usize = null,

    pub fn init(allocator: std.mem.Allocator, buffer_count: usize, pixel_format: u32) !SurfacePool {
        if (buffer_count < 2 or buffer_count > MAX_SWAP_BUFFERS) return error.InvalidBufferCount;
        return .{
            .allocator = allocator,
            .buffer_count = buffer_count,
            .pixel_format = pixel_format,
        };
    }

    pub fn deinit(self: *SurfacePool) void {
        for (&self.slots) |*maybe_slot| {
            if (maybe_slot.*) |*slot| {
                slot.deinit();
                maybe_slot.* = null;
            }
        }
    }

    /// Resize or lazily initialize all swap slots to `(width, height)`, destroying old wl_buffers if needed.
    pub fn ensureSize(
        self: *SurfacePool,
        state: *protocol.ClientState,
        b: *wire.MessageBuilder,
        width: u32,
        height: u32,
    ) !void {
        if (width == 0 or height == 0) return error.InvalidDimensions;
        if (self.width == width and self.height == height and self.slots[0] != null) return;

        // Destroy existing buffers on resize
        for (0..self.buffer_count) |i| {
            if (self.slots[i]) |*slot| {
                if (slot.wl_buffer_id != 0) {
                    const s = try b.begin(slot.wl_buffer_id, BufferOp.destroy);
                    try b.finish(s);
                }
                slot.deinit();
                self.slots[i] = null;
            }
        }

        if (state.shm_id == 0) return error.MissingGlobals;

        for (0..self.buffer_count) |i| {
            var shm_buf = try shm.ShmBuffer.create(width, height);
            errdefer shm_buf.deinit();

            const pool_id = state.allocId();
            {
                const s = try b.begin(state.shm_id, protocol.ShmOp.create_pool);
                try b.putU32(pool_id);
                try b.putFd(shm_buf.fd);
                try b.putI32(@intCast(shm_buf.byte_len));
                try b.finish(s);
            }

            const buf_id = state.allocId();
            {
                const s = try b.begin(pool_id, protocol.ShmPoolOp.create_buffer);
                try b.putU32(buf_id);
                try b.putI32(0);
                try b.putI32(@intCast(width));
                try b.putI32(@intCast(height));
                try b.putI32(@intCast(shm_buf.stride));
                try b.putU32(self.pixel_format);
                try b.finish(s);
            }

            {
                const s = try b.begin(pool_id, protocol.ShmPoolOp.destroy);
                try b.finish(s);
            }

            self.slots[i] = .{
                .shm_buf = shm_buf,
                .wl_buffer_id = buf_id,
                .busy = false,
                .age = 0,
                .pixel_format = self.pixel_format,
            };
        }

        self.width = width;
        self.height = height;
        self.last_presented_slot = null;
        self.damage.markFull();
    }

    /// Acquire a free (non-busy) back-buffer slot index for CPU rendering.
    pub fn acquireBackBuffer(self: *SurfacePool) ?usize {
        var best: ?usize = null;
        for (0..self.buffer_count) |i| {
            const slot = self.slots[i] orelse continue;
            if (slot.busy) continue;
            // Prefer the most recently used free slot (lowest non-zero age) for cache warmth
            if (best == null) {
                best = i;
            } else {
                const bslot = self.slots[best.?].?;
                if (slot.age > 0 and (bslot.age == 0 or slot.age < bslot.age)) {
                    best = i;
                }
            }
        }
        return best;
    }

    pub fn slotBuffer(self: *SurfacePool, slot_idx: usize) ?*shm.ShmBuffer {
        if (slot_idx >= self.buffer_count) return null;
        if (self.slots[slot_idx]) |*slot| return &slot.shm_buf;
        return null;
    }

    pub fn addDamage(self: *SurfacePool, rect: display.Rect) void {
        self.damage.addRect(rect);
    }

    /// Encode wl_surface.attach + wl_surface.damage_buffer(s) + wl_surface.commit for `slot_idx`.
    pub fn encodePresent(
        self: *SurfacePool,
        b: *wire.MessageBuilder,
        surface_id: wire.ObjectId,
        slot_idx: usize,
    ) !void {
        if (surface_id == 0 or slot_idx >= self.buffer_count) return error.InvalidSlot;
        const slot = &(self.slots[slot_idx] orelse return error.InvalidSlot);
        if (slot.busy) return error.BufferBusy;

        {
            const s = try b.begin(surface_id, protocol.SurfaceOp.attach);
            try b.putU32(slot.wl_buffer_id);
            try b.putI32(0);
            try b.putI32(0);
            try b.finish(s);
        }

        if (self.damage.full_damage or self.damage.isEmpty()) {
            const s = try b.begin(surface_id, protocol.SurfaceOp.damage_buffer);
            try b.putI32(0);
            try b.putI32(0);
            try b.putI32(@intCast(self.width));
            try b.putI32(@intCast(self.height));
            try b.finish(s);
        } else {
            for (self.damage.rects[0..self.damage.count]) |r| {
                const s = try b.begin(surface_id, protocol.SurfaceOp.damage_buffer);
                try b.putI32(r.x);
                try b.putI32(r.y);
                try b.putI32(r.width);
                try b.putI32(r.height);
                try b.finish(s);
            }
        }

        {
            const s = try b.begin(surface_id, protocol.SurfaceOp.commit);
            try b.finish(s);
        }

        // Advance buffer ages and mark presented slot busy until wl_buffer.release
        for (0..self.buffer_count) |i| {
            if (self.slots[i]) |*sl| {
                if (i == slot_idx) {
                    sl.busy = true;
                    sl.age = 1;
                } else if (sl.age > 0) {
                    sl.age += 1;
                }
            }
        }
        self.damage.reset();
        self.frame_number += 1;
        self.last_presented_slot = slot_idx;
    }

    /// Process a compositor wl_buffer.release event by wl_buffer object ID.
    pub fn onBufferRelease(self: *SurfacePool, wl_buffer_id: wire.ObjectId) bool {
        for (0..self.buffer_count) |i| {
            if (self.slots[i]) |*slot| {
                if (slot.wl_buffer_id == wl_buffer_id) {
                    slot.busy = false;
                    return true;
                }
            }
        }
        return false;
    }

    pub fn busyCount(self: *const SurfacePool) usize {
        var n: usize = 0;
        for (0..self.buffer_count) |i| {
            if (self.slots[i]) |slot| {
                if (slot.busy) n += 1;
            }
        }
        return n;
    }
};

test "SurfacePool triple-buffering, damage accumulation, release tracking, and resize" {
    const allocator = std.testing.allocator;
    var state = protocol.ClientState.init(allocator);
    defer state.deinit();
    state.shm_id = state.allocId();
    const surface_id = state.allocId();

    var pool = try SurfacePool.init(allocator, 3, protocol.ShmFormat.xrgb8888);
    defer pool.deinit();

    var b = wire.MessageBuilder.init(allocator);
    defer b.deinit();

    try pool.ensureSize(&state, &b, 64, 64);
    try std.testing.expectEqual(@as(usize, 3), b.fds.items.len);
    try std.testing.expectEqual(@as(usize, 0), pool.busyCount());

    // Frame 1 on slot 0
    const s0 = pool.acquireBackBuffer().?;
    pool.slotBuffer(s0).?.fillArgb(0xff112233);
    b.reset();
    try pool.encodePresent(&b, surface_id, s0);
    try std.testing.expectEqual(@as(usize, 1), pool.busyCount());

    // Frame 2 on slot 1 with merged damage rects
    const s1 = pool.acquireBackBuffer().?;
    try std.testing.expect(s1 != s0);
    pool.addDamage(.{ .x = 0, .y = 0, .width = 16, .height = 16 });
    pool.addDamage(.{ .x = 16, .y = 0, .width = 16, .height = 16 }); // touches first -> merges to 32x16
    try std.testing.expectEqual(@as(usize, 1), pool.damage.count);
    try std.testing.expectEqual(@as(i32, 32), pool.damage.rects[0].width);
    try pool.encodePresent(&b, surface_id, s1);

    // Frame 3 on slot 2 -> all 3 buffers busy
    const s2 = pool.acquireBackBuffer().?;
    try pool.encodePresent(&b, surface_id, s2);
    try std.testing.expectEqual(@as(usize, 3), pool.busyCount());
    try std.testing.expect(pool.acquireBackBuffer() == null);

    // Compositor releases slot 0 -> available again
    const buf0_id = pool.slots[s0].?.wl_buffer_id;
    try std.testing.expect(pool.onBufferRelease(buf0_id));
    try std.testing.expectEqual(@as(?usize, s0), pool.acquireBackBuffer());

    // Resize rebuilds all 3 buffers cleanly
    b.reset();
    try pool.ensureSize(&state, &b, 128, 96);
    try std.testing.expectEqual(@as(u32, 128), pool.width);
    try std.testing.expectEqual(@as(u32, 96), pool.height);
    try std.testing.expectEqual(@as(usize, 0), pool.busyCount());
}
