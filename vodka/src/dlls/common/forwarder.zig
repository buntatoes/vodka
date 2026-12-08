// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch PE DLL forwarder registry & dynamic delegation helpers.
// Used by thin forwarder and version-alias Vodka PE DLLs to map public exports
// onto their canonical implementation DLLs cleanly across x86_64, i386, and aarch64.

const std = @import("std");
const abi = @import("pe_abi.zig");

pub const ForwardEntry = struct {
    export_name: []const u8,
    target_dll: []const u8,
    target_symbol: []const u8,
};

pub fn findForward(table: []const ForwardEntry, export_name: []const u8) ?ForwardEntry {
    for (table) |entry| {
        if (std.mem.eql(u8, entry.export_name, export_name)) return entry;
    }
    return null;
}

pub fn countTargets(table: []const ForwardEntry, target_dll: []const u8) usize {
    var count: usize = 0;
    for (table) |entry| {
        if (std.mem.eql(u8, entry.target_dll, target_dll)) count += 1;
    }
    return count;
}

/// Standard DllCanUnloadNow implementation for stateless forwarder/proxy DLLs.
pub fn canUnloadNow() callconv(abi.win_cc) i32 {
    return abi.S_OK;
}

/// Standard DllRegisterServer / DllUnregisterServer success implementation.
pub fn selfRegisterOk() callconv(abi.win_cc) i32 {
    return abi.S_OK;
}

test "forwarder table lookup and target count" {
    const tbl = [_]ForwardEntry{
        .{ .export_name = "SHGetFolderPathA", .target_dll = "shell32.dll", .target_symbol = "SHGetFolderPathA" },
        .{ .export_name = "SHGetFolderPathW", .target_dll = "shell32.dll", .target_symbol = "SHGetFolderPathW" },
        .{ .export_name = "LogPoseResolve", .target_dll = "grandline.dll", .target_symbol = "ThousandSunnyHeading" },
    };
    const hit = findForward(&tbl, "SHGetFolderPathW").?;
    try std.testing.expectEqualStrings("shell32.dll", hit.target_dll);
    try std.testing.expectEqual(@as(usize, 2), countTargets(&tbl, "shell32.dll"));
    try std.testing.expectEqualStrings("grandline.dll", findForward(&tbl, "LogPoseResolve").?.target_dll);
    try std.testing.expect(findForward(&tbl, "Missing") == null);
}
