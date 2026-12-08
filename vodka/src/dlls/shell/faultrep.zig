// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE faultrep.dll (Windows Error Reporting Fault Reporting).
// From-scratch ReportFault and AddERExcludedApplicationA/W.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn ReportFault(_: ?*anyopaque, _: u32) callconv(win_cc) u32 {
    return 0; // frrvOk
}

pub export fn AddERExcludedApplicationA(app_name: ?[*:0]const u8) callconv(win_cc) i32 {
    return if (app_name != null) 1 else 0;
}

pub export fn AddERExcludedApplicationW(app_name: ?[*:0]const u16) callconv(win_cc) i32 {
    return if (app_name != null) 1 else 0;
}

test "Vodka PE faultrep ReportFault" {
    try std.testing.expectEqual(@as(u32, 0), ReportFault(null, 0));
    try std.testing.expectEqual(@as(i32, 1), AddERExcludedApplicationA("game.exe"));
}
