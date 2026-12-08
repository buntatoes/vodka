// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE prntvpt.dll (x86_64, i386, aarch64).
// From-scratch Print Ticket / Print Capabilities Provider API.

const std = @import("std");
const builtin = @import("builtin");
const ec = @import("enterprise_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = ec.win_cc;
const DllBool = ec.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return ec.dllTrue();
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return ec.S_FALSE;
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return ec.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return ec.S_OK;
}

pub export fn PTQuerySchemaVersionSupport(printer_name: ?[*:0]const u16, max_ver: ?*u32) callconv(win_cc) i32 {
    if (ec.sliceFromWString(printer_name).len == 0) return ec.E_INVALIDARG;
    const out = max_ver orelse return ec.E_INVALIDARG;
    out.* = 1;
    return ec.S_OK;
}

pub export fn PTOpenProvider(printer_name: ?[*:0]const u16, version: u32, ph_provider: ?*usize) callconv(win_cc) i32 {
    return ec.ptOpenProvider(printer_name, version, null, ph_provider);
}

pub export fn PTOpenProviderEx(printer_name: ?[*:0]const u16, max_ver: u32, _: u32, ph_provider: ?*usize, used_ver: ?*u32) callconv(win_cc) i32 {
    return ec.ptOpenProvider(printer_name, max_ver, used_ver, ph_provider);
}

pub export fn BindPTProviderThunk(printer_name: ?[*:0]const u16, max_ver: u32, pref_ver: u32, ph_provider: ?*usize, used_ver: ?*u32) callconv(win_cc) i32 {
    return ec.ptOpenProvider(printer_name, if (max_ver != 0) max_ver else pref_ver, used_ver, ph_provider);
}

pub export fn PTCloseProvider(h_provider: usize) callconv(win_cc) i32 {
    return ec.ptCloseProvider(h_provider);
}

pub export fn UnbindPTProviderThunk(h_provider: usize) callconv(win_cc) i32 {
    return ec.ptCloseProvider(h_provider);
}

pub export fn PTReleaseMemory(ptr: ?*anyopaque) callconv(win_cc) i32 {
    _ = ec.heapFree(ptr);
    return ec.S_OK;
}

pub export fn PTGetPrintCapabilities(_: usize, _: ?*anyopaque, _: ?*anyopaque, err_msg: ?*?[*:0]u16) callconv(win_cc) i32 {
    if (err_msg) |e| e.* = null;
    return ec.S_OK;
}

pub export fn GetPrintCapabilitiesThunk2(_: usize, _: ?*anyopaque, _: u32, _: ?*?*anyopaque, _: ?*u32, err_msg: ?*?[*:0]u16) callconv(win_cc) i32 {
    if (err_msg) |e| e.* = null;
    return ec.S_OK;
}

pub export fn PTMergeAndValidatePrintTicket(_: usize, _: ?*anyopaque, _: ?*anyopaque, _: u32, _: ?*anyopaque, err_msg: ?*?[*:0]u16) callconv(win_cc) i32 {
    if (err_msg) |e| e.* = null;
    return ec.S_OK;
}

pub export fn PTConvertPrintTicketToDevMode(_: usize, _: ?*anyopaque, _: u32, _: u32, pcb_dm: ?*u32, pp_dm: ?*?*anyopaque, err_msg: ?*?[*:0]u16) callconv(win_cc) i32 {
    if (err_msg) |e| e.* = null;
    if (pcb_dm) |cb| cb.* = 0;
    if (pp_dm) |p| p.* = null;
    return ec.E_NOTIMPL;
}

pub export fn ConvertPrintTicketToDevModeThunk2(_: usize, _: ?*anyopaque, _: u32, _: u32, _: u32, pcb_dm: ?*u32, pp_dm: ?*?*anyopaque, err_msg: ?*?[*:0]u16) callconv(win_cc) i32 {
    if (err_msg) |e| e.* = null;
    if (pcb_dm) |cb| cb.* = 0;
    if (pp_dm) |p| p.* = null;
    return ec.E_NOTIMPL;
}

pub export fn PTConvertDevModeToPrintTicket(_: usize, _: u32, _: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return ec.S_OK;
}

pub export fn ConvertDevModeToPrintTicketThunk2(_: usize, _: ?*anyopaque, _: u32, _: u32, _: ?*?*anyopaque, _: ?*u32) callconv(win_cc) i32 {
    return ec.S_OK;
}

test "prntvpt provider open/close and schema version" {
    var printer: [16]u16 = undefined;
    _ = ec.copyWStringFromAscii(&printer, "VodkaPDF");
    var ver: u32 = 0;
    try std.testing.expectEqual(ec.S_OK, PTQuerySchemaVersionSupport(@ptrCast(&printer[0]), &ver));
    try std.testing.expectEqual(@as(u32, 1), ver);
    var hpt: usize = 0;
    try std.testing.expectEqual(ec.S_OK, PTOpenProvider(@ptrCast(&printer[0]), 1, &hpt));
    try std.testing.expect(hpt != 0);
    try std.testing.expectEqual(ec.S_OK, PTCloseProvider(hpt));
}
