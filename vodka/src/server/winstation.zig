// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka NT WindowStation, Desktop, HWND Tree & Win32 Message Queue engine.
// Manages parent/child HWND hierarchy, Z-order, rects, styles, visibility,
// posted & sent message queues, WM_PAINT/WM_TIMER coalescing, focus/active/capture
// state, and clipboard ownership.

const std = @import("std");
const obj_mod = @import("object.zig");

pub const Hwnd = u32;

// Standard Win32 messages handled by the server queue
pub const WM_NULL: u32 = 0x0000;
pub const WM_CREATE: u32 = 0x0001;
pub const WM_DESTROY: u32 = 0x0002;
pub const WM_MOVE: u32 = 0x0003;
pub const WM_SIZE: u32 = 0x0005;
pub const WM_ACTIVATE: u32 = 0x0006;
pub const WM_SETFOCUS: u32 = 0x0007;
pub const WM_KILLFOCUS: u32 = 0x0008;
pub const WM_PAINT: u32 = 0x000F;
pub const WM_CLOSE: u32 = 0x0010;
pub const WM_QUIT: u32 = 0x0012;
pub const WM_TIMER: u32 = 0x0113;
pub const WM_MOUSEMOVE: u32 = 0x0200;

// Window style bits
pub const WS_VISIBLE: u32 = 0x10000000;
pub const WS_DISABLED: u32 = 0x08000000;
pub const WS_CHILD: u32 = 0x40000000;
pub const WS_POPUP: u32 = 0x80000000;
pub const WS_EX_TOPMOST: u32 = 0x00000008;

pub const Rect = struct {
    left: i32 = 0,
    top: i32 = 0,
    right: i32 = 0,
    bottom: i32 = 0,

    pub fn width(self: Rect) i32 {
        return self.right - self.left;
    }

    pub fn height(self: Rect) i32 {
        return self.bottom - self.top;
    }

    pub fn contains(self: Rect, x: i32, y: i32) bool {
        return x >= self.left and x < self.right and y >= self.top and y < self.bottom;
    }
};

pub const WindowNode = struct {
    allocator: std.mem.Allocator,
    hwnd: Hwnd,
    owner_tid: u32,
    owner_pid: u32,
    parent: Hwnd = 0,
    owner: Hwnd = 0,
    class_atom: u16 = 0,
    style: u32 = 0,
    ex_style: u32 = 0,
    window_rect: Rect = .{},
    client_rect: Rect = .{},
    visible: bool = false,
    needs_paint: bool = false,
    children: std.ArrayList(Hwnd) = .empty, // index 0 = top-most in Z-order

    pub fn init(allocator: std.mem.Allocator, hwnd: Hwnd, pid: u32, tid: u32) WindowNode {
        return .{
            .allocator = allocator,
            .hwnd = hwnd,
            .owner_pid = pid,
            .owner_tid = tid,
        };
    }

    pub fn deinit(self: *WindowNode) void {
        self.children.deinit(self.allocator);
    }

    pub fn isTopmost(self: *const WindowNode) bool {
        return (self.ex_style & WS_EX_TOPMOST) != 0;
    }
};

pub const Msg = struct {
    hwnd: Hwnd = 0,
    message: u32 = WM_NULL,
    wparam: usize = 0,
    lparam: isize = 0,
    time_ms: u32 = 0,
    pt_x: i32 = 0,
    pt_y: i32 = 0,
};

pub const SentMessage = struct {
    msg: Msg,
    sender_tid: u32,
    result: isize = 0,
    replied: bool = false,
};

pub const TimerEntry = struct {
    hwnd: Hwnd,
    id: usize,
    interval_ms: u32,
    next_fire_ms: u64,
    pending: bool = false,
};

/// Per-thread Win32 message queue with posted/sent priority, WM_PAINT & WM_TIMER coalescing,
/// WM_QUIT flag, and per-queue focus/active/capture tracking.
pub const MsgQueue = struct {
    allocator: std.mem.Allocator,
    tid: u32,
    posted: std.ArrayList(Msg) = .empty,
    sent: std.ArrayList(SentMessage) = .empty,
    timers: std.ArrayList(TimerEntry) = .empty,
    paint_hwnds: std.ArrayList(Hwnd) = .empty,
    quit_posted: bool = false,
    quit_exit_code: usize = 0,
    focus_hwnd: Hwnd = 0,
    active_hwnd: Hwnd = 0,
    capture_hwnd: Hwnd = 0,

    pub fn init(allocator: std.mem.Allocator, tid: u32) MsgQueue {
        return .{ .allocator = allocator, .tid = tid };
    }

    pub fn deinit(self: *MsgQueue) void {
        self.posted.deinit(self.allocator);
        self.sent.deinit(self.allocator);
        self.timers.deinit(self.allocator);
        self.paint_hwnds.deinit(self.allocator);
    }

    pub fn postMessage(self: *MsgQueue, msg: Msg) !void {
        if (msg.message == WM_QUIT) {
            self.quit_posted = true;
            self.quit_exit_code = msg.wparam;
            return;
        }
        if (msg.message == WM_PAINT) {
            try self.invalidateWindow(msg.hwnd);
            return;
        }
        // Coalesce consecutive WM_MOUSEMOVE for the same window
        if (msg.message == WM_MOUSEMOVE and self.posted.items.len > 0) {
            const last = &self.posted.items[self.posted.items.len - 1];
            if (last.message == WM_MOUSEMOVE and last.hwnd == msg.hwnd) {
                last.* = msg;
                return;
            }
        }
        try self.posted.append(self.allocator, msg);
    }

    pub fn sendMessage(self: *MsgQueue, sender_tid: u32, msg: Msg) !void {
        try self.sent.append(self.allocator, .{
            .msg = msg,
            .sender_tid = sender_tid,
        });
    }

    pub fn invalidateWindow(self: *MsgQueue, hwnd: Hwnd) !void {
        for (self.paint_hwnds.items) |existing| {
            if (existing == hwnd) return; // Coalesced!
        }
        try self.paint_hwnds.append(self.allocator, hwnd);
    }

    pub fn validateWindow(self: *MsgQueue, hwnd: Hwnd) void {
        for (self.paint_hwnds.items, 0..) |existing, idx| {
            if (existing == hwnd) {
                _ = self.paint_hwnds.orderedRemove(idx);
                return;
            }
        }
    }

    pub fn setTimer(self: *MsgQueue, hwnd: Hwnd, id: usize, interval_ms: u32, now_ms: u64) !void {
        const clamped = @max(interval_ms, 10);
        for (self.timers.items) |*t| {
            if (t.hwnd == hwnd and t.id == id) {
                t.interval_ms = clamped;
                t.next_fire_ms = now_ms + clamped;
                t.pending = false;
                return;
            }
        }
        try self.timers.append(self.allocator, .{
            .hwnd = hwnd,
            .id = id,
            .interval_ms = clamped,
            .next_fire_ms = now_ms + clamped,
        });
    }

    pub fn killTimer(self: *MsgQueue, hwnd: Hwnd, id: usize) bool {
        for (self.timers.items, 0..) |t, idx| {
            if (t.hwnd == hwnd and t.id == id) {
                _ = self.timers.orderedRemove(idx);
                return true;
            }
        }
        return false;
    }

    pub fn tickTimers(self: *MsgQueue, now_ms: u64) void {
        for (self.timers.items) |*t| {
            if (now_ms >= t.next_fire_ms) {
                t.pending = true; // Coalesces multiple missed ticks into one pending WM_TIMER
                t.next_fire_ms = now_ms + t.interval_ms;
            }
        }
    }

    fn matchesFilter(msg: Msg, filter_hwnd: Hwnd, min_msg: u32, max_msg: u32) bool {
        if (filter_hwnd != 0 and msg.hwnd != filter_hwnd) return false;
        if (min_msg != 0 or max_msg != 0) {
            if (msg.message < min_msg or msg.message > max_msg) return false;
        }
        return true;
    }

    /// Win32 PeekMessage priority order:
    /// 1. Sent messages (dispatched synchronously)
    /// 2. Posted messages
    /// 3. WM_QUIT
    /// 4. Coalesced WM_PAINT
    /// 5. Coalesced WM_TIMER
    pub fn peekMessage(
        self: *MsgQueue,
        filter_hwnd: Hwnd,
        min_msg: u32,
        max_msg: u32,
        remove: bool,
    ) ?Msg {
        // 1. Posted messages
        for (self.posted.items, 0..) |m, idx| {
            if (matchesFilter(m, filter_hwnd, min_msg, max_msg)) {
                if (remove) _ = self.posted.orderedRemove(idx);
                return m;
            }
        }

        // 2. WM_QUIT
        if (self.quit_posted) {
            const q = Msg{ .hwnd = 0, .message = WM_QUIT, .wparam = self.quit_exit_code };
            if (matchesFilter(q, filter_hwnd, min_msg, max_msg)) {
                if (remove) self.quit_posted = false;
                return q;
            }
        }

        // 3. Synthesized WM_PAINT
        for (self.paint_hwnds.items, 0..) |phwnd, idx| {
            const pm = Msg{ .hwnd = phwnd, .message = WM_PAINT };
            if (matchesFilter(pm, filter_hwnd, min_msg, max_msg)) {
                if (remove) _ = self.paint_hwnds.orderedRemove(idx);
                return pm;
            }
        }

        // 4. Synthesized WM_TIMER
        for (self.timers.items) |*t| {
            if (!t.pending) continue;
            const tm = Msg{ .hwnd = t.hwnd, .message = WM_TIMER, .wparam = t.id };
            if (matchesFilter(tm, filter_hwnd, min_msg, max_msg)) {
                if (remove) t.pending = false;
                return tm;
            }
        }

        return null;
    }

    pub fn popSentMessage(self: *MsgQueue) ?SentMessage {
        if (self.sent.items.len == 0) return null;
        return self.sent.orderedRemove(0);
    }
};

pub const Desktop = struct {
    allocator: std.mem.Allocator,
    name: []u16,
    next_hwnd: Hwnd = 0x0001_0000,
    root_hwnd: Hwnd = 0,
    foreground_hwnd: Hwnd = 0,
    windows: std.AutoHashMapUnmanaged(Hwnd, *WindowNode) = .empty,
    queues: std.AutoHashMapUnmanaged(u32, *MsgQueue) = .empty,

    pub fn init(allocator: std.mem.Allocator, name: []const u16) !*Desktop {
        const dup = try allocator.dupe(u16, name);
        errdefer allocator.free(dup);

        const desk = try allocator.create(Desktop);
        errdefer allocator.destroy(desk);
        desk.* = .{
            .allocator = allocator,
            .name = dup,
        };
        // Create root desktop window
        const root = try desk.createWindow(0, 0, 0, 0, WS_VISIBLE, 0, .{ .right = 1920, .bottom = 1080 });
        desk.root_hwnd = root.hwnd;
        return desk;
    }

    pub fn deinit(self: *Desktop) void {
        var wit = self.windows.valueIterator();
        while (wit.next()) |w| {
            w.*.deinit();
            self.allocator.destroy(w.*);
        }
        self.windows.deinit(self.allocator);

        var qit = self.queues.valueIterator();
        while (qit.next()) |q| {
            q.*.deinit();
            self.allocator.destroy(q.*);
        }
        self.queues.deinit(self.allocator);
        self.allocator.free(self.name);
        self.allocator.destroy(self);
    }

    pub fn getOrCreateQueue(self: *Desktop, tid: u32) !*MsgQueue {
        if (self.queues.get(tid)) |existing| return existing;
        const q = try self.allocator.create(MsgQueue);
        errdefer self.allocator.destroy(q);
        q.* = MsgQueue.init(self.allocator, tid);
        try self.queues.put(self.allocator, tid, q);
        return q;
    }

    pub fn createWindow(
        self: *Desktop,
        pid: u32,
        tid: u32,
        parent: Hwnd,
        class_atom: u16,
        style: u32,
        ex_style: u32,
        rect: Rect,
    ) !*WindowNode {
        const hwnd = self.next_hwnd;
        self.next_hwnd += 4;

        const node = try self.allocator.create(WindowNode);
        errdefer self.allocator.destroy(node);
        node.* = WindowNode.init(self.allocator, hwnd, pid, tid);
        node.parent = if (parent == 0 and self.root_hwnd != 0) self.root_hwnd else parent;
        node.class_atom = class_atom;
        node.style = style;
        node.ex_style = ex_style;
        node.window_rect = rect;
        node.client_rect = rect;
        node.visible = (style & WS_VISIBLE) != 0;

        try self.windows.put(self.allocator, hwnd, node);

        if (node.parent != 0) {
            if (self.windows.get(node.parent)) |pnode| {
                // Insert at front of Z-order (respecting topmost windows)
                var insert_idx: usize = 0;
                if (!node.isTopmost()) {
                    while (insert_idx < pnode.children.items.len) : (insert_idx += 1) {
                        const ch = self.windows.get(pnode.children.items[insert_idx]) orelse continue;
                        if (!ch.isTopmost()) break;
                    }
                }
                try pnode.children.insert(self.allocator, insert_idx, hwnd);
            }
        }
        return node;
    }

    pub fn bringToTop(self: *Desktop, hwnd: Hwnd) bool {
        const node = self.windows.get(hwnd) orelse return false;
        const pnode = self.windows.get(node.parent) orelse return false;
        for (pnode.children.items, 0..) |ch, idx| {
            if (ch == hwnd) {
                _ = pnode.children.orderedRemove(idx);
                var insert_idx: usize = 0;
                if (!node.isTopmost()) {
                    while (insert_idx < pnode.children.items.len) : (insert_idx += 1) {
                        const other = self.windows.get(pnode.children.items[insert_idx]) orelse continue;
                        if (!other.isTopmost()) break;
                    }
                }
                pnode.children.insert(self.allocator, insert_idx, hwnd) catch return false;
                return true;
            }
        }
        return false;
    }

    pub fn setForeground(self: *Desktop, hwnd: Hwnd) !bool {
        const node = self.windows.get(hwnd) orelse return false;
        self.foreground_hwnd = hwnd;
        _ = self.bringToTop(hwnd);
        const q = try self.getOrCreateQueue(node.owner_tid);
        q.active_hwnd = hwnd;
        q.focus_hwnd = hwnd;
        return true;
    }

    pub fn destroyWindow(self: *Desktop, hwnd: Hwnd) bool {
        if (hwnd == self.root_hwnd) return false;
        const node = self.windows.get(hwnd) orelse return false;

        // Destroy children first
        while (node.children.items.len > 0) {
            const child = node.children.items[node.children.items.len - 1];
            _ = self.destroyWindow(child);
        }

        // Remove from parent's child list
        if (self.windows.get(node.parent)) |pnode| {
            for (pnode.children.items, 0..) |ch, idx| {
                if (ch == hwnd) {
                    _ = pnode.children.orderedRemove(idx);
                    break;
                }
            }
        }

        if (self.foreground_hwnd == hwnd) self.foreground_hwnd = 0;
        if (self.queues.get(node.owner_tid)) |q| {
            if (q.focus_hwnd == hwnd) q.focus_hwnd = 0;
            if (q.active_hwnd == hwnd) q.active_hwnd = 0;
            if (q.capture_hwnd == hwnd) q.capture_hwnd = 0;
            q.validateWindow(hwnd);
        }

        _ = self.windows.remove(hwnd);
        node.deinit();
        self.allocator.destroy(node);
        return true;
    }
};

pub const WindowStation = struct {
    allocator: std.mem.Allocator,
    name: []u16,
    desktops: std.ArrayList(*Desktop) = .empty,
    clipboard_owner_hwnd: Hwnd = 0,
    clipboard_open_hwnd: Hwnd = 0,
    clipboard_open_tid: u32 = 0,
    clipboard_seq_num: u32 = 1,

    pub fn init(allocator: std.mem.Allocator, name: []const u16) !WindowStation {
        return .{
            .allocator = allocator,
            .name = try allocator.dupe(u16, name),
        };
    }

    pub fn deinit(self: *WindowStation) void {
        for (self.desktops.items) |d| d.deinit();
        self.desktops.deinit(self.allocator);
        self.allocator.free(self.name);
    }

    pub fn createDesktop(self: *WindowStation, name: []const u16) !*Desktop {
        for (self.desktops.items) |d| {
            if (obj_mod.utf16Eql(d.name, name, true)) return d;
        }
        const desk = try Desktop.init(self.allocator, name);
        errdefer desk.deinit();
        try self.desktops.append(self.allocator, desk);
        return desk;
    }

    pub fn openClipboard(self: *WindowStation, hwnd: Hwnd, tid: u32) bool {
        if (self.clipboard_open_tid != 0 and self.clipboard_open_tid != tid) return false;
        self.clipboard_open_hwnd = hwnd;
        self.clipboard_open_tid = tid;
        return true;
    }

    pub fn emptyClipboard(self: *WindowStation, tid: u32) bool {
        if (self.clipboard_open_tid != tid) return false;
        self.clipboard_owner_hwnd = self.clipboard_open_hwnd;
        self.clipboard_seq_num +%= 1;
        return true;
    }

    pub fn closeClipboard(self: *WindowStation, tid: u32) bool {
        if (self.clipboard_open_tid != tid) return false;
        self.clipboard_open_hwnd = 0;
        self.clipboard_open_tid = 0;
        return true;
    }
};

test "WindowStation, Desktop HWND Z-order, MsgQueue coalescing, and clipboard ownership" {
    const allocator = std.testing.allocator;
    const winsta_name = try obj_mod.utf8ToUtf16Alloc(allocator, "WinSta0");
    defer allocator.free(winsta_name);
    const desk_name = try obj_mod.utf8ToUtf16Alloc(allocator, "Default");
    defer allocator.free(desk_name);

    var winsta = try WindowStation.init(allocator, winsta_name);
    defer winsta.deinit();
    const desk = try winsta.createDesktop(desk_name);

    // Create normal, topmost, and child windows
    const w1 = try desk.createWindow(4, 12, 0, 0xC000, WS_VISIBLE, 0, .{ .right = 800, .bottom = 600 });
    const w_top = try desk.createWindow(4, 12, 0, 0xC000, WS_VISIBLE, WS_EX_TOPMOST, .{ .right = 300, .bottom = 200 });
    const w2 = try desk.createWindow(4, 12, 0, 0xC000, WS_VISIBLE, 0, .{ .right = 640, .bottom = 480 });
    const child = try desk.createWindow(4, 12, w1.hwnd, 0xC001, WS_VISIBLE | WS_CHILD, 0, .{ .right = 100, .bottom = 30 });
    _ = child;

    const root = desk.windows.get(desk.root_hwnd).?;
    // Topmost stays above normal windows in Z-order
    try std.testing.expectEqual(w_top.hwnd, root.children.items[0]);
    try std.testing.expectEqual(w2.hwnd, root.children.items[1]);
    try std.testing.expectEqual(w1.hwnd, root.children.items[2]);

    // Bring w1 to foreground -> stays behind w_top, ahead of w2
    try std.testing.expect(try desk.setForeground(w1.hwnd));
    try std.testing.expectEqual(w_top.hwnd, root.children.items[0]);
    try std.testing.expectEqual(w1.hwnd, root.children.items[1]);
    try std.testing.expectEqual(w1.hwnd, desk.foreground_hwnd);

    // MsgQueue coalescing: posted mousemove, WM_PAINT, WM_TIMER, WM_QUIT priority
    const q = try desk.getOrCreateQueue(12);
    try q.postMessage(.{ .hwnd = w1.hwnd, .message = WM_MOUSEMOVE, .lparam = 1 });
    try q.postMessage(.{ .hwnd = w1.hwnd, .message = WM_MOUSEMOVE, .lparam = 2 });
    try std.testing.expectEqual(@as(usize, 1), q.posted.items.len);

    try q.invalidateWindow(w1.hwnd);
    try q.invalidateWindow(w1.hwnd);
    try std.testing.expectEqual(@as(usize, 1), q.paint_hwnds.items.len);

    try q.setTimer(w1.hwnd, 7, 50, 1000);
    q.tickTimers(1100);
    q.tickTimers(1200); // Coalesced to a single pending timer

    // Order: posted WM_MOUSEMOVE -> WM_PAINT -> WM_TIMER
    const m1 = q.peekMessage(0, 0, 0, true).?;
    try std.testing.expectEqual(WM_MOUSEMOVE, m1.message);
    try std.testing.expectEqual(@as(isize, 2), m1.lparam);

    const m2 = q.peekMessage(0, 0, 0, true).?;
    try std.testing.expectEqual(WM_PAINT, m2.message);

    const m3 = q.peekMessage(0, 0, 0, true).?;
    try std.testing.expectEqual(WM_TIMER, m3.message);
    try std.testing.expectEqual(@as(usize, 7), m3.wparam);
    try std.testing.expect(q.peekMessage(0, 0, 0, true) == null);

    // Clipboard ownership locking between threads
    try std.testing.expect(winsta.openClipboard(w1.hwnd, 12));
    try std.testing.expect(!winsta.openClipboard(w2.hwnd, 16));
    try std.testing.expect(winsta.emptyClipboard(12));
    try std.testing.expectEqual(w1.hwnd, winsta.clipboard_owner_hwnd);
    try std.testing.expect(winsta.closeClipboard(12));

    // Destroying parent recursively destroys children
    try std.testing.expect(desk.destroyWindow(w1.hwnd));
    try std.testing.expectEqual(@as(usize, 3), desk.windows.count()); // root + w_top + w2
}
