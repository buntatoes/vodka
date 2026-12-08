// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Shell Doc Object Resource DLL (shdoclc.dll) for Vodka.
// Supplies standard browser navigation, HTTP error, and shell UI resource strings.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const ResourceString = struct {
    id: u32,
    text: [*:0]const u8,
};

const g_strings = [_]ResourceString{
    .{ .id = 100, .text = "Back" },
    .{ .id = 101, .text = "Forward" },
    .{ .id = 102, .text = "Stop" },
    .{ .id = 103, .text = "Refresh" },
    .{ .id = 104, .text = "Home" },
    .{ .id = 105, .text = "Search" },
    .{ .id = 106, .text = "Favorites" },
    .{ .id = 107, .text = "History" },
    .{ .id = 108, .text = "Print" },
    .{ .id = 109, .text = "Properties" },
    .{ .id = 110, .text = "Save Target As..." },
    .{ .id = 111, .text = "Copy Shortcut" },
    .{ .id = 112, .text = "View Source" },
    .{ .id = 113, .text = "Open in New Window" },
    .{ .id = 200, .text = "Done" },
    .{ .id = 201, .text = "Opening page..." },
    .{ .id = 202, .text = "Navigation to the webpage was canceled." },
    .{ .id = 203, .text = "The page cannot be displayed." },
    .{ .id = 400, .text = "HTTP 400 - Bad Request" },
    .{ .id = 403, .text = "HTTP 403 - Forbidden" },
    .{ .id = 404, .text = "HTTP 404 - File not found" },
    .{ .id = 500, .text = "HTTP 500 - Internal Server Error" },
    .{ .id = 503, .text = "HTTP 503 - Service Unavailable" },
    .{ .id = 600, .text = "Security Alert: Certificate verification failed." },
    .{ .id = 601, .text = "File Download - Security Warning" },
    .{ .id = 602, .text = "Document Properties" },
};

const g_empty: [*:0]const u8 = "";

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn VodkaShdoclcString(id: u32) callconv(abi.win_cc) [*:0]const u8 {
    for (g_strings) |entry| {
        if (entry.id == id) return entry.text;
    }
    return g_empty;
}

pub export fn VodkaShdoclcStringCount() callconv(abi.win_cc) u32 {
    return g_strings.len;
}

test "shdoclc browser and shell resource string lookup" {
    try std.testing.expect(VodkaShdoclcStringCount() >= 20);
    try std.testing.expectEqualStrings("Back", std.mem.span(VodkaShdoclcString(100)));
    try std.testing.expectEqualStrings("Refresh", std.mem.span(VodkaShdoclcString(103)));
    try std.testing.expectEqualStrings("HTTP 404 - File not found", std.mem.span(VodkaShdoclcString(404)));
    try std.testing.expectEqualStrings("", std.mem.span(VodkaShdoclcString(99999)));
}
