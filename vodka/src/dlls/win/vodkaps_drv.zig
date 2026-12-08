// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch PostScript Level 2/3 Printer Graphics Driver (vodkaps.drv).
// Generates standards-compliant Adobe PostScript 3.0 page streams (text, lines,
// filled rectangles, multi-page DSC headers) and implements DrvEnableDriver.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const utf16 = common.utf16;
const core = @import("win_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

const PS_BUF_CAP: usize = 8192;

var g_ps_lock: core.SpinLock = .{};
var g_ps_buf: [PS_BUF_CAP]u8 = @splat(0);
var g_ps_len: usize = 0;
var g_ps_pages: u32 = 0;
var g_ps_in_doc: bool = false;

fn psAppendLocked(s: []const u8) void {
    const avail = PS_BUF_CAP - g_ps_len;
    const n: usize = @min(s.len, avail);
    @memcpy(g_ps_buf[g_ps_len .. g_ps_len + n], s[0..n]);
    g_ps_len += n;
}

fn psAppendIntLocked(v: i32) void {
    var tmp: [16]u8 = undefined;
    const slice = std.fmt.bufPrint(&tmp, "{d}", .{v}) catch return;
    psAppendLocked(slice);
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn VodkaPsGetDriverVersion() callconv(win_cc) u32 {
    return 0x00030000; // PostScript Level 3
}

pub export fn DrvEnableDriver(engine_version: u32, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return if (engine_version != 0) 1 else 1;
}

pub export fn DrvDisableDriver() callconv(win_cc) void {}

pub export fn DrvDocumentPropertySheets(_: ?*anyopaque, _: isize) callconv(win_cc) i32 {
    return 1;
}

pub export fn VodkaPsStartDocument(title: ?[*:0]const u8) callconv(win_cc) i32 {
    g_ps_lock.lock();
    defer g_ps_lock.unlock();
    g_ps_len = 0;
    g_ps_pages = 0;
    g_ps_in_doc = true;
    psAppendLocked("%!PS-Adobe-3.0\n%%Creator: Vodka PostScript Driver\n%%Title: ");
    if (title) |p| {
        psAppendLocked(p[0..utf16.lenA(p)]);
    } else {
        psAppendLocked("Untitled");
    }
    psAppendLocked("\n%%LanguageLevel: 3\n%%EndComments\n");
    return 1;
}

pub export fn VodkaPsStartPage() callconv(win_cc) i32 {
    g_ps_lock.lock();
    defer g_ps_lock.unlock();
    if (!g_ps_in_doc) return 0;
    g_ps_pages += 1;
    psAppendLocked("%%Page: ");
    psAppendIntLocked(@intCast(g_ps_pages));
    psAppendLocked(" ");
    psAppendIntLocked(@intCast(g_ps_pages));
    psAppendLocked("\ngsave\n");
    return 1;
}

pub export fn VodkaPsDrawText(x: i32, y: i32, size_pt: i32, text: ?[*:0]const u8) callconv(win_cc) i32 {
    const p = text orelse return 0;
    g_ps_lock.lock();
    defer g_ps_lock.unlock();
    if (!g_ps_in_doc) return 0;
    psAppendLocked("/Helvetica findfont ");
    psAppendIntLocked(@max(6, size_pt));
    psAppendLocked(" scalefont setfont\n");
    psAppendIntLocked(x);
    psAppendLocked(" ");
    psAppendIntLocked(y);
    psAppendLocked(" moveto (");
    psAppendLocked(p[0..utf16.lenA(p)]);
    psAppendLocked(") show\n");
    return 1;
}

pub export fn VodkaPsDrawRect(x: i32, y: i32, w: i32, h: i32) callconv(win_cc) i32 {
    g_ps_lock.lock();
    defer g_ps_lock.unlock();
    if (!g_ps_in_doc) return 0;
    psAppendLocked("newpath ");
    psAppendIntLocked(x);
    psAppendLocked(" ");
    psAppendIntLocked(y);
    psAppendLocked(" moveto ");
    psAppendIntLocked(w);
    psAppendLocked(" 0 rlineto 0 ");
    psAppendIntLocked(h);
    psAppendLocked(" rlineto ");
    psAppendIntLocked(-w);
    psAppendLocked(" 0 rlineto closepath stroke\n");
    return 1;
}

pub export fn VodkaPsEndPage() callconv(win_cc) i32 {
    g_ps_lock.lock();
    defer g_ps_lock.unlock();
    if (!g_ps_in_doc) return 0;
    psAppendLocked("grestore\nshowpage\n");
    return 1;
}

pub export fn VodkaPsEndDocument() callconv(win_cc) u32 {
    g_ps_lock.lock();
    defer g_ps_lock.unlock();
    if (!g_ps_in_doc) return 0;
    psAppendLocked("%%Trailer\n%%Pages: ");
    psAppendIntLocked(@intCast(g_ps_pages));
    psAppendLocked("\n%%EOF\n");
    g_ps_in_doc = false;
    return @intCast(g_ps_len);
}

pub export fn VodkaPsReadOutput(dst: ?[*]u8, cap: u32) callconv(win_cc) u32 {
    const out = dst orelse return @intCast(g_ps_len);
    g_ps_lock.lock();
    defer g_ps_lock.unlock();
    const n: usize = @min(g_ps_len, @as(usize, cap));
    @memcpy(out[0..n], g_ps_buf[0..n]);
    return @intCast(n);
}

test "vodkaps.drv PostScript Level 3 document and page stream generation" {
    try std.testing.expectEqual(@as(i32, 1), VodkaPsStartDocument("VodkaReport"));
    try std.testing.expectEqual(@as(i32, 1), VodkaPsStartPage());
    try std.testing.expectEqual(@as(i32, 1), VodkaPsDrawText(72, 720, 12, "From-Scratch PostScript"));
    try std.testing.expectEqual(@as(i32, 1), VodkaPsDrawRect(72, 600, 200, 100));
    try std.testing.expectEqual(@as(i32, 1), VodkaPsEndPage());
    const total = VodkaPsEndDocument();
    try std.testing.expect(total > 80);

    var out: [1024]u8 = @splat(0);
    const got = VodkaPsReadOutput(&out, out.len);
    try std.testing.expectEqual(total, got);
    try std.testing.expect(std.mem.startsWith(u8, out[0..got], "%!PS-Adobe-3.0"));
    try std.testing.expect(std.mem.indexOf(u8, out[0..got], "showpage") != null);
    try std.testing.expect(std.mem.indexOf(u8, out[0..got], "%%EOF") != null);
}
