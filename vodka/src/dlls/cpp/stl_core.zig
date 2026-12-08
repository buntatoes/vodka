// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch MSVC C++ Standard Library (STL) core runtime engine.
// Shared foundation for msvcp140.dll, msvcp140_1.dll, msvcp140_2.dll,
// msvcp140_atomic_wait.dll, msvcp140_codecvt_ids.dll, msvcp60..msvcp120,
// msvcirt.dll, and msvcm80/msvcm90 managed CRT bridges.
//
// Designed for link_libc = false across x86_64-windows-gnu, x86-windows-gnu,
// and aarch64-windows-gnu (strictly 32-bit atomic safe, zero OS syscalls).

const std = @import("std");
const builtin = @import("builtin");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const win_cc: std.builtin.CallingConvention = if (builtin.os.tag == .windows) .winapi else .c;
pub const DllBool = if (builtin.os.tag == .windows) std.os.windows.BOOL else i32;

pub fn dllTrue() DllBool {
    return if (builtin.os.tag == .windows) .TRUE else 1;
}

pub fn dllFalse() DllBool {
    return if (builtin.os.tag == .windows) .FALSE else 0;
}

// ============================================================================
// Internal 32-bit-Safe Spinlock & Monotonic Clock Primitives
// ============================================================================

pub const SpinLock = struct {
    state: std.atomic.Value(u32) = .init(0),

    pub fn lock(self: *SpinLock) void {
        while (self.state.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
            std.atomic.spinLoopHint();
        }
    }

    pub fn unlock(self: *SpinLock) void {
        self.state.store(0, .release);
    }
};

// 64-bit monotonic tick counter stored as hi/lo u32 under a spinlock (i386 safe).
// Initialized to 1_000_000_000 (100 seconds in 100ns units) so callers always
// observe a positive, strictly non-decreasing baseline.
var g_clock_lock: SpinLock = .{};
var g_ticks_lo: u32 = 1_000_000_000;
var g_ticks_hi: u32 = 0;
var g_qpc_lo: u32 = 10_000_000;
var g_qpc_hi: u32 = 0;

pub const QPC_FREQUENCY: i64 = 10_000_000; // 10 MHz (100ns per tick)
pub const TICKS_PER_SEC: i64 = 10_000_000;
pub const TICKS_PER_MSEC: i64 = 10_000;
pub const NSEC_PER_TICK: i64 = 100;
pub const TIME_UTC: c_int = 1;

fn readAndBumpClock(lo: *u32, hi: *u32, delta: u32) i64 {
    g_clock_lock.lock();
    defer g_clock_lock.unlock();
    const cur: u64 = (@as(u64, hi.*) << 32) | @as(u64, lo.*);
    const next: u64 = cur + @as(u64, delta);
    lo.* = @truncate(next);
    hi.* = @truncate(next >> 32);
    return @bitCast(cur);
}

fn readClock(lo: *u32, hi: *u32) i64 {
    g_clock_lock.lock();
    defer g_clock_lock.unlock();
    const cur: u64 = (@as(u64, hi.*) << 32) | @as(u64, lo.*);
    return @bitCast(cur);
}

fn advanceClockBy(lo: *u32, hi: *u32, delta_u64: u64) void {
    g_clock_lock.lock();
    defer g_clock_lock.unlock();
    const cur: u64 = (@as(u64, hi.*) << 32) | @as(u64, lo.*);
    const next: u64 = cur +% delta_u64;
    lo.* = @truncate(next);
    hi.* = @truncate(next >> 32);
}

// ============================================================================
// Section 1: C++11/14/17/20 Threading, Mutex, Condvar & Time Runtime
// ============================================================================

pub const THRD_SUCCESS: c_int = 0;
pub const THRD_NOMEM: c_int = 1;
pub const THRD_TIMEDOUT: c_int = 2;
pub const THRD_BUSY: c_int = 3;
pub const THRD_ERROR: c_int = 4;

pub const MTX_PLAIN: c_int = 0x01;
pub const MTX_TRY: c_int = 0x02;
pub const MTX_TIMED: c_int = 0x04;
pub const MTX_RECURSIVE: c_int = 0x100;

pub const ThrdId = u32;

pub const ThrdT = extern struct {
    hnd: ?*anyopaque = null,
    id: ThrdId = 0,
};

pub const ThrdStartFn = *const fn (?*anyopaque) callconv(.c) c_int;

pub const Xtime = extern struct {
    sec: i64 = 0,
    nsec: i32 = 0,
};

const MTX_MAGIC: u32 = 0x564D5458; // "VMTX"
const CND_MAGIC: u32 = 0x56434E44; // "VCND"

// Compact 40-byte in-situ layout: safely fits inside both 32-bit (48B) and 64-bit (80B) MSVC buffers.
pub const MtxInternal = extern struct {
    mtype: c_int = 0,
    lock_state: u32 = 0,
    owner_id: u32 = 0,
    count: u32 = 0,
    magic: u32 = 0,
    pool_index: u32 = 0xFFFF_FFFF,
    concrt_cs: [4]u32 = .{ 0, 0, 0, 0 },
};

// Compact 32-byte in-situ layout: safely fits inside both 32-bit (40B) and 64-bit (72B) MSVC buffers.
pub const CndInternal = extern struct {
    magic: u32 = 0,
    seq: u32 = 0,
    waiters: u32 = 0,
    signaled: u32 = 0,
    lock_state: u32 = 0,
    pool_index: u32 = 0xFFFF_FFFF,
    reserved: [2]u32 = .{ 0, 0 },
};

pub const MtxT = ?*MtxInternal;
pub const CndT = ?*CndInternal;

const MAX_THREADS: usize = 64;
const MAX_POOLED_MTX: usize = 128;
const MAX_POOLED_CND: usize = 128;
const MAX_EXIT_BROADCASTS: usize = 32;

const ThreadSlot = struct {
    active: bool = false,
    joined: bool = false,
    detached: bool = false,
    id: ThrdId = 0,
    exit_code: c_int = 0,
};

const ExitBroadcastEntry = struct {
    active: bool = false,
    owner_tid: ThrdId = 0,
    cnd: CndT = null,
    mtx: MtxT = null,
    res_ptr: ?*c_int = null,
};

var g_thrd_lock: SpinLock = .{};
var g_next_tid: std.atomic.Value(u32) = .init(100);
var g_current_tid: std.atomic.Value(u32) = .init(1);
var g_threads: [MAX_THREADS]ThreadSlot = @splat(.{});

var g_pool_lock: SpinLock = .{};
var g_mtx_pool: [MAX_POOLED_MTX]MtxInternal = @splat(.{});
var g_mtx_used: [MAX_POOLED_MTX]bool = @splat(false);
var g_cnd_pool: [MAX_POOLED_CND]CndInternal = @splat(.{});
var g_cnd_used: [MAX_POOLED_CND]bool = @splat(false);

var g_exit_lock: SpinLock = .{};
var g_exit_entries: [MAX_EXIT_BROADCASTS]ExitBroadcastEntry = @splat(.{});

pub fn thrdId() ThrdId {
    return g_current_tid.load(.monotonic);
}

pub fn thrdCurrent() ThrdT {
    const tid = thrdId();
    return .{
        .hnd = @ptrFromInt(@as(usize, tid)),
        .id = tid,
    };
}

pub fn thrdHardwareConcurrency() u32 {
    return 8;
}

pub fn thrdSleep(xt: ?*const Xtime) void {
    if (xt) |t| {
        if (t.sec > 0 or t.nsec > 0) {
            const sec_ticks: u64 = if (t.sec > 0) @as(u64, @intCast(t.sec)) *% @as(u64, @intCast(TICKS_PER_SEC)) else 0;
            const nsec_ticks: u64 = if (t.nsec > 0) @as(u64, @intCast(@divTrunc(t.nsec, 100))) else 0;
            const total = sec_ticks +% nsec_ticks;
            // Advance virtual clock smoothly without hanging cooperative callers.
            advanceClockBy(&g_ticks_lo, &g_ticks_hi, if (total > 0) total else 1);
        }
    }
    std.atomic.spinLoopHint();
}

pub fn thrdYield() void {
    std.atomic.spinLoopHint();
}

pub fn thrdEqual(a: ThrdT, b: ThrdT) c_int {
    return if (a.id == b.id) 1 else 0;
}

pub fn thrdStart(thr: ?*ThrdT, func: ?ThrdStartFn, arg: ?*anyopaque) c_int {
    const out = thr orelse return THRD_ERROR;
    const f = func orelse return THRD_ERROR;

    const new_id = g_next_tid.fetchAdd(1, .monotonic);
    var slot_idx: ?usize = null;

    g_thrd_lock.lock();
    for (&g_threads, 0..) |*slot, i| {
        if (!slot.active or slot.joined or slot.detached) {
            slot.* = .{
                .active = true,
                .joined = false,
                .detached = false,
                .id = new_id,
                .exit_code = 0,
            };
            slot_idx = i;
            break;
        }
    }
    g_thrd_lock.unlock();

    const idx = slot_idx orelse return THRD_NOMEM;

    // Run cooperatively under the assigned thread ID so from-scratch link_libc=false
    // DLLs deliver deterministic execution and real exit codes for _Thrd_join.
    const prev_tid = g_current_tid.swap(new_id, .acq_rel);
    const result = f(arg);
    cndDoBroadcastAtThreadExit();
    g_current_tid.store(prev_tid, .release);

    g_thrd_lock.lock();
    g_threads[idx].exit_code = result;
    g_thrd_lock.unlock();

    out.* = .{
        .hnd = @ptrFromInt(idx + 1),
        .id = new_id,
    };
    return THRD_SUCCESS;
}

pub fn thrdJoin(thr: ThrdT, code: ?*c_int) c_int {
    g_thrd_lock.lock();
    defer g_thrd_lock.unlock();
    for (&g_threads) |*slot| {
        if (slot.active and slot.id == thr.id) {
            if (slot.joined or slot.detached) return THRD_ERROR;
            slot.joined = true;
            slot.active = false;
            if (code) |out| out.* = slot.exit_code;
            return THRD_SUCCESS;
        }
    }
    return THRD_ERROR;
}

pub fn thrdDetach(thr: ThrdT) c_int {
    g_thrd_lock.lock();
    defer g_thrd_lock.unlock();
    for (&g_threads) |*slot| {
        if (slot.active and slot.id == thr.id) {
            if (slot.joined or slot.detached) return THRD_ERROR;
            slot.detached = true;
            slot.active = false;
            return THRD_SUCCESS;
        }
    }
    return THRD_ERROR;
}

pub fn mtxInitInSitu(mtx: MtxT, mtype: c_int) void {
    const m = mtx orelse return;
    m.* = .{
        .mtype = mtype,
        .lock_state = 0,
        .owner_id = 0,
        .count = 0,
        .magic = MTX_MAGIC,
        .pool_index = 0xFFFF_FFFF,
        .concrt_cs = .{ 0, 0, 0, 0 },
    };
}

pub fn mtxInit(mtx_out: ?*MtxT, mtype: c_int) c_int {
    const out = mtx_out orelse return THRD_ERROR;
    g_pool_lock.lock();
    defer g_pool_lock.unlock();
    for (&g_mtx_used, 0..) |*used, i| {
        if (!used.*) {
            used.* = true;
            mtxInitInSitu(&g_mtx_pool[i], mtype);
            g_mtx_pool[i].pool_index = @intCast(i);
            out.* = &g_mtx_pool[i];
            return THRD_SUCCESS;
        }
    }
    out.* = null;
    return THRD_NOMEM;
}

pub fn mtxDestroyInSitu(mtx: MtxT) void {
    const m = mtx orelse return;
    m.magic = 0;
    m.lock_state = 0;
    m.owner_id = 0;
    m.count = 0;
}

pub fn mtxDestroy(mtx: MtxT) void {
    const m = mtx orelse return;
    const idx = m.pool_index;
    mtxDestroyInSitu(m);
    if (idx < MAX_POOLED_MTX) {
        g_pool_lock.lock();
        g_mtx_used[idx] = false;
        g_pool_lock.unlock();
    }
}

fn mtxAcquireInternal(m: *MtxInternal, try_only: bool) c_int {
    const tid = thrdId();
    const is_recursive = (m.mtype & MTX_RECURSIVE) != 0;

    // Fast path for recursive re-entry by current owner.
    if (m.owner_id == tid and m.count > 0) {
        if (is_recursive) {
            m.count += 1;
            return THRD_SUCCESS;
        }
        return THRD_BUSY;
    }

    const lock_ptr: *std.atomic.Value(u32) = @ptrCast(&m.lock_state);
    if (try_only) {
        if (lock_ptr.cmpxchgStrong(0, 1, .acquire, .monotonic) != null) {
            return THRD_BUSY;
        }
    } else {
        while (lock_ptr.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
            std.atomic.spinLoopHint();
        }
    }
    m.owner_id = tid;
    m.count = 1;
    return THRD_SUCCESS;
}

pub fn mtxLock(mtx: MtxT) c_int {
    const m = mtx orelse return THRD_ERROR;
    return mtxAcquireInternal(m, false);
}

pub fn mtxTrylock(mtx: MtxT) c_int {
    const m = mtx orelse return THRD_ERROR;
    return mtxAcquireInternal(m, true);
}

pub fn mtxTimedlock(mtx: MtxT, xt: ?*const Xtime) c_int {
    const m = mtx orelse return THRD_ERROR;
    if ((m.mtype & MTX_TIMED) == 0) return THRD_ERROR;
    if (mtxAcquireInternal(m, true) == THRD_SUCCESS) return THRD_SUCCESS;
    if (xt) |target| {
        const wait_ms = xtimeDiffToMillis(target);
        if (wait_ms > 0) {
            // Brief spin window before timing out.
            var spins: u32 = 0;
            while (spins < 64) : (spins += 1) {
                std.atomic.spinLoopHint();
                if (mtxAcquireInternal(m, true) == THRD_SUCCESS) return THRD_SUCCESS;
            }
        }
    }
    return THRD_TIMEDOUT;
}

pub fn mtxUnlock(mtx: MtxT) c_int {
    const m = mtx orelse return THRD_ERROR;
    if (m.count == 0) return THRD_ERROR;
    m.count -= 1;
    if (m.count == 0) {
        m.owner_id = 0;
        const lock_ptr: *std.atomic.Value(u32) = @ptrCast(&m.lock_state);
        lock_ptr.store(0, .release);
    }
    return THRD_SUCCESS;
}

pub fn mtxCurrentOwns(mtx: MtxT) c_int {
    const m = mtx orelse return 0;
    return if (m.count > 0 and m.owner_id == thrdId()) 1 else 0;
}

pub fn mtxClearOwner(mtx: MtxT) void {
    const m = mtx orelse return;
    m.owner_id = 0;
    m.count = 0;
}

pub fn mtxResetOwner(mtx: MtxT) void {
    const m = mtx orelse return;
    m.owner_id = thrdId();
    if (m.count == 0) m.count = 1;
}

pub fn mtxGetconcrtcs(mtx: MtxT) ?*anyopaque {
    const m = mtx orelse return null;
    return @ptrCast(&m.concrt_cs[0]);
}

pub fn cndInitInSitu(cnd: CndT) void {
    const c = cnd orelse return;
    c.* = .{
        .magic = CND_MAGIC,
        .seq = 0,
        .waiters = 0,
        .signaled = 0,
        .lock_state = 0,
        .pool_index = 0xFFFF_FFFF,
        .reserved = .{ 0, 0 },
    };
}

pub fn cndInit(cnd_out: ?*CndT) c_int {
    const out = cnd_out orelse return THRD_ERROR;
    g_pool_lock.lock();
    defer g_pool_lock.unlock();
    for (&g_cnd_used, 0..) |*used, i| {
        if (!used.*) {
            used.* = true;
            cndInitInSitu(&g_cnd_pool[i]);
            g_cnd_pool[i].pool_index = @intCast(i);
            out.* = &g_cnd_pool[i];
            return THRD_SUCCESS;
        }
    }
    out.* = null;
    return THRD_NOMEM;
}

pub fn cndDestroyInSitu(cnd: CndT) void {
    const c = cnd orelse return;
    c.magic = 0;
    c.waiters = 0;
    c.signaled = 0;
}

pub fn cndDestroy(cnd: CndT) void {
    const c = cnd orelse return;
    const idx = c.pool_index;
    cndDestroyInSitu(c);
    if (idx < MAX_POOLED_CND) {
        g_pool_lock.lock();
        g_cnd_used[idx] = false;
        g_pool_lock.unlock();
    }
}

pub fn cndSignal(cnd: CndT) c_int {
    const c = cnd orelse return THRD_ERROR;
    const seq_ptr: *std.atomic.Value(u32) = @ptrCast(&c.seq);
    const sig_ptr: *std.atomic.Value(u32) = @ptrCast(&c.signaled);
    _ = seq_ptr.fetchAdd(1, .acq_rel);
    _ = sig_ptr.fetchAdd(1, .release);
    return THRD_SUCCESS;
}

pub fn cndBroadcast(cnd: CndT) c_int {
    const c = cnd orelse return THRD_ERROR;
    const seq_ptr: *std.atomic.Value(u32) = @ptrCast(&c.seq);
    const sig_ptr: *std.atomic.Value(u32) = @ptrCast(&c.signaled);
    _ = seq_ptr.fetchAdd(1, .acq_rel);
    sig_ptr.store(0xFFFF, .release);
    return THRD_SUCCESS;
}

pub fn cndWait(cnd: CndT, mtx: MtxT) c_int {
    const c = cnd orelse return THRD_ERROR;
    const m = mtx orelse return THRD_ERROR;
    const waiters_ptr: *std.atomic.Value(u32) = @ptrCast(&c.waiters);
    const sig_ptr: *std.atomic.Value(u32) = @ptrCast(&c.signaled);
    _ = waiters_ptr.fetchAdd(1, .acq_rel);
    _ = mtxUnlock(m);

    // Consume pending signal if present; in single-threaded cooperative execution
    // avoid infinite deadlock by returning after a brief yield if uncontended.
    var spins: u32 = 0;
    while (spins < 32) : (spins += 1) {
        const s = sig_ptr.load(.acquire);
        if (s > 0) {
            _ = sig_ptr.cmpxchgWeak(s, s - 1, .acq_rel, .monotonic);
            break;
        }
        std.atomic.spinLoopHint();
    }

    _ = waiters_ptr.fetchSub(1, .acq_rel);
    return mtxLock(m);
}

pub fn cndTimedwait(cnd: CndT, mtx: MtxT, xt: ?*const Xtime) c_int {
    const c = cnd orelse return THRD_ERROR;
    const m = mtx orelse return THRD_ERROR;
    const sig_ptr: *std.atomic.Value(u32) = @ptrCast(&c.signaled);
    _ = mtxUnlock(m);

    const s = sig_ptr.load(.acquire);
    if (s > 0) {
        _ = sig_ptr.cmpxchgWeak(s, s - 1, .acq_rel, .monotonic);
        _ = mtxLock(m);
        return THRD_SUCCESS;
    }

    const wait_ms = if (xt) |t| xtimeDiffToMillis(t) else 0;
    if (wait_ms > 0) {
        std.atomic.spinLoopHint();
    }
    _ = mtxLock(m);
    return THRD_TIMEDOUT;
}

pub fn cndRegisterAtThreadExit(cnd: CndT, mtx: MtxT, p: ?*c_int) void {
    g_exit_lock.lock();
    defer g_exit_lock.unlock();
    const tid = thrdId();
    for (&g_exit_entries) |*entry| {
        if (!entry.active) {
            entry.* = .{
                .active = true,
                .owner_tid = tid,
                .cnd = cnd,
                .mtx = mtx,
                .res_ptr = p,
            };
            return;
        }
    }
}

pub fn cndUnregisterAtThreadExit(mtx: MtxT) void {
    g_exit_lock.lock();
    defer g_exit_lock.unlock();
    for (&g_exit_entries) |*entry| {
        if (entry.active and entry.mtx == mtx) {
            entry.active = false;
        }
    }
}

pub fn cndDoBroadcastAtThreadExit() void {
    const tid = thrdId();
    var pending: [MAX_EXIT_BROADCASTS]ExitBroadcastEntry = @splat(.{});
    var count: usize = 0;

    g_exit_lock.lock();
    for (&g_exit_entries) |*entry| {
        if (entry.active and entry.owner_tid == tid) {
            pending[count] = entry.*;
            count += 1;
            entry.active = false;
        }
    }
    g_exit_lock.unlock();

    for (pending[0..count]) |item| {
        if (item.res_ptr) |rp| rp.* = 1;
        if (item.cnd) |c| _ = cndBroadcast(c);
        if (item.mtx) |m| _ = mtxUnlock(m);
    }
}

pub fn xtimeGetTicks() i64 {
    return readAndBumpClock(&g_ticks_lo, &g_ticks_hi, 1);
}

pub fn xtimeGet(xt: ?*Xtime, kind: c_int) c_int {
    if (kind != TIME_UTC) return 0;
    const out = xt orelse return 0;
    const ticks = xtimeGetTicks();
    out.sec = @divTrunc(ticks, TICKS_PER_SEC);
    out.nsec = @intCast(@rem(ticks, TICKS_PER_SEC) * NSEC_PER_TICK);
    return TIME_UTC;
}

pub fn xtimeDiffToMillis2(xt1: ?*const Xtime, xt2: ?*const Xtime) u32 {
    const a = xt1 orelse return 0;
    const b = xt2 orelse return 0;
    const diff_sec = a.sec - b.sec;
    const diff_nsec = @as(i64, a.nsec) - @as(i64, b.nsec);
    const total_nsec = diff_sec * 1_000_000_000 + diff_nsec;
    if (total_nsec <= 0) return 0;
    const ms: i64 = @divTrunc(total_nsec + 999_999, 1_000_000);
    if (ms >= 0xFFFF_FFFE) return 0xFFFF_FFFE;
    return @intCast(ms);
}

pub fn xtimeDiffToMillis(xt: ?*const Xtime) u32 {
    const target = xt orelse return 0;
    var now: Xtime = .{};
    const ticks = readClock(&g_ticks_lo, &g_ticks_hi);
    now.sec = @divTrunc(ticks, TICKS_PER_SEC);
    now.nsec = @intCast(@rem(ticks, TICKS_PER_SEC) * NSEC_PER_TICK);
    return xtimeDiffToMillis2(target, &now);
}

pub fn queryPerfCounter() i64 {
    return readAndBumpClock(&g_qpc_lo, &g_qpc_hi, 10);
}

pub fn queryPerfFrequency() i64 {
    return QPC_FREQUENCY;
}

// ============================================================================
// Section 2: C++20 Atomic Wait, Parallel Algorithms, Threadpool & TZDB
// ============================================================================

pub const AtomicWaitCompareFn = *const fn (?*const anyopaque, ?*const anyopaque, usize) callconv(.c) bool;
pub const ThreadpoolWorkCallback = *const fn (?*anyopaque, ?*anyopaque, ?*anyopaque) callconv(win_cc) void;

const MAX_WAIT_SLOTS: usize = 64;
const WaitSlot = struct {
    addr: usize = 0,
    epoch: std.atomic.Value(u32) = .init(0),
};

var g_atomic_api_level: std.atomic.Value(u32) = .init(2);
var g_wait_slots: [MAX_WAIT_SLOTS]WaitSlot = initWaitSlots();

fn initWaitSlots() [MAX_WAIT_SLOTS]WaitSlot {
    var slots: [MAX_WAIT_SLOTS]WaitSlot = undefined;
    for (&slots) |*s| {
        s.* = .{ .addr = 0, .epoch = .init(0) };
    }
    return slots;
}

fn slotIndexForAddr(ptr: ?*const anyopaque) usize {
    const addr = @intFromPtr(ptr);
    return ((addr >> 3) ^ (addr >> 9)) & (MAX_WAIT_SLOTS - 1);
}

fn bytesEqual(a: ?*const anyopaque, b: ?*const anyopaque, size: usize) bool {
    const pa: [*]const u8 = @ptrCast(a orelse return false);
    const pb: [*]const u8 = @ptrCast(b orelse return false);
    for (0..size) |i| {
        if (pa[i] != pb[i]) return false;
    }
    return true;
}

pub fn atomicWaitDirect(
    storage: ?*const anyopaque,
    comparand: ?*const anyopaque,
    size: usize,
    remaining_timeout: u32,
) c_int {
    if (storage == null or comparand == null or size == 0) return 0;
    const idx = slotIndexForAddr(storage);
    const start_epoch = g_wait_slots[idx].epoch.load(.acquire);

    if (!bytesEqual(storage, comparand, size)) return 1;
    if (remaining_timeout == 0) return 0;

    // Bounded cooperative poll for notification or value change.
    const max_spins: u32 = if (remaining_timeout > 64) 64 else remaining_timeout;
    var i: u32 = 0;
    while (i < max_spins) : (i += 1) {
        if (!bytesEqual(storage, comparand, size)) return 1;
        if (g_wait_slots[idx].epoch.load(.acquire) != start_epoch) return 1;
        std.atomic.spinLoopHint();
    }
    return if (!bytesEqual(storage, comparand, size)) 1 else 0;
}

pub fn atomicWaitIndirect(
    storage: ?*const anyopaque,
    comparand: ?*const anyopaque,
    size: usize,
    _: ?*anyopaque,
    cmp_fn: ?AtomicWaitCompareFn,
    remaining_timeout: u32,
) c_int {
    if (storage == null or comparand == null) return 0;
    const idx = slotIndexForAddr(storage);
    const start_epoch = g_wait_slots[idx].epoch.load(.acquire);

    const is_eq = if (cmp_fn) |f| f(storage, comparand, size) else bytesEqual(storage, comparand, size);
    if (!is_eq) return 1;
    if (remaining_timeout == 0) return 0;

    const max_spins: u32 = if (remaining_timeout > 64) 64 else remaining_timeout;
    var i: u32 = 0;
    while (i < max_spins) : (i += 1) {
        const still_eq = if (cmp_fn) |f| f(storage, comparand, size) else bytesEqual(storage, comparand, size);
        if (!still_eq) return 1;
        if (g_wait_slots[idx].epoch.load(.acquire) != start_epoch) return 1;
        std.atomic.spinLoopHint();
    }
    return 0;
}

pub fn atomicNotifyOneDirect(storage: ?*const anyopaque) void {
    if (storage == null) return;
    const idx = slotIndexForAddr(storage);
    _ = g_wait_slots[idx].epoch.fetchAdd(1, .acq_rel);
}

pub fn atomicNotifyAllDirect(storage: ?*const anyopaque) void {
    atomicNotifyOneDirect(storage);
}

pub fn atomicNotifyOneIndirect(storage: ?*const anyopaque) void {
    atomicNotifyOneDirect(storage);
}

pub fn atomicNotifyAllIndirect(storage: ?*const anyopaque) void {
    atomicNotifyOneDirect(storage);
}

pub fn atomicWaitGetDeadline(timeout_ms: u64) u64 {
    if (timeout_ms == 0xFFFF_FFFF or timeout_ms == std.math.maxInt(u64)) {
        return std.math.maxInt(u64);
    }
    const now_ms: u64 = @intCast(@divTrunc(readClock(&g_ticks_lo, &g_ticks_hi), TICKS_PER_MSEC));
    return now_ms +| timeout_ms;
}

pub fn atomicWaitGetRemainingTimeout(deadline_ms: u64) u32 {
    if (deadline_ms == std.math.maxInt(u64)) return 0xFFFF_FFFF;
    const now_ms: u64 = @intCast(@divTrunc(readClock(&g_ticks_lo, &g_ticks_hi), TICKS_PER_MSEC));
    if (deadline_ms <= now_ms) return 0;
    const rem = deadline_ms - now_ms;
    return if (rem >= 0xFFFF_FFFE) 0xFFFF_FFFE else @intCast(rem);
}

pub fn atomicSetApiLevel(requested: u32) u32 {
    const clamped: u32 = if (requested > 2) 2 else requested;
    g_atomic_api_level.store(clamped, .release);
    return clamped;
}

// Shared Mutex for Instance (used by std::shared_mutex / <atomic> lock pools)
const MAX_SHARED_MUTEX_INSTANCES: usize = 64;
const SharedMutexSlot = struct {
    in_use: bool = false,
    id: usize = 0,
    ref_count: u32 = 0,
    srw_lock: usize = 0,
};

var g_smtx_lock: SpinLock = .{};
var g_smtx_slots: [MAX_SHARED_MUTEX_INSTANCES]SharedMutexSlot = @splat(.{});

pub fn acquireSharedMutexForInstance(id: usize) ?*anyopaque {
    g_smtx_lock.lock();
    defer g_smtx_lock.unlock();
    var free_idx: ?usize = null;
    for (&g_smtx_slots, 0..) |*slot, i| {
        if (slot.in_use and slot.id == id) {
            slot.ref_count += 1;
            return @ptrCast(&slot.srw_lock);
        }
        if (!slot.in_use and free_idx == null) {
            free_idx = i;
        }
    }
    if (free_idx) |idx| {
        g_smtx_slots[idx] = .{
            .in_use = true,
            .id = id,
            .ref_count = 1,
            .srw_lock = 0,
        };
        return @ptrCast(&g_smtx_slots[idx].srw_lock);
    }
    return null;
}

pub fn releaseSharedMutexForInstance(id: usize) void {
    g_smtx_lock.lock();
    defer g_smtx_lock.unlock();
    for (&g_smtx_slots) |*slot| {
        if (slot.in_use and slot.id == id) {
            if (slot.ref_count > 1) {
                slot.ref_count -= 1;
            } else {
                slot.in_use = false;
                slot.ref_count = 0;
                slot.id = 0;
                slot.srw_lock = 0;
            }
            return;
        }
    }
}

pub fn parallelAlgorithmsHwThreads() u32 {
    return thrdHardwareConcurrency();
}

// Parallel Threadpool Work Items
const MAX_TP_WORKS: usize = 64;
const TpWorkItem = struct {
    in_use: bool = false,
    callback: ?ThreadpoolWorkCallback = null,
    context: ?*anyopaque = null,
    completed: std.atomic.Value(u32) = .init(0),
};

var g_tp_lock: SpinLock = .{};
var g_tp_works: [MAX_TP_WORKS]TpWorkItem = initTpWorks();

fn initTpWorks() [MAX_TP_WORKS]TpWorkItem {
    var items: [MAX_TP_WORKS]TpWorkItem = undefined;
    for (&items) |*item| {
        item.* = .{ .in_use = false, .callback = null, .context = null, .completed = .init(0) };
    }
    return items;
}

pub fn createThreadpoolWork(cb: ?ThreadpoolWorkCallback, ctx: ?*anyopaque, _: ?*anyopaque) ?*anyopaque {
    if (cb == null) return null;
    g_tp_lock.lock();
    defer g_tp_lock.unlock();
    for (&g_tp_works) |*item| {
        if (!item.in_use) {
            item.in_use = true;
            item.callback = cb;
            item.context = ctx;
            item.completed.store(0, .release);
            return @ptrCast(item);
        }
    }
    return null;
}

pub fn submitThreadpoolWork(work: ?*anyopaque) void {
    const item: *TpWorkItem = @ptrCast(@alignCast(work orelse return));
    if (!item.in_use) return;
    if (item.callback) |cb| {
        cb(null, item.context, work);
        _ = item.completed.fetchAdd(1, .acq_rel);
    }
}

pub fn bulkSubmitThreadpoolWork(work: ?*anyopaque, submissions: usize) void {
    const item: *TpWorkItem = @ptrCast(@alignCast(work orelse return));
    if (!item.in_use) return;
    if (item.callback) |cb| {
        for (0..submissions) |_| {
            cb(null, item.context, work);
            _ = item.completed.fetchAdd(1, .acq_rel);
        }
    }
}

pub fn waitForThreadpoolWorkCallbacks(_: ?*anyopaque, _: c_int) void {
    // Submissions complete synchronously in from-scratch cooperative pool.
}

pub fn closeThreadpoolWork(work: ?*anyopaque) void {
    const item: *TpWorkItem = @ptrCast(@alignCast(work orelse return));
    g_tp_lock.lock();
    defer g_tp_lock.unlock();
    item.in_use = false;
    item.callback = null;
    item.context = null;
}

// C++20 TZDB (Time Zone Database)
pub const TzdbTimeZonesInfo = extern struct {
    err: i32 = 0,
    version: ?[*:0]const u8 = null,
    num_time_zones: usize = 0,
    names: ?[*]const [*:0]const u8 = null,
    links: ?[*]const [*:0]const u8 = null,
};

pub const TzdbCurrentZoneInfo = extern struct {
    err: i32 = 0,
    tz_name: ?[*:0]const u8 = null,
};

const g_tz_names = [_][*:0]const u8{
    "UTC",
    "Etc/UTC",
    "Etc/GMT",
    "America/New_York",
    "America/Chicago",
    "America/Denver",
    "America/Los_Angeles",
    "Europe/London",
    "Europe/Berlin",
    "Asia/Tokyo",
};

const g_tz_links = [_][*:0]const u8{
    "Etc/UTC",
    "Etc/UTC",
    "Etc/UTC",
    "",
    "",
    "",
    "",
    "",
    "",
    "",
};

var g_tzdb_info = TzdbTimeZonesInfo{
    .err = 0,
    .version = "2026a",
    .num_time_zones = g_tz_names.len,
    .names = &g_tz_names,
    .links = &g_tz_links,
};

var g_tzdb_current = TzdbCurrentZoneInfo{
    .err = 0,
    .tz_name = "UTC",
};

pub fn tzdbGetTimeZones() ?*TzdbTimeZonesInfo {
    return &g_tzdb_info;
}

pub fn tzdbDeleteTimeZones(_: ?*TzdbTimeZonesInfo) void {}

pub fn tzdbGetCurrentZone() ?*TzdbCurrentZoneInfo {
    return &g_tzdb_current;
}

pub fn tzdbDeleteCurrentZone(_: ?*TzdbCurrentZoneInfo) void {}

// ============================================================================
// Section 3: C++17 Special Mathematical Functions (Real Numerical Engine)
// ============================================================================

const PI: f64 = 3.14159265358979323846264338327950288;
const EULER_GAMMA: f64 = 0.57721566490153286060651209008240243;
const LN_SQRT_2PI: f64 = 0.91893853320467274178032973640561764;

// Lanczos g=7, n=9 approximation for log(Gamma(z)) (Re(z) >= 0.5).
const LANCZOS_COEFFS = [_]f64{
    0.99999999999980993,
    676.5203681218851,
    -1259.1392167224028,
    771.32342877765313,
    -176.61502916214059,
    12.507343278686905,
    -0.13857109526572012,
    9.9843695780195716e-6,
    1.5056327351493116e-7,
};

fn lgammaSigned(x: f64) struct { val: f64, sign: f64 } {
    if (std.math.isNan(x)) return .{ .val = std.math.nan(f64), .sign = 1.0 };
    if (x <= 0.0 and @floor(x) == x) {
        return .{ .val = std.math.inf(f64), .sign = 1.0 };
    }
    if (x < 0.5) {
        const s = @sin(PI * x);
        const r = lgammaSigned(1.0 - x);
        return .{
            .val = @log(PI / @abs(s)) - r.val,
            .sign = if (s < 0.0) -r.sign else r.sign,
        };
    }
    const z = x - 1.0;
    var acc: f64 = LANCZOS_COEFFS[0];
    for (1..LANCZOS_COEFFS.len) |i| {
        acc += LANCZOS_COEFFS[i] / (z + @as(f64, @floatFromInt(i)));
    }
    const t = z + 7.5;
    const val = LN_SQRT_2PI + (z + 0.5) * @log(t) - t + @log(acc);
    return .{ .val = val, .sign = 1.0 };
}

pub fn tgammaImpl(x: f64) f64 {
    const r = lgammaSigned(x);
    if (std.math.isInf(r.val)) return r.val;
    return r.sign * @exp(r.val);
}

// 1. Beta function: B(x, y) = Gamma(x)*Gamma(y)/Gamma(x+y)
pub fn smfBeta(x: f64, y: f64) f64 {
    if (std.math.isNan(x) or std.math.isNan(y)) return std.math.nan(f64);
    const gx = lgammaSigned(x);
    const gy = lgammaSigned(y);
    const gxy = lgammaSigned(x + y);
    if (std.math.isInf(gxy.val)) return 0.0;
    return (gx.sign * gy.sign * gxy.sign) * @exp(gx.val + gy.val - gxy.val);
}

// 2. Physicist's Hermite polynomial H_n(x)
pub fn smfHermite(n: u32, x: f64) f64 {
    if (std.math.isNan(x)) return std.math.nan(f64);
    if (n == 0) return 1.0;
    if (n == 1) return 2.0 * x;
    var h0: f64 = 1.0;
    var h1: f64 = 2.0 * x;
    var k: u32 = 2;
    while (k <= n) : (k += 1) {
        const kf: f64 = @floatFromInt(k - 1);
        const h2 = 2.0 * x * h1 - 2.0 * kf * h0;
        h0 = h1;
        h1 = h2;
    }
    return h1;
}

// 3. Associated Laguerre polynomial L_n^m(x)
pub fn smfAssocLaguerre(n: u32, m: u32, x: f64) f64 {
    if (std.math.isNan(x)) return std.math.nan(f64);
    if (n == 0) return 1.0;
    const mf: f64 = @floatFromInt(m);
    var l0: f64 = 1.0;
    var l1: f64 = 1.0 + mf - x;
    if (n == 1) return l1;
    var k: u32 = 2;
    while (k <= n) : (k += 1) {
        const kf: f64 = @floatFromInt(k);
        const l2 = ((2.0 * kf - 1.0 + mf - x) * l1 - (kf - 1.0 + mf) * l0) / kf;
        l0 = l1;
        l1 = l2;
    }
    return l1;
}

// 4. Laguerre polynomial L_n(x) = L_n^0(x)
pub fn smfLaguerre(n: u32, x: f64) f64 {
    return smfAssocLaguerre(n, 0, x);
}

// 5. Legendre polynomial P_n(x)
pub fn smfLegendre(n: u32, x: f64) f64 {
    if (std.math.isNan(x)) return std.math.nan(f64);
    if (n == 0) return 1.0;
    if (n == 1) return x;
    var p0: f64 = 1.0;
    var p1: f64 = x;
    var k: u32 = 2;
    while (k <= n) : (k += 1) {
        const kf: f64 = @floatFromInt(k);
        const p2 = ((2.0 * kf - 1.0) * x * p1 - (kf - 1.0) * p0) / kf;
        p0 = p1;
        p1 = p2;
    }
    return p1;
}

// 6. Associated Legendre polynomial P_l^m(x) (ISO C++17 unsigned, no Condon-Shortley phase)
pub fn smfAssocLegendre(l: u32, m: u32, x: f64) f64 {
    if (std.math.isNan(x) or @abs(x) > 1.0) return std.math.nan(f64);
    if (m > l) return 0.0;
    if (m == 0) return smfLegendre(l, x);

    const somx2 = @sqrt(@max(0.0, (1.0 - x) * (1.0 + x)));
    var pmm: f64 = 1.0;
    var fact: f64 = 1.0;
    var i: u32 = 1;
    while (i <= m) : (i += 1) {
        pmm *= fact * somx2;
        fact += 2.0;
    }
    if (l == m) return pmm;

    const mf: f64 = @floatFromInt(m);
    var pmmp1 = x * (2.0 * mf + 1.0) * pmm;
    if (l == m + 1) return pmmp1;

    var pll: f64 = 0.0;
    var ll: u32 = m + 2;
    while (ll <= l) : (ll += 1) {
        const llf: f64 = @floatFromInt(ll);
        pll = ((2.0 * llf - 1.0) * x * pmmp1 - (llf + mf - 1.0) * pmm) / (llf - mf);
        pmm = pmmp1;
        pmmp1 = pll;
    }
    return pll;
}

// 7. Spherical associated Legendre function Y_l^m(theta, 0)
pub fn smfSphLegendre(l: u32, m: u32, theta: f64) f64 {
    if (std.math.isNan(theta)) return std.math.nan(f64);
    if (m > l) return 0.0;
    const lf: f64 = @floatFromInt(l);
    const mf: f64 = @floatFromInt(m);
    const log_norm = 0.5 * (@log((2.0 * lf + 1.0) / (4.0 * PI)) +
        lgammaSigned(lf - mf + 1.0).val - lgammaSigned(lf + mf + 1.0).val);
    const phase: f64 = if ((m & 1) != 0) -1.0 else 1.0;
    return phase * @exp(log_norm) * smfAssocLegendre(l, m, @cos(theta));
}

// Carlson symmetric elliptic integrals (R_F, R_C, R_D, R_J)
fn carlsonRF(x0: f64, y0: f64, z0: f64) f64 {
    var x = x0;
    var y = y0;
    var z = z0;
    var iter: usize = 0;
    while (iter < 64) : (iter += 1) {
        const sx = @sqrt(x);
        const sy = @sqrt(y);
        const sz = @sqrt(z);
        const lam = sx * sy + sy * sz + sz * sx;
        x = 0.25 * (x + lam);
        y = 0.25 * (y + lam);
        z = 0.25 * (z + lam);
        const ave = (x + y + z) / 3.0;
        const dx = (ave - x) / ave;
        const dy = (ave - y) / ave;
        const dz = (ave - z) / ave;
        if (@max(@abs(dx), @max(@abs(dy), @abs(dz))) < 1e-4) {
            const e2 = dx * dy - dz * dz;
            const e3 = dx * dy * dz;
            return (1.0 - e2 / 10.0 + e3 / 14.0 + e2 * e2 / 24.0 - 3.0 * e2 * e3 / 44.0) / @sqrt(ave);
        }
    }
    return 1.0 / @sqrt((x + y + z) / 3.0);
}

fn carlsonRC(x0: f64, y0: f64) f64 {
    if (y0 == 0.0) return std.math.inf(f64);
    var x = x0;
    var y = y0;
    var scale: f64 = 1.0;
    if (y < 0.0) {
        // Cauchy principal value transformation
        const w = x - y;
        scale = @sqrt(x / w);
        x = w;
        y = -y;
    }
    var iter: usize = 0;
    while (iter < 64) : (iter += 1) {
        const lam = 2.0 * @sqrt(x * y) + y;
        x = 0.25 * (x + lam);
        y = 0.25 * (y + lam);
        const ave = (x + 2.0 * y) / 3.0;
        const s = (y - ave) / ave;
        if (@abs(s) < 1e-4) {
            return scale * (1.0 + s * s * (0.3 + s * (1.0 / 7.0 + s * (0.375 + s * (9.0 / 22.0))))) / @sqrt(ave);
        }
    }
    return scale / @sqrt((x + 2.0 * y) / 3.0);
}

fn carlsonRD(x0: f64, y0: f64, z0: f64) f64 {
    var x = x0;
    var y = y0;
    var z = z0;
    var sum: f64 = 0.0;
    var fac: f64 = 1.0;
    var iter: usize = 0;
    while (iter < 64) : (iter += 1) {
        const sx = @sqrt(x);
        const sy = @sqrt(y);
        const sz = @sqrt(z);
        const lam = sx * sy + sy * sz + sz * sx;
        sum += fac / (sz * (z + lam));
        fac *= 0.25;
        x = 0.25 * (x + lam);
        y = 0.25 * (y + lam);
        z = 0.25 * (z + lam);
        const ave = 0.2 * (x + y + 3.0 * z);
        const dx = (ave - x) / ave;
        const dy = (ave - y) / ave;
        const dz = (ave - z) / ave;
        if (@max(@abs(dx), @max(@abs(dy), @abs(dz))) < 1e-4) {
            const ea = dx * dy;
            const eb = dz * dz;
            const ec = ea - eb;
            const ed = ea - 6.0 * eb;
            const ee = ed + ec + ec;
            const poly = 1.0 + ed * (-3.0 / 14.0 + 9.0 / 88.0 * ed - 4.5 / 26.0 * dz * ee) +
                dz * (1.0 / 6.0 * ee + dz * (-9.0 / 22.0 * ec + 3.0 / 26.0 * dz * ea));
            return 3.0 * sum + fac * poly / (ave * @sqrt(ave));
        }
    }
    const ave = 0.2 * (x + y + 3.0 * z);
    return 3.0 * sum + fac / (ave * @sqrt(ave));
}

fn carlsonRJ(x0: f64, y0: f64, z0: f64, p0: f64) f64 {
    if (p0 == 0.0) return std.math.inf(f64);
    var x = x0;
    var y = y0;
    var z = z0;
    var p = p0;

    if (p < 0.0) {
        // Cauchy principal value via Carlson's transformation
        // Sort x, y, z ascending into a <= b <= c
        var a = x;
        var b = y;
        var c = z;
        if (a > b) std.mem.swap(f64, &a, &b);
        if (b > c) std.mem.swap(f64, &b, &c);
        if (a > b) std.mem.swap(f64, &a, &b);
        const gamma = b + (c - b) * (b - a) / (b - p);
        const rj_pos = carlsonRJ(a, b, c, gamma);
        const rf_val = carlsonRF(a, b, c);
        const rc_val = carlsonRC(a * c / b + p * gamma / b, p * gamma / b);
        return ((gamma - b) * rj_pos - 3.0 * rf_val + 3.0 * @sqrt((a * b * c) / (a * c + p * gamma)) * rc_val) / (b - p);
    }

    var sum: f64 = 0.0;
    var fac: f64 = 1.0;
    var iter: usize = 0;
    while (iter < 64) : (iter += 1) {
        const sx = @sqrt(x);
        const sy = @sqrt(y);
        const sz = @sqrt(z);
        const lam = sx * sy + sy * sz + sz * sx;
        const alpha = (p * (sx + sy + sz) + sx * sy * sz);
        const beta = p * (p + lam) * (p + lam);
        sum += fac * carlsonRC(alpha * alpha, beta);
        fac *= 0.25;
        x = 0.25 * (x + lam);
        y = 0.25 * (y + lam);
        z = 0.25 * (z + lam);
        p = 0.25 * (p + lam);
        const ave = 0.2 * (x + y + z + 2.0 * p);
        const dx = (ave - x) / ave;
        const dy = (ave - y) / ave;
        const dz = (ave - z) / ave;
        const dp = (ave - p) / ave;
        if (@max(@max(@abs(dx), @abs(dy)), @max(@abs(dz), @abs(dp))) < 1e-4) {
            const ea = dx * (dy + dz) + dy * dz;
            const eb = dx * dy * dz;
            const ec = dp * dp;
            const ed = ea - 3.0 * ec;
            const ee = eb + 2.0 * dp * (ea - ec);
            const poly = 1.0 + ed * (-3.0 / 14.0 + 9.0 / 88.0 * ed - 4.5 / 26.0 * ee) +
                eb * (1.0 / 6.0 + dp * (-9.0 / 22.0 + 3.0 / 26.0 * dp)) +
                dp * ea * (1.0 / 3.0 - 3.0 / 22.0 * dp) - 3.0 / 22.0 * dp * ec;
            return 3.0 * sum + fac * poly / (ave * @sqrt(ave));
        }
    }
    const ave = 0.2 * (x + y + z + 2.0 * p);
    return 3.0 * sum + fac / (ave * @sqrt(ave));
}

// 8. Complete elliptic integral of the first kind K(k)
pub fn smfCompEllint1(k: f64) f64 {
    if (std.math.isNan(k) or @abs(k) > 1.0) return std.math.nan(f64);
    if (@abs(k) == 1.0) return std.math.inf(f64);
    return carlsonRF(0.0, 1.0 - k * k, 1.0);
}

// 9. Complete elliptic integral of the second kind E(k)
pub fn smfCompEllint2(k: f64) f64 {
    if (std.math.isNan(k) or @abs(k) > 1.0) return std.math.nan(f64);
    if (@abs(k) == 1.0) return 1.0;
    const k2 = k * k;
    return carlsonRF(0.0, 1.0 - k2, 1.0) - (k2 / 3.0) * carlsonRD(0.0, 1.0 - k2, 1.0);
}

// 10. Complete elliptic integral of the third kind Pi(nu, k)
pub fn smfCompEllint3(k: f64, nu: f64) f64 {
    if (std.math.isNan(k) or std.math.isNan(nu) or @abs(k) > 1.0) return std.math.nan(f64);
    if (@abs(k) == 1.0 or nu == 1.0) return std.math.inf(f64);
    const k2 = k * k;
    return carlsonRF(0.0, 1.0 - k2, 1.0) + (nu / 3.0) * carlsonRJ(0.0, 1.0 - k2, 1.0, 1.0 - nu);
}

// 11. Incomplete elliptic integral of the first kind F(k, phi)
pub fn smfEllint1(k: f64, phi: f64) f64 {
    if (std.math.isNan(k) or std.math.isNan(phi) or @abs(k) > 1.0) return std.math.nan(f64);
    if (phi == 0.0) return 0.0;
    const n = @round(phi / PI);
    const r = phi - n * PI;
    const s = @sin(r);
    const c = @cos(r);
    const base = if (s == 0.0) 0.0 else s * carlsonRF(c * c, 1.0 - k * k * s * s, 1.0);
    return if (n == 0.0) base else base + 2.0 * n * smfCompEllint1(k);
}

// 12. Incomplete elliptic integral of the second kind E(k, phi)
pub fn smfEllint2(k: f64, phi: f64) f64 {
    if (std.math.isNan(k) or std.math.isNan(phi) or @abs(k) > 1.0) return std.math.nan(f64);
    if (phi == 0.0) return 0.0;
    const n = @round(phi / PI);
    const r = phi - n * PI;
    const s = @sin(r);
    const c = @cos(r);
    const s2 = s * s;
    const k2 = k * k;
    const base = if (s == 0.0)
        0.0
    else
        s * carlsonRF(c * c, 1.0 - k2 * s2, 1.0) - (k2 * s * s2 / 3.0) * carlsonRD(c * c, 1.0 - k2 * s2, 1.0);
    return if (n == 0.0) base else base + 2.0 * n * smfCompEllint2(k);
}

// 13. Incomplete elliptic integral of the third kind Pi(nu, k, phi)
pub fn smfEllint3(k: f64, nu: f64, phi: f64) f64 {
    if (std.math.isNan(k) or std.math.isNan(nu) or std.math.isNan(phi) or @abs(k) > 1.0) {
        return std.math.nan(f64);
    }
    if (phi == 0.0) return 0.0;
    const n = @round(phi / PI);
    const r = phi - n * PI;
    const s = @sin(r);
    const c = @cos(r);
    const s2 = s * s;
    const k2 = k * k;
    const base = if (s == 0.0)
        0.0
    else
        s * carlsonRF(c * c, 1.0 - k2 * s2, 1.0) +
            (nu * s * s2 / 3.0) * carlsonRJ(c * c, 1.0 - k2 * s2, 1.0, 1.0 - nu * s2);
    return if (n == 0.0) base else base + 2.0 * n * smfCompEllint3(k, nu);
}

// Helper: Hankel asymptotic expansion for J_nu(x) and Y_nu(x) at large x
fn besselHankelPQ(nu: f64, x: f64) struct { p: f64, q: f64 } {
    const mu = 4.0 * nu * nu;
    const x8 = 8.0 * x;
    var p: f64 = 1.0;
    var q: f64 = (mu - 1.0) / x8;
    var term: f64 = q;
    var k: usize = 2;
    while (k <= 18) : (k += 1) {
        const m_odd: f64 = @floatFromInt(2 * k - 1);
        const kf: f64 = @floatFromInt(k);
        const factor = (mu - m_odd * m_odd) / (kf * x8);
        const next_term = term * factor;
        if (@abs(next_term) > @abs(term) and k > 4) break;
        term = next_term;
        if ((k & 1) == 0) {
            const sign: f64 = if (((k / 2) & 1) == 1) -1.0 else 1.0;
            p += sign * term;
        } else {
            const sign: f64 = if ((((k - 1) / 2) & 1) == 1) -1.0 else 1.0;
            q += sign * term;
        }
        if (@abs(term) < 1e-16) break;
    }
    return .{ .p = p, .q = q };
}

fn besselJSeries(nu: f64, x: f64) f64 {
    if (x == 0.0) {
        if (nu == 0.0) return 1.0;
        if (nu > 0.0) return 0.0;
        return std.math.inf(f64);
    }
    const half_x = 0.5 * x;
    const hx2 = -(half_x * half_x);
    const g = lgammaSigned(nu + 1.0);
    if (std.math.isInf(g.val)) return 0.0;
    var term = g.sign * @exp(nu * @log(half_x) - g.val);
    var sum = term;
    var k: usize = 1;
    while (k < 200) : (k += 1) {
        const kf: f64 = @floatFromInt(k);
        term *= hx2 / (kf * (nu + kf));
        sum += term;
        if (@abs(term) <= @abs(sum) * 1e-16) break;
    }
    return sum;
}

// 14. Cylindrical Bessel function of the first kind J_nu(x)
pub fn smfCylBesselJ(nu: f64, x: f64) f64 {
    if (std.math.isNan(nu) or std.math.isNan(x) or x < 0.0) return std.math.nan(f64);
    if (x == 0.0) {
        if (nu == 0.0) return 1.0;
        if (nu > 0.0) return 0.0;
        return std.math.nan(f64);
    }
    if (nu < 0.0 and @floor(nu) == nu) {
        const n_int: i64 = @intFromFloat(-nu);
        const sign: f64 = if ((@as(u64, @intCast(n_int)) & 1) != 0) -1.0 else 1.0;
        return sign * smfCylBesselJ(-nu, x);
    }
    if (x > 25.0 and x > @abs(nu) * @abs(nu) * 0.5 + 15.0) {
        const pq = besselHankelPQ(nu, x);
        const chi = x - (0.5 * nu + 0.25) * PI;
        return @sqrt(2.0 / (PI * x)) * (pq.p * @cos(chi) - pq.q * @sin(chi));
    }
    if (x <= 16.0 or x <= @abs(nu) + 8.0) {
        return besselJSeries(nu, x);
    }
    // Moderate x (16 < x <= 25) with small nu: Miller downward recurrence from high order M
    const frac = nu - @floor(nu);
    const n_target: i32 = @intFromFloat(@floor(nu));
    const m_start: i32 = @max(n_target + 40, @as(i32, @intFromFloat(x)) + 30);
    var j_next: f64 = 0.0;
    var j_curr: f64 = 1e-30;
    var j_target: f64 = 0.0;
    var norm_sum: f64 = 0.0;
    var k: i32 = m_start;
    while (k >= 1) : (k -= 1) {
        const order = @as(f64, @floatFromInt(k)) + frac;
        const j_prev = (2.0 * order / x) * j_curr - j_next;
        if (k - 1 == n_target) j_target = j_prev;
        if (frac == 0.0 and (@mod(k - 1, 2) == 0)) {
            norm_sum += if (k - 1 == 0) j_prev else 2.0 * j_prev;
        }
        j_next = j_curr;
        j_curr = j_prev;
        if (@abs(j_curr) > 1e100) {
            j_curr *= 1e-100;
            j_next *= 1e-100;
            j_target *= 1e-100;
            norm_sum *= 1e-100;
        }
    }
    if (frac == 0.0) {
        return j_target / norm_sum;
    }
    // For fractional order, normalize against Hankel at order frac or power series
    const pq = besselHankelPQ(frac, x);
    const chi = x - (0.5 * frac + 0.25) * PI;
    const j_frac = @sqrt(2.0 / (PI * x)) * (pq.p * @cos(chi) - pq.q * @sin(chi));
    return j_target * (j_frac / j_curr);
}

fn besselY0Series(x: f64) f64 {
    const half_x = 0.5 * x;
    const hx2 = -(half_x * half_x);
    const log_term = @log(half_x) + EULER_GAMMA;
    var j0_term: f64 = 1.0;
    var j0_sum: f64 = 1.0;
    var h_k: f64 = 0.0;
    var y_sum: f64 = 0.0;
    var k: usize = 1;
    while (k < 100) : (k += 1) {
        const kf: f64 = @floatFromInt(k);
        j0_term *= hx2 / (kf * kf);
        j0_sum += j0_term;
        h_k += 1.0 / kf;
        y_sum += j0_term * h_k;
        if (@abs(j0_term * h_k) <= @abs(y_sum) * 1e-16 and k > 4) break;
    }
    return (2.0 / PI) * (log_term * j0_sum - y_sum);
}

fn besselY1Series(x: f64) f64 {
    const half_x = 0.5 * x;
    const hx2 = -(half_x * half_x);
    const log_term = @log(half_x) + EULER_GAMMA;
    var term: f64 = half_x;
    var j1_sum: f64 = term;
    var h_k: f64 = 0.0;
    var y_sum: f64 = term; // k=0: H_0 + H_1 = 1
    var k: usize = 1;
    while (k < 100) : (k += 1) {
        const kf: f64 = @floatFromInt(k);
        term *= hx2 / (kf * (kf + 1.0));
        j1_sum += term;
        h_k += 1.0 / kf;
        const h_sum = h_k + (h_k + 1.0 / (kf + 1.0));
        y_sum += term * h_sum;
        if (@abs(term * h_sum) <= @abs(y_sum) * 1e-16 and k > 4) break;
    }
    return (2.0 / PI) * (log_term * j1_sum - 1.0 / x - 0.5 * y_sum);
}

// 15. Cylindrical Neumann function Y_nu(x)
pub fn smfCylNeumann(nu: f64, x: f64) f64 {
    if (std.math.isNan(nu) or std.math.isNan(x) or x < 0.0) return std.math.nan(f64);
    if (x == 0.0) return -std.math.inf(f64);
    if (x > 20.0 and x > @abs(nu) * @abs(nu) * 0.5 + 15.0) {
        const pq = besselHankelPQ(nu, x);
        const chi = x - (0.5 * nu + 0.25) * PI;
        return @sqrt(2.0 / (PI * x)) * (pq.p * @sin(chi) + pq.q * @cos(chi));
    }
    const nearest_int = @round(nu);
    if (@abs(nu - nearest_int) < 1e-12) {
        const n_signed: i32 = @intFromFloat(nearest_int);
        if (n_signed < 0) {
            const sign: f64 = if ((@as(u32, @intCast(-n_signed)) & 1) != 0) -1.0 else 1.0;
            return sign * smfCylNeumann(@floatFromInt(-n_signed), x);
        }
        const y0 = if (x <= 12.0) besselY0Series(x) else blk: {
            const pq = besselHankelPQ(0.0, x);
            const chi = x - 0.25 * PI;
            break :blk @sqrt(2.0 / (PI * x)) * (pq.p * @sin(chi) + pq.q * @cos(chi));
        };
        if (n_signed == 0) return y0;
        const y1 = if (x <= 12.0) besselY1Series(x) else blk: {
            const pq = besselHankelPQ(1.0, x);
            const chi = x - 0.75 * PI;
            break :blk @sqrt(2.0 / (PI * x)) * (pq.p * @sin(chi) + pq.q * @cos(chi));
        };
        if (n_signed == 1) return y1;
        var ym1 = y0;
        var ym = y1;
        var k: i32 = 1;
        while (k < n_signed) : (k += 1) {
            const yp1 = (2.0 * @as(f64, @floatFromInt(k)) / x) * ym - ym1;
            ym1 = ym;
            ym = yp1;
        }
        return ym;
    }
    const sin_nupi = @sin(nu * PI);
    const cos_nupi = @cos(nu * PI);
    return (smfCylBesselJ(nu, x) * cos_nupi - smfCylBesselJ(-nu, x)) / sin_nupi;
}

// 16. Regular modified cylindrical Bessel function I_nu(x)
pub fn smfCylBesselI(nu: f64, x: f64) f64 {
    if (std.math.isNan(nu) or std.math.isNan(x) or x < 0.0) return std.math.nan(f64);
    if (x == 0.0) {
        if (nu == 0.0) return 1.0;
        if (nu > 0.0) return 0.0;
        return std.math.inf(f64);
    }
    if (x > 30.0 and x > @abs(nu) * 2.0 + 10.0) {
        const mu = 4.0 * nu * nu;
        const x8 = 8.0 * x;
        var sum: f64 = 1.0;
        var term: f64 = 1.0;
        var k: usize = 1;
        while (k <= 20) : (k += 1) {
            const m_odd: f64 = @floatFromInt(2 * k - 1);
            const kf: f64 = @floatFromInt(k);
            const next = -term * (mu - m_odd * m_odd) / (kf * x8);
            if (@abs(next) > @abs(term) and k > 3) break;
            term = next;
            sum += term;
            if (@abs(term) < 1e-16) break;
        }
        return (@exp(x) / @sqrt(2.0 * PI * x)) * sum;
    }
    const half_x = 0.5 * x;
    const hx2 = half_x * half_x;
    const g = lgammaSigned(nu + 1.0);
    if (std.math.isInf(g.val)) return 0.0;
    var term = g.sign * @exp(nu * @log(half_x) - g.val);
    var sum = term;
    var k: usize = 1;
    while (k < 250) : (k += 1) {
        const kf: f64 = @floatFromInt(k);
        term *= hx2 / (kf * (nu + kf));
        sum += term;
        if (@abs(term) <= @abs(sum) * 1e-16) break;
    }
    return sum;
}

// 17. Irregular modified cylindrical Bessel function K_nu(x)
// Uses doubly-exponentially convergent trapezoidal quadrature on
// K_nu(x) = integral_0^inf exp(-x*cosh(t)) * cosh(nu*t) dt for x >= 0.25,
// and exact series/reflection for small x < 0.25.
pub fn smfCylBesselK(nu_in: f64, x: f64) f64 {
    if (std.math.isNan(nu_in) or std.math.isNan(x) or x < 0.0) return std.math.nan(f64);
    if (x == 0.0) return std.math.inf(f64);
    const nu = @abs(nu_in); // K_{-nu}(x) == K_nu(x)

    if (x >= 0.25) {
        // Trapezoidal rule on [0, T] with step h = 0.125: super-exponential accuracy
        const h: f64 = 0.1;
        var sum: f64 = 0.5 * @exp(-x);
        var i: usize = 1;
        while (i < 400) : (i += 1) {
            const t = @as(f64, @floatFromInt(i)) * h;
            const c = std.math.cosh(t);
            const exponent = -x * c + nu * t;
            if (exponent < -720.0) break;
            // cosh(nu*t) = 0.5*(exp(nu*t) + exp(-nu*t))
            const val = 0.5 * (@exp(-x * c + nu * t) + @exp(-x * c - nu * t));
            sum += val;
            if (i > 10 and val <= sum * 1e-16) break;
        }
        return sum * h;
    }

    // Small x (< 0.25): non-integer reflection or integer K_0/K_1 + upward recurrence
    const nearest_int = @round(nu);
    if (@abs(nu - nearest_int) > 1e-9) {
        const sin_nupi = @sin(nu * PI);
        return (PI * 0.5) * (smfCylBesselI(-nu, x) - smfCylBesselI(nu, x)) / sin_nupi;
    }
    const n_int: u32 = @intFromFloat(nearest_int);
    const half_x = 0.5 * x;
    const hx2 = half_x * half_x;
    const log_term = -(@log(half_x) + EULER_GAMMA);

    // K_0(x) = -(ln(x/2) + gamma)*I_0(x) + sum_{k>=1} H_k * (x^2/4)^k / (k!)^2
    var i0_term: f64 = 1.0;
    var k0_sum: f64 = log_term;
    var h_k: f64 = 0.0;
    var k: usize = 1;
    while (k < 60) : (k += 1) {
        const kf: f64 = @floatFromInt(k);
        i0_term *= hx2 / (kf * kf);
        h_k += 1.0 / kf;
        const add = i0_term * (log_term + h_k);
        k0_sum += add;
        if (@abs(add) <= @abs(k0_sum) * 1e-16) break;
    }
    if (n_int == 0) return k0_sum;

    // K_1(x) = 1/x + (ln(x/2)+gamma)*I_1(x) - 0.5*(x/2)*sum_{k>=0} (H_k + H_{k+1})*(x^2/4)^k / (k!(k+1)!)
    var i1_term: f64 = half_x;
    var k1_sum: f64 = 1.0 / x + i1_term * (-log_term - 0.5);
    h_k = 0.0;
    k = 1;
    while (k < 60) : (k += 1) {
        const kf: f64 = @floatFromInt(k);
        i1_term *= hx2 / (kf * (kf + 1.0));
        h_k += 1.0 / kf;
        const h_pair = h_k + (h_k + 1.0 / (kf + 1.0));
        const add = i1_term * (-log_term - 0.5 * h_pair);
        k1_sum += add;
        if (@abs(add) <= @abs(k1_sum) * 1e-16) break;
    }
    if (n_int == 1) return k1_sum;

    var km1 = k0_sum;
    var km = k1_sum;
    var j: u32 = 1;
    while (j < n_int) : (j += 1) {
        const kp1 = (2.0 * @as(f64, @floatFromInt(j)) / x) * km + km1;
        km1 = km;
        km = kp1;
    }
    return km;
}

// 18. Spherical Bessel function of the first kind j_n(x)
pub fn smfSphBessel(n: u32, x: f64) f64 {
    if (std.math.isNan(x) or x < 0.0) return std.math.nan(f64);
    if (x == 0.0) return if (n == 0) 1.0 else 0.0;
    if (n == 0) return @sin(x) / x;
    if (n == 1) return (@sin(x) / x - @cos(x)) / x;
    const nu = @as(f64, @floatFromInt(n)) + 0.5;
    return @sqrt(PI / (2.0 * x)) * smfCylBesselJ(nu, x);
}

// 19. Spherical Neumann function n_n(x)
pub fn smfSphNeumann(n: u32, x: f64) f64 {
    if (std.math.isNan(x) or x < 0.0) return std.math.nan(f64);
    if (x == 0.0) return -std.math.inf(f64);
    const n0 = -@cos(x) / x;
    if (n == 0) return n0;
    const n1 = -@cos(x) / (x * x) - @sin(x) / x;
    if (n == 1) return n1;
    var nm1 = n0;
    var nm = n1;
    var k: u32 = 1;
    while (k < n) : (k += 1) {
        const np1 = (@as(f64, @floatFromInt(2 * k + 1)) / x) * nm - nm1;
        nm1 = nm;
        nm = np1;
    }
    return nm;
}

// 20. Exponential integral Ei(x)
pub fn smfExpint(x: f64) f64 {
    if (std.math.isNan(x)) return std.math.nan(f64);
    if (x == 0.0) return -std.math.inf(f64);
    if (x > 0.0) {
        if (x > 40.0) {
            var sum: f64 = 1.0;
            var term: f64 = 1.0;
            var k: usize = 1;
            while (k <= 30) : (k += 1) {
                const next = term * @as(f64, @floatFromInt(k)) / x;
                if (next > term and k > 3) break;
                term = next;
                sum += term;
                if (term < 1e-16) break;
            }
            return (@exp(x) / x) * sum;
        }
        var sum: f64 = EULER_GAMMA + @log(x);
        var term: f64 = x;
        var k: usize = 1;
        while (k < 250) : (k += 1) {
            const kf: f64 = @floatFromInt(k);
            const add = term / kf;
            sum += add;
            if (@abs(add) <= @abs(sum) * 1e-16) break;
            term *= x / (kf + 1.0);
        }
        return sum;
    }

    // x < 0: Ei(x) = -E_1(-x)
    const t = -x;
    if (t <= 1.5) {
        var sum: f64 = EULER_GAMMA + @log(t);
        var term: f64 = -t;
        var k: usize = 1;
        while (k < 150) : (k += 1) {
            const kf: f64 = @floatFromInt(k);
            const add = term / kf;
            sum += add;
            if (@abs(add) <= @abs(sum) * 1e-16) break;
            term *= -t / (kf + 1.0);
        }
        return sum;
    }

    // Lentz continued fraction for E_1(t) at t > 1.5
    var b: f64 = t + 1.0;
    var c: f64 = 1e30;
    var d: f64 = 1.0 / b;
    var h: f64 = d;
    var i: usize = 1;
    while (i < 200) : (i += 1) {
        const fi: f64 = @floatFromInt(i);
        const a = -fi * fi;
        b += 2.0;
        d = 1.0 / (a * d + b);
        c = b + a / c;
        const del = c * d;
        h *= del;
        if (@abs(del - 1.0) < 1e-15) break;
    }
    return -h * @exp(-t);
}

// 21. Riemann zeta function zeta(x) via Borwein's accelerated eta series + functional eq
fn riemannEtaBorwein(s: f64) f64 {
    // Borwein (2000) algorithm with n = 20: ~16 digits for all Re(s) > 0
    const N: usize = 20;
    var d: [N + 1]f64 = undefined;
    d[0] = 0.0;
    // Compute weights d_k = N * sum_{i=0}^{k} (N+i-1)! * 4^i / ((N-i)! * (2i)!)
    var term: f64 = 1.0; // i = 0: (N-1)!/N! * N = 1
    var running: f64 = term;
    d[0] = running;
    for (1..N + 1) |i| {
        const fi: f64 = @floatFromInt(i);
        const nf: f64 = @floatFromInt(N);
        term *= 4.0 * (nf + fi - 1.0) * (nf - fi + 1.0) / ((2.0 * fi - 1.0) * (2.0 * fi));
        running += term;
        d[i] = running;
    }
    const d_n = d[N];
    var sum: f64 = 0.0;
    for (0..N) |k| {
        const sign: f64 = if ((k & 1) == 0) 1.0 else -1.0;
        const base: f64 = @floatFromInt(k + 1);
        sum += sign * (d[k] - d_n) / std.math.pow(f64, base, s);
    }
    return -sum / d_n;
}

pub fn smfRiemannZeta(x: f64) f64 {
    if (std.math.isNan(x)) return std.math.nan(f64);
    if (x == 1.0) return std.math.inf(f64);
    if (x == 0.0) return -0.5;
    if (x > 55.0) {
        return 1.0 + std.math.pow(f64, 2.0, -x) + std.math.pow(f64, 3.0, -x);
    }
    if (x > 0.0) {
        const eta = riemannEtaBorwein(x);
        const denom = 1.0 - std.math.pow(f64, 2.0, 1.0 - x);
        return eta / denom;
    }
    // Negative even integers are exact trivial zeros of zeta(x).
    if (@floor(x) == x) {
        const xi: i64 = @intFromFloat(x);
        if (@rem(xi, 2) == 0) return 0.0;
    }
    // Functional equation: zeta(x) = 2^x * pi^(x-1) * sin(pi*x/2) * Gamma(1-x) * zeta(1-x)
    const sin_term = @sin(0.5 * PI * x);
    const z_ref = smfRiemannZeta(1.0 - x);
    const g = lgammaSigned(1.0 - x);
    const log_mag = x * @log(2.0) + (x - 1.0) * @log(PI) + g.val;
    return sin_term * g.sign * @exp(log_mag) * z_ref;
}

pub fn smfHypot3(x: f64, y: f64, z: f64) f64 {
    const ax = @abs(x);
    const ay = @abs(y);
    const az = @abs(z);
    const m = @max(ax, @max(ay, az));
    if (m == 0.0) return 0.0;
    if (std.math.isInf(m)) return std.math.inf(f64);
    const sx = ax / m;
    const sy = ay / m;
    const sz = az / m;
    return m * @sqrt(sx * sx + sy * sy + sz * sz);
}

// ============================================================================
// Section 4: C++17 PMR (msvcp140_1) & Codecvt Locale Facet IDs
// ============================================================================

pub const MemoryResourceVtable = extern struct {
    dtor: *const fn (*MemoryResource) callconv(.c) void,
    do_allocate: *const fn (*MemoryResource, usize, usize) callconv(.c) ?*anyopaque,
    do_deallocate: *const fn (*MemoryResource, ?*anyopaque, usize, usize) callconv(.c) void,
    do_is_equal: *const fn (*const MemoryResource, *const MemoryResource) callconv(.c) bool,
};

pub const MemoryResource = extern struct {
    vtable: *const MemoryResourceVtable,
    kind: u32, // 1 = new_delete_aligned, 2 = new_delete_unaligned, 3 = null_resource
    alloc_count: u32,
};

const PMR_ARENA_SIZE: usize = 65536;
var g_pmr_lock: SpinLock = .{};
var g_pmr_arena: [PMR_ARENA_SIZE]u8 align(64) = @splat(0);
var g_pmr_offset: usize = 0;

fn pmrDtor(_: *MemoryResource) callconv(.c) void {}

fn pmrNewDeleteAllocate(self: *MemoryResource, bytes: usize, alignment: usize) callconv(.c) ?*anyopaque {
    g_pmr_lock.lock();
    defer g_pmr_lock.unlock();
    const eff_align: usize = if (alignment == 0 or (alignment & (alignment - 1)) != 0) 8 else @min(alignment, 64);
    const aligned_off = (g_pmr_offset + (eff_align - 1)) & ~(eff_align - 1);
    const req = if (bytes == 0) 1 else bytes;
    if (aligned_off + req > PMR_ARENA_SIZE) {
        // Wrap from-scratch scratch arena for long-running tests
        if (req <= PMR_ARENA_SIZE) {
            g_pmr_offset = req;
            self.alloc_count +%= 1;
            return @ptrCast(&g_pmr_arena[0]);
        }
        return null;
    }
    const ptr: *anyopaque = @ptrCast(&g_pmr_arena[aligned_off]);
    g_pmr_offset = aligned_off + req;
    self.alloc_count +%= 1;
    return ptr;
}

fn pmrNewDeleteDeallocate(self: *MemoryResource, _: ?*anyopaque, _: usize, _: usize) callconv(.c) void {
    g_pmr_lock.lock();
    defer g_pmr_lock.unlock();
    if (self.alloc_count > 0) self.alloc_count -= 1;
    if (self.alloc_count == 0) g_pmr_offset = 0;
}

fn pmrIsEqual(self: *const MemoryResource, other: *const MemoryResource) callconv(.c) bool {
    return self == other or self.kind == other.kind;
}

fn pmrNullAllocate(_: *MemoryResource, _: usize, _: usize) callconv(.c) ?*anyopaque {
    setLastStlError("pmr::null_memory_resource::do_allocate: bad_alloc", 12);
    return null;
}

fn pmrNullDeallocate(_: *MemoryResource, _: ?*anyopaque, _: usize, _: usize) callconv(.c) void {}

const g_new_delete_vtable = MemoryResourceVtable{
    .dtor = pmrDtor,
    .do_allocate = pmrNewDeleteAllocate,
    .do_deallocate = pmrNewDeleteDeallocate,
    .do_is_equal = pmrIsEqual,
};

const g_null_vtable = MemoryResourceVtable{
    .dtor = pmrDtor,
    .do_allocate = pmrNullAllocate,
    .do_deallocate = pmrNullDeallocate,
    .do_is_equal = pmrIsEqual,
};

var g_aligned_new_delete_res = MemoryResource{
    .vtable = &g_new_delete_vtable,
    .kind = 1,
    .alloc_count = 0,
};

var g_unaligned_new_delete_res = MemoryResource{
    .vtable = &g_new_delete_vtable,
    .kind = 2,
    .alloc_count = 0,
};

var g_null_res = MemoryResource{
    .vtable = &g_null_vtable,
    .kind = 3,
    .alloc_count = 0,
};

var g_pmr_default_lock: SpinLock = .{};
var g_aligned_default: *MemoryResource = &g_aligned_new_delete_res;
var g_unaligned_default: *MemoryResource = &g_unaligned_new_delete_res;

pub fn pmrAlignedNewDeleteResource() *MemoryResource {
    return &g_aligned_new_delete_res;
}

pub fn pmrUnalignedNewDeleteResource() *MemoryResource {
    return &g_unaligned_new_delete_res;
}

pub fn pmrNullMemoryResource() *MemoryResource {
    return &g_null_res;
}

pub fn pmrAlignedGetDefaultResource() *MemoryResource {
    g_pmr_default_lock.lock();
    defer g_pmr_default_lock.unlock();
    return g_aligned_default;
}

pub fn pmrAlignedSetDefaultResource(new_res: ?*MemoryResource) *MemoryResource {
    g_pmr_default_lock.lock();
    defer g_pmr_default_lock.unlock();
    const prev = g_aligned_default;
    g_aligned_default = new_res orelse &g_aligned_new_delete_res;
    return prev;
}

pub fn pmrUnalignedGetDefaultResource() *MemoryResource {
    g_pmr_default_lock.lock();
    defer g_pmr_default_lock.unlock();
    return g_unaligned_default;
}

pub fn pmrUnalignedSetDefaultResource(new_res: ?*MemoryResource) *MemoryResource {
    g_pmr_default_lock.lock();
    defer g_pmr_default_lock.unlock();
    const prev = g_unaligned_default;
    g_unaligned_default = new_res orelse &g_unaligned_new_delete_res;
    return prev;
}

// Codecvt locale facet IDs (MSVC std::locale::id ABI)
pub const LocaleFacetId = extern struct {
    id: usize = 0,
};

var g_next_facet_id: std.atomic.Value(u32) = .init(100);

pub fn localeIdEnsure(facet_id: ?*LocaleFacetId) usize {
    const f = facet_id orelse return 0;
    if (f.id == 0) {
        f.id = g_next_facet_id.fetchAdd(1, .acq_rel);
    }
    return f.id;
}

// ============================================================================
// Section 5: Diagnostics, Error Mapping, Numeric Parsing, Locale & Spinlock
// ============================================================================

var g_diag_lock: SpinLock = .{};
var g_last_stl_err_code: std.atomic.Value(u32) = .init(0);
var g_last_stl_msg: [256]u8 = @splat(0);
var g_last_stl_msg_len: usize = 0;
var g_shared_ptr_spinlock: SpinLock = .{};

pub fn setLastStlError(msg: []const u8, code: u32) void {
    g_diag_lock.lock();
    defer g_diag_lock.unlock();
    const n: usize = @min(msg.len, g_last_stl_msg.len - 1);
    for (0..n) |i| g_last_stl_msg[i] = msg[i];
    g_last_stl_msg[n] = 0;
    g_last_stl_msg_len = n;
    g_last_stl_err_code.store(code, .release);
}

fn recordCStrError(prefix: []const u8, msg: ?[*:0]const u8, code: u32) void {
    g_diag_lock.lock();
    defer g_diag_lock.unlock();
    var pos: usize = 0;
    const pn: usize = @min(prefix.len, g_last_stl_msg.len - 1);
    for (0..pn) |i| {
        g_last_stl_msg[pos] = prefix[i];
        pos += 1;
    }
    if (msg) |m| {
        var i: usize = 0;
        while (m[i] != 0 and pos < g_last_stl_msg.len - 1) : (i += 1) {
            g_last_stl_msg[pos] = m[i];
            pos += 1;
        }
    }
    g_last_stl_msg[pos] = 0;
    g_last_stl_msg_len = pos;
    g_last_stl_err_code.store(code, .release);
}

pub fn getLastStlErrorMessage() []const u8 {
    g_diag_lock.lock();
    defer g_diag_lock.unlock();
    return g_last_stl_msg[0..g_last_stl_msg_len];
}

pub fn xLengthError(msg: ?[*:0]const u8) void {
    recordCStrError("length_error: ", msg, 34);
}
pub fn xOutOfRange(msg: ?[*:0]const u8) void {
    recordCStrError("out_of_range: ", msg, 34);
}
pub fn xInvalidArgument(msg: ?[*:0]const u8) void {
    recordCStrError("invalid_argument: ", msg, 22);
}
pub fn xBadAlloc() void {
    setLastStlError("bad_alloc", 12);
}
pub fn xBadFunctionCall() void {
    setLastStlError("bad_function_call", 22);
}
pub fn xOverflowError(msg: ?[*:0]const u8) void {
    recordCStrError("overflow_error: ", msg, 34);
}
pub fn xRuntimeError(msg: ?[*:0]const u8) void {
    recordCStrError("runtime_error: ", msg, 5);
}
pub fn xRegexError(code: c_int) void {
    setLastStlError("regex_error", @bitCast(code));
}
pub fn xGetLastError() u32 {
    return g_last_stl_err_code.load(.acquire);
}

pub fn syserrorMap(err: c_int) ?[*:0]const u8 {
    return switch (err) {
        0 => "no error",
        1 => "operation not permitted",
        2 => "no such file or directory",
        3 => "no such process",
        4 => "interrupted",
        5 => "io error",
        6 => "no such device or address",
        7 => "argument list too long",
        8 => "executable format error",
        9 => "bad file descriptor",
        10 => "no child process",
        11 => "resource unavailable try again",
        12 => "not enough memory",
        13 => "permission denied",
        14 => "bad address",
        16 => "device or resource busy",
        17 => "file exists",
        18 => "cross device link",
        19 => "no such device",
        20 => "not a directory",
        21 => "is a directory",
        22 => "invalid argument",
        23 => "too many files open in system",
        24 => "too many files open",
        25 => "inappropriate io control operation",
        27 => "file too large",
        28 => "no space on device",
        29 => "invalid seek",
        30 => "read only file system",
        31 => "too many links",
        32 => "broken pipe",
        33 => "argument out of domain",
        34 => "result out of range",
        36 => "resource deadlock would occur",
        38 => "filename too long",
        39 => "no lock available",
        40 => "function not supported",
        41 => "directory not empty",
        42 => "illegal byte sequence",
        100 => "address in use",
        101 => "address not available",
        105 => "already connected",
        106 => "connection aborted",
        107 => "connection refused",
        108 => "connection reset",
        110 => "host unreachable",
        112 => "in progress",
        119 => "network down",
        123 => "network unreachable",
        126 => "not connected",
        128 => "not a socket",
        129 => "not supported",
        138 => "timed out",
        140 => "operation would block",
        else => null,
    };
}

pub fn winerrorMap(winerr: c_int) c_int {
    return switch (winerr) {
        0 => 0,
        2, 3, 15, 53, 67, 161 => 2, // ENOENT
        4 => 24, // EMFILE
        5, 19, 32, 33, 65, 82, 1314 => 13, // EACCES
        6 => 9, // EBADF
        8, 14, 1455 => 12, // ENOMEM
        12, 87, 123, 160 => 22, // EINVAL
        17 => 18, // EXDEV
        39, 112 => 28, // ENOSPC
        50, 120 => 40, // ENOSYS
        80, 183 => 17, // EEXIST
        109, 232 => 32, // EPIPE
        111, 206 => 38, // ENAMETOOLONG
        145 => 41, // ENOTEMPTY
        170 => 16, // EBUSY
        258, 1460 => 138, // ETIMEDOUT
        267 => 20, // ENOTDIR
        10035 => 140, // EWOULDBLOCK
        10048 => 100, // EADDRINUSE
        10054 => 108, // ECONNRESET
        10060 => 138, // ETIMEDOUT
        10061 => 107, // ECONNREFUSED
        else => 5, // EIO
    };
}

pub fn winerrorMessage(winerr: u32, buf: ?[*]u8, size: u32) u32 {
    const out = buf orelse return 0;
    if (size == 0) return 0;
    const posix_err = winerrorMap(@bitCast(winerr));
    const text: [*:0]const u8 = syserrorMap(posix_err) orelse "unknown error";
    var len: usize = 0;
    while (text[len] != 0) : (len += 1) {}
    const cap: usize = @intCast(size);
    const n: usize = @min(len, cap - 1);
    for (0..n) |i| out[i] = text[i];
    out[n] = 0;
    return @intCast(n);
}

pub fn lockSharedPtrSpinLock() void {
    g_shared_ptr_spinlock.lock();
}

pub fn unlockSharedPtrSpinLock() void {
    g_shared_ptr_spinlock.unlock();
}

// Numeric Parsers (_Stolx, _Stoulx, _Stollx, _Stoullx, _Stodx, _Stofx, _Stoldx)
fn isAsciiSpace(c: u8) bool {
    return c == ' ' or c == '\t' or c == '\n' or c == '\r' or c == 0x0B or c == 0x0C;
}

fn digitValue(c: u8) ?u32 {
    if (c >= '0' and c <= '9') return c - '0';
    if (c >= 'a' and c <= 'z') return 10 + (c - 'a');
    if (c >= 'A' and c <= 'Z') return 10 + (c - 'A');
    return null;
}

fn parseUnsigned64(s: ?[*:0]const u8, endptr: ?*?[*:0]u8, base_in: c_int, perr: ?*c_int) struct {
    val: u64,
    neg: bool,
    overflow: bool,
    any_digit: bool,
} {
    if (perr) |e| e.* = 0;
    const str = s orelse {
        if (endptr) |ep| ep.* = null;
        return .{ .val = 0, .neg = false, .overflow = false, .any_digit = false };
    };
    var i: usize = 0;
    while (isAsciiSpace(str[i])) : (i += 1) {}

    var neg = false;
    if (str[i] == '-') {
        neg = true;
        i += 1;
    } else if (str[i] == '+') {
        i += 1;
    }

    var base: u32 = if (base_in < 0 or base_in == 1 or base_in > 36) 0 else @intCast(base_in);
    if (base == 0) {
        if (str[i] == '0') {
            if (str[i + 1] == 'x' or str[i + 1] == 'X') {
                base = 16;
                i += 2;
            } else {
                base = 8;
            }
        } else {
            base = 10;
        }
    } else if (base == 16 and str[i] == '0' and (str[i + 1] == 'x' or str[i + 1] == 'X')) {
        i += 2;
    }

    var acc: u64 = 0;
    var overflow = false;
    var any_digit = false;
    const base64: u64 = base;

    while (str[i] != 0) : (i += 1) {
        const dv = digitValue(str[i]) orelse break;
        if (dv >= base) break;
        any_digit = true;
        if (!overflow) {
            const mul_res = @mulWithOverflow(acc, base64);
            if (mul_res[1] != 0) {
                overflow = true;
                acc = std.math.maxInt(u64);
            } else {
                const add_res = @addWithOverflow(mul_res[0], @as(u64, dv));
                if (add_res[1] != 0) {
                    overflow = true;
                    acc = std.math.maxInt(u64);
                } else {
                    acc = add_res[0];
                }
            }
        }
    }

    if (endptr) |ep| {
        const end_off: usize = if (any_digit) i else 0;
        ep.* = @constCast(@ptrCast(str + end_off));
    }
    return .{ .val = acc, .neg = neg, .overflow = overflow, .any_digit = any_digit };
}

pub fn stoullx(s: ?[*:0]const u8, endptr: ?*?[*:0]u8, base: c_int, perr: ?*c_int) u64 {
    const r = parseUnsigned64(s, endptr, base, perr);
    if (r.overflow) {
        if (perr) |e| e.* = 1;
        return std.math.maxInt(u64);
    }
    return if (r.neg) 0 -% r.val else r.val;
}

pub fn stollx(s: ?[*:0]const u8, endptr: ?*?[*:0]u8, base: c_int, perr: ?*c_int) i64 {
    const r = parseUnsigned64(s, endptr, base, perr);
    const max_pos: u64 = @intCast(std.math.maxInt(i64));
    const max_neg_mag: u64 = max_pos + 1;
    if (r.neg) {
        if (r.overflow or r.val > max_neg_mag) {
            if (perr) |e| e.* = 1;
            return std.math.minInt(i64);
        }
        if (r.val == max_neg_mag) return std.math.minInt(i64);
        return -@as(i64, @intCast(r.val));
    } else {
        if (r.overflow or r.val > max_pos) {
            if (perr) |e| e.* = 1;
            return std.math.maxInt(i64);
        }
        return @intCast(r.val);
    }
}

pub fn stoulx(s: ?[*:0]const u8, endptr: ?*?[*:0]u8, base: c_int, perr: ?*c_int) u32 {
    const r = parseUnsigned64(s, endptr, base, perr);
    if (r.overflow or r.val > std.math.maxInt(u32)) {
        if (perr) |e| e.* = 1;
        return std.math.maxInt(u32);
    }
    const v32: u32 = @intCast(r.val);
    return if (r.neg) 0 -% v32 else v32;
}

pub fn stolx(s: ?[*:0]const u8, endptr: ?*?[*:0]u8, base: c_int, perr: ?*c_int) i32 {
    const r = parseUnsigned64(s, endptr, base, perr);
    const max_pos: u64 = @intCast(std.math.maxInt(i32));
    const max_neg_mag: u64 = max_pos + 1;
    if (r.neg) {
        if (r.overflow or r.val > max_neg_mag) {
            if (perr) |e| e.* = 1;
            return std.math.minInt(i32);
        }
        if (r.val == max_neg_mag) return std.math.minInt(i32);
        return -@as(i32, @intCast(r.val));
    } else {
        if (r.overflow or r.val > max_pos) {
            if (perr) |e| e.* = 1;
            return std.math.maxInt(i32);
        }
        return @intCast(r.val);
    }
}

pub fn stodx(s: ?[*:0]const u8, endptr: ?*?[*:0]u8, pten: i32, perr: ?*c_int) f64 {
    if (perr) |e| e.* = 0;
    const str = s orelse {
        if (endptr) |ep| ep.* = null;
        return 0.0;
    };
    var i: usize = 0;
    while (isAsciiSpace(str[i])) : (i += 1) {}

    var neg = false;
    if (str[i] == '-') {
        neg = true;
        i += 1;
    } else if (str[i] == '+') {
        i += 1;
    }

    // Check inf / nan
    const c0 = toLowerAscii(str[i]);
    if (c0 == 'i' and toLowerAscii(str[i + 1]) == 'n' and toLowerAscii(str[i + 2]) == 'f') {
        i += 3;
        if (toLowerAscii(str[i]) == 'i' and toLowerAscii(str[i + 1]) == 'n' and
            toLowerAscii(str[i + 2]) == 'i' and toLowerAscii(str[i + 3]) == 't' and
            toLowerAscii(str[i + 4]) == 'y')
        {
            i += 5;
        }
        if (endptr) |ep| ep.* = @constCast(@ptrCast(str + i));
        return if (neg) -std.math.inf(f64) else std.math.inf(f64);
    }
    if (c0 == 'n' and toLowerAscii(str[i + 1]) == 'a' and toLowerAscii(str[i + 2]) == 'n') {
        i += 3;
        if (endptr) |ep| ep.* = @constCast(@ptrCast(str + i));
        return std.math.nan(f64);
    }

    var mantissa: f64 = 0.0;
    var frac_scale: f64 = 1.0;
    var any_digit = false;

    while (str[i] >= '0' and str[i] <= '9') : (i += 1) {
        any_digit = true;
        mantissa = mantissa * 10.0 + @as(f64, @floatFromInt(str[i] - '0'));
    }
    if (str[i] == '.') {
        i += 1;
        while (str[i] >= '0' and str[i] <= '9') : (i += 1) {
            any_digit = true;
            frac_scale *= 0.1;
            mantissa += @as(f64, @floatFromInt(str[i] - '0')) * frac_scale;
        }
    }

    if (!any_digit) {
        if (endptr) |ep| ep.* = @constCast(str);
        return 0.0;
    }

    var exp10: i32 = pten;
    if (str[i] == 'e' or str[i] == 'E') {
        const exp_mark = i;
        i += 1;
        var exp_neg = false;
        if (str[i] == '-') {
            exp_neg = true;
            i += 1;
        } else if (str[i] == '+') {
            i += 1;
        }
        var exp_val: i32 = 0;
        var has_exp_digit = false;
        while (str[i] >= '0' and str[i] <= '9') : (i += 1) {
            has_exp_digit = true;
            if (exp_val < 10000) exp_val = exp_val * 10 + @as(i32, str[i] - '0');
        }
        if (has_exp_digit) {
            exp10 += if (exp_neg) -exp_val else exp_val;
        } else {
            i = exp_mark;
        }
    }

    if (endptr) |ep| ep.* = @constCast(@ptrCast(str + i));

    var res = mantissa;
    if (exp10 != 0 and res != 0.0) {
        res *= std.math.pow(f64, 10.0, @floatFromInt(exp10));
        if (std.math.isInf(res) or res == 0.0) {
            if (perr) |e| e.* = 1;
        }
    }
    return if (neg) -res else res;
}

pub fn stofx(s: ?[*:0]const u8, endptr: ?*?[*:0]u8, pten: i32, perr: ?*c_int) f32 {
    const v = stodx(s, endptr, pten, perr);
    const f: f32 = @floatCast(v);
    if (std.math.isInf(f) and !std.math.isInf(v)) {
        if (perr) |e| e.* = 1;
    }
    return f;
}

pub fn stoldx(s: ?[*:0]const u8, endptr: ?*?[*:0]u8, pten: i32, perr: ?*c_int) f64 {
    return stodx(s, endptr, pten, perr);
}

// Locale / Ctype / Collation / Multibyte Conversion
pub const CtypeVec = extern struct {
    page: u32 = 0,
    table: ?[*]const i16 = null,
    delfl: c_int = 0,
    locale_name: ?[*:0]const u16 = null,
};

pub const CvtVec = extern struct {
    page: u32 = 65001, // UTF-8
    maxchar: u32 = 4,
    isclocale: c_int = 1,
    isleadbyte: [32]u8 = @splat(0),
};

pub const CollVec = extern struct {
    page: u32 = 0,
    locale_name: ?[*:0]const u16 = null,
};

pub const MbstateT = extern struct {
    wchar: u32 = 0,
    byte: u16 = 0,
    state: u16 = 0,
};

// Standard MSVC ctype mask bits
const CT_UPPER: i16 = 0x0001;
const CT_LOWER: i16 = 0x0002;
const CT_DIGIT: i16 = 0x0004;
const CT_SPACE: i16 = 0x0008;
const CT_PUNCT: i16 = 0x0010;
const CT_CNTRL: i16 = 0x0020;
const CT_BLANK: i16 = 0x0040;
const CT_HEX: i16 = 0x0080;

const g_ascii_ctype_table: [256]i16 = buildAsciiCtypeTable();

fn buildAsciiCtypeTable() [256]i16 {
    var t: [256]i16 = @splat(0);
    for (0..128) |i| {
        var mask: i16 = 0;
        const c: u8 = @intCast(i);
        if (c >= 'A' and c <= 'Z') mask |= CT_UPPER;
        if (c >= 'a' and c <= 'z') mask |= CT_LOWER;
        if (c >= '0' and c <= '9') mask |= CT_DIGIT | CT_HEX;
        if ((c >= 'A' and c <= 'F') or (c >= 'a' and c <= 'f')) mask |= CT_HEX;
        if (c == ' ' or c == '\t' or c == '\n' or c == '\r' or c == 0x0B or c == 0x0C) mask |= CT_SPACE;
        if (c == ' ' or c == '\t') mask |= CT_BLANK;
        if (c < 0x20 or c == 0x7F) mask |= CT_CNTRL;
        if ((c >= '!' and c <= '/') or (c >= ':' and c <= '@') or (c >= '[' and c <= '`') or (c >= '{' and c <= '~')) {
            mask |= CT_PUNCT;
        }
        t[i] = mask;
    }
    return t;
}

fn toLowerAscii(c: u8) u8 {
    return if (c >= 'A' and c <= 'Z') c + ('a' - 'A') else c;
}

fn toUpperAscii(c: u8) u8 {
    return if (c >= 'a' and c <= 'z') c - ('a' - 'A') else c;
}

pub fn getCtype() CtypeVec {
    return .{
        .page = 0,
        .table = &g_ascii_ctype_table,
        .delfl = 0,
        .locale_name = null,
    };
}

pub fn getCvt() CvtVec {
    return .{};
}

pub fn getColl() CollVec {
    return .{};
}

pub fn getWctype(ch: u16, _: ?*const CtypeVec) i16 {
    return if (ch < 256) g_ascii_ctype_table[ch] else 0;
}

pub fn getWctypes(first: ?[*]const u16, last: ?[*]const u16, dest: ?[*]i16, tbl: ?*const CtypeVec) ?[*]const u16 {
    const f = first orelse return null;
    const l = last orelse return null;
    const d = dest orelse return null;
    const count = (@intFromPtr(l) -| @intFromPtr(f)) / @sizeOf(u16);
    for (0..count) |i| {
        d[i] = getWctype(f[i], tbl);
    }
    return l;
}

pub fn tolowerChar(ch: c_int, _: ?*const CtypeVec) c_int {
    if (ch >= 'A' and ch <= 'Z') return ch + ('a' - 'A');
    return ch;
}

pub fn toupperChar(ch: c_int, _: ?*const CtypeVec) c_int {
    if (ch >= 'a' and ch <= 'z') return ch - ('a' - 'A');
    return ch;
}

pub fn towlowerChar(ch: u16, _: ?*const CtypeVec) u16 {
    if (ch >= 'A' and ch <= 'Z') return ch + ('a' - 'A');
    return ch;
}

pub fn towupperChar(ch: u16, _: ?*const CtypeVec) u16 {
    if (ch >= 'a' and ch <= 'z') return ch - ('a' - 'A');
    return ch;
}

pub fn strcollRange(
    first1: ?[*]const u8,
    last1: ?[*]const u8,
    first2: ?[*]const u8,
    last2: ?[*]const u8,
    _: ?*const CollVec,
) c_int {
    const f1 = first1 orelse return 0;
    const l1 = last1 orelse return 0;
    const f2 = first2 orelse return 0;
    const l2 = last2 orelse return 0;
    const len1 = @intFromPtr(l1) -| @intFromPtr(f1);
    const len2 = @intFromPtr(l2) -| @intFromPtr(f2);
    const n: usize = @min(len1, len2);
    for (0..n) |i| {
        if (f1[i] != f2[i]) return if (f1[i] < f2[i]) -1 else 1;
    }
    if (len1 < len2) return -1;
    if (len1 > len2) return 1;
    return 0;
}

pub fn strxfrmRange(
    dst_first: ?[*]u8,
    dst_last: ?[*]u8,
    src_first: ?[*]const u8,
    src_last: ?[*]const u8,
    _: ?*const CollVec,
) usize {
    const sf = src_first orelse return 0;
    const sl = src_last orelse return 0;
    const src_len = @intFromPtr(sl) -| @intFromPtr(sf);
    if (dst_first != null and dst_last != null) {
        const df = dst_first.?;
        const dl = dst_last.?;
        const dst_len = @intFromPtr(dl) -| @intFromPtr(df);
        const n: usize = @min(src_len, dst_len);
        for (0..n) |i| df[i] = sf[i];
    }
    return src_len;
}

pub fn wcscollRange(
    first1: ?[*]const u16,
    last1: ?[*]const u16,
    first2: ?[*]const u16,
    last2: ?[*]const u16,
    _: ?*const CollVec,
) c_int {
    const f1 = first1 orelse return 0;
    const l1 = last1 orelse return 0;
    const f2 = first2 orelse return 0;
    const l2 = last2 orelse return 0;
    const len1 = (@intFromPtr(l1) -| @intFromPtr(f1)) / @sizeOf(u16);
    const len2 = (@intFromPtr(l2) -| @intFromPtr(f2)) / @sizeOf(u16);
    const n: usize = @min(len1, len2);
    for (0..n) |i| {
        if (f1[i] != f2[i]) return if (f1[i] < f2[i]) -1 else 1;
    }
    if (len1 < len2) return -1;
    if (len1 > len2) return 1;
    return 0;
}

pub fn wcsxfrmRange(
    dst_first: ?[*]u16,
    dst_last: ?[*]u16,
    src_first: ?[*]const u16,
    src_last: ?[*]const u16,
    _: ?*const CollVec,
) usize {
    const sf = src_first orelse return 0;
    const sl = src_last orelse return 0;
    const src_len = (@intFromPtr(sl) -| @intFromPtr(sf)) / @sizeOf(u16);
    if (dst_first != null and dst_last != null) {
        const df = dst_first.?;
        const dl = dst_last.?;
        const dst_len = (@intFromPtr(dl) -| @intFromPtr(df)) / @sizeOf(u16);
        const n: usize = @min(src_len, dst_len);
        for (0..n) |i| df[i] = sf[i];
    }
    return src_len;
}

// UTF-8 -> UTF-16LE multibyte conversion
pub fn mbrtowcImpl(pwc: ?*u16, s: ?[*]const u8, n: usize, pst: ?*MbstateT, _: ?*const CvtVec) c_int {
    if (pst) |st| st.* = .{};
    const src = s orelse return 0;
    if (n == 0) return -2;
    const b0 = src[0];
    if (b0 == 0) {
        if (pwc) |out| out.* = 0;
        return 0;
    }
    if (b0 < 0x80) {
        if (pwc) |out| out.* = b0;
        return 1;
    }
    if ((b0 & 0xE0) == 0xC0) {
        if (n < 2) return -2;
        if ((src[1] & 0xC0) != 0x80) return -1;
        const cp: u16 = (@as(u16, b0 & 0x1F) << 6) | @as(u16, src[1] & 0x3F);
        if (pwc) |out| out.* = cp;
        return 2;
    }
    if ((b0 & 0xF0) == 0xE0) {
        if (n < 3) return -2;
        if ((src[1] & 0xC0) != 0x80 or (src[2] & 0xC0) != 0x80) return -1;
        const cp: u16 = (@as(u16, b0 & 0x0F) << 12) | (@as(u16, src[1] & 0x3F) << 6) | @as(u16, src[2] & 0x3F);
        if (pwc) |out| out.* = cp;
        return 3;
    }
    return -1;
}

// UTF-16LE -> UTF-8 multibyte conversion
pub fn wcrtombImpl(s: ?[*]u8, wc: u16, pst: ?*MbstateT, _: ?*const CvtVec) c_int {
    if (pst) |st| st.* = .{};
    const dst = s orelse return 1;
    if (wc < 0x80) {
        dst[0] = @intCast(wc);
        return 1;
    }
    if (wc < 0x800) {
        dst[0] = @intCast(0xC0 | (wc >> 6));
        dst[1] = @intCast(0x80 | (wc & 0x3F));
        return 2;
    }
    dst[0] = @intCast(0xE0 | (wc >> 12));
    dst[1] = @intCast(0x80 | ((wc >> 6) & 0x3F));
    dst[2] = @intCast(0x80 | (wc & 0x3F));
    return 3;
}

// ============================================================================
// Section 6: From-Scratch Virtual std::filesystem Runtime (Zero OS Syscalls)
// ============================================================================

pub const FS_TYPE_NOT_FOUND: c_int = -1;
pub const FS_TYPE_NONE: c_int = 0;
pub const FS_TYPE_REGULAR: c_int = 1;
pub const FS_TYPE_DIRECTORY: c_int = 2;
pub const FS_TYPE_SYMLINK: c_int = 3;

pub const SpaceInfo = extern struct {
    capacity: u64 = 0,
    free: u64 = 0,
    available: u64 = 0,
};

const MAX_VFS_ENTRIES: usize = 64;
const MAX_VFS_PATH: usize = 128;
const MAX_VFS_DIRS: usize = 16;

const VfsEntry = struct {
    used: bool = false,
    ftype: c_int = FS_TYPE_NONE,
    size: u64 = 0,
    hard_links: u64 = 1,
    mtime: i64 = 1_700_000_000,
    path_len: usize = 0,
    path: [MAX_VFS_PATH]u16 = @splat(0),
};

const VfsDirHandle = struct {
    used: bool = false,
    cursor: usize = 0,
    prefix_len: usize = 0,
    prefix: [MAX_VFS_PATH]u16 = @splat(0),
};

var g_vfs_lock: SpinLock = .{};
var g_vfs_initialized: bool = false;
var g_vfs_entries: [MAX_VFS_ENTRIES]VfsEntry = @splat(.{});
var g_vfs_dirs: [MAX_VFS_DIRS]VfsDirHandle = @splat(.{});
var g_vfs_cwd: [MAX_VFS_PATH]u16 = initWideLiteral("C:\\");
var g_vfs_cwd_len: usize = 3;
var g_vfs_temp: [MAX_VFS_PATH]u16 = initWideLiteral("C:\\Temp");
var g_vfs_temp_len: usize = 7;

fn initWideLiteral(comptime s: []const u8) [MAX_VFS_PATH]u16 {
    var out: [MAX_VFS_PATH]u16 = @splat(0);
    for (s, 0..) |ch, i| {
        if (i + 1 < MAX_VFS_PATH) out[i] = ch;
    }
    return out;
}

fn ensureVfsInitLocked() void {
    if (g_vfs_initialized) return;
    g_vfs_initialized = true;
    // Seed root C:\ and C:\Temp directories
    g_vfs_entries[0] = .{
        .used = true,
        .ftype = FS_TYPE_DIRECTORY,
        .size = 0,
        .hard_links = 1,
        .mtime = 1_700_000_000,
        .path_len = 3,
        .path = initWideLiteral("C:\\"),
    };
    g_vfs_entries[1] = .{
        .used = true,
        .ftype = FS_TYPE_DIRECTORY,
        .size = 0,
        .hard_links = 1,
        .mtime = 1_700_000_000,
        .path_len = 7,
        .path = initWideLiteral("C:\\Temp"),
    };
}

fn normalizeWidePath(src: [*:0]const u16, out: *[MAX_VFS_PATH]u16) usize {
    var len: usize = 0;
    while (src[len] != 0 and len < MAX_VFS_PATH - 1) : (len += 1) {
        const ch = src[len];
        out[len] = if (ch == '/') '\\' else ch;
    }
    // Strip trailing backslash except root "C:\"
    while (len > 3 and out[len - 1] == '\\') : (len -= 1) {}
    out[len] = 0;
    return len;
}

fn wideEqlIgnoreCase(a: []const u16, b: []const u16) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        const la = if (ca >= 'A' and ca <= 'Z') ca + ('a' - 'A') else ca;
        const lb = if (cb >= 'A' and cb <= 'Z') cb + ('a' - 'A') else cb;
        if (la != lb) return false;
    }
    return true;
}

fn findVfsEntryLocked(norm: []const u16) ?usize {
    for (&g_vfs_entries, 0..) |*e, i| {
        if (e.used and wideEqlIgnoreCase(e.path[0..e.path_len], norm)) return i;
    }
    return null;
}

pub fn fsCurrentGet(buf: ?[*]u16) ?[*:0]u16 {
    const out = buf orelse return null;
    g_vfs_lock.lock();
    defer g_vfs_lock.unlock();
    ensureVfsInitLocked();
    for (0..g_vfs_cwd_len) |i| out[i] = g_vfs_cwd[i];
    out[g_vfs_cwd_len] = 0;
    return @ptrCast(out);
}

pub fn fsCurrentSet(path: ?[*:0]const u16) c_int {
    const p = path orelse return 0;
    g_vfs_lock.lock();
    defer g_vfs_lock.unlock();
    ensureVfsInitLocked();
    var norm: [MAX_VFS_PATH]u16 = @splat(0);
    const len = normalizeWidePath(p, &norm);
    if (len == 0) return 0;
    g_vfs_cwd = norm;
    g_vfs_cwd_len = len;
    return 1;
}

pub fn fsTempGet(buf: ?[*]u16) ?[*:0]u16 {
    const out = buf orelse return null;
    g_vfs_lock.lock();
    defer g_vfs_lock.unlock();
    ensureVfsInitLocked();
    for (0..g_vfs_temp_len) |i| out[i] = g_vfs_temp[i];
    out[g_vfs_temp_len] = 0;
    return @ptrCast(out);
}

pub fn fsStat(path: ?[*:0]const u16, err: ?*c_int) c_int {
    if (err) |e| e.* = 0;
    const p = path orelse {
        if (err) |e| e.* = 22;
        return FS_TYPE_NOT_FOUND;
    };
    g_vfs_lock.lock();
    defer g_vfs_lock.unlock();
    ensureVfsInitLocked();
    var norm: [MAX_VFS_PATH]u16 = @splat(0);
    const len = normalizeWidePath(p, &norm);
    if (findVfsEntryLocked(norm[0..len])) |idx| {
        return g_vfs_entries[idx].ftype;
    }
    if (err) |e| e.* = 2;
    return FS_TYPE_NOT_FOUND;
}

pub fn fsLstat(path: ?[*:0]const u16, err: ?*c_int) c_int {
    return fsStat(path, err);
}

pub fn fsFileSize(path: ?[*:0]const u16) u64 {
    const p = path orelse return std.math.maxInt(u64);
    g_vfs_lock.lock();
    defer g_vfs_lock.unlock();
    ensureVfsInitLocked();
    var norm: [MAX_VFS_PATH]u16 = @splat(0);
    const len = normalizeWidePath(p, &norm);
    if (findVfsEntryLocked(norm[0..len])) |idx| {
        return g_vfs_entries[idx].size;
    }
    return std.math.maxInt(u64);
}

pub fn fsMakeDir(path: ?[*:0]const u16) c_int {
    const p = path orelse return -1;
    g_vfs_lock.lock();
    defer g_vfs_lock.unlock();
    ensureVfsInitLocked();
    var norm: [MAX_VFS_PATH]u16 = @splat(0);
    const len = normalizeWidePath(p, &norm);
    if (len == 0) return -1;
    if (findVfsEntryLocked(norm[0..len]) != null) return 0; // already exists
    for (&g_vfs_entries) |*e| {
        if (!e.used) {
            e.* = .{
                .used = true,
                .ftype = FS_TYPE_DIRECTORY,
                .size = 0,
                .hard_links = 1,
                .mtime = @divTrunc(readClock(&g_ticks_lo, &g_ticks_hi), TICKS_PER_SEC),
                .path_len = len,
                .path = norm,
            };
            return 1;
        }
    }
    return -1;
}

pub fn fsCreateVirtualFile(path: [*:0]const u16, size: u64) c_int {
    g_vfs_lock.lock();
    defer g_vfs_lock.unlock();
    ensureVfsInitLocked();
    var norm: [MAX_VFS_PATH]u16 = @splat(0);
    const len = normalizeWidePath(path, &norm);
    if (len == 0) return -1;
    if (findVfsEntryLocked(norm[0..len])) |idx| {
        g_vfs_entries[idx].size = size;
        return 1;
    }
    for (&g_vfs_entries) |*e| {
        if (!e.used) {
            e.* = .{
                .used = true,
                .ftype = FS_TYPE_REGULAR,
                .size = size,
                .hard_links = 1,
                .mtime = @divTrunc(readClock(&g_ticks_lo, &g_ticks_hi), TICKS_PER_SEC),
                .path_len = len,
                .path = norm,
            };
            return 1;
        }
    }
    return -1;
}

pub fn fsRemoveDir(path: ?[*:0]const u16) c_int {
    const p = path orelse return 0;
    g_vfs_lock.lock();
    defer g_vfs_lock.unlock();
    ensureVfsInitLocked();
    var norm: [MAX_VFS_PATH]u16 = @splat(0);
    const len = normalizeWidePath(p, &norm);
    if (findVfsEntryLocked(norm[0..len])) |idx| {
        if (g_vfs_entries[idx].ftype == FS_TYPE_DIRECTORY) {
            g_vfs_entries[idx].used = false;
            return 1;
        }
    }
    return 0;
}

pub fn fsUnlink(path: ?[*:0]const u16) c_int {
    const p = path orelse return 2;
    g_vfs_lock.lock();
    defer g_vfs_lock.unlock();
    ensureVfsInitLocked();
    var norm: [MAX_VFS_PATH]u16 = @splat(0);
    const len = normalizeWidePath(p, &norm);
    if (findVfsEntryLocked(norm[0..len])) |idx| {
        g_vfs_entries[idx].used = false;
        return 0;
    }
    return 2; // ENOENT
}

pub fn fsRename(old_path: ?[*:0]const u16, new_path: ?[*:0]const u16) c_int {
    const op = old_path orelse return 22;
    const np = new_path orelse return 22;
    g_vfs_lock.lock();
    defer g_vfs_lock.unlock();
    ensureVfsInitLocked();
    var old_norm: [MAX_VFS_PATH]u16 = @splat(0);
    var new_norm: [MAX_VFS_PATH]u16 = @splat(0);
    const old_len = normalizeWidePath(op, &old_norm);
    const new_len = normalizeWidePath(np, &new_norm);
    const idx = findVfsEntryLocked(old_norm[0..old_len]) orelse return 2;
    if (findVfsEntryLocked(new_norm[0..new_len])) |dst_idx| {
        if (dst_idx != idx) g_vfs_entries[dst_idx].used = false;
    }
    g_vfs_entries[idx].path = new_norm;
    g_vfs_entries[idx].path_len = new_len;
    return 0;
}

pub fn fsEquivalent(p1: ?[*:0]const u16, p2: ?[*:0]const u16) c_int {
    const a = p1 orelse return -1;
    const b = p2 orelse return -1;
    g_vfs_lock.lock();
    defer g_vfs_lock.unlock();
    ensureVfsInitLocked();
    var na: [MAX_VFS_PATH]u16 = @splat(0);
    var nb: [MAX_VFS_PATH]u16 = @splat(0);
    const la = normalizeWidePath(a, &na);
    const lb = normalizeWidePath(b, &nb);
    const ia = findVfsEntryLocked(na[0..la]) orelse return -1;
    const ib = findVfsEntryLocked(nb[0..lb]) orelse return -1;
    return if (ia == ib) 1 else 0;
}

pub fn fsCopyFile(src: ?[*:0]const u16, dst: ?[*:0]const u16) c_int {
    const s = src orelse return 22;
    const d = dst orelse return 22;
    g_vfs_lock.lock();
    defer g_vfs_lock.unlock();
    ensureVfsInitLocked();
    var ns: [MAX_VFS_PATH]u16 = @splat(0);
    var nd: [MAX_VFS_PATH]u16 = @splat(0);
    const ls = normalizeWidePath(s, &ns);
    const ld = normalizeWidePath(d, &nd);
    const src_idx = findVfsEntryLocked(ns[0..ls]) orelse return 2;
    const src_entry = g_vfs_entries[src_idx];
    if (findVfsEntryLocked(nd[0..ld])) |dst_idx| {
        g_vfs_entries[dst_idx].ftype = src_entry.ftype;
        g_vfs_entries[dst_idx].size = src_entry.size;
        g_vfs_entries[dst_idx].mtime = src_entry.mtime;
        return 0;
    }
    for (&g_vfs_entries) |*e| {
        if (!e.used) {
            e.* = src_entry;
            e.path = nd;
            e.path_len = ld;
            return 0;
        }
    }
    return 12; // ENOMEM
}

pub fn fsHardLinks(path: ?[*:0]const u16) u64 {
    const p = path orelse return std.math.maxInt(u64);
    g_vfs_lock.lock();
    defer g_vfs_lock.unlock();
    ensureVfsInitLocked();
    var norm: [MAX_VFS_PATH]u16 = @splat(0);
    const len = normalizeWidePath(p, &norm);
    if (findVfsEntryLocked(norm[0..len])) |idx| {
        return g_vfs_entries[idx].hard_links;
    }
    return std.math.maxInt(u64);
}

pub fn fsLastWriteTime(path: ?[*:0]const u16) i64 {
    const p = path orelse return -1;
    g_vfs_lock.lock();
    defer g_vfs_lock.unlock();
    ensureVfsInitLocked();
    var norm: [MAX_VFS_PATH]u16 = @splat(0);
    const len = normalizeWidePath(p, &norm);
    if (findVfsEntryLocked(norm[0..len])) |idx| {
        return g_vfs_entries[idx].mtime;
    }
    return -1;
}

pub fn fsSetLastWriteTime(path: ?[*:0]const u16, new_time: i64) c_int {
    const p = path orelse return 0;
    g_vfs_lock.lock();
    defer g_vfs_lock.unlock();
    ensureVfsInitLocked();
    var norm: [MAX_VFS_PATH]u16 = @splat(0);
    const len = normalizeWidePath(p, &norm);
    if (findVfsEntryLocked(norm[0..len])) |idx| {
        g_vfs_entries[idx].mtime = new_time;
        return 1;
    }
    return 0;
}

pub fn fsStatvfs(_: ?[*:0]const u16) SpaceInfo {
    const gib: u64 = 1024 * 1024 * 1024;
    return .{
        .capacity = 256 * gib,
        .free = 192 * gib,
        .available = 192 * gib,
    };
}

fn copyBasenameIfDirectChild(prefix: []const u16, entry: []const u16, dest: [*]u16) bool {
    if (entry.len <= prefix.len) return false;
    if (!wideEqlIgnoreCase(entry[0..prefix.len], prefix)) return false;
    var rest_start = prefix.len;
    if (prefix.len > 0 and prefix[prefix.len - 1] != '\\') {
        if (entry[rest_start] != '\\') return false;
        rest_start += 1;
    }
    if (rest_start >= entry.len) return false;
    // Ensure direct child (no further backslash)
    for (entry[rest_start..]) |ch| {
        if (ch == '\\') return false;
    }
    const name = entry[rest_start..];
    for (name, 0..) |ch, i| dest[i] = ch;
    dest[name.len] = 0;
    return true;
}

pub fn fsOpenDir(first_name: ?[*]u16, path: ?[*:0]const u16, err: ?*c_int, ftype: ?*c_int) ?*anyopaque {
    if (err) |e| e.* = 0;
    const p = path orelse {
        if (err) |e| e.* = 22;
        return null;
    };
    g_vfs_lock.lock();
    defer g_vfs_lock.unlock();
    ensureVfsInitLocked();
    var norm: [MAX_VFS_PATH]u16 = @splat(0);
    const len = normalizeWidePath(p, &norm);
    if (findVfsEntryLocked(norm[0..len]) == null) {
        if (err) |e| e.* = 2;
        return null;
    }
    for (&g_vfs_dirs) |*dh| {
        if (!dh.used) {
            dh.* = .{
                .used = true,
                .cursor = 0,
                .prefix_len = len,
                .prefix = norm,
            };
            if (first_name) |out| {
                out[0] = 0;
                while (dh.cursor < MAX_VFS_ENTRIES) : (dh.cursor += 1) {
                    const e = &g_vfs_entries[dh.cursor];
                    if (e.used and copyBasenameIfDirectChild(dh.prefix[0..dh.prefix_len], e.path[0..e.path_len], out)) {
                        if (ftype) |ft| ft.* = e.ftype;
                        dh.cursor += 1;
                        break;
                    }
                }
            }
            return @ptrCast(dh);
        }
    }
    if (err) |e| e.* = 24;
    return null;
}

pub fn fsReadDir(dest: ?[*]u16, handle: ?*anyopaque, ftype: ?*c_int) ?[*:0]u16 {
    const out = dest orelse return null;
    const dh: *VfsDirHandle = @ptrCast(@alignCast(handle orelse return null));
    g_vfs_lock.lock();
    defer g_vfs_lock.unlock();
    if (!dh.used) return null;
    while (dh.cursor < MAX_VFS_ENTRIES) : (dh.cursor += 1) {
        const e = &g_vfs_entries[dh.cursor];
        if (e.used and copyBasenameIfDirectChild(dh.prefix[0..dh.prefix_len], e.path[0..e.path_len], out)) {
            if (ftype) |ft| ft.* = e.ftype;
            dh.cursor += 1;
            return @ptrCast(out);
        }
    }
    out[0] = 0;
    return null;
}

pub fn fsCloseDir(handle: ?*anyopaque) void {
    const dh: *VfsDirHandle = @ptrCast(@alignCast(handle orelse return));
    g_vfs_lock.lock();
    defer g_vfs_lock.unlock();
    dh.used = false;
}

// ============================================================================
// Section 7: Legacy C++ Iostream (msvcirt) & Managed C++/CLI (msvcm80/90) Core
// ============================================================================

pub const IOS_GOODBIT: u32 = 0x00;
pub const IOS_EOFBIT: u32 = 0x01;
pub const IOS_FAILBIT: u32 = 0x02;
pub const IOS_BADBIT: u32 = 0x04;

pub const IrtStream = extern struct {
    state: u32 = IOS_GOODBIT,
    flags: u32 = 0x0201, // skipws | dec
    width: i32 = 0,
    precision: i32 = 6,
    fill_char: u8 = ' ',
    _pad: [3]u8 = .{ 0, 0, 0 },
    read_pos: usize = 0,
    write_pos: usize = 0,
    buf: [256]u8 = @splat(0),
};

var g_irt_cin = IrtStream{};
var g_irt_cout = IrtStream{};
var g_irt_cerr = IrtStream{};
var g_irt_clog = IrtStream{};

pub fn irtGetStdStream(which: u32) *IrtStream {
    return switch (which) {
        0 => &g_irt_cin,
        1 => &g_irt_cout,
        2 => &g_irt_cerr,
        else => &g_irt_clog,
    };
}

pub fn irtInit(stream: ?*IrtStream) void {
    const s = stream orelse return;
    s.* = .{};
}

pub fn irtClear(stream: ?*IrtStream, new_state: u32) void {
    const s = stream orelse return;
    s.state = new_state;
}

pub fn irtRdstate(stream: ?*const IrtStream) u32 {
    const s = stream orelse return IOS_BADBIT;
    return s.state;
}

pub fn irtSputc(stream: ?*IrtStream, ch: c_int) c_int {
    const s = stream orelse return -1;
    if (s.write_pos >= s.buf.len) {
        s.state |= IOS_FAILBIT;
        return -1;
    }
    const b: u8 = @truncate(@as(u32, @bitCast(ch)));
    s.buf[s.write_pos] = b;
    s.write_pos += 1;
    return @intCast(b);
}

pub fn irtSputn(stream: ?*IrtStream, data: ?[*]const u8, count: usize) usize {
    const s = stream orelse return 0;
    const src = data orelse return 0;
    const avail = s.buf.len -| s.write_pos;
    const n: usize = @min(count, avail);
    for (0..n) |i| s.buf[s.write_pos + i] = src[i];
    s.write_pos += n;
    if (n < count) s.state |= IOS_FAILBIT;
    return n;
}

pub fn irtSgetc(stream: ?*IrtStream) c_int {
    const s = stream orelse return -1;
    if (s.read_pos >= s.write_pos) {
        s.state |= IOS_EOFBIT;
        return -1;
    }
    return @intCast(s.buf[s.read_pos]);
}

pub fn irtSbumpc(stream: ?*IrtStream) c_int {
    const s = stream orelse return -1;
    if (s.read_pos >= s.write_pos) {
        s.state |= IOS_EOFBIT;
        return -1;
    }
    const ch = s.buf[s.read_pos];
    s.read_pos += 1;
    return @intCast(ch);
}

pub fn irtSync(stream: ?*IrtStream) c_int {
    const s = stream orelse return -1;
    s.read_pos = 0;
    s.write_pos = 0;
    s.state = IOS_GOODBIT;
    return 0;
}

// Managed C++/CLI CRT startup & AppDomain bridge (msvcm80 / msvcm90)
pub const ManagedDomainCallback = *const fn (?*anyopaque) callconv(.c) void;

const MAX_DOMAIN_EXITS: usize = 32;
const DomainExitEntry = struct {
    active: bool = false,
    domain_id: u32 = 0,
    func: ?ManagedDomainCallback = null,
    ctx: ?*anyopaque = null,
};

var g_managed_lock: SpinLock = .{};
var g_active_domain_id: std.atomic.Value(u32) = .init(1);
var g_managed_init_count: std.atomic.Value(u32) = .init(0);
var g_managed_exc_depth: std.atomic.Value(u32) = .init(0);
var g_domain_exits: [MAX_DOMAIN_EXITS]DomainExitEntry = @splat(.{});

pub fn managedStartupInit() c_int {
    _ = g_managed_init_count.fetchAdd(1, .acq_rel);
    return 0;
}

pub fn managedStartupShutdown() c_int {
    const domain = g_active_domain_id.load(.acquire);
    managedRunDomainExitCallbacks(domain);
    const cur = g_managed_init_count.load(.acquire);
    if (cur > 0) _ = g_managed_init_count.fetchSub(1, .acq_rel);
    return 0;
}

pub fn managedGetCurrentDomainId() u32 {
    return g_active_domain_id.load(.acquire);
}

pub fn managedSetCurrentDomainId(id: u32) u32 {
    return g_active_domain_id.swap(id, .acq_rel);
}

pub fn managedRegisterDomainExit(func: ?ManagedDomainCallback, ctx: ?*anyopaque) c_int {
    const f = func orelse return -1;
    g_managed_lock.lock();
    defer g_managed_lock.unlock();
    const dom = g_active_domain_id.load(.acquire);
    for (&g_domain_exits) |*entry| {
        if (!entry.active) {
            entry.* = .{
                .active = true,
                .domain_id = dom,
                .func = f,
                .ctx = ctx,
            };
            return 0;
        }
    }
    return -1;
}

pub fn managedRunDomainExitCallbacks(domain_id: u32) void {
    var pending: [MAX_DOMAIN_EXITS]DomainExitEntry = @splat(.{});
    var count: usize = 0;

    g_managed_lock.lock();
    for (&g_domain_exits) |*entry| {
        if (entry.active and entry.domain_id == domain_id) {
            pending[count] = entry.*;
            count += 1;
            entry.active = false;
        }
    }
    g_managed_lock.unlock();

    // LIFO atexit order
    var i: usize = count;
    while (i > 0) {
        i -= 1;
        if (pending[i].func) |f| f(pending[i].ctx);
    }
}

pub fn managedRegisterException(_: ?*anyopaque, _: ?*anyopaque) c_int {
    _ = g_managed_exc_depth.fetchAdd(1, .acq_rel);
    return 1;
}

pub fn managedUnregisterException(_: ?*anyopaque) void {
    const d = g_managed_exc_depth.load(.acquire);
    if (d > 0) _ = g_managed_exc_depth.fetchSub(1, .acq_rel);
}

pub fn managedExceptionDepth() u32 {
    return g_managed_exc_depth.load(.acquire);
}

// ============================================================================
// Unit Tests
// ============================================================================

fn sampleThreadEntry(arg: ?*anyopaque) callconv(.c) c_int {
    const val: *i32 = @ptrCast(@alignCast(arg orelse return -1));
    val.* += 42;
    return val.*;
}

fn sampleTpCallback(_: ?*anyopaque, ctx: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) void {
    const counter: *u32 = @ptrCast(@alignCast(ctx orelse return));
    counter.* += 1;
}

fn sampleDomainExitCb(ctx: ?*anyopaque) callconv(.c) void {
    const flag: *u32 = @ptrCast(@alignCast(ctx orelse return));
    flag.* = 0xCAFE;
}

test "stl_core threading, mutexes, condvars, and xtime/QPC" {
    try std.testing.expectEqual(@as(u32, 8), thrdHardwareConcurrency());

    // Thread start + join
    var payload: i32 = 10;
    var thr: ThrdT = .{};
    try std.testing.expectEqual(THRD_SUCCESS, thrdStart(&thr, sampleThreadEntry, &payload));
    var exit_code: c_int = 0;
    try std.testing.expectEqual(THRD_SUCCESS, thrdJoin(thr, &exit_code));
    try std.testing.expectEqual(@as(i32, 52), payload);
    try std.testing.expectEqual(@as(c_int, 52), exit_code);

    // Recursive + timed mutex
    var mtx: MtxT = null;
    try std.testing.expectEqual(THRD_SUCCESS, mtxInit(&mtx, MTX_PLAIN | MTX_RECURSIVE | MTX_TIMED));
    try std.testing.expectEqual(THRD_SUCCESS, mtxLock(mtx));
    try std.testing.expectEqual(@as(c_int, 1), mtxCurrentOwns(mtx));
    try std.testing.expectEqual(THRD_SUCCESS, mtxTrylock(mtx));
    try std.testing.expectEqual(THRD_SUCCESS, mtxUnlock(mtx));
    try std.testing.expectEqual(@as(c_int, 1), mtxCurrentOwns(mtx));
    try std.testing.expectEqual(THRD_SUCCESS, mtxUnlock(mtx));
    try std.testing.expectEqual(@as(c_int, 0), mtxCurrentOwns(mtx));
    try std.testing.expect(mtxGetconcrtcs(mtx) != null);
    mtxDestroy(mtx);

    // Condvar + broadcast at thread exit
    var cnd: CndT = null;
    try std.testing.expectEqual(THRD_SUCCESS, cndInit(&cnd));
    try std.testing.expectEqual(THRD_SUCCESS, cndSignal(cnd));
    var m2: MtxInternal = .{};
    mtxInitInSitu(&m2, MTX_PLAIN);
    try std.testing.expectEqual(THRD_SUCCESS, mtxLock(&m2));
    try std.testing.expectEqual(THRD_SUCCESS, cndWait(cnd, &m2));
    var exit_flag: c_int = 0;
    cndRegisterAtThreadExit(cnd, &m2, &exit_flag);
    cndDoBroadcastAtThreadExit();
    try std.testing.expectEqual(@as(c_int, 1), exit_flag);
    try std.testing.expectEqual(@as(c_int, 0), mtxCurrentOwns(&m2));
    cndDestroy(cnd);

    // Monotonic ticks & QPC
    const t1 = xtimeGetTicks();
    const t2 = xtimeGetTicks();
    try std.testing.expect(t2 > t1);
    const q1 = queryPerfCounter();
    const q2 = queryPerfCounter();
    try std.testing.expect(q2 > q1);
    try std.testing.expectEqual(@as(i64, 10_000_000), queryPerfFrequency());

    var xt: Xtime = .{};
    try std.testing.expectEqual(TIME_UTC, xtimeGet(&xt, TIME_UTC));
    try std.testing.expect(xt.sec >= 100);
}

test "stl_core C++20 atomic wait, threadpool, and TZDB" {
    var val: u32 = 7;
    var other: u32 = 9;
    try std.testing.expectEqual(@as(c_int, 1), atomicWaitDirect(&val, &other, @sizeOf(u32), 10));
    var same: u32 = 7;
    try std.testing.expectEqual(@as(c_int, 0), atomicWaitDirect(&val, &same, @sizeOf(u32), 0));
    atomicNotifyAllDirect(&val);

    try std.testing.expectEqual(@as(u32, 2), atomicSetApiLevel(2));
    const dl = atomicWaitGetDeadline(500);
    try std.testing.expect(atomicWaitGetRemainingTimeout(dl) <= 500);

    var hits: u32 = 0;
    const work = createThreadpoolWork(sampleTpCallback, &hits, null);
    try std.testing.expect(work != null);
    submitThreadpoolWork(work);
    bulkSubmitThreadpoolWork(work, 4);
    waitForThreadpoolWorkCallbacks(work, 0);
    closeThreadpoolWork(work);
    try std.testing.expectEqual(@as(u32, 5), hits);

    const tz = tzdbGetTimeZones().?;
    try std.testing.expect(tz.num_time_zones >= 10);
    const cur = tzdbGetCurrentZone().?;
    try std.testing.expectEqualStrings("UTC", std.mem.span(cur.tz_name.?));
}

test "stl_core C++17 special math functions numerical accuracy" {
    // Hermite: H_3(2) == 40
    try std.testing.expectApproxEqAbs(@as(f64, 40.0), smfHermite(3, 2.0), 1e-12);
    // Legendre: P_2(0.5) == -0.125
    try std.testing.expectApproxEqAbs(@as(f64, -0.125), smfLegendre(2, 0.5), 1e-12);
    // Assoc Legendre: P_2^1(0.5) == 3 * 0.5 * sqrt(0.75)
    try std.testing.expectApproxEqAbs(1.5 * @sqrt(0.75), smfAssocLegendre(2, 1, 0.5), 1e-12);
    // Laguerre & Assoc Laguerre: L_2(1) == (1 - 4 + 2)/2 == -0.5, L_2^1(1) == (1 - 6 + 6)/2 == 0.5
    try std.testing.expectApproxEqAbs(@as(f64, -0.5), smfLaguerre(2, 1.0), 1e-12);
    try std.testing.expectApproxEqAbs(@as(f64, 0.5), smfAssocLaguerre(2, 1, 1.0), 1e-12);
    // Beta: B(2, 3) == 1/12
    try std.testing.expectApproxEqAbs(@as(f64, 1.0 / 12.0), smfBeta(2.0, 3.0), 1e-13);
    // Riemann zeta: zeta(2) == pi^2 / 6, zeta(4) == pi^4 / 90, zeta(-1) == -1/12
    try std.testing.expectApproxEqAbs((PI * PI) / 6.0, smfRiemannZeta(2.0), 1e-11);
    try std.testing.expectApproxEqAbs((PI * PI * PI * PI) / 90.0, smfRiemannZeta(4.0), 1e-11);
    try std.testing.expectApproxEqAbs(@as(f64, -1.0 / 12.0), smfRiemannZeta(-1.0), 1e-11);
    try std.testing.expectEqual(@as(f64, 0.0), smfRiemannZeta(-4.0));
    // Bessel J, Y, I, K & Spherical Bessel / Neumann
    try std.testing.expectEqual(@as(f64, 1.0), smfCylBesselJ(0.0, 0.0));
    try std.testing.expectApproxEqAbs(@as(f64, 0.7651976865579666), smfCylBesselJ(0.0, 1.0), 1e-12);
    try std.testing.expectApproxEqAbs(@as(f64, 0.44005058574493355), smfCylBesselJ(1.0, 1.0), 1e-12);
    try std.testing.expectApproxEqAbs(@as(f64, 0.08825696421567697), smfCylNeumann(0.0, 1.0), 1e-12);
    try std.testing.expectApproxEqAbs(@as(f64, 1.2660658777520084), smfCylBesselI(0.0, 1.0), 1e-12);
    try std.testing.expectApproxEqAbs(@as(f64, 0.42102443824070834), smfCylBesselK(0.0, 1.0), 1e-11);
    try std.testing.expectApproxEqAbs(@sin(1.0), smfSphBessel(0, 1.0), 1e-12);
    try std.testing.expectApproxEqAbs(-@cos(1.0), smfSphNeumann(0, 1.0), 1e-12);
    // Elliptic integrals: K(0) == pi/2, E(0) == pi/2, E(1) == 1, Pi(0, 0) == pi/2
    try std.testing.expectApproxEqAbs(PI * 0.5, smfCompEllint1(0.0), 1e-12);
    try std.testing.expectApproxEqAbs(PI * 0.5, smfCompEllint2(0.0), 1e-12);
    try std.testing.expectApproxEqAbs(@as(f64, 1.0), smfCompEllint2(1.0), 1e-12);
    try std.testing.expectApproxEqAbs(PI * 0.5, smfCompEllint3(0.0, 0.0), 1e-12);
    try std.testing.expectApproxEqAbs(@as(f64, 1.685750354812596), smfCompEllint1(0.5), 1e-11);
    try std.testing.expectApproxEqAbs(@as(f64, 1.4674622093394272), smfCompEllint2(0.5), 1e-11);
    try std.testing.expectApproxEqAbs(PI * 0.25, smfEllint1(0.0, PI * 0.25), 1e-12);
    try std.testing.expectApproxEqAbs(PI * 0.25, smfEllint2(0.0, PI * 0.25), 1e-12);
    try std.testing.expectApproxEqAbs(PI * 0.25, smfEllint3(0.0, 0.0, PI * 0.25), 1e-12);
    // Expint: Ei(1) ≈ 1.8951178163559368, Ei(-1) ≈ -0.21938393439552027
    try std.testing.expectApproxEqAbs(@as(f64, 1.8951178163559368), smfExpint(1.0), 1e-12);
    try std.testing.expectApproxEqAbs(@as(f64, -0.21938393439552027), smfExpint(-1.0), 1e-12);
    // Spherical Legendre Y_0^0 == 1/sqrt(4*pi)
    try std.testing.expectApproxEqAbs(1.0 / @sqrt(4.0 * PI), smfSphLegendre(0, 0, 0.7), 1e-12);
}

test "stl_core PMR, numeric parsing, locale, virtual filesystem, iostream, and managed CRT" {
    // PMR
    const def_res = pmrAlignedGetDefaultResource();
    const ptr = def_res.vtable.do_allocate(def_res, 64, 16);
    try std.testing.expect(ptr != null);
    def_res.vtable.do_deallocate(def_res, ptr, 64, 16);
    const null_res = pmrNullMemoryResource();
    try std.testing.expect(null_res.vtable.do_allocate(null_res, 16, 8) == null);

    // Numeric parsing
    var err_flag: c_int = 0;
    try std.testing.expectEqual(@as(i32, -42), stolx("  -42", null, 10, &err_flag));
    try std.testing.expectEqual(@as(c_int, 0), err_flag);
    try std.testing.expectEqual(@as(u64, 0xDEAD_BEEF), stoullx("0xDEADBEEF", null, 0, &err_flag));
    try std.testing.expectApproxEqAbs(@as(f64, 3.14159), stodx("3.14159", null, 0, &err_flag), 1e-9);

    // Locale & UTF-8
    var wc: u16 = 0;
    var st: MbstateT = .{};
    const cvt = getCvt();
    try std.testing.expectEqual(@as(c_int, 2), mbrtowcImpl(&wc, "\xC3\xA9", 2, &st, &cvt));
    try std.testing.expectEqual(@as(u16, 0x00E9), wc);
    var utf8_out: [4]u8 = @splat(0);
    try std.testing.expectEqual(@as(c_int, 2), wcrtombImpl(&utf8_out, 0x00E9, &st, &cvt));
    try std.testing.expectEqual(@as(u8, 0xC3), utf8_out[0]);
    try std.testing.expectEqual(@as(u8, 0xA9), utf8_out[1]);

    // Virtual filesystem (featuring an understated Garrison Lane test fixture)
    const dir_path = std.unicode.utf8ToUtf16LeStringLiteral("C:\\Temp\\GarrisonLane");
    try std.testing.expectEqual(@as(c_int, 1), fsMakeDir(dir_path));
    var fs_err: c_int = 0;
    try std.testing.expectEqual(FS_TYPE_DIRECTORY, fsStat(dir_path, &fs_err));
    const file_path = std.unicode.utf8ToUtf16LeStringLiteral("C:\\Temp\\GarrisonLane\\ledger.txt");
    try std.testing.expectEqual(@as(c_int, 1), fsCreateVirtualFile(file_path, 128));
    try std.testing.expectEqual(@as(u64, 128), fsFileSize(file_path));
    try std.testing.expectEqual(@as(c_int, 0), fsUnlink(file_path));
    try std.testing.expectEqual(@as(c_int, 1), fsRemoveDir(dir_path));

    // Legacy iostream
    var s: IrtStream = .{};
    irtInit(&s);
    try std.testing.expectEqual(@as(usize, 5), irtSputn(&s, "vodka", 5));
    try std.testing.expectEqual(@as(c_int, 'v'), irtSbumpc(&s));

    // Managed CRT bridge
    try std.testing.expectEqual(@as(c_int, 0), managedStartupInit());
    var exit_marker: u32 = 0;
    try std.testing.expectEqual(@as(c_int, 0), managedRegisterDomainExit(sampleDomainExitCb, &exit_marker));
    try std.testing.expectEqual(@as(c_int, 0), managedStartupShutdown());
    try std.testing.expectEqual(@as(u32, 0xCAFE), exit_marker);
}
