// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch spoolss.dll (Spooler SubSystem Router DLL).
// Provides spooler memory slab helpers (AllocSplMem/FreeSplMem/AllocSplStr/FreeSplStr),
// SplInitializeWinSpoolDrv, and printer/job router entry points backed by win_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const utf16 = common.utf16;
const core = @import("win_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

const MAX_SPL_SLOTS: usize = 32;
const SPL_SLOT_SIZE: usize = 512;

var g_spl_lock: core.SpinLock = .{};
var g_spl_used: [MAX_SPL_SLOTS]bool = @splat(false);
var g_spl_pool: [MAX_SPL_SLOTS][SPL_SLOT_SIZE]u8 align(8) = undefined;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn SpoolerInit() callconv(win_cc) i32 {
    return 1;
}

pub export fn SplInitializeWinSpoolDrv(_: ?*anyopaque) callconv(win_cc) i32 {
    return 1;
}

pub export fn AllocSplMem(cb: usize) callconv(win_cc) ?*anyopaque {
    if (cb == 0 or cb > SPL_SLOT_SIZE) return null;
    g_spl_lock.lock();
    defer g_spl_lock.unlock();
    for (0..MAX_SPL_SLOTS) |i| {
        if (!g_spl_used[i]) {
            g_spl_used[i] = true;
            @memset(&g_spl_pool[i], 0);
            return @ptrCast(&g_spl_pool[i]);
        }
    }
    return null;
}

pub export fn FreeSplMem(ptr: ?*anyopaque) callconv(win_cc) i32 {
    const p = ptr orelse return 1;
    const addr = @intFromPtr(p);
    g_spl_lock.lock();
    defer g_spl_lock.unlock();
    for (0..MAX_SPL_SLOTS) |i| {
        if (g_spl_used[i] and @intFromPtr(&g_spl_pool[i]) == addr) {
            g_spl_used[i] = false;
            return 1;
        }
    }
    return 0;
}

pub export fn AllocSplStr(src: ?[*:0]const u16) callconv(win_cc) ?[*:0]u16 {
    const s = src orelse return null;
    const len = utf16.lenW(s);
    const bytes = (len + 1) * 2;
    const mem = AllocSplMem(bytes) orelse return null;
    const dst: [*]u16 = @ptrCast(@alignCast(mem));
    @memcpy(dst[0..len], s[0..len]);
    dst[len] = 0;
    return @ptrCast(dst);
}

pub export fn FreeSplStr(ptr: ?[*:0]u16) callconv(win_cc) i32 {
    return FreeSplMem(@ptrCast(ptr));
}

pub export fn OpenPrinterW(name: ?[*:0]const u16, ph: ?*usize, _: ?*const anyopaque) callconv(win_cc) i32 {
    var abuf: [64]u8 = @splat(0);
    const opt: ?[]const u8 = if (name) |p| abuf[0..utf16.utf16ToAsciiBuf(p[0..utf16.lenW(p)], &abuf)] else null;
    return core.openPrinterAscii(opt, ph);
}

pub export fn ClosePrinter(h: usize) callconv(win_cc) i32 {
    return core.closePrinter(h);
}

pub export fn StartDocPrinterW(h: usize, level: u32, di: ?*const core.DOC_INFO_1W) callconv(win_cc) u32 {
    if (level != 1) return 0;
    var abuf: [64]u8 = @splat(0);
    const name: []const u8 = if (di) |d| (if (d.pDocName) |p| abuf[0..utf16.utf16ToAsciiBuf(p[0..utf16.lenW(p)], &abuf)] else "SpoolSSDoc") else "SpoolSSDoc";
    return core.startDocPrinterAscii(h, name);
}

pub export fn StartPagePrinter(h: usize) callconv(win_cc) i32 {
    return core.startPagePrinter(h);
}

pub export fn WritePrinter(h: usize, buf: ?[*]const u8, cb: u32, written: ?*u32) callconv(win_cc) i32 {
    return core.writePrinter(h, buf, cb, written);
}

pub export fn EndPagePrinter(h: usize) callconv(win_cc) i32 {
    return core.endPagePrinter(h);
}

pub export fn EndDocPrinter(h: usize) callconv(win_cc) i32 {
    return core.endDocPrinter(h);
}

test "spoolss AllocSplMem/AllocSplStr and printer router" {
    const mem = AllocSplMem(64);
    try std.testing.expect(mem != null);
    try std.testing.expectEqual(@as(i32, 1), FreeSplMem(mem));

    const src = [_:0]u16{ 'V', 'o', 'd', 'k', 'a' };
    const dup = AllocSplStr(&src);
    try std.testing.expect(dup != null);
    try std.testing.expectEqual(@as(u16, 'V'), dup.?[0]);
    try std.testing.expectEqual(@as(i32, 1), FreeSplStr(dup));

    var hp: usize = 0;
    try std.testing.expectEqual(@as(i32, 1), OpenPrinterW(null, &hp, null));
    try std.testing.expectEqual(@as(i32, 1), ClosePrinter(hp));
}
