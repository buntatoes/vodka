// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch printui.dll (Printer User Interface DLL).
// Implements PrintUIEntryA/W command parser, ConnectToPrinterDlg,
// and printer default configuration helpers backed by win_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const utf16 = common.utf16;
const core = @import("win_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

var g_last_cmd_count: u32 = 0;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn PrintUIEntryA(_: usize, _: usize, cmd_line: ?[*:0]const u8, _: i32) callconv(win_cc) void {
    g_last_cmd_count +%= 1;
    const p = cmd_line orelse return;
    const s = p[0..utf16.lenA(p)];
    // Handle "/y /n <printer>" to set default printer
    if (std.mem.indexOf(u8, s, "/y") != null) {
        if (std.mem.indexOf(u8, s, "Vodka PostScript Printer") != null) {
            _ = core.setDefaultPrinterAscii("Vodka PostScript Printer");
        } else if (std.mem.indexOf(u8, s, "Vodka PDF Printer") != null) {
            _ = core.setDefaultPrinterAscii("Vodka PDF Printer");
        }
    }
}

pub export fn PrintUIEntryW(hwnd: usize, hinst: usize, cmd_line: ?[*:0]const u16, show: i32) callconv(win_cc) void {
    var abuf: [128]u8 = @splat(0);
    if (cmd_line) |p| {
        const n = utf16.utf16ToAsciiBuf(p[0..utf16.lenW(p)], &abuf);
        abuf[n] = 0;
        PrintUIEntryA(hwnd, hinst, @ptrCast(&abuf), show);
    } else {
        PrintUIEntryA(hwnd, hinst, null, show);
    }
}

pub export fn ConnectToPrinterDlg(_: usize, _: u32) callconv(win_cc) usize {
    var hp: usize = 0;
    if (core.openPrinterAscii(null, &hp) != 0) return hp;
    return 0;
}

pub export fn PrintUIDocumentDefaults(_: usize, name: ?[*:0]const u16, _: u32) callconv(win_cc) i32 {
    var abuf: [64]u8 = @splat(0);
    const opt: ?[]const u8 = if (name) |p| abuf[0..utf16.utf16ToAsciiBuf(p[0..utf16.lenW(p)], &abuf)] else null;
    var hp: usize = 0;
    if (core.openPrinterAscii(opt, &hp) == 0) return 0;
    _ = core.closePrinter(hp);
    return 1;
}

test "printui PrintUIEntryA and ConnectToPrinterDlg" {
    PrintUIEntryA(0, 0, "/y /n Vodka PostScript Printer", 1);
    var buf: [64]u8 = @splat(0);
    const n = core.getDefaultPrinterAscii(&buf);
    try std.testing.expectEqualStrings("Vodka PostScript Printer", buf[0..n]);

    PrintUIEntryA(0, 0, "/y /n Vodka PDF Printer", 1);
    const hp = ConnectToPrinterDlg(0, 0);
    try std.testing.expect(hp != 0);
    try std.testing.expectEqual(@as(i32, 1), core.closePrinter(hp));
}
