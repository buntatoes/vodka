// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// AF_UNIX binary RPC client inside libvodka_ntdll.so for talking
// directly to vodkaserver using the 64-byte GenericRequest / GenericReply wire protocol.

const std = @import("std");
const builtin = @import("builtin");
const os_thunks = @import("os_thunks.zig");

pub const MAX_REQUEST_SIZE: usize = 64;
pub const STATUS_SUCCESS: u32 = 0x00000000;
pub const STATUS_TIMEOUT: u32 = 0x00000102;
pub const STATUS_NO_MORE_ENTRIES: u32 = 0x8000001A;
pub const STATUS_BUFFER_TOO_SMALL: u32 = 0xC0000023;
pub const STATUS_OBJECT_NAME_NOT_FOUND: u32 = 0xC0000034;
pub const STATUS_FILE_LOCK_CONFLICT: u32 = 0xC0000054;
pub const STATUS_RANGE_NOT_LOCKED: u32 = 0xC000007E;

pub const RpcOpcode = enum(i32) {
    ping = 0,
    init_first_thread = 1,
    create_event = 2,
    event_op = 3,
    close_handle = 4,
    reg_set_value = 5,
    reg_get_value = 6,
    create_mutex = 7,
    release_mutex = 8,
    create_semaphore = 9,
    release_semaphore = 10,
    dup_handle = 11,
    flush_registry = 12,
    reg_delete_value = 13,
    // Extended NT kernel subsystem opcodes
    create_process = 14,
    terminate_process = 15,
    query_process = 16,
    add_atom = 17,
    find_atom = 18,
    get_atom_name = 19,
    delete_atom = 20,
    create_pipe = 21,
    pipe_write = 22,
    pipe_read = 23,
    create_iocp = 24,
    post_iocp = 25,
    dequeue_iocp = 26,
    create_mapping = 27,
    query_mapping = 28,
    create_job = 29,
    assign_job = 30,
    query_job = 31,
    create_token = 32,
    check_privilege = 33,
    open_winstation = 34,
    set_clipboard = 35,
    get_clipboard = 36,
    lock_file = 37,
    unlock_file = 38,
    create_mailslot = 39,
    mailslot_write = 40,
    mailslot_read = 41,
    get_kernel_stats = 42,
};

pub const RequestHeader = extern struct {
    req: i32,
    request_size: u32,
    reply_size: u32,
};

pub const ReplyHeader = extern struct {
    @"error": u32,
    reply_size: u32,
};

pub const GenericRequest = extern union {
    header: RequestHeader,
    raw: [MAX_REQUEST_SIZE]u8,
};

pub const GenericReply = extern union {
    header: ReplyHeader,
    raw: [MAX_REQUEST_SIZE]u8,
};

pub const IocpPacket = struct {
    key: u64,
    bytes: u64,
    overlapped: u64,
    status: u32,
};

pub const KernelStats = struct {
    processes: u32,
    atoms: u32,
    pipes: u32,
    iocps: u32,
    mappings: u32,
    jobs: u32,
    tokens: u32,
    locks: u32,
    mailslots: u32,
    handles: u32,
    winstations: u32,
    requests_served: u64,
};

pub fn encodePostIocpRequest(iocp_id: u32, key: u64, bytes: u64, overlapped: u64) GenericRequest {
    var req = GenericRequest{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.post_iocp);
    std.mem.writeInt(u32, req.raw[12..16], iocp_id, .little);
    std.mem.writeInt(u64, req.raw[16..24], key, .little);
    std.mem.writeInt(u64, req.raw[24..32], bytes, .little);
    std.mem.writeInt(u64, req.raw[32..40], overlapped, .little);
    return req;
}

pub fn decodeIocpPacketReply(rep: *const GenericReply) IocpPacket {
    return .{
        .key = std.mem.readInt(u64, rep.raw[8..16], .little),
        .bytes = std.mem.readInt(u64, rep.raw[16..24], .little),
        .overlapped = std.mem.readInt(u64, rep.raw[24..32], .little),
        .status = std.mem.readInt(u32, rep.raw[32..36], .little),
    };
}

pub fn decodeKernelStatsReply(rep: *const GenericReply) KernelStats {
    return .{
        .processes = std.mem.readInt(u32, rep.raw[8..12], .little),
        .atoms = std.mem.readInt(u32, rep.raw[12..16], .little),
        .pipes = std.mem.readInt(u32, rep.raw[16..20], .little),
        .iocps = std.mem.readInt(u32, rep.raw[20..24], .little),
        .mappings = std.mem.readInt(u32, rep.raw[24..28], .little),
        .jobs = std.mem.readInt(u32, rep.raw[28..32], .little),
        .tokens = std.mem.readInt(u32, rep.raw[32..36], .little),
        .locks = std.mem.readInt(u32, rep.raw[36..40], .little),
        .mailslots = std.mem.readInt(u32, rep.raw[40..44], .little),
        .handles = std.mem.readInt(u32, rep.raw[44..48], .little),
        .winstations = std.mem.readInt(u32, rep.raw[48..52], .little),
        .requests_served = std.mem.readInt(u64, rep.raw[56..64], .little),
    };
}

pub fn encodeLockFileRequest(file_id: u64, offset: u64, len: u64, exclusive: bool) GenericRequest {
    var req = GenericRequest{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.lock_file);
    std.mem.writeInt(u64, req.raw[12..20], file_id, .little);
    std.mem.writeInt(u64, req.raw[20..28], offset, .little);
    std.mem.writeInt(u64, req.raw[28..36], len, .little);
    std.mem.writeInt(u32, req.raw[36..40], @intFromBool(exclusive), .little);
    return req;
}

const AF_UNIX: c_int = 1;
const SOCK_STREAM: c_int = 1;
const SOCK_CLOEXEC: c_int = 0o2000000;
const AT_FDCWD: c_int = -100;
const STATX_BASIC_STATS: u32 = 0x07ff;

const SockAddrUn = extern struct {
    sun_family: u16,
    sun_path: [108]u8,
};

const StatxTimestamp = extern struct { tv_sec: i64, tv_nsec: u32, __reserved: i32 };
const Statx = extern struct {
    stx_mask: u32,
    stx_blksize: u32,
    stx_attributes: u64,
    stx_nlink: u32,
    stx_uid: u32,
    stx_gid: u32,
    stx_mode: u16,
    __spare0: [1]u16,
    stx_ino: u64,
    stx_size: u64,
    stx_blocks: u64,
    stx_attributes_mask: u64,
    stx_atime: StatxTimestamp,
    stx_btime: StatxTimestamp,
    stx_ctime: StatxTimestamp,
    stx_mtime: StatxTimestamp,
    stx_rdev_major: u32,
    stx_rdev_minor: u32,
    stx_dev_major: u32,
    stx_dev_minor: u32,
    stx_mnt_id: u64,
    stx_dio_mem_align: u32,
    stx_dio_offset_align: u32,
    __spare3: [12]u64,
};

extern "c" fn socket(domain: c_int, sock_type: c_int, protocol: c_int) c_int;
extern "c" fn connect(fd: c_int, addr: *const SockAddrUn, addrlen: u32) c_int;
extern "c" fn read(fd: c_int, buf: [*]u8, count: usize) isize;
extern "c" fn write(fd: c_int, buf: [*]const u8, count: usize) isize;
extern "c" fn close(fd: c_int) c_int;
extern "c" fn getuid() u32;
extern "c" fn getenv(name: [*:0]const u8) ?[*:0]const u8;
inline fn statx(dirfd: c_int, pathname: [*:0]const u8, flags: c_int, mask: u32, buf: anytype) c_int {
    return os_thunks.posixStatx(dirfd, pathname, flags, mask, @ptrCast(buf));
}

fn makeDev(major: u32, minor: u32) u64 {
    return (@as(u64, major & 0xfffff000) << 32) |
        (@as(u64, major & 0x00000fff) << 8) |
        (@as(u64, minor & 0xffffff00) << 12) |
        @as(u64, minor & 0x000000ff);
}

fn writeAll(fd: c_int, data: []const u8) bool {
    var off: usize = 0;
    while (off < data.len) {
        const n = write(fd, data.ptr + off, data.len - off);
        if (n <= 0) return false;
        off += @intCast(n);
    }
    return true;
}

fn readExact(fd: c_int, buf: []u8) bool {
    var off: usize = 0;
    while (off < buf.len) {
        const n = read(fd, buf.ptr + off, buf.len - off);
        if (n <= 0) return false;
        off += @intCast(n);
    }
    return true;
}

pub fn resolveSocketPathAlloc(allocator: std.mem.Allocator) ?[:0]u8 {
    var pfx_buf: ?[:0]u8 = null;
    defer if (pfx_buf) |b| allocator.free(b);

    const pfx_z: [*:0]const u8 = blk: {
        if (getenv("VODKAPREFIX")) |p| break :blk p;
        if (getenv("HOME")) |h| {
            pfx_buf = std.fmt.allocPrintSentinel(allocator, "{s}/.vodka", .{std.mem.span(h)}, 0) catch return null;
            break :blk pfx_buf.?.ptr;
        }
        return null;
    };

    var st: Statx = std.mem.zeroes(Statx);
    if (statx(AT_FDCWD, pfx_z, 0, STATX_BASIC_STATS, &st) != 0) return null;

    const dev_id: u64 = if (builtin.os.tag == .freebsd)
        ((@as(u64, st.stx_dev_major) << 32) | st.stx_dev_minor)
    else
        makeDev(st.stx_dev_major, st.stx_dev_minor);
    const uid = getuid();
    return std.fmt.allocPrintSentinel(
        allocator,
        "/tmp/.vodka-{d}/server-{x}-{x}/socket",
        .{ uid, dev_id, st.stx_ino },
        0,
    ) catch null;
}

pub const RpcClient = struct {
    fd: c_int = -1,
    mutex: std.atomic.Mutex = .unlocked,

    pub fn tryConnect(allocator: std.mem.Allocator) ?RpcClient {
        const sock_path = resolveSocketPathAlloc(allocator) orelse return null;
        defer allocator.free(sock_path);
        return tryConnectPath(sock_path);
    }

    pub fn tryConnectPath(sock_path: []const u8) ?RpcClient {
        if (sock_path.len == 0 or sock_path.len >= 108) return null;
        const fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
        if (fd < 0) return null;

        var addr = SockAddrUn{
            .sun_family = AF_UNIX,
            .sun_path = @splat(0),
        };
        @memcpy(addr.sun_path[0..sock_path.len], sock_path);
        const addr_len: u32 = @intCast(@offsetOf(SockAddrUn, "sun_path") + sock_path.len + 1);
        if (connect(fd, &addr, addr_len) != 0) {
            _ = close(fd);
            return null;
        }
        return .{ .fd = fd };
    }

    pub fn deinit(self: *RpcClient) void {
        if (self.fd >= 0) {
            _ = close(self.fd);
            self.fd = -1;
        }
    }

    pub fn call(
        self: *RpcClient,
        op: RpcOpcode,
        req_template: *const GenericRequest,
        req_vararg: []const u8,
        reply_vararg_buf: []u8,
    ) ?struct { reply: GenericReply, vararg_len: usize } {
        while (!self.mutex.tryLock()) std.atomic.spinLoopHint();
        defer self.mutex.unlock();

        if (self.fd < 0) return null;
        var req = req_template.*;
        req.header.req = @intFromEnum(op);
        req.header.request_size = @intCast(req_vararg.len);
        req.header.reply_size = @intCast(reply_vararg_buf.len);

        if (!writeAll(self.fd, &req.raw)) return null;
        if (req_vararg.len > 0 and !writeAll(self.fd, req_vararg)) return null;

        var rep = GenericReply{ .raw = @splat(0) };
        if (!readExact(self.fd, &rep.raw)) return null;

        const rlen: usize = @min(@as(usize, rep.header.reply_size), reply_vararg_buf.len);
        if (rlen > 0) {
            if (!readExact(self.fd, reply_vararg_buf[0..rlen])) return null;
        }
        return .{ .reply = rep, .vararg_len = rlen };
    }

    pub fn ping(self: *RpcClient) bool {
        const req = GenericRequest{ .raw = @splat(0) };
        var dummy: [0]u8 = .{};
        const res = self.call(.ping, &req, "", &dummy) orelse return false;
        return res.reply.header.@"error" == STATUS_SUCCESS and
            std.mem.readInt(u32, res.reply.raw[8..12], .little) == 0x564F444B;
    }

    pub fn regSetValue(self: *RpcClient, allocator: std.mem.Allocator, path: []const u8, name: []const u8, val: []const u8) bool {
        var payload: std.ArrayList(u8) = .empty;
        defer payload.deinit(allocator);
        payload.appendSlice(allocator, path) catch return false;
        payload.append(allocator, 0) catch return false;
        payload.appendSlice(allocator, name) catch return false;
        payload.append(allocator, 0) catch return false;
        payload.appendSlice(allocator, val) catch return false;

        const req = GenericRequest{ .raw = @splat(0) };
        var dummy: [0]u8 = .{};
        const res = self.call(.reg_set_value, &req, payload.items, &dummy) orelse return false;
        return res.reply.header.@"error" == STATUS_SUCCESS;
    }

    pub fn regGetValue(self: *RpcClient, allocator: std.mem.Allocator, path: []const u8, name: []const u8, out_buf: []u8) ?usize {
        var payload: std.ArrayList(u8) = .empty;
        defer payload.deinit(allocator);
        payload.appendSlice(allocator, path) catch return null;
        payload.append(allocator, 0) catch return null;
        payload.appendSlice(allocator, name) catch return null;

        const req = GenericRequest{ .raw = @splat(0) };
        const res = self.call(.reg_get_value, &req, payload.items, out_buf) orelse return null;
        if (res.reply.header.@"error" != STATUS_SUCCESS) return null;
        return res.vararg_len;
    }

    pub fn regDeleteValue(self: *RpcClient, allocator: std.mem.Allocator, path: []const u8, name: []const u8) bool {
        var payload: std.ArrayList(u8) = .empty;
        defer payload.deinit(allocator);
        payload.appendSlice(allocator, path) catch return false;
        payload.append(allocator, 0) catch return false;
        payload.appendSlice(allocator, name) catch return false;

        const req = GenericRequest{ .raw = @splat(0) };
        var dummy: [0]u8 = .{};
        const res = self.call(.reg_delete_value, &req, payload.items, &dummy) orelse return false;
        return res.reply.header.@"error" == STATUS_SUCCESS;
    }

    pub fn flushRegistry(self: *RpcClient, out_buf: []u8) ?usize {
        const req = GenericRequest{ .raw = @splat(0) };
        const res = self.call(.flush_registry, &req, "", out_buf) orelse return null;
        if (res.reply.header.@"error" != STATUS_SUCCESS) return null;
        return res.vararg_len;
    }

    // ---- Atom RPC ----
    pub fn addAtom(self: *RpcClient, name: []const u8) ?u16 {
        const req = GenericRequest{ .raw = @splat(0) };
        var dummy: [0]u8 = .{};
        const res = self.call(.add_atom, &req, name, &dummy) orelse return null;
        if (res.reply.header.@"error" != STATUS_SUCCESS) return null;
        return @truncate(std.mem.readInt(u32, res.reply.raw[8..12], .little));
    }

    pub fn findAtom(self: *RpcClient, name: []const u8) ?u16 {
        const req = GenericRequest{ .raw = @splat(0) };
        var dummy: [0]u8 = .{};
        const res = self.call(.find_atom, &req, name, &dummy) orelse return null;
        if (res.reply.header.@"error" != STATUS_SUCCESS) return null;
        return @truncate(std.mem.readInt(u32, res.reply.raw[8..12], .little));
    }

    pub fn getAtomName(self: *RpcClient, atom_id: u16, out_buf: []u8) ?usize {
        var req = GenericRequest{ .raw = @splat(0) };
        std.mem.writeInt(u32, req.raw[12..16], atom_id, .little);
        const res = self.call(.get_atom_name, &req, "", out_buf) orelse return null;
        if (res.reply.header.@"error" != STATUS_SUCCESS) return null;
        return res.vararg_len;
    }

    pub fn deleteAtom(self: *RpcClient, atom_id: u16) bool {
        var req = GenericRequest{ .raw = @splat(0) };
        std.mem.writeInt(u32, req.raw[12..16], atom_id, .little);
        var dummy: [0]u8 = .{};
        const res = self.call(.delete_atom, &req, "", &dummy) orelse return false;
        return res.reply.header.@"error" == STATUS_SUCCESS;
    }

    // ---- Named Pipe RPC ----
    pub fn createPipe(self: *RpcClient, name: []const u8, buf_size: u32) ?u32 {
        var req = GenericRequest{ .raw = @splat(0) };
        std.mem.writeInt(u32, req.raw[12..16], buf_size, .little);
        var dummy: [0]u8 = .{};
        const res = self.call(.create_pipe, &req, name, &dummy) orelse return null;
        if (res.reply.header.@"error" != STATUS_SUCCESS) return null;
        return std.mem.readInt(u32, res.reply.raw[8..12], .little);
    }

    pub fn pipeWrite(self: *RpcClient, pipe_id: u32, data: []const u8) ?usize {
        var req = GenericRequest{ .raw = @splat(0) };
        std.mem.writeInt(u32, req.raw[12..16], pipe_id, .little);
        var dummy: [0]u8 = .{};
        const res = self.call(.pipe_write, &req, data, &dummy) orelse return null;
        if (res.reply.header.@"error" != STATUS_SUCCESS) return null;
        return std.mem.readInt(u32, res.reply.raw[8..12], .little);
    }

    pub fn pipeRead(self: *RpcClient, pipe_id: u32, out_buf: []u8) ?usize {
        var req = GenericRequest{ .raw = @splat(0) };
        std.mem.writeInt(u32, req.raw[12..16], pipe_id, .little);
        const res = self.call(.pipe_read, &req, "", out_buf) orelse return null;
        if (res.reply.header.@"error" != STATUS_SUCCESS) return null;
        return res.vararg_len;
    }

    // ---- IOCP RPC ----
    pub fn createIocp(self: *RpcClient, max_concurrency: u32) ?u32 {
        var req = GenericRequest{ .raw = @splat(0) };
        std.mem.writeInt(u32, req.raw[12..16], max_concurrency, .little);
        var dummy: [0]u8 = .{};
        const res = self.call(.create_iocp, &req, "", &dummy) orelse return null;
        if (res.reply.header.@"error" != STATUS_SUCCESS) return null;
        return std.mem.readInt(u32, res.reply.raw[8..12], .little);
    }

    pub fn postIocp(self: *RpcClient, iocp_id: u32, key: u64, bytes: u64, overlapped: u64) bool {
        const req = encodePostIocpRequest(iocp_id, key, bytes, overlapped);
        var dummy: [0]u8 = .{};
        const res = self.call(.post_iocp, &req, "", &dummy) orelse return false;
        return res.reply.header.@"error" == STATUS_SUCCESS;
    }

    pub fn dequeueIocp(self: *RpcClient, iocp_id: u32) ?IocpPacket {
        var req = GenericRequest{ .raw = @splat(0) };
        std.mem.writeInt(u32, req.raw[12..16], iocp_id, .little);
        var dummy: [0]u8 = .{};
        const res = self.call(.dequeue_iocp, &req, "", &dummy) orelse return null;
        if (res.reply.header.@"error" != STATUS_SUCCESS) return null;
        return decodeIocpPacketReply(&res.reply);
    }

    // ---- Mapping / Section RPC ----
    pub fn createMapping(self: *RpcClient, name: []const u8, size: u64, protect: u32) ?u32 {
        var req = GenericRequest{ .raw = @splat(0) };
        std.mem.writeInt(u64, req.raw[12..20], size, .little);
        std.mem.writeInt(u32, req.raw[20..24], protect, .little);
        var dummy: [0]u8 = .{};
        const res = self.call(.create_mapping, &req, name, &dummy) orelse return null;
        if (res.reply.header.@"error" != STATUS_SUCCESS) return null;
        return std.mem.readInt(u32, res.reply.raw[8..12], .little);
    }

    // ---- Job Object RPC ----
    pub fn createJob(self: *RpcClient, name: []const u8) ?u32 {
        const req = GenericRequest{ .raw = @splat(0) };
        var dummy: [0]u8 = .{};
        const res = self.call(.create_job, &req, name, &dummy) orelse return null;
        if (res.reply.header.@"error" != STATUS_SUCCESS) return null;
        return std.mem.readInt(u32, res.reply.raw[8..12], .little);
    }

    pub fn assignJob(self: *RpcClient, job_id: u32, pid: u32) bool {
        var req = GenericRequest{ .raw = @splat(0) };
        std.mem.writeInt(u32, req.raw[12..16], job_id, .little);
        std.mem.writeInt(u32, req.raw[16..20], pid, .little);
        var dummy: [0]u8 = .{};
        const res = self.call(.assign_job, &req, "", &dummy) orelse return false;
        return res.reply.header.@"error" == STATUS_SUCCESS;
    }

    // ---- Security Token RPC ----
    pub fn createToken(self: *RpcClient, pid: u32) ?u32 {
        var req = GenericRequest{ .raw = @splat(0) };
        std.mem.writeInt(u32, req.raw[12..16], pid, .little);
        var dummy: [0]u8 = .{};
        const res = self.call(.create_token, &req, "", &dummy) orelse return null;
        if (res.reply.header.@"error" != STATUS_SUCCESS) return null;
        return std.mem.readInt(u32, res.reply.raw[8..12], .little);
    }

    pub fn checkPrivilege(self: *RpcClient, token_id: u32, priv_luid: u32) bool {
        var req = GenericRequest{ .raw = @splat(0) };
        std.mem.writeInt(u32, req.raw[12..16], token_id, .little);
        std.mem.writeInt(u32, req.raw[16..20], priv_luid, .little);
        var dummy: [0]u8 = .{};
        const res = self.call(.check_privilege, &req, "", &dummy) orelse return false;
        if (res.reply.header.@"error" != STATUS_SUCCESS) return false;
        return std.mem.readInt(u32, res.reply.raw[8..12], .little) != 0;
    }

    // ---- WindowStation & Clipboard RPC ----
    pub fn setClipboard(self: *RpcClient, fmt: u32, data: []const u8) bool {
        var req = GenericRequest{ .raw = @splat(0) };
        std.mem.writeInt(u32, req.raw[12..16], fmt, .little);
        var dummy: [0]u8 = .{};
        const res = self.call(.set_clipboard, &req, data, &dummy) orelse return false;
        return res.reply.header.@"error" == STATUS_SUCCESS;
    }

    pub fn getClipboard(self: *RpcClient, fmt: u32, out_buf: []u8) ?usize {
        var req = GenericRequest{ .raw = @splat(0) };
        std.mem.writeInt(u32, req.raw[12..16], fmt, .little);
        const res = self.call(.get_clipboard, &req, "", out_buf) orelse return null;
        if (res.reply.header.@"error" != STATUS_SUCCESS) return null;
        return res.vararg_len;
    }

    // ---- File Lock RPC ----
    pub fn lockFile(self: *RpcClient, file_id: u64, offset: u64, len: u64, exclusive: bool) bool {
        const req = encodeLockFileRequest(file_id, offset, len, exclusive);
        var dummy: [0]u8 = .{};
        const res = self.call(.lock_file, &req, "", &dummy) orelse return false;
        return res.reply.header.@"error" == STATUS_SUCCESS;
    }

    pub fn unlockFile(self: *RpcClient, file_id: u64, offset: u64, len: u64) bool {
        var req = GenericRequest{ .raw = @splat(0) };
        std.mem.writeInt(u64, req.raw[12..20], file_id, .little);
        std.mem.writeInt(u64, req.raw[20..28], offset, .little);
        std.mem.writeInt(u64, req.raw[28..36], len, .little);
        var dummy: [0]u8 = .{};
        const res = self.call(.unlock_file, &req, "", &dummy) orelse return false;
        return res.reply.header.@"error" == STATUS_SUCCESS;
    }

    // ---- Mailslot RPC ----
    pub fn createMailslot(self: *RpcClient, name: []const u8, max_msg_size: u32) ?u32 {
        var req = GenericRequest{ .raw = @splat(0) };
        std.mem.writeInt(u32, req.raw[12..16], max_msg_size, .little);
        var dummy: [0]u8 = .{};
        const res = self.call(.create_mailslot, &req, name, &dummy) orelse return null;
        if (res.reply.header.@"error" != STATUS_SUCCESS) return null;
        return std.mem.readInt(u32, res.reply.raw[8..12], .little);
    }

    pub fn mailslotWrite(self: *RpcClient, slot_id: u32, data: []const u8) ?usize {
        var req = GenericRequest{ .raw = @splat(0) };
        std.mem.writeInt(u32, req.raw[12..16], slot_id, .little);
        var dummy: [0]u8 = .{};
        const res = self.call(.mailslot_write, &req, data, &dummy) orelse return null;
        if (res.reply.header.@"error" != STATUS_SUCCESS) return null;
        return std.mem.readInt(u32, res.reply.raw[8..12], .little);
    }

    pub fn mailslotRead(self: *RpcClient, slot_id: u32, out_buf: []u8) ?usize {
        var req = GenericRequest{ .raw = @splat(0) };
        std.mem.writeInt(u32, req.raw[12..16], slot_id, .little);
        const res = self.call(.mailslot_read, &req, "", out_buf) orelse return null;
        if (res.reply.header.@"error" != STATUS_SUCCESS) return null;
        return res.vararg_len;
    }

    // ---- Process RPC ----
    pub fn createProcess(self: *RpcClient, parent_pid: u32, image_name: []const u8) ?u32 {
        var req = GenericRequest{ .raw = @splat(0) };
        std.mem.writeInt(u32, req.raw[12..16], parent_pid, .little);
        var dummy: [0]u8 = .{};
        const res = self.call(.create_process, &req, image_name, &dummy) orelse return null;
        if (res.reply.header.@"error" != STATUS_SUCCESS) return null;
        return std.mem.readInt(u32, res.reply.raw[8..12], .little);
    }

    pub fn terminateProcess(self: *RpcClient, pid: u32, exit_code: u32) bool {
        var req = GenericRequest{ .raw = @splat(0) };
        std.mem.writeInt(u32, req.raw[12..16], pid, .little);
        std.mem.writeInt(u32, req.raw[16..20], exit_code, .little);
        var dummy: [0]u8 = .{};
        const res = self.call(.terminate_process, &req, "", &dummy) orelse return false;
        return res.reply.header.@"error" == STATUS_SUCCESS;
    }

    // ---- Kernel Telemetry RPC ----
    pub fn getKernelStats(self: *RpcClient) ?KernelStats {
        const req = GenericRequest{ .raw = @splat(0) };
        var dummy: [0]u8 = .{};
        const res = self.call(.get_kernel_stats, &req, "", &dummy) orelse return null;
        if (res.reply.header.@"error" != STATUS_SUCCESS) return null;
        return decodeKernelStatsReply(&res.reply);
    }
};

test "RpcClient wire sizes and opcode/frame encoding match vodkaserver protocol" {
    try std.testing.expectEqual(@as(usize, 64), @sizeOf(GenericRequest));
    try std.testing.expectEqual(@as(usize, 64), @sizeOf(GenericReply));
    try std.testing.expect(RpcClient.tryConnectPath("/nonexistent/vodka.sock") == null);

    // Verify opcode alignment with dispatch.zig
    try std.testing.expectEqual(@as(i32, 14), @intFromEnum(RpcOpcode.create_process));
    try std.testing.expectEqual(@as(i32, 17), @intFromEnum(RpcOpcode.add_atom));
    try std.testing.expectEqual(@as(i32, 21), @intFromEnum(RpcOpcode.create_pipe));
    try std.testing.expectEqual(@as(i32, 24), @intFromEnum(RpcOpcode.create_iocp));
    try std.testing.expectEqual(@as(i32, 27), @intFromEnum(RpcOpcode.create_mapping));
    try std.testing.expectEqual(@as(i32, 29), @intFromEnum(RpcOpcode.create_job));
    try std.testing.expectEqual(@as(i32, 32), @intFromEnum(RpcOpcode.create_token));
    try std.testing.expectEqual(@as(i32, 34), @intFromEnum(RpcOpcode.open_winstation));
    try std.testing.expectEqual(@as(i32, 37), @intFromEnum(RpcOpcode.lock_file));
    try std.testing.expectEqual(@as(i32, 39), @intFromEnum(RpcOpcode.create_mailslot));
    try std.testing.expectEqual(@as(i32, 42), @intFromEnum(RpcOpcode.get_kernel_stats));

    // Verify post_iocp request encoding
    const post_req = encodePostIocpRequest(7, 0xCAFE, 1337, 0x1234);
    try std.testing.expectEqual(@as(u32, 7), std.mem.readInt(u32, post_req.raw[12..16], .little));
    try std.testing.expectEqual(@as(u64, 0xCAFE), std.mem.readInt(u64, post_req.raw[16..24], .little));
    try std.testing.expectEqual(@as(u64, 1337), std.mem.readInt(u64, post_req.raw[24..32], .little));
    try std.testing.expectEqual(@as(u64, 0x1234), std.mem.readInt(u64, post_req.raw[32..40], .little));

    // Verify dequeue_iocp reply decoding
    var iocp_rep = GenericReply{ .raw = @splat(0) };
    std.mem.writeInt(u64, iocp_rep.raw[8..16], 0xCAFE, .little);
    std.mem.writeInt(u64, iocp_rep.raw[16..24], 1337, .little);
    std.mem.writeInt(u64, iocp_rep.raw[24..32], 0x1234, .little);
    std.mem.writeInt(u32, iocp_rep.raw[32..36], STATUS_SUCCESS, .little);
    const pkt = decodeIocpPacketReply(&iocp_rep);
    try std.testing.expectEqual(@as(u64, 0xCAFE), pkt.key);
    try std.testing.expectEqual(@as(u64, 1337), pkt.bytes);
    try std.testing.expectEqual(@as(u64, 0x1234), pkt.overlapped);

    // Verify lock_file encoding
    const lock_req = encodeLockFileRequest(42, 1024, 512, true);
    try std.testing.expectEqual(@as(u64, 42), std.mem.readInt(u64, lock_req.raw[12..20], .little));
    try std.testing.expectEqual(@as(u64, 1024), std.mem.readInt(u64, lock_req.raw[20..28], .little));
    try std.testing.expectEqual(@as(u64, 512), std.mem.readInt(u64, lock_req.raw[28..36], .little));
    try std.testing.expectEqual(@as(u32, 1), std.mem.readInt(u32, lock_req.raw[36..40], .little));

    // Verify get_kernel_stats reply decoding
    var st_rep = GenericReply{ .raw = @splat(0) };
    std.mem.writeInt(u32, st_rep.raw[8..12], 3, .little);
    std.mem.writeInt(u32, st_rep.raw[12..16], 5, .little);
    std.mem.writeInt(u32, st_rep.raw[16..20], 2, .little);
    std.mem.writeInt(u32, st_rep.raw[20..24], 4, .little);
    std.mem.writeInt(u32, st_rep.raw[24..28], 1, .little);
    std.mem.writeInt(u32, st_rep.raw[28..32], 6, .little);
    std.mem.writeInt(u32, st_rep.raw[32..36], 7, .little);
    std.mem.writeInt(u32, st_rep.raw[36..40], 8, .little);
    std.mem.writeInt(u32, st_rep.raw[40..44], 9, .little);
    std.mem.writeInt(u32, st_rep.raw[44..48], 10, .little);
    std.mem.writeInt(u32, st_rep.raw[48..52], 1, .little);
    std.mem.writeInt(u64, st_rep.raw[56..64], 999, .little);
    const stats = decodeKernelStatsReply(&st_rep);
    try std.testing.expectEqual(@as(u32, 3), stats.processes);
    try std.testing.expectEqual(@as(u32, 5), stats.atoms);
    try std.testing.expectEqual(@as(u32, 9), stats.mailslots);
    try std.testing.expectEqual(@as(u32, 10), stats.handles);
    try std.testing.expectEqual(@as(u64, 999), stats.requests_served);
}
