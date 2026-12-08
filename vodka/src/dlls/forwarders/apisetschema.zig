// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Windows PE apisetschema.dll — API-Set v6 host resolution engine.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub const UnicodeString = extern struct {
    length: u16,
    maximum_length: u16,
    buffer: ?[*]const u16,
};

const ApiSetRule = struct {
    prefix: []const u8,
    host_w: []const u16,
};

fn comptimeUtf16(comptime s: []const u8) []const u16 {
    comptime {
        var out: [s.len]u16 = undefined;
        for (s, 0..) |c, i| out[i] = c;
        const final = out;
        return &final;
    }
}

const g_rules = [_]ApiSetRule{
    .{ .prefix = "api-ms-win-core-", .host_w = comptimeUtf16("kernelbase.dll") },
    .{ .prefix = "api-ms-win-crt-", .host_w = comptimeUtf16("ucrtbase.dll") },
    .{ .prefix = "api-ms-win-security-", .host_w = comptimeUtf16("advapi32.dll") },
    .{ .prefix = "api-ms-win-ntuser-", .host_w = comptimeUtf16("user32.dll") },
    .{ .prefix = "api-ms-win-gdi-", .host_w = comptimeUtf16("gdi32.dll") },
    .{ .prefix = "api-ms-win-service-", .host_w = comptimeUtf16("sechost.dll") },
    .{ .prefix = "api-ms-win-eventing-", .host_w = comptimeUtf16("sechost.dll") },
    .{ .prefix = "api-ms-win-shcore-", .host_w = comptimeUtf16("shcore.dll") },
    .{ .prefix = "api-ms-win-shell-", .host_w = comptimeUtf16("shell32.dll") },
    .{ .prefix = "api-ms-win-com-", .host_w = comptimeUtf16("combase.dll") },
    .{ .prefix = "api-ms-win-ole-", .host_w = comptimeUtf16("ole32.dll") },
    .{ .prefix = "api-ms-win-downlevel-kernel32-", .host_w = comptimeUtf16("kernel32.dll") },
    .{ .prefix = "api-ms-win-downlevel-advapi32-", .host_w = comptimeUtf16("advapi32.dll") },
    .{ .prefix = "api-ms-win-downlevel-user32-", .host_w = comptimeUtf16("user32.dll") },
    .{ .prefix = "api-ms-win-downlevel-ole32-", .host_w = comptimeUtf16("ole32.dll") },
    .{ .prefix = "api-ms-win-downlevel-shlwapi-", .host_w = comptimeUtf16("shlwapi.dll") },
    .{ .prefix = "api-ms-win-downlevel-version-", .host_w = comptimeUtf16("version.dll") },
    .{ .prefix = "ext-ms-win-ntuser-", .host_w = comptimeUtf16("user32.dll") },
    .{ .prefix = "ext-ms-win-gdi-", .host_w = comptimeUtf16("gdi32.dll") },
    .{ .prefix = "ext-ms-win-kernel32-", .host_w = comptimeUtf16("kernel32.dll") },
    .{ .prefix = "ext-ms-win-advapi32-", .host_w = comptimeUtf16("advapi32.dll") },
};

fn startsWithIgnoreCaseUtf16(haystack: []const u16, prefix_ascii: []const u8) bool {
    if (haystack.len < prefix_ascii.len) return false;
    return utf16.eqlUtf16IgnoreCaseAscii(haystack[0..prefix_ascii.len], prefix_ascii);
}

fn lookupHost(name_w: []const u16) ?[]const u16 {
    if (name_w.len == 0) return null;
    for (g_rules) |rule| {
        if (startsWithIgnoreCaseUtf16(name_w, rule.prefix)) {
            return rule.host_w;
        }
    }
    return null;
}

pub export fn ApiSetResolveToHost(
    _: ?*const anyopaque,
    api_to_resolve: ?*const UnicodeString,
    _: ?*const UnicodeString,
    resolved: ?*u8,
    host_binary: ?*UnicodeString,
) callconv(abi.win_cc) i32 {
    const req = api_to_resolve orelse return abi.STATUS_INVALID_PARAMETER;
    const out_resolved = resolved orelse return abi.STATUS_INVALID_PARAMETER;
    const out_host = host_binary orelse return abi.STATUS_INVALID_PARAMETER;

    out_resolved.* = 0;
    out_host.* = .{ .length = 0, .maximum_length = 0, .buffer = null };

    const buf = req.buffer orelse return abi.STATUS_INVALID_PARAMETER;
    const char_len: usize = @as(usize, req.length) / 2;
    if (char_len == 0) return abi.STATUS_INVALID_PARAMETER;

    if (lookupHost(buf[0..char_len])) |host_w| {
        const byte_len: u16 = @intCast(host_w.len * 2);
        out_resolved.* = 1;
        out_host.* = .{
            .length = byte_len,
            .maximum_length = byte_len,
            .buffer = host_w.ptr,
        };
    }
    return abi.STATUS_SUCCESS;
}

pub export fn ApiSetQueryApiSetPresence(
    namespace_name: ?*const UnicodeString,
    present: ?*u8,
) callconv(abi.win_cc) i32 {
    const req = namespace_name orelse return abi.STATUS_INVALID_PARAMETER;
    const out_present = present orelse return abi.STATUS_INVALID_PARAMETER;

    out_present.* = 0;
    const buf = req.buffer orelse return abi.STATUS_INVALID_PARAMETER;
    const char_len: usize = @as(usize, req.length) / 2;
    if (char_len == 0) return abi.STATUS_INVALID_PARAMETER;

    if (lookupHost(buf[0..char_len]) != null) {
        out_present.* = 1;
    }
    return abi.STATUS_SUCCESS;
}

pub export fn VodkaApiSetCount() callconv(abi.win_cc) u32 {
    return @intCast(g_rules.len);
}

test "apisetschema resolves core, crt, security, ntuser, gdi prefixes" {
    try std.testing.expect(VodkaApiSetCount() >= 5);

    const cases = [_]struct { api: []const u8, expected: []const u8 }{
        .{ .api = "api-ms-win-core-file-l1-2-0.dll", .expected = "kernelbase.dll" },
        .{ .api = "API-MS-WIN-CRT-RUNTIME-L1-1-0.DLL", .expected = "ucrtbase.dll" },
        .{ .api = "api-ms-win-security-base-l1-1-0", .expected = "advapi32.dll" },
        .{ .api = "api-ms-win-ntuser-window-l1-1-0.dll", .expected = "user32.dll" },
        .{ .api = "api-ms-win-gdi-dc-l1-1-0.dll", .expected = "gdi32.dll" },
    };

    for (cases) |tc| {
        var wbuf: [128]u16 = @splat(0);
        const wlen = utf16.asciiToUtf16Buf(tc.api, &wbuf);
        const req = UnicodeString{
            .length = @intCast(wlen * 2),
            .maximum_length = @intCast((wlen + 1) * 2),
            .buffer = &wbuf,
        };
        var resolved: u8 = 0;
        var host = UnicodeString{ .length = 0, .maximum_length = 0, .buffer = null };
        try std.testing.expectEqual(abi.STATUS_SUCCESS, ApiSetResolveToHost(null, &req, null, &resolved, &host));
        try std.testing.expectEqual(@as(u8, 1), resolved);
        try std.testing.expect(host.buffer != null);
        const host_slice = host.buffer.?[0 .. host.length / 2];
        try std.testing.expect(utf16.eqlUtf16IgnoreCaseAscii(host_slice, tc.expected));

        var present: u8 = 0;
        try std.testing.expectEqual(abi.STATUS_SUCCESS, ApiSetQueryApiSetPresence(&req, &present));
        try std.testing.expectEqual(@as(u8, 1), present);
    }

    var unknown_w: [32]u16 = @splat(0);
    const ulen = utf16.asciiToUtf16Buf("custom-app-lib.dll", &unknown_w);
    const ureq = UnicodeString{ .length = @intCast(ulen * 2), .maximum_length = @intCast(ulen * 2), .buffer = &unknown_w };
    var present: u8 = 1;
    try std.testing.expectEqual(abi.STATUS_SUCCESS, ApiSetQueryApiSetPresence(&ureq, &present));
    try std.testing.expectEqual(@as(u8, 0), present);
}
