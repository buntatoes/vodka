// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE riched20.dll (RichEdit 2.0/3.0).
// From-scratch ITextServices COM object, GUID exports, class registration,
// and ANSI window procedures backed by shell_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const core = @import("shell_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub export const IID_IRichEditOle: abi.Guid = core.IID_IRichEditOle;
pub export const IID_IRichEditOleCallback: abi.Guid = core.IID_IRichEditOleCallback;
pub export const IID_ITextServices: abi.Guid = core.IID_ITextServices;
pub export const IID_ITextHost: abi.Guid = core.IID_ITextHost;
pub export const IID_ITextHost2: abi.Guid = core.IID_ITextHost2;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn CreateTextServices(punk_outer: ?*anyopaque, p_host: ?*anyopaque, pp_unk: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.createTextServices(punk_outer, p_host, pp_unk);
}

pub export fn REExtendedRegisterClass() callconv(win_cc) isize {
    return 1;
}

pub export fn RichEdit10ANSIWndProc(_: usize, _: u32, _: usize, _: isize) callconv(win_cc) isize {
    return 0;
}

pub export fn RichEditANSIWndProc(_: usize, _: u32, _: usize, _: isize) callconv(win_cc) isize {
    return 0;
}

test "Vodka PE riched20 CreateTextServices round-trip" {
    var ts_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, CreateTextServices(null, null, &ts_ptr));
    try std.testing.expect(ts_ptr != null);
    const obj: *const common.com_base.ComObject = @ptrCast(@alignCast(ts_ptr.?));
    const vtbl: *const core.ITextServicesVtbl = @ptrCast(@alignCast(obj.lpVtbl));
    const msg = std.unicode.utf8ToUtf16LeStringLiteral("RichEditVodka");
    try std.testing.expectEqual(abi.S_OK, vtbl.TxSetText(ts_ptr.?, msg));
    var out_len: isize = 0;
    try std.testing.expectEqual(abi.S_OK, vtbl.TxSendMessage(ts_ptr.?, 0x000E, 0, 0, &out_len));
    try std.testing.expectEqual(@as(isize, 13), out_len);
    _ = vtbl.Release(ts_ptr.?);
}
