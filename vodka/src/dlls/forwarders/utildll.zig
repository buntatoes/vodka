// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch native Windows PE utildll.dll (Terminal Services Utility).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const SID_HEADER = extern struct {
    revision: u8,
    sub_authority_count: u8,
    identifier_authority: [6]u8,
    first_sub_authority: u32,
};

var g_unknown_w: [8]u16 = .{ 'U', 'n', 'k', 'n', 'o', 'w', 'n', 0 };

fn resolveWellKnownSid(pSid: ?*const anyopaque) []const u8 {
    const raw = pSid orelse return "Unknown";
    const hdr: *const SID_HEADER = @ptrCast(@alignCast(raw));
    if (hdr.revision != 1) return "Unknown";
    const auth = hdr.identifier_authority[5];
    if (auth == 1 and hdr.sub_authority_count >= 1 and hdr.first_sub_authority == 0) {
        return "Everyone";
    }
    if (auth == 5 and hdr.sub_authority_count >= 1) {
        return switch (hdr.first_sub_authority) {
            18 => "SYSTEM",
            19 => "LOCAL SERVICE",
            20 => "NETWORK SERVICE",
            32 => "BUILTIN",
            else => "User",
        };
    }
    return "User";
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn CachedGetUserFromSid(
    pSid: ?*const anyopaque,
    pUserName: ?[*]u16,
    cbUserName: ?*u32,
) callconv(abi.win_cc) void {
    const cap_ptr = cbUserName orelse return;
    const dst = pUserName orelse {
        cap_ptr.* = 0;
        return;
    };
    const name = resolveWellKnownSid(pSid);
    const max_chars = cap_ptr.* / 2;
    if (max_chars == 0) {
        cap_ptr.* = 0;
        return;
    }
    const written = utf16.asciiToUtf16Buf(name, dst[0..max_chars]);
    cap_ptr.* = @intCast((written + 1) * 2);
}

pub export fn GetUnknownString() callconv(abi.win_cc) [*:0]const u16 {
    return @ptrCast(&g_unknown_w[0]);
}

pub export fn QueryCurrentWinStation(
    pWinStationName: ?[*]u16,
    pUserName: ?[*]u16,
    pSessionId: ?*u32,
    pFlags: ?*u32,
) callconv(abi.win_cc) u32 {
    if (pWinStationName) |ws| _ = utf16.asciiToUtf16Buf("Console", ws[0..32]);
    if (pUserName) |un| _ = utf16.asciiToUtf16Buf("User", un[0..32]);
    if (pSessionId) |sid| sid.* = 1;
    if (pFlags) |fl| fl.* = 0;
    return 1;
}

pub export fn WinStationGetLanAdapterNameW(
    _: ?*anyopaque,
    _: u32,
    _: u32,
    pAdapterName: ?[*]u16,
    cchAdapterName: u32,
) callconv(abi.win_cc) u32 {
    const dst = pAdapterName orelse return abi.ERROR_INVALID_PARAMETER;
    if (cchAdapterName == 0) return abi.ERROR_INSUFFICIENT_BUFFER;
    _ = utf16.asciiToUtf16Buf("Local Area Connection", dst[0..cchAdapterName]);
    return abi.ERROR_SUCCESS;
}

test "utildll resolves well-known SIDs, current WinStation, unknown string, and LAN adapter name" {
    const sys_sid = SID_HEADER{
        .revision = 1,
        .sub_authority_count = 1,
        .identifier_authority = .{ 0, 0, 0, 0, 0, 5 },
        .first_sub_authority = 18,
    };
    var name_buf: [32]u16 = @splat(0);
    var cb: u32 = @sizeOf(@TypeOf(name_buf));
    CachedGetUserFromSid(&sys_sid, &name_buf, &cb);
    try std.testing.expectEqual(@as(u32, 14), cb);
    try std.testing.expect(utf16.eqlUtf16IgnoreCaseAscii(name_buf[0..6], "SYSTEM"));

    const unk = GetUnknownString();
    try std.testing.expect(utf16.eqlUtf16IgnoreCaseAscii(unk[0..7], "Unknown"));

    var ws_buf: [32]u16 = @splat(0);
    var user_buf: [32]u16 = @splat(0);
    var session_id: u32 = 0;
    var flags: u32 = 99;
    try std.testing.expectEqual(@as(u32, 1), QueryCurrentWinStation(&ws_buf, &user_buf, &session_id, &flags));
    try std.testing.expectEqual(@as(u32, 1), session_id);
    try std.testing.expect(utf16.eqlUtf16IgnoreCaseAscii(ws_buf[0..7], "Console"));

    var lan_buf: [32]u16 = @splat(0);
    try std.testing.expectEqual(abi.ERROR_SUCCESS, WinStationGetLanAdapterNameW(null, 0, 0, &lan_buf, 32));
    try std.testing.expect(utf16.eqlUtf16IgnoreCaseAscii(lan_buf[0..21], "Local Area Connection"));
}
