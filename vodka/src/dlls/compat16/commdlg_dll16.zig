// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE commdlg.dll16 (x86_64, i386, aarch64).
// From-scratch 16-bit Common Dialogs (Open/Save/Color/Font/Print/Find/Replace).

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

var g_commdlg_err = std.atomic.Value(u32).init(0);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn GetOpenFileName16(_: u32) callconv(win_cc) u16 {
    g_commdlg_err.store(0, .monotonic);
    return 0; // Cancelled
}

pub export fn GetSaveFileName16(_: u32) callconv(win_cc) u16 {
    g_commdlg_err.store(0, .monotonic);
    return 0;
}

pub export fn ChooseColor16(_: ?*anyopaque) callconv(win_cc) u16 {
    g_commdlg_err.store(0, .monotonic);
    return 0;
}

pub export fn ChooseFont16(_: ?*anyopaque) callconv(win_cc) u16 {
    g_commdlg_err.store(0, .monotonic);
    return 0;
}

pub export fn PrintDlg16(_: ?*anyopaque) callconv(win_cc) u16 {
    g_commdlg_err.store(0, .monotonic);
    return 0;
}

pub export fn FindText16(_: u32) callconv(win_cc) u16 {
    return 0;
}

pub export fn ReplaceText16(_: u32) callconv(win_cc) u16 {
    return 0;
}

pub export fn FileOpenDlgProc16(_: u16, _: u16, _: u16, _: i32) callconv(win_cc) u32 {
    return 0;
}

pub export fn FileSaveDlgProc16(_: u16, _: u16, _: u16, _: i32) callconv(win_cc) u32 {
    return 0;
}

pub export fn ColorDlgProc16(_: u16, _: u16, _: u16, _: i32) callconv(win_cc) u32 {
    return 0;
}

pub export fn FindTextDlgProc16(_: u16, _: u16, _: u16, _: i32) callconv(win_cc) u32 {
    return 0;
}

pub export fn ReplaceTextDlgProc16(_: u16, _: u16, _: u16, _: i32) callconv(win_cc) u32 {
    return 0;
}

pub export fn FormatCharDlgProc16(_: u16, _: u16, _: u16, _: i32) callconv(win_cc) u16 {
    return 0;
}

pub export fn PrintDlgProc16(_: u16, _: u16, _: u16, _: i32) callconv(win_cc) u32 {
    return 0;
}

pub export fn PrintSetupDlgProc16(_: u16, _: u16, _: u16, _: i32) callconv(win_cc) u32 {
    return 0;
}

pub export fn CommDlgExtendedError16() callconv(win_cc) u32 {
    return g_commdlg_err.load(.monotonic);
}

pub export fn GetFileTitle16(path: ?[*:0]const u8, buf: ?[*]u8, max_len: u16) callconv(win_cc) i16 {
    const s = core.cStrSlice(path);
    if (s.len == 0) return -1;
    var start: usize = 0;
    for (s, 0..) |c, i| {
        if (c == '\\' or c == '/' or c == ':') start = i + 1;
    }
    const base = s[start..];
    if (buf == null or max_len == 0) return @intCast(base.len + 1);
    if (base.len + 1 > max_len) return @intCast(base.len + 1);
    _ = core.copyCString(buf.?[0..max_len], base);
    return 0;
}

test "commdlg_dll16 GetFileTitle16 and extended error" {
    var title: [32]u8 = undefined;
    try std.testing.expectEqual(@as(i16, 0), GetFileTitle16("C:\\DIR\\README.TXT", &title, 32));
    try std.testing.expectEqualStrings("README.TXT", std.mem.sliceTo(&title, 0));
    try std.testing.expectEqual(@as(u32, 0), CommDlgExtendedError16());
}
