// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Pure-Zig Wayland binary wire protocol codec and AF_UNIX socket transport.
// Zero libwayland-client dependency: encodes/decodes native Wayland wire messages
// (32-bit little-endian words, 24.8 wl_fixed_t, padded strings/arrays, SCM_RIGHTS fds).

const std = @import("std");
const wire_h = @import("wire_core_h");

pub const ObjectId = u32;
pub const NewId = u32;
pub const Fixed = i32; // Wayland 24.8 signed fixed-point

pub const DISPLAY_ID: ObjectId = 1;

pub const Header = extern struct {
    object_id: u32,
    size_and_opcode: u32,

    pub inline fn init(object_id: u32, op: u16, msg_size: u16) Header {
        return .{
            .object_id = object_id,
            .size_and_opcode = wire_h.wire_core_h__wl_header_pack_size_op(op, msg_size),
        };
    }

    pub inline fn opcode(self: Header) u16 {
        return wire_h.wire_core_h__wl_header_opcode(self.size_and_opcode);
    }

    pub inline fn size(self: Header) u16 {
        return wire_h.wire_core_h__wl_header_size(self.size_and_opcode);
    }
};

comptime {
    if (@sizeOf(Header) != 8) @compileError("Wayland wire Header must be 8 bytes");
}

pub inline fn fixedToF64(f: Fixed) f64 {
    return wire_h.wire_core_h__wl_fixed_to_f64(f);
}

pub inline fn f64ToFixed(v: f64) Fixed {
    return wire_h.wire_core_h__wl_f64_to_fixed(v);
}

pub inline fn align4(len: usize) usize {
    return wire_h.wire_core_h__wl_align4(len);
}

pub const MessageBuilder = struct {
    allocator: std.mem.Allocator,
    buf: std.ArrayList(u8) = .empty,
    fds: std.ArrayList(c_int) = .empty,

    pub fn init(allocator: std.mem.Allocator) MessageBuilder {
        return .{ .allocator = allocator };
    }

    pub fn deinit(self: *MessageBuilder) void {
        self.buf.deinit(self.allocator);
        self.fds.deinit(self.allocator);
    }

    pub fn reset(self: *MessageBuilder) void {
        self.buf.clearRetainingCapacity();
        self.fds.clearRetainingCapacity();
    }

    pub fn begin(self: *MessageBuilder, object_id: ObjectId, opcode: u16) !usize {
        const start = self.buf.items.len;
        const hdr = Header.init(object_id, opcode, 8);
        try self.buf.appendSlice(self.allocator, std.mem.asBytes(&hdr));
        return start;
    }

    pub fn putU32(self: *MessageBuilder, val: u32) !void {
        try self.buf.appendSlice(self.allocator, std.mem.asBytes(&val));
    }

    pub fn putI32(self: *MessageBuilder, val: i32) !void {
        try self.buf.appendSlice(self.allocator, std.mem.asBytes(&val));
    }

    pub fn putFixed(self: *MessageBuilder, val: Fixed) !void {
        try self.putI32(val);
    }

    pub fn putString(self: *MessageBuilder, s: []const u8) !void {
        const len_with_nul: u32 = @intCast(s.len + 1);
        try self.putU32(len_with_nul);
        try self.buf.appendSlice(self.allocator, s);
        try self.buf.append(self.allocator, 0);
        const pad = align4(len_with_nul) - len_with_nul;
        for (0..pad) |_| try self.buf.append(self.allocator, 0);
    }

    pub fn putArray(self: *MessageBuilder, bytes: []const u8) !void {
        const len: u32 = @intCast(bytes.len);
        try self.putU32(len);
        try self.buf.appendSlice(self.allocator, bytes);
        const pad = align4(bytes.len) - bytes.len;
        for (0..pad) |_| try self.buf.append(self.allocator, 0);
    }

    pub fn putFd(self: *MessageBuilder, fd: c_int) !void {
        try self.fds.append(self.allocator, fd);
    }

    pub fn finish(self: *MessageBuilder, start: usize) !void {
        const total = self.buf.items.len - start;
        if (self.buf.items.len == 0 or !wire_h.wire_core_h__wl_finish_header_bytes(self.buf.items.ptr, start, total)) {
            return error.InvalidMessageSize;
        }
    }
};

pub const MessageReader = struct {
    payload: []const u8,
    pos: usize = 0,

    pub fn init(payload: []const u8) MessageReader {
        return .{ .payload = payload };
    }

    pub fn readU32(self: *MessageReader) !u32 {
        const ptr: [*c]u8 = if (self.payload.len > 0) @constCast(self.payload.ptr) else null;
        const r = wire_h.wire_core_h__wl_read_u32(ptr, self.payload.len, self.pos);
        if (!r.ok) return error.UnexpectedEof;
        self.pos = r.next_pos;
        return r.val;
    }

    pub fn readI32(self: *MessageReader) !i32 {
        return @bitCast(try self.readU32());
    }

    pub fn readFixed(self: *MessageReader) !Fixed {
        return try self.readI32();
    }

    pub fn readString(self: *MessageReader) ![]const u8 {
        const ptr: [*c]u8 = if (self.payload.len > 0) @constCast(self.payload.ptr) else null;
        const r = wire_h.wire_core_h__wl_read_string_bounds(ptr, self.payload.len, self.pos);
        if (!r.ok) return error.UnexpectedEof;
        self.pos = r.next_pos;
        if (r.len == 0) return "";
        return self.payload[r.start .. r.start + r.len];
    }

    pub fn readArray(self: *MessageReader) ![]const u8 {
        const ptr: [*c]u8 = if (self.payload.len > 0) @constCast(self.payload.ptr) else null;
        const r = wire_h.wire_core_h__wl_read_array_bounds(ptr, self.payload.len, self.pos);
        if (!r.ok) return error.UnexpectedEof;
        self.pos = r.next_pos;
        return self.payload[r.start .. r.start + r.len];
    }
};

// AF_UNIX Wayland display transport
const AF_UNIX: c_int = 1;
const SOCK_STREAM: c_int = 1;
const SOCK_CLOEXEC: c_int = 0o2000000;
const MSG_NOSIGNAL: c_int = 0x4000;
const MSG_DONTWAIT: c_int = 0x40;
const SOL_SOCKET: c_int = 1;
const SCM_RIGHTS: c_int = 1;

const SockAddrUn = extern struct {
    sun_family: u16,
    sun_path: [108]u8,
};

const IoVec = extern struct {
    iov_base: ?*anyopaque,
    iov_len: usize,
};

const MsgHdr = extern struct {
    msg_name: ?*anyopaque,
    msg_namelen: u32,
    msg_iov: ?[*]IoVec,
    msg_iovlen: usize,
    msg_control: ?*anyopaque,
    msg_controllen: usize,
    msg_flags: c_int,
};

const CMsgHdr = extern struct {
    cmsg_len: usize,
    cmsg_level: c_int,
    cmsg_type: c_int,
};

extern "c" fn getenv(name: [*:0]const u8) ?[*:0]const u8;
extern "c" fn socket(domain: c_int, sock_type: c_int, protocol: c_int) c_int;
extern "c" fn connect(sockfd: c_int, addr: *const SockAddrUn, addrlen: u32) c_int;
extern "c" fn sendmsg(sockfd: c_int, msg: *const MsgHdr, flags: c_int) isize;
extern "c" fn recvmsg(sockfd: c_int, msg: *MsgHdr, flags: c_int) isize;
extern "c" fn close(fd: c_int) c_int;

pub const Connection = struct {
    fd: c_int,

    pub fn resolveSocketPath(allocator: std.mem.Allocator) ![]u8 {
        const display_c = getenv("WAYLAND_DISPLAY");
        const display = if (display_c) |d| std.mem.span(d) else "wayland-0";
        if (display.len > 0 and display[0] == '/') {
            return try allocator.dupe(u8, display);
        }
        const runtime_c = getenv("XDG_RUNTIME_DIR") orelse return error.NoXdgRuntimeDir;
        const runtime = std.mem.span(runtime_c);
        return try std.fmt.allocPrint(allocator, "{s}/{s}", .{ runtime, display });
    }

    pub fn connectDefault(allocator: std.mem.Allocator) !Connection {
        const path = try resolveSocketPath(allocator);
        defer allocator.free(path);
        return try connectPath(path);
    }

    pub fn connectPath(path: []const u8) !Connection {
        if (path.len >= 108) return error.PathTooLong;
        const fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
        if (fd < 0) return error.SocketFailed;
        errdefer _ = close(fd);

        var addr = SockAddrUn{
            .sun_family = AF_UNIX,
            .sun_path = @splat(0),
        };
        @memcpy(addr.sun_path[0..path.len], path);
        const addr_len: u32 = @intCast(@offsetOf(SockAddrUn, "sun_path") + path.len + 1);
        if (connect(fd, &addr, addr_len) != 0) return error.ConnectFailed;
        return .{ .fd = fd };
    }

    pub fn deinit(self: *Connection) void {
        if (self.fd >= 0) {
            _ = close(self.fd);
            self.fd = -1;
        }
    }

    pub fn send(self: *const Connection, data: []const u8, fds: []const c_int) !void {
        var iov = IoVec{
            .iov_base = @ptrCast(@constCast(data.ptr)),
            .iov_len = data.len,
        };
        var ctrl_buf: [256]u8 align(@alignOf(CMsgHdr)) = @splat(0);
        var msg = MsgHdr{
            .msg_name = null,
            .msg_namelen = 0,
            .msg_iov = @ptrCast(&iov),
            .msg_iovlen = 1,
            .msg_control = null,
            .msg_controllen = 0,
            .msg_flags = 0,
        };

        if (fds.len > 0) {
            const fds_bytes = fds.len * @sizeOf(c_int);
            const hdr_size = @sizeOf(CMsgHdr);
            if (hdr_size + fds_bytes > ctrl_buf.len) return error.TooManyFds;
            const cmsg: *CMsgHdr = @ptrCast(&ctrl_buf);
            cmsg.* = .{
                .cmsg_len = hdr_size + fds_bytes,
                .cmsg_level = SOL_SOCKET,
                .cmsg_type = SCM_RIGHTS,
            };
            @memcpy(ctrl_buf[hdr_size .. hdr_size + fds_bytes], std.mem.sliceAsBytes(fds));
            msg.msg_control = &ctrl_buf;
            msg.msg_controllen = (hdr_size + fds_bytes + @sizeOf(usize) - 1) & ~@as(usize, @sizeOf(usize) - 1);
        }

        const n = sendmsg(self.fd, &msg, MSG_NOSIGNAL);
        if (n < 0 or @as(usize, @intCast(n)) != data.len) return error.SendFailed;
    }

    pub fn recv(self: *const Connection, out_buf: []u8, nonblocking: bool) !usize {
        var iov = IoVec{
            .iov_base = @ptrCast(out_buf.ptr),
            .iov_len = out_buf.len,
        };
        var msg = MsgHdr{
            .msg_name = null,
            .msg_namelen = 0,
            .msg_iov = @ptrCast(&iov),
            .msg_iovlen = 1,
            .msg_control = null,
            .msg_controllen = 0,
            .msg_flags = 0,
        };
        const flags: c_int = if (nonblocking) MSG_DONTWAIT else 0;
        const n = recvmsg(self.fd, &msg, flags);
        if (n < 0) return error.RecvFailed;
        return @intCast(n);
    }
};

test "Wayland wire MessageBuilder and MessageReader round-trip strings, fixed, and arrays" {
    const allocator = std.testing.allocator;
    var b = MessageBuilder.init(allocator);
    defer b.deinit();

    const start = try b.begin(DISPLAY_ID, 1);
    try b.putU32(42);
    try b.putString("wp_fractional_scale_manager_v1");
    try b.putFixed(f64ToFixed(1.5));
    try b.putArray(&.{ 1, 2, 3, 4, 5 });
    try b.finish(start);

    const hdr: *const align(1) Header = @ptrCast(b.buf.items.ptr);
    try std.testing.expectEqual(@as(u32, DISPLAY_ID), hdr.object_id);
    try std.testing.expectEqual(@as(u16, 1), hdr.opcode());
    try std.testing.expectEqual(@as(u16, @intCast(b.buf.items.len)), hdr.size());

    var r = MessageReader.init(b.buf.items[8..]);
    try std.testing.expectEqual(@as(u32, 42), try r.readU32());
    try std.testing.expectEqualStrings("wp_fractional_scale_manager_v1", try r.readString());
    try std.testing.expectApproxEqAbs(@as(f64, 1.5), fixedToF64(try r.readFixed()), 0.001);
    try std.testing.expectEqualSlices(u8, &.{ 1, 2, 3, 4, 5 }, try r.readArray());
}
