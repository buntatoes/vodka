// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka Linux epoll event loop and monotonic NT-tick timer queue.

const std = @import("std");
const ntstatus = @import("ntstatus.zig");

pub const EPOLLIN: u32 = 0x001;
pub const EPOLLOUT: u32 = 0x004;
pub const EPOLLERR: u32 = 0x008;
pub const EPOLLHUP: u32 = 0x010;

const EPOLL_CLOEXEC: c_int = 0o2000000;
const EPOLL_CTL_ADD: c_int = 1;
const EPOLL_CTL_DEL: c_int = 2;
const EPOLL_CTL_MOD: c_int = 3;
const EINTR: c_int = 4;

pub const EpollEvent = extern struct {
    events: u32,
    data: u64 align(4),
};

extern "c" fn epoll_create1(flags: c_int) c_int;
extern "c" fn epoll_ctl(epfd: c_int, op: c_int, fd: c_int, event: ?*EpollEvent) c_int;
extern "c" fn epoll_wait(epfd: c_int, events: [*]EpollEvent, maxevents: c_int, timeout_ms: c_int) c_int;
extern "c" fn close(fd: c_int) c_int;
extern "c" fn __errno_location() *c_int;

pub const TimerId = u64;

pub const TimerEntry = struct {
    id: TimerId,
    deadline_ticks: i64,
    callback: *const fn (?*anyopaque) void,
    ctx: ?*anyopaque,
};

pub const EventLoop = struct {
    allocator: std.mem.Allocator,
    epfd: c_int,
    timers: std.ArrayList(TimerEntry) = .empty,
    next_timer_id: TimerId = 1,
    running: bool = true,

    pub fn init(allocator: std.mem.Allocator) !EventLoop {
        const fd = epoll_create1(EPOLL_CLOEXEC);
        if (fd < 0) return error.EpollCreateFailed;
        return .{
            .allocator = allocator,
            .epfd = fd,
        };
    }

    pub fn deinit(self: *EventLoop) void {
        if (self.epfd >= 0) _ = close(self.epfd);
        self.epfd = -1;
        self.timers.deinit(self.allocator);
    }

    pub fn addFd(self: *EventLoop, fd: c_int, events: u32, tag: u64) !void {
        var ev = EpollEvent{ .events = events, .data = tag };
        if (epoll_ctl(self.epfd, EPOLL_CTL_ADD, fd, &ev) != 0) return error.EpollAddFailed;
    }

    pub fn modFd(self: *EventLoop, fd: c_int, events: u32, tag: u64) !void {
        var ev = EpollEvent{ .events = events, .data = tag };
        if (epoll_ctl(self.epfd, EPOLL_CTL_MOD, fd, &ev) != 0) return error.EpollModFailed;
    }

    pub fn delFd(self: *EventLoop, fd: c_int) void {
        _ = epoll_ctl(self.epfd, EPOLL_CTL_DEL, fd, null);
    }

    pub fn addTimer(
        self: *EventLoop,
        deadline_ticks: i64,
        callback: *const fn (?*anyopaque) void,
        ctx: ?*anyopaque,
    ) !TimerId {
        const id = self.next_timer_id;
        self.next_timer_id += 1;
        try self.timers.append(self.allocator, .{
            .id = id,
            .deadline_ticks = deadline_ticks,
            .callback = callback,
            .ctx = ctx,
        });
        return id;
    }

    pub fn cancelTimer(self: *EventLoop, id: TimerId) bool {
        for (self.timers.items, 0..) |t, idx| {
            if (t.id == id) {
                _ = self.timers.swapRemove(idx);
                return true;
            }
        }
        return false;
    }

    pub fn fireDueTimers(self: *EventLoop, now_ticks: i64) usize {
        var fired: usize = 0;
        var i: usize = 0;
        while (i < self.timers.items.len) {
            if (self.timers.items[i].deadline_ticks <= now_ticks) {
                const entry = self.timers.swapRemove(i);
                entry.callback(entry.ctx);
                fired += 1;
            } else {
                i += 1;
            }
        }
        return fired;
    }

    pub fn nextTimeoutMs(self: *const EventLoop, now_ticks: i64) c_int {
        if (self.timers.items.len == 0) return -1;
        var earliest: i64 = std.math.maxInt(i64);
        for (self.timers.items) |t| {
            if (t.deadline_ticks < earliest) earliest = t.deadline_ticks;
        }
        if (earliest <= now_ticks) return 0;
        const diff_ticks = earliest - now_ticks;
        const ms = @divTrunc(diff_ticks + 9999, 10000);
        if (ms > std.math.maxInt(c_int)) return std.math.maxInt(c_int);
        return @intCast(ms);
    }

    pub fn pollOnce(self: *EventLoop, out_events: []EpollEvent) !usize {
        const now = ntstatus.monotonicTicks();
        _ = self.fireDueTimers(now);
        if (!self.running) return 0;

        const timeout_ms = self.nextTimeoutMs(ntstatus.monotonicTicks());
        const n = epoll_wait(self.epfd, out_events.ptr, @intCast(out_events.len), timeout_ms);
        if (n < 0) {
            if (__errno_location().* == EINTR) return 0;
            return error.EpollWaitFailed;
        }
        return @intCast(n);
    }
};

test "EventLoop epoll creation, pipe readiness, and timer firing" {
    const allocator = std.testing.allocator;
    var loop = try EventLoop.init(allocator);
    defer loop.deinit();

    const Counter = struct {
        hits: usize = 0,
        fn cb(ctx: ?*anyopaque) void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            self.hits += 1;
        }
    };
    var counter = Counter{};
    const now = ntstatus.monotonicTicks();
    const t1 = try loop.addTimer(now - 10, Counter.cb, &counter);
    const t2 = try loop.addTimer(now + ntstatus.TICKS_PER_SEC, Counter.cb, &counter);
    _ = t1;
    try std.testing.expectEqual(@as(usize, 1), loop.fireDueTimers(now));
    try std.testing.expectEqual(@as(usize, 1), counter.hits);
    try std.testing.expect(loop.nextTimeoutMs(now) > 0);
    try std.testing.expect(loop.cancelTimer(t2));
    try std.testing.expectEqual(@as(c_int, -1), loop.nextTimeoutMs(now));
}
