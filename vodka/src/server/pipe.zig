// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka NT Named Pipe server/client engine: byte-stream and message-framed modes,
// full-duplex ring buffers, connect/disconnect/peek/transact state machine, and
// max-instance enforcement.
// Liquid Morkite pipelines laid straight — Rock and Stone!

const std = @import("std");
const obj_mod = @import("object.zig");

pub const PipeMode = enum(u8) {
    byte = 0,
    message = 1,
};

pub const PipeDirection = enum(u8) {
    inbound = 0, // client -> server only
    outbound = 1, // server -> client only
    duplex = 2, // bidirectional
};

pub const PipeState = enum(u8) {
    listening = 0,
    connected = 1,
    closing = 2,
    disconnected = 3,
};

pub const UNLIMITED_INSTANCES: u32 = 255;

pub const PipeError = error{
    PipeNotFound,
    MaxInstancesReached,
    InvalidState,
    BrokenPipe,
    BufferFull,
    BufferEmpty,
    MoreData,
    AccessDenied,
    InvalidParameter,
    OutOfMemory,
};

/// Fixed-capacity byte ring buffer with optional message-boundary queue.
pub const PipeBuffer = struct {
    allocator: std.mem.Allocator,
    data: []u8,
    head: usize = 0,
    tail: usize = 0,
    len: usize = 0,
    msg_sizes: std.ArrayList(usize) = .empty,

    pub fn init(allocator: std.mem.Allocator, buf_capacity: usize) !PipeBuffer {
        const cap = @max(buf_capacity, 64);
        const buf = try allocator.alloc(u8, cap);
        return .{
            .allocator = allocator,
            .data = buf,
        };
    }

    pub fn deinit(self: *PipeBuffer) void {
        self.allocator.free(self.data);
        self.msg_sizes.deinit(self.allocator);
    }

    pub fn capacity(self: *const PipeBuffer) usize {
        return self.data.len;
    }

    pub fn availableWrite(self: *const PipeBuffer) usize {
        return self.data.len - self.len;
    }

    pub fn clear(self: *PipeBuffer) void {
        self.head = 0;
        self.tail = 0;
        self.len = 0;
        self.msg_sizes.clearRetainingCapacity();
    }

    pub fn writeBytes(self: *PipeBuffer, src: []const u8, record_message: bool) PipeError!usize {
        if (src.len == 0) {
            if (record_message) try self.msg_sizes.append(self.allocator, 0);
            return 0;
        }
        if (record_message) {
            if (src.len > self.availableWrite()) return error.BufferFull;
        } else {
            if (self.availableWrite() == 0) return error.BufferFull;
        }

        const to_write = @min(src.len, self.availableWrite());
        const first = @min(to_write, self.data.len - self.tail);
        @memcpy(self.data[self.tail .. self.tail + first], src[0..first]);
        if (to_write > first) {
            @memcpy(self.data[0 .. to_write - first], src[first..to_write]);
        }
        self.tail = (self.tail + to_write) % self.data.len;
        self.len += to_write;

        if (record_message) {
            try self.msg_sizes.append(self.allocator, to_write);
        }
        return to_write;
    }

    pub const PeekResult = struct {
        bytes_copied: usize,
        total_available: usize,
        bytes_left_in_message: usize,
    };

    pub fn peekBytes(self: *const PipeBuffer, dst: []u8, message_mode: bool) PeekResult {
        const msg_len = if (message_mode and self.msg_sizes.items.len > 0)
            self.msg_sizes.items[0]
        else
            self.len;

        const to_copy = @min(dst.len, @min(msg_len, self.len));
        if (to_copy > 0) {
            const first = @min(to_copy, self.data.len - self.head);
            @memcpy(dst[0..first], self.data[self.head .. self.head + first]);
            if (to_copy > first) {
                @memcpy(dst[first..to_copy], self.data[0 .. to_copy - first]);
            }
        }
        return .{
            .bytes_copied = to_copy,
            .total_available = self.len,
            .bytes_left_in_message = if (message_mode) msg_len - to_copy else 0,
        };
    }

    pub const ReadResult = struct {
        bytes_read: usize,
        more_data: bool,
    };

    pub fn readBytes(self: *PipeBuffer, dst: []u8, message_mode: bool) PipeError!ReadResult {
        if (self.len == 0 and (!message_mode or self.msg_sizes.items.len == 0)) {
            return error.BufferEmpty;
        }

        if (message_mode and self.msg_sizes.items.len > 0) {
            const msg_len = self.msg_sizes.items[0];
            const to_read = @min(dst.len, msg_len);
            if (to_read > 0) {
                const first = @min(to_read, self.data.len - self.head);
                @memcpy(dst[0..first], self.data[self.head .. self.head + first]);
                if (to_read > first) {
                    @memcpy(dst[first..to_read], self.data[0 .. to_read - first]);
                }
                self.head = (self.head + to_read) % self.data.len;
                self.len -= to_read;
            }
            if (to_read < msg_len) {
                self.msg_sizes.items[0] = msg_len - to_read;
                return .{ .bytes_read = to_read, .more_data = true };
            } else {
                _ = self.msg_sizes.orderedRemove(0);
                return .{ .bytes_read = to_read, .more_data = false };
            }
        }

        const to_read = @min(dst.len, self.len);
        const first = @min(to_read, self.data.len - self.head);
        @memcpy(dst[0..first], self.data[self.head .. self.head + first]);
        if (to_read > first) {
            @memcpy(dst[first..to_read], self.data[0 .. to_read - first]);
        }
        self.head = (self.head + to_read) % self.data.len;
        self.len -= to_read;
        return .{ .bytes_read = to_read, .more_data = false };
    }
};

pub const PipeEnd = enum(u8) {
    server = 0,
    client = 1,
};

pub const PipeInstance = struct {
    id: u32,
    state: PipeState = .listening,
    pipe_type: PipeMode,
    server_read_mode: PipeMode,
    client_read_mode: PipeMode,
    direction: PipeDirection,
    server_to_client: PipeBuffer,
    client_to_server: PipeBuffer,
    server_open: bool = true,
    client_open: bool = false,

    pub fn init(
        allocator: std.mem.Allocator,
        id: u32,
        pipe_type: PipeMode,
        direction: PipeDirection,
        out_buf_size: usize,
        in_buf_size: usize,
    ) !PipeInstance {
        var s2c = try PipeBuffer.init(allocator, out_buf_size);
        errdefer s2c.deinit();
        const c2s = try PipeBuffer.init(allocator, in_buf_size);
        return .{
            .id = id,
            .pipe_type = pipe_type,
            .server_read_mode = pipe_type,
            .client_read_mode = pipe_type,
            .direction = direction,
            .server_to_client = s2c,
            .client_to_server = c2s,
        };
    }

    pub fn deinit(self: *PipeInstance) void {
        self.server_to_client.deinit();
        self.client_to_server.deinit();
    }

    pub fn acceptClient(self: *PipeInstance) PipeError!void {
        if (self.state != .listening) return error.InvalidState;
        self.state = .connected;
        self.client_open = true;
    }

    pub fn disconnectServer(self: *PipeInstance) void {
        self.server_to_client.clear();
        self.client_to_server.clear();
        self.client_open = false;
        self.state = .disconnected;
    }

    pub fn relisten(self: *PipeInstance) PipeError!void {
        if (self.state != .disconnected and self.state != .closing) return error.InvalidState;
        self.server_to_client.clear();
        self.client_to_server.clear();
        self.client_open = false;
        self.state = .listening;
    }

    pub fn closeEnd(self: *PipeInstance, end: PipeEnd) void {
        switch (end) {
            .server => self.server_open = false,
            .client => self.client_open = false,
        }
        if (self.state == .connected) {
            self.state = .closing;
        }
    }

    pub fn write(self: *PipeInstance, sender: PipeEnd, payload: []const u8) PipeError!usize {
        if (self.state != .connected) return error.BrokenPipe;
        switch (sender) {
            .server => {
                if (self.direction == .inbound) return error.AccessDenied;
                if (!self.client_open) return error.BrokenPipe;
                return try self.server_to_client.writeBytes(payload, self.pipe_type == .message);
            },
            .client => {
                if (self.direction == .outbound) return error.AccessDenied;
                if (!self.server_open) return error.BrokenPipe;
                return try self.client_to_server.writeBytes(payload, self.pipe_type == .message);
            },
        }
    }

    pub fn read(self: *PipeInstance, reader: PipeEnd, dst: []u8) PipeError!PipeBuffer.ReadResult {
        if (self.state == .listening or self.state == .disconnected) return error.InvalidState;
        const buf = switch (reader) {
            .server => blk: {
                if (self.direction == .outbound) return error.AccessDenied;
                break :blk &self.client_to_server;
            },
            .client => blk: {
                if (self.direction == .inbound) return error.AccessDenied;
                break :blk &self.server_to_client;
            },
        };
        const msg_mode = switch (reader) {
            .server => self.server_read_mode == .message,
            .client => self.client_read_mode == .message,
        };
        if (buf.len == 0 and self.state == .closing) return error.BrokenPipe;
        return try buf.readBytes(dst, msg_mode);
    }

    pub fn peek(self: *const PipeInstance, reader: PipeEnd, dst: []u8) PipeError!PipeBuffer.PeekResult {
        if (self.state == .listening or self.state == .disconnected) return error.InvalidState;
        const buf = switch (reader) {
            .server => &self.client_to_server,
            .client => &self.server_to_client,
        };
        const msg_mode = switch (reader) {
            .server => self.server_read_mode == .message,
            .client => self.client_read_mode == .message,
        };
        return buf.peekBytes(dst, msg_mode);
    }

    /// Transact (FSCTL_PIPE_TRANSCEIVE): atomic client write followed by reading server's reply.
    pub fn transact(self: *PipeInstance, write_payload: []const u8, reply_dst: []u8) PipeError!PipeBuffer.ReadResult {
        if (self.pipe_type != .message or self.client_read_mode != .message) {
            return error.InvalidParameter;
        }
        _ = try self.write(.client, write_payload);
        return try self.read(.client, reply_dst);
    }
};

pub const NamedPipe = struct {
    allocator: std.mem.Allocator,
    name: []u16,
    pipe_type: PipeMode,
    direction: PipeDirection,
    max_instances: u32,
    out_buf_size: usize,
    in_buf_size: usize,
    next_instance_id: u32 = 1,
    instances: std.ArrayList(*PipeInstance) = .empty,

    pub fn init(
        allocator: std.mem.Allocator,
        name: []const u16,
        pipe_type: PipeMode,
        direction: PipeDirection,
        max_instances: u32,
        out_buf_size: usize,
        in_buf_size: usize,
    ) !*NamedPipe {
        if (max_instances == 0 or max_instances > UNLIMITED_INSTANCES) return error.InvalidParameter;
        const dup = try allocator.dupe(u16, name);
        errdefer allocator.free(dup);

        const np = try allocator.create(NamedPipe);
        np.* = .{
            .allocator = allocator,
            .name = dup,
            .pipe_type = pipe_type,
            .direction = direction,
            .max_instances = max_instances,
            .out_buf_size = out_buf_size,
            .in_buf_size = in_buf_size,
        };
        return np;
    }

    pub fn deinit(self: *NamedPipe) void {
        for (self.instances.items) |inst| {
            inst.deinit();
            self.allocator.destroy(inst);
        }
        self.instances.deinit(self.allocator);
        self.allocator.free(self.name);
        self.allocator.destroy(self);
    }

    pub fn createInstance(self: *NamedPipe) PipeError!*PipeInstance {
        if (self.max_instances != UNLIMITED_INSTANCES and self.instances.items.len >= self.max_instances) {
            return error.MaxInstancesReached;
        }
        const inst = try self.allocator.create(PipeInstance);
        errdefer self.allocator.destroy(inst);
        inst.* = try PipeInstance.init(
            self.allocator,
            self.next_instance_id,
            self.pipe_type,
            self.direction,
            self.out_buf_size,
            self.in_buf_size,
        );
        self.next_instance_id += 1;
        try self.instances.append(self.allocator, inst);
        return inst;
    }

    pub fn connectClient(self: *NamedPipe) PipeError!*PipeInstance {
        for (self.instances.items) |inst| {
            if (inst.state == .listening) {
                try inst.acceptClient();
                return inst;
            }
        }
        return error.InvalidState;
    }
};

pub const PipeManager = struct {
    allocator: std.mem.Allocator,
    pipes: std.ArrayList(*NamedPipe) = .empty,

    pub fn init(allocator: std.mem.Allocator) PipeManager {
        return .{ .allocator = allocator };
    }

    pub fn deinit(self: *PipeManager) void {
        for (self.pipes.items) |p| p.deinit();
        self.pipes.deinit(self.allocator);
    }

    pub fn findPipe(self: *const PipeManager, name: []const u16) ?*NamedPipe {
        for (self.pipes.items) |p| {
            if (obj_mod.utf16Eql(p.name, name, true)) return p;
        }
        return null;
    }

    pub fn createNamedPipe(
        self: *PipeManager,
        name: []const u16,
        pipe_type: PipeMode,
        direction: PipeDirection,
        max_instances: u32,
        out_buf_size: usize,
        in_buf_size: usize,
    ) PipeError!*PipeInstance {
        if (self.findPipe(name)) |existing| {
            return try existing.createInstance();
        }
        const np = try NamedPipe.init(self.allocator, name, pipe_type, direction, max_instances, out_buf_size, in_buf_size);
        errdefer np.deinit();
        const inst = try np.createInstance();
        try self.pipes.append(self.allocator, np);
        return inst;
    }

    pub fn openClientPipe(self: *PipeManager, name: []const u16) PipeError!*PipeInstance {
        const np = self.findPipe(name) orelse return error.PipeNotFound;
        return try np.connectClient();
    }
};

test "NamedPipe message mode, partial read MORE_DATA, peek, max instances, and disconnect/relisten" {
    const allocator = std.testing.allocator;
    var mgr = PipeManager.init(allocator);
    defer mgr.deinit();

    const name = try obj_mod.utf8ToUtf16Alloc(allocator, "\\\\.\\pipe\\vodka_rpc");
    defer allocator.free(name);

    const inst1 = try mgr.createNamedPipe(name, .message, .duplex, 2, 1024, 1024);
    const inst2 = try mgr.createNamedPipe(name, .message, .duplex, 2, 1024, 1024);
    _ = inst2;
    try std.testing.expectError(error.MaxInstancesReached, mgr.createNamedPipe(name, .message, .duplex, 2, 1024, 1024));

    const client = try mgr.openClientPipe(name);
    try std.testing.expectEqual(inst1, client);
    try std.testing.expectEqual(PipeState.connected, inst1.state);

    // Client writes two framed messages
    _ = try inst1.write(.client, "HelloVodka");
    _ = try inst1.write(.client, "Second");

    // Server peeks first message
    var peek_buf: [5]u8 = undefined;
    const pk = try inst1.peek(.server, &peek_buf);
    try std.testing.expectEqualStrings("Hello", peek_buf[0..pk.bytes_copied]);
    try std.testing.expectEqual(@as(usize, 16), pk.total_available);
    try std.testing.expectEqual(@as(usize, 5), pk.bytes_left_in_message);

    // Server reads first message in two chunks (MORE_DATA on first chunk)
    var rbuf: [6]u8 = undefined;
    const r1 = try inst1.read(.server, &rbuf);
    try std.testing.expect(r1.more_data);
    try std.testing.expectEqualStrings("HelloV", rbuf[0..r1.bytes_read]);

    const r2 = try inst1.read(.server, &rbuf);
    try std.testing.expect(!r2.more_data);
    try std.testing.expectEqualStrings("odka", rbuf[0..r2.bytes_read]);

    const r3 = try inst1.read(.server, &rbuf);
    try std.testing.expect(!r3.more_data);
    try std.testing.expectEqualStrings("Second", rbuf[0..r3.bytes_read]);

    // Disconnect and relisten
    inst1.disconnectServer();
    try std.testing.expectEqual(PipeState.disconnected, inst1.state);
    try inst1.relisten();
    try std.testing.expectEqual(PipeState.listening, inst1.state);
}
