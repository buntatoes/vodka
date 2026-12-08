// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch native Windows PE scarddlg.dll (Smart Card Common Dialogs).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const SCARD_S_SUCCESS: i32 = 0;
pub const SCARD_E_INVALID_PARAMETER: i32 = @bitCast(@as(u32, 0x80100004));
pub const SCARD_E_CANCELLED: i32 = @bitCast(@as(u32, 0x80100002));
pub const SCARD_E_NO_READERS_AVAILABLE: i32 = @bitCast(@as(u32, 0x8010002E));

pub const OPENCARDNAME_HEADER = extern struct {
    dwStructSize: u32,
    hwndOwner: ?*anyopaque,
    hSCardContext: usize,
};

fn validateDialogHeader(ptr: ?*const anyopaque, min_size: u32) i32 {
    const raw = ptr orelse return SCARD_E_INVALID_PARAMETER;
    const hdr: *const OPENCARDNAME_HEADER = @ptrCast(@alignCast(raw));
    if (hdr.dwStructSize < min_size) return SCARD_E_INVALID_PARAMETER;
    return SCARD_E_NO_READERS_AVAILABLE;
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn GetOpenCardNameA(pDlgStruc: ?*anyopaque) callconv(abi.win_cc) i32 {
    return validateDialogHeader(pDlgStruc, @sizeOf(OPENCARDNAME_HEADER));
}

pub export fn GetOpenCardNameW(pDlgStruc: ?*anyopaque) callconv(abi.win_cc) i32 {
    return validateDialogHeader(pDlgStruc, @sizeOf(OPENCARDNAME_HEADER));
}

pub export fn SCardUIDlgSelectCardA(pDlgStruc: ?*anyopaque) callconv(abi.win_cc) i32 {
    return validateDialogHeader(pDlgStruc, @sizeOf(OPENCARDNAME_HEADER));
}

pub export fn SCardUIDlgSelectCardW(pDlgStruc: ?*anyopaque) callconv(abi.win_cc) i32 {
    return validateDialogHeader(pDlgStruc, @sizeOf(OPENCARDNAME_HEADER));
}

test "scarddlg validates struct sizes and reports no smart card readers cleanly" {
    try std.testing.expectEqual(SCARD_E_INVALID_PARAMETER, GetOpenCardNameA(null));
    try std.testing.expectEqual(SCARD_E_INVALID_PARAMETER, SCardUIDlgSelectCardW(null));

    var bad = OPENCARDNAME_HEADER{ .dwStructSize = 4, .hwndOwner = null, .hSCardContext = 1 };
    try std.testing.expectEqual(SCARD_E_INVALID_PARAMETER, GetOpenCardNameW(&bad));

    var good = OPENCARDNAME_HEADER{ .dwStructSize = @sizeOf(OPENCARDNAME_HEADER), .hwndOwner = null, .hSCardContext = 1 };
    try std.testing.expectEqual(SCARD_E_NO_READERS_AVAILABLE, GetOpenCardNameA(&good));
    try std.testing.expectEqual(SCARD_E_NO_READERS_AVAILABLE, GetOpenCardNameW(&good));
    try std.testing.expectEqual(SCARD_E_NO_READERS_AVAILABLE, SCardUIDlgSelectCardA(&good));
    try std.testing.expectEqual(SCARD_E_NO_READERS_AVAILABLE, SCardUIDlgSelectCardW(&good));
}
