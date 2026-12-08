// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Win32 User32 window lifecycle state machine.
// Tracks deterministic transitions (`empty -> created -> shown -> surface_bound -> presented -> hidden -> destroyed`)
// and window role classification (`message_only`, `helper_probe`, `interactive`) so process shutdown
// triggers exclusively when the last interactive surface window is destroyed—even when an application
// calls `ShowWindow(SW_HIDE)` immediately prior to `DestroyWindow` or keeps hidden helper windows alive.

const std = @import("std");

pub const MIN_INTERACTIVE_EXTENT: i32 = 64;

pub const WindowPhase = enum(u8) {
    empty = 0,
    created = 1,
    shown = 2,
    surface_bound = 3,
    presented = 4,
    hidden = 5,
    destroyed = 6,
};

pub const WindowRole = enum(u8) {
    unknown = 0,
    message_only = 1,
    helper_probe = 2,
    interactive = 3,
};

pub const WindowLifecycle = struct {
    phase: WindowPhase = .empty,
    role: WindowRole = .unknown,
    ever_shown: bool = false,
    has_host_surface: bool = false,
    has_presented: bool = false,

    pub fn onCreate(is_message_only: bool, initially_visible: bool, width: i32, height: i32) WindowLifecycle {
        const role: WindowRole = if (is_message_only)
            .message_only
        else if (width >= MIN_INTERACTIVE_EXTENT and height >= MIN_INTERACTIVE_EXTENT)
            .interactive
        else
            .helper_probe;
        const shown = !is_message_only and initially_visible;
        return .{
            .phase = if (shown) .shown else .created,
            .role = role,
            .ever_shown = shown,
            .has_host_surface = false,
            .has_presented = false,
        };
    }

    // If a tiny hidden helper window suddenly grows into a real window, stop treating it like a disposable fart in the wind.
    pub fn onResize(self: *WindowLifecycle, width: i32, height: i32) void {
        if (self.phase == .empty or self.phase == .destroyed) return;
        if (self.role == .helper_probe and width >= MIN_INTERACTIVE_EXTENT and height >= MIN_INTERACTIVE_EXTENT) {
            self.role = .interactive;
        }
    }

    pub fn onShow(self: *WindowLifecycle, visible: bool) void {
        if (self.phase == .empty or self.phase == .destroyed) return;
        if (visible) {
            if (self.role != .message_only) self.ever_shown = true;
            if (self.phase == .created or self.phase == .hidden) {
                self.phase = if (self.has_presented)
                    .presented
                else if (self.has_host_surface)
                    .surface_bound
                else
                    .shown;
            }
        } else {
            if (self.phase != .created) {
                self.phase = .hidden;
            }
        }
    }

    pub fn onSurfaceBound(self: *WindowLifecycle, mapped_visible: bool, width: i32, height: i32) void {
        if (self.phase == .empty or self.phase == .destroyed) return;
        self.has_host_surface = true;
        self.onResize(width, height);
        if (mapped_visible and self.role != .message_only) {
            self.ever_shown = true;
        }
        if (self.phase != .presented) {
            self.phase = .surface_bound;
        }
    }

    pub fn onPresented(self: *WindowLifecycle, width: i32, height: i32) void {
        if (self.phase == .empty or self.phase == .destroyed) return;
        self.onResize(width, height);
        if (self.role == .interactive) {
            self.has_presented = true;
            self.phase = .presented;
        }
    }

    /// True if this window represents a live interactive presentation surface (remains true
    /// even if temporarily hidden via `ShowWindow(SW_HIDE)` right before `DestroyWindow`).
    pub fn isInteractivePrimary(self: WindowLifecycle) bool {
        if (self.phase == .empty or self.phase == .destroyed) return false;
        if (self.role != .interactive) return false;
        return self.has_presented or (self.has_host_surface and self.ever_shown);
    }

    /// Transitions the window to `.destroyed` and returns true if it was an interactive primary window.
    pub fn onDestroy(self: *WindowLifecycle) bool {
        const was_primary = self.isInteractivePrimary();
        self.phase = .destroyed;
        return was_primary;
    }
};

test "WindowLifecycle preserves primary classification across ShowWindow(SW_HIDE) -> DestroyWindow" {
    // 1. Hidden helper window (32x32, non-surface) is never primary.
    var helper = WindowLifecycle.onCreate(false, false, 32, 32);
    try std.testing.expectEqual(WindowRole.helper_probe, helper.role);
    try std.testing.expect(!helper.isInteractivePrimary());

    // 2. Main DXGI/Vulkan window: created visible -> surface bound -> hidden on quit -> destroyed.
    var main_win = WindowLifecycle.onCreate(false, true, 1920, 1080);
    try std.testing.expectEqual(WindowRole.interactive, main_win.role);
    try std.testing.expectEqual(WindowPhase.shown, main_win.phase);
    main_win.onSurfaceBound(true, 1920, 1080);
    try std.testing.expect(main_win.isInteractivePrimary());

    // Hiding immediately before DestroyWindow must NOT clear primary surface classification.
    main_win.onShow(false);
    try std.testing.expectEqual(WindowPhase.hidden, main_win.phase);
    try std.testing.expect(main_win.isInteractivePrimary());
    try std.testing.expect(main_win.onDestroy());
    try std.testing.expect(!main_win.isInteractivePrimary());

    // 3. Tiny hidden WGL probe window (10x10) with bound surface is never primary.
    var wgl_probe = WindowLifecycle.onCreate(false, false, 10, 10);
    wgl_probe.onSurfaceBound(false, 10, 10);
    wgl_probe.onPresented(10, 10);
    try std.testing.expect(!wgl_probe.isInteractivePrimary());
    try std.testing.expect(!wgl_probe.onDestroy());

    // 4. HWND_MESSAGE window is never primary regardless of size.
    var msg_only = WindowLifecycle.onCreate(true, true, 800, 600);
    msg_only.onSurfaceBound(true, 800, 600);
    try std.testing.expect(!msg_only.isInteractivePrimary());
    try std.testing.expect(!msg_only.onDestroy());
}
