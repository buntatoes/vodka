// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch localspl.dll (Local Print Spooler Provider).
// Implements InitializePrintProvidor and local spooler provider dispatch table
// backed by win_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const utf16 = common.utf16;
const core = @import("win_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const PRINTPROVIDOR = extern struct {
    fpOpenPrinter: *const fn (?[*:0]const u16, ?*usize, ?*const anyopaque) callconv(win_cc) i32,
    fpClosePrinter: *const fn (usize) callconv(win_cc) i32,
    fpStartDocPrinter: *const fn (usize, u32, ?*const core.DOC_INFO_1W) callconv(win_cc) u32,
    fpStartPagePrinter: *const fn (usize) callconv(win_cc) i32,
    fpWritePrinter: *const fn (usize, ?[*]const u8, u32, ?*u32) callconv(win_cc) i32,
    fpEndPagePrinter: *const fn (usize) callconv(win_cc) i32,
    fpEndDocPrinter: *const fn (usize) callconv(win_cc) i32,
};

fn splOpenPrinterW(name: ?[*:0]const u16, ph: ?*usize, _: ?*const anyopaque) callconv(win_cc) i32 {
    var abuf: [64]u8 = @splat(0);
    const opt: ?[]const u8 = if (name) |p| abuf[0..utf16.utf16ToAsciiBuf(p[0..utf16.lenW(p)], &abuf)] else null;
    return core.openPrinterAscii(opt, ph);
}

fn splClosePrinter(h: usize) callconv(win_cc) i32 {
    return core.closePrinter(h);
}

fn splStartDocPrinter(h: usize, level: u32, di: ?*const core.DOC_INFO_1W) callconv(win_cc) u32 {
    if (level != 1) return 0;
    var abuf: [64]u8 = @splat(0);
    const name: []const u8 = if (di) |d| (if (d.pDocName) |p| abuf[0..utf16.utf16ToAsciiBuf(p[0..utf16.lenW(p)], &abuf)] else "LocalJob") else "LocalJob";
    return core.startDocPrinterAscii(h, name);
}

fn splStartPagePrinter(h: usize) callconv(win_cc) i32 {
    return core.startPagePrinter(h);
}

fn splWritePrinter(h: usize, buf: ?[*]const u8, cb: u32, written: ?*u32) callconv(win_cc) i32 {
    return core.writePrinter(h, buf, cb, written);
}

fn splEndPagePrinter(h: usize) callconv(win_cc) i32 {
    return core.endPagePrinter(h);
}

fn splEndDocPrinter(h: usize) callconv(win_cc) i32 {
    return core.endDocPrinter(h);
}

pub const g_local_provider = PRINTPROVIDOR{
    .fpOpenPrinter = splOpenPrinterW,
    .fpClosePrinter = splClosePrinter,
    .fpStartDocPrinter = splStartDocPrinter,
    .fpStartPagePrinter = splStartPagePrinter,
    .fpWritePrinter = splWritePrinter,
    .fpEndPagePrinter = splEndPagePrinter,
    .fpEndDocPrinter = splEndDocPrinter,
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn InitializePrintProvidor(prov: ?*PRINTPROVIDOR, cb: u32, _: ?[*:0]const u16) callconv(win_cc) i32 {
    const out = prov orelse return 0;
    if (cb < @sizeOf(PRINTPROVIDOR)) return 0;
    out.* = g_local_provider;
    return 1;
}

pub export fn InitializePrintMonitor2(_: ?*const anyopaque, ph_monitor: ?*usize) callconv(win_cc) ?*const PRINTPROVIDOR {
    if (ph_monitor) |ph| ph.* = 0x05100001;
    return &g_local_provider;
}

test "localspl InitializePrintProvidor dispatch" {
    var prov: PRINTPROVIDOR = undefined;
    try std.testing.expectEqual(@as(i32, 1), InitializePrintProvidor(&prov, @sizeOf(PRINTPROVIDOR), null));
    var hp: usize = 0;
    try std.testing.expectEqual(@as(i32, 1), prov.fpOpenPrinter(null, &hp, null));
    try std.testing.expect(hp != 0);
    try std.testing.expectEqual(@as(i32, 1), prov.fpClosePrinter(hp));
}
