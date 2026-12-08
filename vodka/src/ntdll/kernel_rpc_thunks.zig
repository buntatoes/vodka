// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Win64 kernel32/NT kernel RPC thunks backed by a lazily connected
// AF_UNIX RpcClient talking live to vodkaserver's 10 NT kernel subsystems
// (atoms, IOCP, jobs, named pipes, mailslots, clipboard, byte-range file locks).

const std = @import("std");
const builtin = @import("builtin");
const rpc = @import("rpc_client.zig");
const os_thunks = @import("os_thunks.zig");

const win64_cc: std.builtin.CallingConvention = if (builtin.cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;

const INVALID_HANDLE_VALUE: usize = std.math.maxInt(usize);
const RPC_HANDLE_TAG: usize = 0x4000_0000;
const RPC_HANDLE_MASK: usize = 0x0FFF_FFFF;

extern "c" fn getpid() c_int;

var g_rpc_lock: std.atomic.Mutex = .unlocked;
var g_rpc_tried: bool = false;
var g_rpc_client: ?rpc.RpcClient = null;
var g_mailslot_seq = std.atomic.Value(u32).init(1);

fn getRpcClient() ?*rpc.RpcClient {
    while (!g_rpc_lock.tryLock()) std.atomic.spinLoopHint();
    defer g_rpc_lock.unlock();

    if (!g_rpc_tried) {
        g_rpc_tried = true;
        g_rpc_client = rpc.RpcClient.tryConnect(std.heap.c_allocator);
    }
    if (g_rpc_client != null) return &g_rpc_client.?;
    return null;
}

inline fn encodeRpcHandle(id: u32) usize {
    return RPC_HANDLE_TAG | @as(usize, id);
}

inline fn decodeRpcHandle(h: usize) u32 {
    if ((h & 0xF000_0000) == RPC_HANDLE_TAG) {
        return @truncate(h & RPC_HANDLE_MASK);
    }
    return @truncate(h);
}

// ---- Global Atom Table ----
// Windows Global Atoms: an immortal 1992 string hash table that still refuses to fuck off into the sun.
pub fn thunkGlobalAddAtomA(lpString: ?[*:0]const u8) callconv(win64_cc) u16 {
    const ptr = lpString orelse return 0;
    const addr = @intFromPtr(ptr);
    if (addr < 0x10000) return @intCast(addr);
    const name = std.mem.span(ptr);
    if (name.len == 0) return 0;
    const client = getRpcClient() orelse return 0;
    return client.addAtom(name) orelse 0;
}

pub fn thunkGlobalFindAtomA(lpString: ?[*:0]const u8) callconv(win64_cc) u16 {
    const ptr = lpString orelse return 0;
    const addr = @intFromPtr(ptr);
    if (addr < 0x10000) return @intCast(addr);
    const name = std.mem.span(ptr);
    if (name.len == 0) return 0;
    const client = getRpcClient() orelse return 0;
    return client.findAtom(name) orelse 0;
}

pub fn thunkGlobalGetAtomNameA(nAtom: u16, lpBuffer: ?[*]u8, nSize: i32) callconv(win64_cc) u32 {
    const dst = lpBuffer orelse return 0;
    if (nAtom == 0 or nSize <= 1) return 0;
    const cap: usize = @intCast(nSize);
    const client = getRpcClient() orelse return 0;
    const n = client.getAtomName(nAtom, dst[0 .. cap - 1]) orelse return 0;
    dst[n] = 0;
    return @intCast(n);
}

pub fn thunkGlobalDeleteAtom(nAtom: u16) callconv(win64_cc) u16 {
    if (nAtom == 0) return 0;
    const client = getRpcClient() orelse return nAtom;
    // Win32 GlobalDeleteAtom returns 0 on success, nAtom on failure.
    return if (client.deleteAtom(nAtom)) 0 else nAtom;
}

// ---- I/O Completion Ports ----
pub fn thunkCreateIoCompletionPort(
    _: usize,
    existing_port: usize,
    _: usize,
    num_concurrent_threads: u32,
) callconv(win64_cc) usize {
    if (existing_port != 0) return existing_port;
    const client = getRpcClient() orelse return 0;
    const id = client.createIocp(num_concurrent_threads) orelse return 0;
    return encodeRpcHandle(id);
}

pub fn thunkPostQueuedCompletionStatus(
    completion_port: usize,
    bytes_transferred: u32,
    completion_key: usize,
    overlapped: usize,
) callconv(win64_cc) i32 {
    if (completion_port == 0) return 0;
    const client = getRpcClient() orelse return 0;
    const id = decodeRpcHandle(completion_port);
    return if (client.postIocp(id, completion_key, bytes_transferred, overlapped)) 1 else 0;
}

pub fn thunkGetQueuedCompletionStatus(
    completion_port: usize,
    lp_bytes: ?*u32,
    lp_key: ?*usize,
    lp_overlapped: ?*usize,
    _: u32,
) callconv(win64_cc) i32 {
    if (completion_port == 0) return 0;
    const client = getRpcClient() orelse return 0;
    const id = decodeRpcHandle(completion_port);
    const pkt = client.dequeueIocp(id) orelse return 0;
    if (lp_bytes) |b| b.* = @truncate(pkt.bytes);
    if (lp_key) |k| k.* = @truncate(pkt.key);
    if (lp_overlapped) |o| o.* = @truncate(pkt.overlapped);
    return 1;
}

// ---- Job Objects ----
pub fn thunkCreateJobObjectA(_: ?*anyopaque, lpName: ?[*:0]const u8) callconv(win64_cc) usize {
    const client = getRpcClient() orelse return 0;
    const name: []const u8 = if (lpName) |n| std.mem.span(n) else "";
    const id = client.createJob(name) orelse return 0;
    return encodeRpcHandle(id);
}

pub fn thunkAssignProcessToJobObject(hJob: usize, hProcess: usize) callconv(win64_cc) i32 {
    if (hJob == 0) return 0;
    const client = getRpcClient() orelse return 0;
    const job_id = decodeRpcHandle(hJob);
    const pid: u32 = if (hProcess == 0 or hProcess == INVALID_HANDLE_VALUE)
        @intCast(@max(getpid(), 4))
    else
        @truncate(hProcess);
    return if (client.assignJob(job_id, pid)) 1 else 0;
}

// ---- Named Pipes & Mailslots ----
pub fn thunkCreateNamedPipeA(
    lpName: ?[*:0]const u8,
    _: u32,
    _: u32,
    _: u32,
    out_buf_size: u32,
    in_buf_size: u32,
    _: u32,
    _: ?*anyopaque,
) callconv(win64_cc) usize {
    const name_c = lpName orelse return INVALID_HANDLE_VALUE;
    const name = std.mem.span(name_c);
    if (name.len == 0) return INVALID_HANDLE_VALUE;
    const client = getRpcClient() orelse return INVALID_HANDLE_VALUE;
    const id = client.createPipe(name, @max(out_buf_size, in_buf_size)) orelse return INVALID_HANDLE_VALUE;
    return encodeRpcHandle(id);
}

pub fn thunkConnectNamedPipe(h_named_pipe: usize, lp_overlapped: ?*anyopaque) callconv(win64_cc) i32 {
    if (h_named_pipe == 0 or h_named_pipe == INVALID_HANDLE_VALUE) {
        os_thunks.thunkSetLastError(6); // ERROR_INVALID_HANDLE
        return 0;
    }
    if (lp_overlapped != null) {
        os_thunks.thunkSetLastError(997); // ERROR_IO_PENDING
        return 0;
    }
    return 1;
}

pub fn thunkDisconnectNamedPipe(h_named_pipe: usize) callconv(win64_cc) i32 {
    if (h_named_pipe == 0 or h_named_pipe == INVALID_HANDLE_VALUE) {
        os_thunks.thunkSetLastError(6); // ERROR_INVALID_HANDLE
        return 0;
    }
    return 1;
}

pub fn thunkCreateMailslotA(
    lpName: ?[*:0]const u8,
    max_msg_size: u32,
    _: u32,
    _: ?*anyopaque,
) callconv(win64_cc) usize {
    const name_c = lpName orelse return INVALID_HANDLE_VALUE;
    const name = std.mem.span(name_c);
    if (name.len == 0) return INVALID_HANDLE_VALUE;
    const client = getRpcClient() orelse return INVALID_HANDLE_VALUE;
    const id = client.createMailslot(name, max_msg_size) orelse return INVALID_HANDLE_VALUE;
    return encodeRpcHandle(id);
}

// ---- Vodka Direct Kernel RPC Diagnostic Helpers ----
pub fn thunkVodkaRpcPing() callconv(win64_cc) u32 {
    const client = getRpcClient() orelse return 0;
    return if (client.ping()) 0x564F444B else 0;
}

pub fn thunkVodkaRpcPipeRoundTrip(
    name_c: ?[*:0]const u8,
    write_data: ?[*]const u8,
    write_len: u32,
    read_buf: ?[*]u8,
    read_cap: u32,
) callconv(win64_cc) i32 {
    const nc = name_c orelse return -1;
    const wptr = write_data orelse return -1;
    const rptr = read_buf orelse return -1;
    if (read_cap == 0) return -1;
    const client = getRpcClient() orelse return -1;

    const pipe_id = client.createPipe(std.mem.span(nc), @max(write_len * 2, 1024)) orelse return -1;
    const written = client.pipeWrite(pipe_id, wptr[0..write_len]) orelse return -1;
    if (written != write_len) return -1;
    const got = client.pipeRead(pipe_id, rptr[0..read_cap]) orelse return -1;
    return @intCast(got);
}

pub fn thunkVodkaRpcMailslotRoundTrip(
    name_c: ?[*:0]const u8,
    msg: ?[*]const u8,
    msg_len: u32,
    out_buf: ?[*]u8,
    out_cap: u32,
) callconv(win64_cc) i32 {
    const nc = name_c orelse return -1;
    const mptr = msg orelse return -1;
    const optr = out_buf orelse return -1;
    if (out_cap == 0) return -1;
    const client = getRpcClient() orelse return -1;

    const base_name = std.mem.span(nc);
    const max_sz = @max(msg_len, 256);
    const slot_id = client.createMailslot(base_name, max_sz) orelse blk: {
        // Fallback to unique name if a previous run already created base_name on a persistent daemon
        var uniq_buf: [256]u8 = undefined;
        const seq = g_mailslot_seq.fetchAdd(1, .monotonic);
        const uniq = std.fmt.bufPrint(&uniq_buf, "{s}_{d}_{d}", .{ base_name, getpid(), seq }) catch return -1;
        break :blk client.createMailslot(uniq, max_sz) orelse return -1;
    };
    const written = client.mailslotWrite(slot_id, mptr[0..msg_len]) orelse return -1;
    if (written != msg_len) return -1;
    const got = client.mailslotRead(slot_id, optr[0..out_cap]) orelse return -1;
    return @intCast(got);
}

pub fn thunkVodkaRpcClipboardRoundTrip(
    fmt: u32,
    data: ?[*]const u8,
    len: u32,
    out_buf: ?[*]u8,
    out_cap: u32,
) callconv(win64_cc) i32 {
    const dptr = data orelse return -1;
    const optr = out_buf orelse return -1;
    if (out_cap == 0) return -1;
    const client = getRpcClient() orelse return -1;

    if (!client.setClipboard(fmt, dptr[0..len])) return -1;
    const got = client.getClipboard(fmt, optr[0..out_cap]) orelse return -1;
    return @intCast(got);
}

pub fn thunkVodkaRpcFileLockTest(file_id: u64, offset: u64, len: u64) callconv(win64_cc) i32 {
    const client = getRpcClient() orelse return 0;
    // 1. Acquire exclusive byte-range lock
    if (!client.lockFile(file_id, offset, len, true)) return 0;
    // 2. Overlapping exclusive lock must conflict
    if (client.lockFile(file_id, offset, len, true)) {
        _ = client.unlockFile(file_id, offset, len);
        return 0;
    }
    // 3. Unlock range and verify re-lock + unlock succeeds
    if (!client.unlockFile(file_id, offset, len)) return 0;
    if (!client.lockFile(file_id, offset, len, true)) return 0;
    if (!client.unlockFile(file_id, offset, len)) return 0;
    return 1;
}

pub fn resolveKernelRpcThunk(func_name: []const u8) ?usize {
    const map = .{
        .{ "GlobalAddAtomA", @intFromPtr(&thunkGlobalAddAtomA) },
        .{ "GlobalFindAtomA", @intFromPtr(&thunkGlobalFindAtomA) },
        .{ "GlobalGetAtomNameA", @intFromPtr(&thunkGlobalGetAtomNameA) },
        .{ "GlobalDeleteAtom", @intFromPtr(&thunkGlobalDeleteAtom) },
        .{ "CreateIoCompletionPort", @intFromPtr(&thunkCreateIoCompletionPort) },
        .{ "PostQueuedCompletionStatus", @intFromPtr(&thunkPostQueuedCompletionStatus) },
        .{ "GetQueuedCompletionStatus", @intFromPtr(&thunkGetQueuedCompletionStatus) },
        .{ "CreateJobObjectA", @intFromPtr(&thunkCreateJobObjectA) },
        .{ "AssignProcessToJobObject", @intFromPtr(&thunkAssignProcessToJobObject) },
        .{ "CreateNamedPipeA", @intFromPtr(&thunkCreateNamedPipeA) },
        .{ "ConnectNamedPipe", @intFromPtr(&thunkConnectNamedPipe) },
        .{ "DisconnectNamedPipe", @intFromPtr(&thunkDisconnectNamedPipe) },
        .{ "CreateMailslotA", @intFromPtr(&thunkCreateMailslotA) },
        .{ "VodkaRpcPing", @intFromPtr(&thunkVodkaRpcPing) },
        .{ "VodkaRpcPipeRoundTrip", @intFromPtr(&thunkVodkaRpcPipeRoundTrip) },
        .{ "VodkaRpcMailslotRoundTrip", @intFromPtr(&thunkVodkaRpcMailslotRoundTrip) },
        .{ "VodkaRpcClipboardRoundTrip", @intFromPtr(&thunkVodkaRpcClipboardRoundTrip) },
        .{ "VodkaRpcFileLockTest", @intFromPtr(&thunkVodkaRpcFileLockTest) },
    };
    inline for (map) |entry| {
        if (std.mem.eql(u8, func_name, entry[0])) return entry[1];
    }
    return null;
}

test "kernel_rpc_thunks resolves all 16 Win64 kernel RPC thunks and handles offline fallback cleanly" {
    const names = [_][]const u8{
        "GlobalAddAtomA",
        "GlobalFindAtomA",
        "GlobalGetAtomNameA",
        "GlobalDeleteAtom",
        "CreateIoCompletionPort",
        "PostQueuedCompletionStatus",
        "GetQueuedCompletionStatus",
        "CreateJobObjectA",
        "AssignProcessToJobObject",
        "CreateNamedPipeA",
        "ConnectNamedPipe",
        "DisconnectNamedPipe",
        "CreateMailslotA",
        "VodkaRpcPing",
        "VodkaRpcPipeRoundTrip",
        "VodkaRpcMailslotRoundTrip",
        "VodkaRpcClipboardRoundTrip",
        "VodkaRpcFileLockTest",
    };
    for (names) |name| {
        try std.testing.expect(resolveKernelRpcThunk(name) != null);
    }
    try std.testing.expect(resolveKernelRpcThunk("NonExistentKernelRpcSymbol") == null);

    // Offline fallback behavior when vodkaserver is not connected
    g_rpc_tried = true;
    g_rpc_client = null;
    try std.testing.expectEqual(@as(u32, 0), thunkVodkaRpcPing());
    try std.testing.expectEqual(@as(u16, 0), thunkGlobalAddAtomA("OfflineAtom"));
    try std.testing.expectEqual(@as(usize, 0), thunkCreateIoCompletionPort(0, 0, 0, 1));
    try std.testing.expectEqual(@as(usize, 0), thunkCreateJobObjectA(null, "OfflineJob"));
    try std.testing.expectEqual(INVALID_HANDLE_VALUE, thunkCreateNamedPipeA("\\\\.\\pipe\\x", 0, 0, 1, 64, 64, 0, null));
    try std.testing.expectEqual(INVALID_HANDLE_VALUE, thunkCreateMailslotA("\\\\.\\mailslot\\x", 64, 0, null));
    try std.testing.expectEqual(@as(i32, 0), thunkVodkaRpcFileLockTest(1, 0, 16));
}
