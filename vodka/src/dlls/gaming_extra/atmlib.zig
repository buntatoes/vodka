// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE atmlib.dll (x86_64, i386, aarch64).
// From-scratch Adobe Type Manager (ATM) font library exports.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("gaming_extra_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn ATMProperlyLoaded() callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn ATMFinish() callconv(win_cc) i32 {
    return 1; // ATM_NOERR
}

pub export fn ATMGetVersion() callconv(win_cc) u32 {
    return 0x0004_0100;
}

fn atmNotSupported() callconv(win_cc) i32 {
    return -1; // ATM_NOTSUPPORTED
}

comptime {
    const names = [_][]const u8{
        "ATMAddFont",            "ATMAddFontA",          "ATMAddFontW",
        "ATMAddFontEx",          "ATMAddFontExA",        "ATMAddFontExW",
        "ATMBBoxBaseXYShowText", "ATMBBoxBaseXYShowTextA", "ATMBBoxBaseXYShowTextW",
        "ATMBeginFontChange",    "ATMClient",            "ATMEndFontChange",
        "ATMEnumFonts",          "ATMEnumFontsA",        "ATMEnumFontsW",
        "ATMEnumMMFonts",        "ATMEnumMMFontsA",      "ATMEnumMMFontsW",
        "ATMFontAvailable",      "ATMFontAvailableA",    "ATMFontAvailableW",
        "ATMFontSelected",       "ATMFontStatus",        "ATMFontStatusA",
        "ATMFontStatusW",        "ATMForceFontChange",   "ATMGetBuildStr",
        "ATMGetBuildStrA",       "ATMGetBuildStrW",      "ATMGetFontBBox",
        "ATMGetFontInfo",        "ATMGetFontInfoA",      "ATMGetFontInfoW",
        "ATMGetFontPaths",       "ATMGetFontPathsA",     "ATMGetFontPathsW",
        "ATMGetGlyphList",       "ATMGetGlyphListA",     "ATMGetGlyphListW",
        "ATMGetMenuName",        "ATMGetMenuNameA",      "ATMGetMenuNameW",
        "ATMGetNtmFields",       "ATMGetNtmFieldsA",     "ATMGetNtmFieldsW",
        "ATMGetOutline",         "ATMGetOutlineA",       "ATMGetOutlineW",
        "ATMGetPostScriptName",  "ATMGetPostScriptNameA","ATMGetPostScriptNameW",
        "ATMGetVersionEx",       "ATMGetVersionExA",     "ATMGetVersionExW",
        "ATMInstallSubstFontA",  "ATMInstallSubstFontW", "ATMMakePFM",
        "ATMMakePFMA",           "ATMMakePFMW",          "ATMMakePSS",
        "ATMMakePSSA",           "ATMMakePSSW",          "ATMRemoveFont",
        "ATMRemoveFontA",        "ATMRemoveFontW",       "ATMRemoveSubstFontA",
        "ATMRemoveSubstFontW",   "ATMSelectEncoding",    "ATMSelectObject",
        "ATMSetFlags",           "ATMXYShowText",        "ATMXYShowTextA",
        "ATMXYShowTextW",
    };
    for (names) |sym| {
        @export(&atmNotSupported, .{ .name = sym });
    }
}

test "atmlib ATMProperlyLoaded and ATMFinish" {
    try std.testing.expectEqual(core.dllTrue(), ATMProperlyLoaded());
    try std.testing.expectEqual(@as(i32, 1), ATMFinish());
    try std.testing.expectEqual(@as(u32, 0x0004_0100), ATMGetVersion());
}
