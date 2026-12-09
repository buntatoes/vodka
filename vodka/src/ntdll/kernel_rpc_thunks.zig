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
const linux = std.os.linux;

const INVALID_HANDLE_VALUE: usize = std.math.maxInt(usize);
const RPC_HANDLE_TAG: usize = 0x4000_0000;
const RPC_HANDLE_MASK: usize = 0x0FFF_FFFF;
const LOCAL_IOCP_TAG: usize = 0x5800_0000;
const LOCAL_IOCP_MASK: usize = 0x00FF_FFFF;
const MAX_LOCAL_IOCPS: usize = 1024;
const WAIT_TIMEOUT_WIN32: u32 = 258;
const ERROR_INVALID_PARAMETER_WIN32: u32 = 87;

const Timespec = extern struct { tv_sec: i64, tv_nsec: i64 };

extern "c" fn getpid() c_int;
extern "c" fn clock_gettime(clk_id: c_int, tp: *Timespec) c_int;
extern "c" fn nanosleep(req: *const Timespec, rem: ?*Timespec) c_int;

pub const OverlappedEntry = extern struct {
    completion_key: usize,
    overlapped: usize,
    internal: usize,
    bytes_transferred: u32,
    _pad: u32 = 0,
};

const LocalIocp = struct {
    mutex: std.atomic.Mutex = .unlocked,
    wake_seq: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    queue: std.ArrayListUnmanaged(rpc.IocpPacket) = .empty,
    head: usize = 0,
    refs: usize = 0,
    closed: bool = false,
};

var g_local_iocp_lock: std.atomic.Mutex = .unlocked;
var g_local_iocps: [MAX_LOCAL_IOCPS]?*LocalIocp = @splat(null);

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

inline fn isLocalIocpHandle(h: usize) bool {
    return (h & 0xFF00_0000) == LOCAL_IOCP_TAG;
}

inline fn isRpcHandle(h: usize) bool {
    return (h & 0xF000_0000) == RPC_HANDLE_TAG;
}

fn nowMsMonotonic() u64 {
    var ts: Timespec = .{ .tv_sec = 0, .tv_nsec = 0 };
    _ = clock_gettime(1, &ts);
    return @as(u64, @intCast(@max(ts.tv_sec, 0))) * 1000 + @as(u64, @intCast(@max(ts.tv_nsec, 0))) / 1_000_000;
}

fn sleepMsShort(ms: u32) void {
    const clamped = @min(ms, 2);
    const ts = Timespec{
        .tv_sec = 0,
        .tv_nsec = @as(i64, clamped) * 1_000_000,
    };
    _ = nanosleep(&ts, null);
}

fn iocpFutexWait(addr: *const std.atomic.Value(u32), expected: u32, timeout_ms: u32) void {
    if (builtin.os.tag != .linux) return;
    var ts: linux.timespec = undefined;
    const ts_ptr: ?*const linux.timespec = if (timeout_ms == 0xFFFFFFFF) null else blk: {
        ts = .{
            .sec = @intCast(timeout_ms / 1000),
            .nsec = @intCast((timeout_ms % 1000) * 1_000_000),
        };
        break :blk &ts;
    };
    _ = linux.futex_4arg(
        @ptrCast(@constCast(&addr.raw)),
        .{ .cmd = .WAIT, .private = true },
        expected,
        ts_ptr,
    );
}

fn iocpFutexWake(addr: *const std.atomic.Value(u32), count: u32) void {
    if (builtin.os.tag != .linux) return;
    const clamped: u32 = @min(count, @as(u32, std.math.maxInt(i32)));
    _ = linux.futex_3arg(
        @ptrCast(@constCast(&addr.raw)),
        .{ .cmd = .WAKE, .private = true },
        clamped,
    );
}

fn createLocalIocp() usize {
    const port = std.heap.c_allocator.create(LocalIocp) catch return 0;
    port.* = .{};

    while (!g_local_iocp_lock.tryLock()) std.atomic.spinLoopHint();
    defer g_local_iocp_lock.unlock();

    var idx: usize = 1;
    while (idx < MAX_LOCAL_IOCPS) : (idx += 1) {
        if (g_local_iocps[idx] == null) {
            g_local_iocps[idx] = port;
            return LOCAL_IOCP_TAG | idx;
        }
    }
    std.heap.c_allocator.destroy(port);
    return 0;
}

fn retainLocalIocp(h: usize) ?*LocalIocp {
    if (!isLocalIocpHandle(h)) return null;
    const idx = h & LOCAL_IOCP_MASK;
    if (idx == 0 or idx >= MAX_LOCAL_IOCPS) return null;

    while (!g_local_iocp_lock.tryLock()) std.atomic.spinLoopHint();
    defer g_local_iocp_lock.unlock();

    const port = g_local_iocps[idx] orelse return null;
    if (port.closed) return null;
    port.refs += 1;
    return port;
}

fn releaseLocalIocp(port: *LocalIocp) void {
    var should_free = false;
    while (!g_local_iocp_lock.tryLock()) std.atomic.spinLoopHint();
    if (port.refs > 0) port.refs -= 1;
    if (port.closed and port.refs == 0) should_free = true;
    g_local_iocp_lock.unlock();

    if (should_free) {
        port.queue.deinit(std.heap.c_allocator);
        std.heap.c_allocator.destroy(port);
    }
}

pub fn tryCloseHandle(h: usize) bool {
    if (isLocalIocpHandle(h)) {
        const idx = h & LOCAL_IOCP_MASK;
        if (idx == 0 or idx >= MAX_LOCAL_IOCPS) return false;
        var freed: ?*LocalIocp = null;
        while (!g_local_iocp_lock.tryLock()) std.atomic.spinLoopHint();
        if (g_local_iocps[idx]) |port| {
            g_local_iocps[idx] = null;
            port.closed = true;
            _ = port.wake_seq.fetchAdd(1, .release);
            iocpFutexWake(&port.wake_seq, std.math.maxInt(u32));
            if (port.refs == 0) freed = port;
        }
        g_local_iocp_lock.unlock();
        if (freed) |port| {
            port.queue.deinit(std.heap.c_allocator);
            std.heap.c_allocator.destroy(port);
        }
        return true;
    }
    if (isRpcHandle(h)) {
        if (getRpcClient()) |client| {
            var req = rpc.GenericRequest{ .raw = @splat(0) };
            std.mem.writeInt(u32, req.raw[12..16], decodeRpcHandle(h), .little);
            var dummy: [0]u8 = .{};
            _ = client.call(.close_handle, &req, "", &dummy);
        }
        return true;
    }
    return false;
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
    file_handle: usize,
    existing_port: usize,
    _: usize,
    num_concurrent_threads: u32,
) callconv(win64_cc) usize {
    if (existing_port != 0) return existing_port;
    if (file_handle == 0) {
        os_thunks.thunkSetLastError(ERROR_INVALID_PARAMETER_WIN32);
        return 0;
    }
    if (getRpcClient()) |client| {
        const id = client.createIocp(num_concurrent_threads) orelse return 0;
        return encodeRpcHandle(id);
    }
    return createLocalIocp();
}

pub fn thunkPostQueuedCompletionStatus(
    completion_port: usize,
    bytes_transferred: u32,
    completion_key: usize,
    overlapped: usize,
) callconv(win64_cc) i32 {
    if (completion_port == 0) {
        os_thunks.thunkSetLastError(ERROR_INVALID_PARAMETER_WIN32);
        return 0;
    }
    if (isLocalIocpHandle(completion_port)) {
        const port = retainLocalIocp(completion_port) orelse return 0;
        defer releaseLocalIocp(port);

        while (!port.mutex.tryLock()) std.atomic.spinLoopHint();
        if (port.closed) {
            port.mutex.unlock();
            return 0;
        }
        port.queue.append(std.heap.c_allocator, .{
            .key = completion_key,
            .bytes = bytes_transferred,
            .overlapped = overlapped,
            .status = 0,
        }) catch {
            port.mutex.unlock();
            return 0;
        };
        // Compact head offset periodically to keep FIFO pops O(1) without unbounded growth.
        if (port.head >= 64 and port.head * 2 >= port.queue.items.len) {
            const rem = port.queue.items.len - port.head;
            std.mem.copyForwards(rpc.IocpPacket, port.queue.items[0..rem], port.queue.items[port.head..]);
            port.queue.items.len = rem;
            port.head = 0;
        }
        port.mutex.unlock();
        _ = port.wake_seq.fetchAdd(1, .release);
        iocpFutexWake(&port.wake_seq, 1);
        return 1;
    }
    const client = getRpcClient() orelse return 0;
    const id = decodeRpcHandle(completion_port);
    return if (client.postIocp(id, completion_key, bytes_transferred, overlapped)) 1 else 0;
}

fn popLocalPacket(port: *LocalIocp) ?rpc.IocpPacket {
    if (port.head >= port.queue.items.len) return null;
    const pkt = port.queue.items[port.head];
    port.head += 1;
    if (port.head == port.queue.items.len) {
        port.queue.items.len = 0;
        port.head = 0;
    }
    return pkt;
}

fn waitAndDequeueIocp(
    completion_port: usize,
    lp_bytes: ?*u32,
    lp_key: ?*usize,
    lp_overlapped: ?*usize,
    timeout_ms: u32,
) i32 {
    if (completion_port == 0) {
        os_thunks.thunkSetLastError(ERROR_INVALID_PARAMETER_WIN32);
        return 0;
    }
    const has_deadline = timeout_ms != 0 and timeout_ms != 0xFFFFFFFF;
    const start_ms = if (has_deadline) nowMsMonotonic() else 0;

    if (isLocalIocpHandle(completion_port)) {
        const port = retainLocalIocp(completion_port) orelse return 0;
        defer releaseLocalIocp(port);

        while (true) {
            while (!port.mutex.tryLock()) std.atomic.spinLoopHint();
            if (popLocalPacket(port)) |pkt| {
                port.mutex.unlock();
                if (lp_bytes) |b| b.* = @truncate(pkt.bytes);
                if (lp_key) |k| k.* = @truncate(pkt.key);
                if (lp_overlapped) |o| o.* = @truncate(pkt.overlapped);
                return 1;
            }
            const is_closed = port.closed;
            port.mutex.unlock();

            if (is_closed) return 0;
            if (timeout_ms == 0) {
                os_thunks.thunkSetLastError(WAIT_TIMEOUT_WIN32);
                return 0;
            }
            const rem_ms: u32 = if (timeout_ms == 0xFFFFFFFF)
                0xFFFFFFFF
            else blk: {
                const elapsed = nowMsMonotonic() -| start_ms;
                if (elapsed >= timeout_ms) {
                    os_thunks.thunkSetLastError(WAIT_TIMEOUT_WIN32);
                    return 0;
                }
                break :blk @intCast(timeout_ms - elapsed);
            };
            const snap = port.wake_seq.load(.acquire);
            while (!port.mutex.tryLock()) std.atomic.spinLoopHint();
            const has_pkt = port.head < port.queue.items.len or port.closed;
            port.mutex.unlock();
            if (!has_pkt) {
                iocpFutexWait(&port.wake_seq, snap, rem_ms);
            }
        }
    }

    const client = getRpcClient() orelse return 0;
    const id = decodeRpcHandle(completion_port);
    while (true) {
        if (client.dequeueIocp(id)) |pkt| {
            if (lp_bytes) |b| b.* = @truncate(pkt.bytes);
            if (lp_key) |k| k.* = @truncate(pkt.key);
            if (lp_overlapped) |o| o.* = @truncate(pkt.overlapped);
            return 1;
        }
        if (timeout_ms == 0) {
            os_thunks.thunkSetLastError(WAIT_TIMEOUT_WIN32);
            return 0;
        }
        if (has_deadline) {
            const elapsed = nowMsMonotonic() -| start_ms;
            if (elapsed >= timeout_ms) {
                os_thunks.thunkSetLastError(WAIT_TIMEOUT_WIN32);
                return 0;
            }
            sleepMsShort(@intCast(timeout_ms - elapsed));
        } else {
            sleepMsShort(2);
        }
    }
}

pub fn thunkGetQueuedCompletionStatus(
    completion_port: usize,
    lp_bytes: ?*u32,
    lp_key: ?*usize,
    lp_overlapped: ?*usize,
    timeout_ms: u32,
) callconv(win64_cc) i32 {
    return waitAndDequeueIocp(completion_port, lp_bytes, lp_key, lp_overlapped, timeout_ms);
}

pub fn thunkGetQueuedCompletionStatusEx(
    completion_port: usize,
    entries_opt: ?[*]OverlappedEntry,
    count: u32,
    num_removed_opt: ?*u32,
    timeout_ms: u32,
    _: i32,
) callconv(win64_cc) i32 {
    const num_removed = num_removed_opt orelse {
        os_thunks.thunkSetLastError(ERROR_INVALID_PARAMETER_WIN32);
        return 0;
    };
    num_removed.* = 0;
    const entries = entries_opt orelse {
        os_thunks.thunkSetLastError(ERROR_INVALID_PARAMETER_WIN32);
        return 0;
    };
    if (count == 0 or completion_port == 0) {
        os_thunks.thunkSetLastError(ERROR_INVALID_PARAMETER_WIN32);
        return 0;
    }

    var b: u32 = 0;
    var k: usize = 0;
    var o: usize = 0;
    if (waitAndDequeueIocp(completion_port, &b, &k, &o, timeout_ms) == 0) {
        return 0;
    }
    entries[0] = .{
        .completion_key = k,
        .overlapped = o,
        .internal = 0,
        .bytes_transferred = b,
    };
    var removed: u32 = 1;
    while (removed < count) {
        if (waitAndDequeueIocp(completion_port, &b, &k, &o, 0) == 0) break;
        entries[removed] = .{
            .completion_key = k,
            .overlapped = o,
            .internal = 0,
            .bytes_transferred = b,
        };
        removed += 1;
    }
    num_removed.* = removed;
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
