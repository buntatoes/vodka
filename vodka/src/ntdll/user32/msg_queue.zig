// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Per-thread Win32 message queue subsystem (`USER32` thread-affinity model) backed by Linux futexes.
// Each Win32 thread receives its own isolated ring buffer and WM_QUIT flag, with deterministic
// futex wakeups on message post, WM_QUIT, and process-wide shutdown so worker threads never hang exit.

const std = @import("std");
const linux = std.os.linux;
const u32_types = @import("types.zig");

pub const Msg = u32_types.Msg;

// Per-thread Win32 message rings backed by Linux futexes: if WM_QUIT forgets to kick the futex awake on shutdown, background threads will sit there staring at the wall like stoned mannequins until the heat death of the universe.
const THREAD_QUEUE_CAP: usize = 1024;
const MAX_THREAD_QUEUES: usize = 64;
const WM_QUIT: u32 = 0x0012;

const Timespec = extern struct {
    tv_sec: isize,
    tv_nsec: isize,
};

const ThreadQueue = struct {
    tid: u32 = 0,
    in_use: bool = false,
    head: usize = 0,
    tail: usize = 0,
    count: usize = 0,
    quit_posted: bool = false,
    quit_code: usize = 0,
    wake_seq: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    buf: [THREAD_QUEUE_CAP]Msg = undefined,
};

var g_lock = std.atomic.Value(u32).init(0);
var g_queues: [MAX_THREAD_QUEUES]ThreadQueue = @splat(.{});
var g_broadcast_quit_posted: bool = false;
var g_broadcast_quit_code: usize = 0;

fn lock() void {
    while (g_lock.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
        std.atomic.spinLoopHint();
    }
}

fn unlock() void {
    g_lock.store(0, .release);
}

fn futexWake(addr: *const u32, count: u32) void {
    _ = linux.futex_3arg(addr, .{ .cmd = .WAKE, .private = true }, @bitCast(count));
}

fn futexWaitTimeout(addr: *const u32, expected: u32, timeout_ns: u64) void {
    const ts = linux.timespec{
        .sec = @intCast(timeout_ns / 1_000_000_000),
        .nsec = @intCast(timeout_ns % 1_000_000_000),
    };
    _ = linux.futex_4arg(addr, .{ .cmd = .WAIT, .private = true }, expected, &ts);
}

fn getOrAllocQueueLocked(tid: u32) ?*ThreadQueue {
    const key = if (tid == 0) 1 else tid;
    for (&g_queues) |*q| {
        if (q.in_use and q.tid == key) return q;
    }
    for (&g_queues) |*q| {
        if (!q.in_use) {
            q.* = .{
                .tid = key,
                .in_use = true,
            };
            return q;
        }
    }
    return &g_queues[0];
}

fn findQueueLocked(tid: u32) ?*ThreadQueue {
    const key = if (tid == 0) 1 else tid;
    for (&g_queues) |*q| {
        if (q.in_use and q.tid == key) return q;
    }
    return null;
}

pub fn pushForThread(target_tid: u32, m: Msg) bool {
    var wake_ptr: ?*const u32 = null;
    var ok = false;
    {
        lock();
        defer unlock();
        if (m.message == WM_QUIT) {
            if (target_tid == 0) {
                g_broadcast_quit_posted = true;
                g_broadcast_quit_code = m.wParam;
            }
            if (getOrAllocQueueLocked(target_tid)) |q| {
                q.quit_posted = true;
                q.quit_code = m.wParam;
                _ = q.wake_seq.fetchAdd(1, .release);
                wake_ptr = &q.wake_seq.raw;
                ok = true;
            }
        } else if (getOrAllocQueueLocked(target_tid)) |q| {
            // Coalesce consecutive WM_MOUSEMOVE (0x0200), WM_POINTERUPDATE (0x0245), or WM_SETCURSOR (0x0020)
            // for the same HWND & wParam/lParam so high-polling mice never flood the message queue.
            if ((m.message == 0x0200 or m.message == 0x0245 or m.message == 0x0020) and q.count > 0) {
                const last_idx = (q.tail + THREAD_QUEUE_CAP - 1) % THREAD_QUEUE_CAP;
                if (q.buf[last_idx].message == m.message and
                    q.buf[last_idx].hwnd == m.hwnd and
                    q.buf[last_idx].wParam == m.wParam and
                    (m.message != 0x0020 or q.buf[last_idx].lParam == m.lParam))
                {
                    q.buf[last_idx] = m;
                    _ = q.wake_seq.fetchAdd(1, .release);
                    wake_ptr = &q.wake_seq.raw;
                    ok = true;
                }
            }
            if (!ok) {
                if (q.count < THREAD_QUEUE_CAP) {
                    q.buf[q.tail] = m;
                    q.tail = (q.tail + 1) % THREAD_QUEUE_CAP;
                    q.count += 1;
                    _ = q.wake_seq.fetchAdd(1, .release);
                    wake_ptr = &q.wake_seq.raw;
                    ok = true;
                }
            }
        }
    }
    if (wake_ptr) |wp| futexWake(wp, 1);
    return ok;
}

pub const OwnerLookupFn = *const fn (hwnd: usize) u32;

pub fn popMatching(
    cur_tid: u32,
    is_main_thread: bool,
    hwnd_filter: usize,
    msg_min: u32,
    msg_max: u32,
    remove: bool,
    owner_lookup: ?OwnerLookupFn,
) ?Msg {
    lock();
    defer unlock();

    // Check calling thread's dedicated queue first, then fallback slot (tid=1) if main thread.
    const keys = [2]u32{
        if (cur_tid == 0) 1 else cur_tid,
        if (is_main_thread) 1 else 0,
    };
    for (keys) |key| {
        if (key == 0) continue;
        const q = findQueueLocked(key) orelse continue;
        var i: usize = 0;
        while (i < q.count) : (i += 1) {
            const idx = (q.head + i) % THREAD_QUEUE_CAP;
            const m = q.buf[idx];
            var hwnd_ok = (hwnd_filter == 0 or m.hwnd == hwnd_filter);
            if (hwnd_ok and hwnd_filter == 0 and m.hwnd != 0) {
                if (owner_lookup) |lookup| {
                    const owner = lookup(m.hwnd);
                    if (owner != 0 and cur_tid != 0 and owner != cur_tid) hwnd_ok = false;
                }
            }
            const range_ok = (msg_min == 0 and msg_max == 0) or (m.message >= msg_min and m.message <= msg_max);
            if (hwnd_ok and range_ok) {
                if (remove) {
                    var j = i;
                    while (j + 1 < q.count) : (j += 1) {
                        const dst = (q.head + j) % THREAD_QUEUE_CAP;
                        const src = (q.head + j + 1) % THREAD_QUEUE_CAP;
                        q.buf[dst] = q.buf[src];
                    }
                    q.count -= 1;
                    q.tail = (q.head + q.count) % THREAD_QUEUE_CAP;
                }
                return m;
            }
        }
        if (keys[0] == keys[1]) break;
    }
    return null;
}

pub fn postQuit(cur_tid: u32, is_main_thread: bool, code: i32) void {
    const wparam: usize = @bitCast(@as(isize, code));
    var wake_ptr: ?*const u32 = null;
    {
        lock();
        defer unlock();
        if (is_main_thread) {
            g_broadcast_quit_posted = true;
            g_broadcast_quit_code = wparam;
            for (&g_queues) |*q| {
                if (q.in_use) {
                    q.quit_posted = true;
                    q.quit_code = wparam;
                    _ = q.wake_seq.fetchAdd(1, .release);
                }
            }
        }
        if (getOrAllocQueueLocked(cur_tid)) |q| {
            q.quit_posted = true;
            q.quit_code = wparam;
            _ = q.wake_seq.fetchAdd(1, .release);
            wake_ptr = &q.wake_seq.raw;
        }
    }
    if (wake_ptr) |wp| futexWake(wp, std.math.maxInt(u32));
    wakeAllThreads();
}

pub fn popQuit(cur_tid: u32, is_main_thread: bool, remove: bool) ?usize {
    lock();
    defer unlock();
    if (findQueueLocked(cur_tid)) |q| {
        if (q.quit_posted) {
            const c = q.quit_code;
            if (remove) q.quit_posted = false;
            return c;
        }
    }
    if (is_main_thread and g_broadcast_quit_posted) {
        const c = g_broadcast_quit_code;
        if (remove) g_broadcast_quit_posted = false;
        return c;
    }
    return null;
}

pub fn hasQueuedMessages(cur_tid: u32, is_main_thread: bool) bool {
    lock();
    defer unlock();
    if (findQueueLocked(cur_tid)) |q| {
        if (q.count > 0 or q.quit_posted) return true;
    }
    if (is_main_thread) {
        if (g_broadcast_quit_posted) return true;
        if (findQueueLocked(1)) |q1| {
            if (q1.count > 0 or q1.quit_posted) return true;
        }
    }
    return false;
}

pub fn waitForWake(cur_tid: u32, timeout_ns: u64) void {
    var seq_ptr: ?*const u32 = null;
    var snap: u32 = 0;
    {
        lock();
        defer unlock();
        if (getOrAllocQueueLocked(cur_tid)) |q| {
            if (q.count > 0 or q.quit_posted) return;
            snap = q.wake_seq.load(.acquire);
            seq_ptr = &q.wake_seq.raw;
        }
    }
    if (seq_ptr) |sp| {
        futexWaitTimeout(sp, snap, timeout_ns);
    }
}

pub fn wakeAllThreads() void {
    var wake_ptrs: [MAX_THREAD_QUEUES]*const u32 = undefined;
    var wake_count: usize = 0;
    {
        lock();
        defer unlock();
        for (&g_queues) |*q| {
            if (q.in_use) {
                _ = q.wake_seq.fetchAdd(1, .release);
                wake_ptrs[wake_count] = &q.wake_seq.raw;
                wake_count += 1;
            }
        }
    }
    for (wake_ptrs[0..wake_count]) |wp| {
        futexWake(wp, std.math.maxInt(u32));
    }
}

pub fn resetForTesting() void {
    lock();
    defer unlock();
    for (&g_queues) |*q| {
        q.* = .{};
    }
    g_broadcast_quit_posted = false;
    g_broadcast_quit_code = 0;
}
