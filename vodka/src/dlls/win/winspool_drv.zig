// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch winspool.drv (Windows Print Spooler Client Driver).
// Implements OpenPrinterA/W, ClosePrinter, StartDocPrinterA/W, StartPagePrinter,
// EndPagePrinter, WritePrinter, EndDocPrinter, EnumPrintersA/W, Get/SetDefaultPrinterA/W,
// DocumentPropertiesA/W, and DeviceCapabilitiesA/W backed by win_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const utf16 = common.utf16;
const core = @import("win_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn OpenPrinterA(name: ?[*:0]const u8, ph_printer: ?*usize, _: ?*const anyopaque) callconv(win_cc) i32 {
    const opt: ?[]const u8 = if (name) |p| p[0..utf16.lenA(p)] else null;
    return core.openPrinterAscii(opt, ph_printer);
}

pub export fn OpenPrinterW(name: ?[*:0]const u16, ph_printer: ?*usize, _: ?*const anyopaque) callconv(win_cc) i32 {
    var abuf: [64]u8 = @splat(0);
    const opt: ?[]const u8 = if (name) |p| abuf[0..utf16.utf16ToAsciiBuf(p[0..utf16.lenW(p)], &abuf)] else null;
    return core.openPrinterAscii(opt, ph_printer);
}

pub export fn ClosePrinter(hprinter: usize) callconv(win_cc) i32 {
    return core.closePrinter(hprinter);
}

pub export fn StartDocPrinterA(hprinter: usize, level: u32, doc_info: ?*const core.DOC_INFO_1A) callconv(win_cc) u32 {
    if (level != 1) return 0;
    const doc_name: []const u8 = if (doc_info) |di| (if (di.pDocName) |p| p[0..utf16.lenA(p)] else "Document") else "Document";
    return core.startDocPrinterAscii(hprinter, doc_name);
}

pub export fn StartDocPrinterW(hprinter: usize, level: u32, doc_info: ?*const core.DOC_INFO_1W) callconv(win_cc) u32 {
    if (level != 1) return 0;
    var abuf: [64]u8 = @splat(0);
    const doc_name: []const u8 = if (doc_info) |di| (if (di.pDocName) |p| abuf[0..utf16.utf16ToAsciiBuf(p[0..utf16.lenW(p)], &abuf)] else "Document") else "Document";
    return core.startDocPrinterAscii(hprinter, doc_name);
}

pub export fn EndDocPrinter(hprinter: usize) callconv(win_cc) i32 {
    return core.endDocPrinter(hprinter);
}

pub export fn StartPagePrinter(hprinter: usize) callconv(win_cc) i32 {
    return core.startPagePrinter(hprinter);
}

pub export fn EndPagePrinter(hprinter: usize) callconv(win_cc) i32 {
    return core.endPagePrinter(hprinter);
}

pub export fn WritePrinter(hprinter: usize, buf: ?[*]const u8, cb: u32, written: ?*u32) callconv(win_cc) i32 {
    return core.writePrinter(hprinter, buf, cb, written);
}

pub export fn EnumPrintersA(_: u32, _: ?[*:0]const u8, level: u32, buf: ?[*]u8, cb_buf: u32, pcb_needed: ?*u32, pc_returned: ?*u32) callconv(win_cc) i32 {
    const count = core.getPrinterCount();
    const entry_sz: usize = if (level == 4) @sizeOf(core.PRINTER_INFO_4A) else @sizeOf(core.PRINTER_INFO_1A);
    const str_budget: usize = 256;
    const needed: u32 = @intCast(@as(usize, count) * (entry_sz + str_budget));
    if (pcb_needed) |n| n.* = needed;
    if (pc_returned) |r| r.* = 0;

    const dst = buf orelse return 0;
    if (cb_buf < needed) return 0;

    var str_off: usize = @as(usize, count) * entry_sz;
    var returned: u32 = 0;
    for (0..count) |i| {
        const p = core.getPrinterInfoByIndex(i) orelse break;
        const name_ptr: [*:0]const u8 = @ptrCast(dst + str_off);
        const nlen = p.name_len;
        @memcpy(dst[str_off .. str_off + nlen], p.name[0..nlen]);
        dst[str_off + nlen] = 0;
        str_off += nlen + 1;

        const desc_ptr: [*:0]const u8 = @ptrCast(dst + str_off);
        const dlen = p.desc_len;
        @memcpy(dst[str_off .. str_off + dlen], p.desc[0..dlen]);
        dst[str_off + dlen] = 0;
        str_off += dlen + 1;

        if (level == 4) {
            const out_arr: [*]core.PRINTER_INFO_4A = @ptrCast(@alignCast(dst));
            out_arr[i] = .{ .pPrinterName = name_ptr, .pServerName = null, .Attributes = 0x40 };
        } else {
            const out_arr: [*]core.PRINTER_INFO_1A = @ptrCast(@alignCast(dst));
            out_arr[i] = .{ .Flags = 0x00008000, .pDescription = desc_ptr, .pName = name_ptr, .pComment = desc_ptr };
        }
        returned += 1;
    }
    if (pc_returned) |r| r.* = returned;
    return 1;
}

pub export fn EnumPrintersW(_: u32, _: ?[*:0]const u16, level: u32, buf: ?[*]u8, cb_buf: u32, pcb_needed: ?*u32, pc_returned: ?*u32) callconv(win_cc) i32 {
    const count = core.getPrinterCount();
    const entry_sz: usize = if (level == 4) @sizeOf(core.PRINTER_INFO_4W) else @sizeOf(core.PRINTER_INFO_1W);
    const str_budget: usize = 512;
    const needed: u32 = @intCast(@as(usize, count) * (entry_sz + str_budget));
    if (pcb_needed) |n| n.* = needed;
    if (pc_returned) |r| r.* = 0;

    const dst = buf orelse return 0;
    if (cb_buf < needed) return 0;

    var str_off: usize = (@as(usize, count) * entry_sz + 1) & ~@as(usize, 1);
    var returned: u32 = 0;
    for (0..count) |i| {
        const p = core.getPrinterInfoByIndex(i) orelse break;
        const name_w: [*]u16 = @ptrCast(@alignCast(dst + str_off));
        const wn = utf16.asciiToUtf16Buf(p.name[0..p.name_len], name_w[0 .. p.name_len + 1]);
        str_off += (wn + 1) * 2;

        const desc_w: [*]u16 = @ptrCast(@alignCast(dst + str_off));
        const wd = utf16.asciiToUtf16Buf(p.desc[0..p.desc_len], desc_w[0 .. p.desc_len + 1]);
        str_off += (wd + 1) * 2;

        if (level == 4) {
            const out_arr: [*]core.PRINTER_INFO_4W = @ptrCast(@alignCast(dst));
            out_arr[i] = .{ .pPrinterName = @ptrCast(name_w), .pServerName = null, .Attributes = 0x40 };
        } else {
            const out_arr: [*]core.PRINTER_INFO_1W = @ptrCast(@alignCast(dst));
            out_arr[i] = .{ .Flags = 0x00008000, .pDescription = @ptrCast(desc_w), .pName = @ptrCast(name_w), .pComment = @ptrCast(desc_w) };
        }
        returned += 1;
    }
    if (pc_returned) |r| r.* = returned;
    return 1;
}

pub export fn GetDefaultPrinterA(buf: ?[*]u8, pcch: ?*u32) callconv(win_cc) i32 {
    const cap_ptr = pcch orelse return 0;
    var tmp: [64]u8 = @splat(0);
    const len = core.getDefaultPrinterAscii(&tmp);
    const needed: u32 = @intCast(len + 1);
    if (buf == null or cap_ptr.* < needed) {
        cap_ptr.* = needed;
        return 0;
    }
    const dst = buf.?;
    @memcpy(dst[0..len], tmp[0..len]);
    dst[len] = 0;
    cap_ptr.* = needed;
    return 1;
}

pub export fn GetDefaultPrinterW(buf: ?[*]u16, pcch: ?*u32) callconv(win_cc) i32 {
    const cap_ptr = pcch orelse return 0;
    var tmp: [64]u8 = @splat(0);
    const len = core.getDefaultPrinterAscii(&tmp);
    const needed: u32 = @intCast(len + 1);
    if (buf == null or cap_ptr.* < needed) {
        cap_ptr.* = needed;
        return 0;
    }
    const dst = buf.?;
    _ = utf16.asciiToUtf16Buf(tmp[0..len], dst[0..needed]);
    cap_ptr.* = needed;
    return 1;
}

pub export fn SetDefaultPrinterA(name: ?[*:0]const u8) callconv(win_cc) i32 {
    const p = name orelse return 0;
    return core.setDefaultPrinterAscii(p[0..utf16.lenA(p)]);
}

pub export fn SetDefaultPrinterW(name: ?[*:0]const u16) callconv(win_cc) i32 {
    const p = name orelse return 0;
    var abuf: [64]u8 = @splat(0);
    const n = utf16.utf16ToAsciiBuf(p[0..utf16.lenW(p)], &abuf);
    return core.setDefaultPrinterAscii(abuf[0..n]);
}

pub export fn DocumentPropertiesA(_: usize, _: usize, _: ?[*:0]const u8, dm_out: ?*core.DEVMODEA, _: ?*const core.DEVMODEA, mode: u32) callconv(win_cc) i32 {
    if (mode == 0) return @sizeOf(core.DEVMODEA);
    if (dm_out) |out| {
        out.* = .{};
        out.dmPelsWidth = 2550; // Letter @ 300 DPI
        out.dmPelsHeight = 3300;
        out.dmLogPixels = 300;
    }
    return 1; // IDOK
}

pub export fn DocumentPropertiesW(_: usize, _: usize, _: ?[*:0]const u16, dm_out: ?*core.DEVMODEW, _: ?*const core.DEVMODEW, mode: u32) callconv(win_cc) i32 {
    if (mode == 0) return @sizeOf(core.DEVMODEW);
    if (dm_out) |out| {
        out.* = .{};
        out.dmPelsWidth = 2550;
        out.dmPelsHeight = 3300;
        out.dmLogPixels = 300;
    }
    return 1;
}

pub export fn DeviceCapabilitiesA(_: ?[*:0]const u8, _: ?[*:0]const u8, capability: u16, _: ?*anyopaque, _: ?*const anyopaque) callconv(win_cc) u32 {
    return switch (capability) {
        1 => 0x00010000, // DC_FIELDS
        12 => 9999, // DC_COPIES
        15 => 1, // DC_DUPLEX
        16 => 1, // DC_COLORDEVICE
        else => 0,
    };
}

pub export fn DeviceCapabilitiesW(dev: ?[*:0]const u16, port: ?[*:0]const u16, capability: u16, out: ?*anyopaque, dm: ?*const anyopaque) callconv(win_cc) u32 {
    _ = dev;
    _ = port;
    return DeviceCapabilitiesA(null, null, capability, out, dm);
}

test "winspool.drv EnumPrinters, GetDefaultPrinter, and full PostScript print job" {
    var def_name: [64]u8 = @splat(0);
    var cch: u32 = 64;
    try std.testing.expectEqual(@as(i32, 1), GetDefaultPrinterA(&def_name, &cch));
    try std.testing.expectEqualStrings("Vodka PDF Printer", def_name[0 .. cch - 1]);

    var enum_buf: [2048]u8 align(8) = @splat(0);
    var needed: u32 = 0;
    var returned: u32 = 0;
    try std.testing.expectEqual(@as(i32, 1), EnumPrintersA(2, null, 1, &enum_buf, enum_buf.len, &needed, &returned));
    try std.testing.expect(returned >= 2);

    var hp: usize = 0;
    try std.testing.expectEqual(@as(i32, 1), OpenPrinterA("Vodka PDF Printer", &hp, null));
    const doc = core.DOC_INFO_1A{ .pDocName = "SpoolTest" };
    const jid = StartDocPrinterA(hp, 1, &doc);
    try std.testing.expect(jid != 0);
    try std.testing.expectEqual(@as(i32, 1), StartPagePrinter(hp));
    var ps: [512]u8 = undefined;
    const plen = core.generatePostScriptPage("SpoolTest", "Hello Print", &ps);
    var written: u32 = 0;
    try std.testing.expectEqual(@as(i32, 1), WritePrinter(hp, &ps, @intCast(plen), &written));
    try std.testing.expectEqual(@as(i32, 1), EndPagePrinter(hp));
    try std.testing.expectEqual(@as(i32, 1), EndDocPrinter(hp));
    try std.testing.expectEqual(@as(i32, 1), ClosePrinter(hp));
}
