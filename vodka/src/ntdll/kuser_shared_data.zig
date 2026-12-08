// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Windows NT `KUSER_SHARED_DATA` (`0x7FFE0000`) read-only user shared page.
//
// Implements the documented Microsoft Windows NT / WDK `KUSER_SHARED_DATA` layout at
// `MM_SHARED_USER_DATA_VA` (`0x7FFE0000`):
//   - Dual-mapped via an anonymous `memfd` so the runtime ticker updates a writable
//     kernel-side view while guest Win32/Win64 code sees `0x7FFE0000` strictly `PROT_READ`.
//   - Lock-free `KSYSTEM_TIME` updates (`High2Time` -> `LowPart` -> `High1Time`) for
//     `InterruptTime` (`0x008`), `SystemTime` (`0x014`), and `TickCount` (`0x320`).

const std = @import("std");
const builtin = @import("builtin");
const os_thunks = @import("os_thunks.zig");
const syscall = @import("syscall.zig");
const vm_h = @import("vm_core_h");

pub const KUSER_SHARED_DATA_VA: usize = 0x7FFE_0000;
pub const KUSER_SHARED_DATA_SIZE: usize = 0x1000;

const PROT_READ: c_int = 1;
const PROT_WRITE: c_int = 2;
const MAP_SHARED: c_int = 1;
const MAP_PRIVATE: c_int = 2;
const MAP_ANONYMOUS: c_int = 0x20;
const MAP_FIXED_NOREPLACE: c_int = 0x100000;
const MAP_FAILED: usize = std.math.maxInt(usize);

const CLOCK_REALTIME: c_int = 0;
const CLOCK_MONOTONIC: c_int = 1;
const WIN_EPOCH_100NS: u64 = 116_444_736_000_000_000;
const BOOT_BASE_100NS: u64 = 600_000_000; // 60s baseline uptime

const Timespec = extern struct {
    tv_sec: i64,
    tv_nsec: i64,
};

extern "c" fn mmap(addr: ?*anyopaque, len: usize, prot: c_int, flags: c_int, fd: c_int, offset: i64) usize;
extern "c" fn munmap(addr: *anyopaque, len: usize) c_int;
extern "c" fn ftruncate(fd: c_int, length: i64) c_int;
extern "c" fn close(fd: c_int) c_int;
extern "c" fn clock_gettime(clk_id: c_int, tp: *Timespec) c_int;
extern "c" fn nanosleep(req: *const Timespec, rem: ?*Timespec) c_int;
extern "c" fn pthread_create(
    thread: *usize,
    attr: ?*const anyopaque,
    start_routine: *const fn (?*anyopaque) callconv(.c) ?*anyopaque,
    arg: ?*anyopaque,
) c_int;
extern "c" fn pthread_detach(thread: usize) c_int;

var g_init_lock: std.atomic.Value(u32) = std.atomic.Value(u32).init(0);
var g_mapped_ro: usize = 0;
var g_writable_view: ?[*]u8 = null;
var g_ticker_started: bool = false;

fn createMemfd() c_int {
    if (builtin.os.tag == .linux and builtin.cpu.arch == .x86_64) {
        const SYS_memfd_create: usize = 319;
        const MFD_CLOEXEC: usize = 1;
        const name = "vodka_kusd\x00";
        const rc = asm volatile ("syscall"
            : [ret] "={rax}" (-> isize),
            : [nr] "{rax}" (SYS_memfd_create),
              [nm] "{rdi}" (@intFromPtr(name.ptr)),
              [fl] "{rsi}" (MFD_CLOEXEC),
            : .{ .rcx = true, .r11 = true, .memory = true });
        if (rc >= 0) return @intCast(rc);
    }
    return -1;
}

fn storeKSystemTime(base: [*]u8, offset: usize, val: u64) void {
    const lo: u32 = @truncate(val);
    const hi: i32 = @bitCast(@as(u32, @truncate(val >> 32)));
    const p_lo: *u32 = @ptrCast(@alignCast(base + offset));
    const p_hi1: *i32 = @ptrCast(@alignCast(base + offset + 4));
    const p_hi2: *i32 = @ptrCast(@alignCast(base + offset + 8));

    // Standard NT lock-free KSYSTEM_TIME update order: High2Time -> LowPart -> High1Time.
    @atomicStore(i32, p_hi2, hi, .release);
    @atomicStore(u32, p_lo, lo, .release);
    @atomicStore(i32, p_hi1, hi, .release);
}

pub fn refreshTimesOnce() void {
    const view = g_writable_view orelse return;

    var mono: Timespec = .{ .tv_sec = 0, .tv_nsec = 0 };
    if (clock_gettime(CLOCK_MONOTONIC, &mono) == 0) {
        const interrupt_100ns = vm_h.vm_core_h__vm_kusd_interrupt_time(mono.tv_sec, mono.tv_nsec);
        const tick_ms = vm_h.vm_core_h__vm_kusd_tick_ms(mono.tv_sec, mono.tv_nsec);
        storeKSystemTime(view, 0x008, interrupt_100ns); // InterruptTime
        storeKSystemTime(view, 0x320, tick_ms); // TickCountQuad / TickCount
        const p_unbiased: *u64 = @ptrCast(@alignCast(view + 0x340));
        @atomicStore(u64, p_unbiased, interrupt_100ns, .release);
    }

    var real_tp: Timespec = .{ .tv_sec = 0, .tv_nsec = 0 };
    if (clock_gettime(CLOCK_REALTIME, &real_tp) == 0) {
        const sys_100ns = vm_h.vm_core_h__vm_kusd_system_time(real_tp.tv_sec, real_tp.tv_nsec);
        storeKSystemTime(view, 0x014, sys_100ns); // SystemTime
    }
}

fn tickerThreadMain(_: ?*anyopaque) callconv(.c) ?*anyopaque {
    _ = os_thunks.splitCurrentThreadGuardPage();
    const sleep_req = Timespec{ .tv_sec = 0, .tv_nsec = 1_000_000 }; // 1 ms
    while (true) {
        refreshTimesOnce();
        _ = nanosleep(&sleep_req, null);
    }
    return null;
}

fn populateStaticFields(view: []u8, active_cpus: u32) void {
    vm_h.vm_core_h__vm_kusd_populate_static(view.ptr, active_cpus);
}

/// Ensures `0x7FFE0000` is mapped as `KUSER_SHARED_DATA` and starts the 1ms ticker thread.
pub fn ensureMapped(active_cpus: u32) bool {
    if (builtin.os.tag != .linux) return false;
    while (g_init_lock.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
        std.atomic.spinLoopHint();
    }
    defer g_init_lock.store(0, .release);

    if (g_mapped_ro != 0) {
        refreshTimesOnce();
        return true;
    }

    const mfd = createMemfd();
    if (mfd >= 0) {
        defer _ = close(mfd);
        if (ftruncate(mfd, KUSER_SHARED_DATA_SIZE) == 0) {
            const rw = mmap(null, KUSER_SHARED_DATA_SIZE, PROT_READ | PROT_WRITE, MAP_SHARED, mfd, 0);
            if (rw != MAP_FAILED and rw != 0) {
                const rw_slice: []u8 = @as([*]u8, @ptrFromInt(rw))[0..KUSER_SHARED_DATA_SIZE];
                populateStaticFields(rw_slice, active_cpus);
                g_writable_view = rw_slice.ptr;
                refreshTimesOnce();

                const ro = mmap(@ptrFromInt(KUSER_SHARED_DATA_VA), KUSER_SHARED_DATA_SIZE, PROT_READ, MAP_SHARED | MAP_FIXED_NOREPLACE, mfd, 0);
                if (ro == KUSER_SHARED_DATA_VA) {
                    g_mapped_ro = ro;
                    _ = os_thunks.g_vm_epoch.fetchAdd(1, .release);
                    if (!g_ticker_started) {
                        var tid: usize = 0;
                        if (pthread_create(&tid, null, tickerThreadMain, null) == 0) {
                            _ = pthread_detach(tid);
                            g_ticker_started = true;
                        }
                    }
                    return true;
                }
                g_writable_view = null;
                _ = munmap(@ptrFromInt(rw), KUSER_SHARED_DATA_SIZE);
            }
        }
    }

    // Fallback: single RW mapping at 0x7FFE0000 if memfd_create was unavailable.
    const fb = mmap(@ptrFromInt(KUSER_SHARED_DATA_VA), KUSER_SHARED_DATA_SIZE, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED_NOREPLACE, -1, 0);
    if (fb == KUSER_SHARED_DATA_VA) {
        const fb_slice: []u8 = @as([*]u8, @ptrFromInt(fb))[0..KUSER_SHARED_DATA_SIZE];
        populateStaticFields(fb_slice, active_cpus);
        g_writable_view = fb_slice.ptr;
        refreshTimesOnce();
        g_mapped_ro = fb;
        _ = os_thunks.g_vm_epoch.fetchAdd(1, .release);
        if (!g_ticker_started) {
            var tid: usize = 0;
            if (pthread_create(&tid, null, tickerThreadMain, null) == 0) {
                _ = pthread_detach(tid);
                g_ticker_started = true;
            }
        }
        return true;
    }
    return false;
}
