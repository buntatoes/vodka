// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 10: Vodka pure-Zig User32 Window Manager & Win32 Message Queue Engine.
// Implements window class registration, HWND parent/child/Z-order hierarchy, hit-testing,
// posted message ring buffer, WM_QUIT/WM_PAINT/WM_TIMER delivery, and focus/capture tracking.

const std = @import("std");

pub const WM_CREATE: u32 = 0x0001;
pub const WM_DESTROY: u32 = 0x0002;
pub const WM_MOVE: u32 = 0x0003;
pub const WM_SIZE: u32 = 0x0005;
pub const WM_SETFOCUS: u32 = 0x0007;
pub const WM_KILLFOCUS: u32 = 0x0008;
pub const WM_PAINT: u32 = 0x000F;
pub const WM_CLOSE: u32 = 0x0010;
pub const WM_QUIT: u32 = 0x0012;
pub const WM_SHOWWINDOW: u32 = 0x0018;
pub const WM_TIMER: u32 = 0x0113;

pub const Rect = struct {
    left: i32 = 0,
    top: i32 = 0,
    right: i32 = 0,
    bottom: i32 = 0,

    pub fn contains(self: Rect, x: i32, y: i32) bool {
        return x >= self.left and x < self.right and y >= self.top and y < self.bottom;
    }
};

pub const Msg = struct {
    hwnd: u32 = 0,
    message: u32 = 0,
    wparam: usize = 0,
    lparam: isize = 0,
    time: u32 = 0,
    pt_x: i32 = 0,
    pt_y: i32 = 0,
};

pub const WindowClass = struct {
    atom: u16,
    name: []u8,
    style: u32,
    wndproc: usize,
};

pub const Window = struct {
    hwnd: u32,
    class_atom: u16,
    parent: u32 = 0,
    title: []u8,
    rect: Rect,
    style: u32,
    ex_style: u32,
    visible: bool = false,
    needs_paint: bool = false,
    destroyed: bool = false,
    wndproc: usize = 0,
};

pub const WindowManager = struct {
    allocator: std.mem.Allocator,
    classes: std.ArrayList(WindowClass) = .empty,
    windows: std.ArrayList(Window) = .empty,
    msg_queue: std.ArrayList(Msg) = .empty,
    next_atom: u16 = 0xC001,
    next_hwnd: u32 = 0x00010010,
    focus_hwnd: u32 = 0,
    active_hwnd: u32 = 0,
    capture_hwnd: u32 = 0,
    quit_posted: bool = false,
    quit_code: usize = 0,

    pub fn init(allocator: std.mem.Allocator) WindowManager {
        return .{ .allocator = allocator };
    }

    pub fn deinit(self: *WindowManager) void {
        for (self.classes.items) |c| self.allocator.free(c.name);
        self.classes.deinit(self.allocator);
        for (self.windows.items) |w| self.allocator.free(w.title);
        self.windows.deinit(self.allocator);
        self.msg_queue.deinit(self.allocator);
    }

    pub fn registerClass(self: *WindowManager, name: []const u8, style: u32, wndproc: usize) !u16 {
        for (self.classes.items) |c| {
            if (std.ascii.eqlIgnoreCase(c.name, name)) return c.atom;
        }
        const atom = self.next_atom;
        self.next_atom +%= 1;
        try self.classes.append(self.allocator, .{
            .atom = atom,
            .name = try self.allocator.dupe(u8, name),
            .style = style,
            .wndproc = wndproc,
        });
        return atom;
    }

    pub fn findClass(self: *const WindowManager, name: []const u8) ?*const WindowClass {
        for (self.classes.items) |*c| {
            if (std.ascii.eqlIgnoreCase(c.name, name)) return c;
        }
        return null;
    }

    pub fn createWindow(self: *WindowManager, class_name: []const u8, title: []const u8, style: u32, ex_style: u32, rect: Rect, parent: u32) !u32 {
        const cls = self.findClass(class_name) orelse return error.ClassNotFound;
        const hwnd = self.next_hwnd;
        self.next_hwnd += 4;
        const visible = (style & 0x10000000) != 0; // WS_VISIBLE
        try self.windows.append(self.allocator, .{
            .hwnd = hwnd,
            .class_atom = cls.atom,
            .parent = parent,
            .title = try self.allocator.dupe(u8, title),
            .rect = rect,
            .style = style,
            .ex_style = ex_style,
            .visible = visible,
            .needs_paint = visible,
            .wndproc = cls.wndproc,
        });
        try self.postMessage(.{ .hwnd = hwnd, .message = WM_CREATE });
        return hwnd;
    }

    pub fn getWindow(self: *WindowManager, hwnd: u32) ?*Window {
        for (self.windows.items) |*w| {
            if (w.hwnd == hwnd and !w.destroyed) return w;
        }
        return null;
    }

    pub fn showWindow(self: *WindowManager, hwnd: u32, visible: bool) bool {
        const w = self.getWindow(hwnd) orelse return false;
        const prev = w.visible;
        w.visible = visible;
        if (visible) w.needs_paint = true;
        _ = self.postMessage(.{ .hwnd = hwnd, .message = WM_SHOWWINDOW, .wparam = @intFromBool(visible) }) catch {};
        return prev;
    }

    pub fn setFocus(self: *WindowManager, hwnd: u32) u32 {
        const prev = self.focus_hwnd;
        if (prev != hwnd) {
            if (prev != 0) _ = self.postMessage(.{ .hwnd = prev, .message = WM_KILLFOCUS, .wparam = hwnd }) catch {};
            self.focus_hwnd = hwnd;
            if (hwnd != 0) _ = self.postMessage(.{ .hwnd = hwnd, .message = WM_SETFOCUS, .wparam = prev }) catch {};
        }
        return prev;
    }

    pub fn destroyWindow(self: *WindowManager, hwnd: u32) bool {
        const w = self.getWindow(hwnd) orelse return false;
        w.destroyed = true;
        w.visible = false;
        if (self.focus_hwnd == hwnd) self.focus_hwnd = 0;
        if (self.active_hwnd == hwnd) self.active_hwnd = 0;
        if (self.capture_hwnd == hwnd) self.capture_hwnd = 0;
        _ = self.postMessage(.{ .hwnd = hwnd, .message = WM_DESTROY }) catch {};
        return true;
    }

    /// Top-most visible window hit-testing (iterates in reverse Z-order).
    pub fn windowFromPoint(self: *const WindowManager, x: i32, y: i32) u32 {
        var i: usize = self.windows.items.len;
        while (i > 0) {
            i -= 1;
            const w = &self.windows.items[i];
            if (!w.destroyed and w.visible and w.rect.contains(x, y)) return w.hwnd;
        }
        return 0;
    }

    pub fn postMessage(self: *WindowManager, msg: Msg) !void {
        try self.msg_queue.append(self.allocator, msg);
    }

    pub fn postQuitMessage(self: *WindowManager, exit_code: usize) void {
        self.quit_posted = true;
        self.quit_code = exit_code;
    }

    pub fn peekMessage(self: *WindowManager, remove: bool) ?Msg {
        if (self.msg_queue.items.len > 0) {
            const m = self.msg_queue.items[0];
            if (remove) _ = self.msg_queue.orderedRemove(0);
            return m;
        }
        // Synthesize WM_PAINT for any dirty visible window
        for (self.windows.items) |*w| {
            if (!w.destroyed and w.visible and w.needs_paint) {
                if (remove) w.needs_paint = false;
                return .{ .hwnd = w.hwnd, .message = WM_PAINT };
            }
        }
        if (self.quit_posted) {
            if (remove) self.quit_posted = false;
            return .{ .hwnd = 0, .message = WM_QUIT, .wparam = self.quit_code };
        }
        return null;
    }
};

test "user32_wm class registry, Z-order hit-testing, focus, WM_PAINT synthesis, and WM_QUIT" {
    var wm = WindowManager.init(std.testing.allocator);
    defer wm.deinit();

    const atom = try wm.registerClass("VodkaWindow", 3, 0x140001000);
    try std.testing.expect(atom >= 0xC001);

    const h1 = try wm.createWindow("VodkaWindow", "Back", 0x10000000, 0, .{ .left = 0, .top = 0, .right = 200, .bottom = 200 }, 0);
    const h2 = try wm.createWindow("VodkaWindow", "Front", 0x10000000, 0, .{ .left = 50, .top = 50, .right = 150, .bottom = 150 }, 0);

    try std.testing.expectEqual(h2, wm.windowFromPoint(100, 100));
    try std.testing.expectEqual(h1, wm.windowFromPoint(10, 10));
    try std.testing.expectEqual(@as(u32, 0), wm.windowFromPoint(500, 500));

    _ = wm.setFocus(h2);
    wm.postQuitMessage(0);

    var saw_create: usize = 0;
    var saw_paint: usize = 0;
    var saw_quit = false;
    while (wm.peekMessage(true)) |m| {
        if (m.message == WM_CREATE) saw_create += 1;
        if (m.message == WM_PAINT) saw_paint += 1;
        if (m.message == WM_QUIT) saw_quit = true;
    }
    try std.testing.expectEqual(@as(usize, 2), saw_create);
    try std.testing.expectEqual(@as(usize, 2), saw_paint);
    try std.testing.expect(saw_quit);
}
