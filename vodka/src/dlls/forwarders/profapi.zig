// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Windows PE profapi.dll — User Profile Folder & Type API.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

const g_profile_folders = [_][]const u8{
    "C:\\Users\\Default", // 0: User Profile
    "C:\\Users\\Default\\AppData\\Local", // 1: Local AppData
    "C:\\Users\\Default\\AppData\\Roaming", // 2: Roaming AppData
    "C:\\Users\\Default\\AppData\\Local\\Temp", // 3: Temp
    "C:\\Users\\Public", // 4: Public Profile
    "C:\\ProgramData", // 5: ProgramData
    "C:\\Users\\Default\\AppData\\LocalLow", // 6: LocalLow AppData
};

pub export fn GetBasicProfileFolderPath(
    folder_id: u32,
    _: ?[*:0]const u16,
    lp_buffer: ?[*]u16,
    cch_buffer: u32,
) callconv(abi.win_cc) i32 {
    if (folder_id >= g_profile_folders.len) return abi.E_INVALIDARG;
    const dst = lp_buffer orelse return abi.E_INVALIDARG;
    const path = g_profile_folders[folder_id];
    if (cch_buffer < path.len + 1) return @bitCast(@as(u32, 0x8007007A)); // HRESULT_FROM_WIN32(ERROR_INSUFFICIENT_BUFFER)
    for (path, 0..) |c, i| dst[i] = c;
    dst[path.len] = 0;
    return abi.S_OK;
}

pub export fn GetProfileType(dw_flags: ?*u32) callconv(abi.win_cc) abi.DllBool {
    const out = dw_flags orelse return abi.dllFalse();
    out.* = 0; // Local profile (no PT_TEMPORARY/PT_ROAMING/PT_MANDATORY flags)
    return abi.dllTrue();
}

pub export fn GetUserProfileDirectoryW(
    h_token: usize,
    lp_profile_dir: ?[*]u16,
    lpcch_size: ?*u32,
) callconv(abi.win_cc) abi.DllBool {
    if (h_token == 0) return abi.dllFalse();
    const sz = lpcch_size orelse return abi.dllFalse();
    const path = g_profile_folders[0];
    const req: u32 = @intCast(path.len + 1);
    if (lp_profile_dir == null or sz.* < req) {
        sz.* = req;
        return abi.dllFalse();
    }
    const dst = lp_profile_dir.?;
    for (path, 0..) |c, i| dst[i] = c;
    dst[path.len] = 0;
    sz.* = req;
    return abi.dllTrue();
}

test "profapi basic profile folder paths, profile type, and user profile directory" {
    var wbuf: [128]u16 = @splat(0);
    try std.testing.expectEqual(abi.S_OK, GetBasicProfileFolderPath(2, null, &wbuf, wbuf.len));
    const n = utf16.lenW(@ptrCast(&wbuf));
    try std.testing.expect(utf16.eqlUtf16IgnoreCaseAscii(wbuf[0..n], "C:\\Users\\Default\\AppData\\Roaming"));

    try std.testing.expectEqual(abi.E_INVALIDARG, GetBasicProfileFolderPath(99, null, &wbuf, wbuf.len));

    var ptype: u32 = 0xFF;
    try std.testing.expectEqual(abi.dllTrue(), GetProfileType(&ptype));
    try std.testing.expectEqual(@as(u32, 0), ptype);

    var sz: u32 = 0;
    try std.testing.expectEqual(abi.dllFalse(), GetUserProfileDirectoryW(1, null, &sz));
    try std.testing.expectEqual(@as(u32, 17), sz);
    try std.testing.expectEqual(abi.dllTrue(), GetUserProfileDirectoryW(1, &wbuf, &sz));
    const dn = utf16.lenW(@ptrCast(&wbuf));
    try std.testing.expect(utf16.eqlUtf16IgnoreCaseAscii(wbuf[0..dn], "C:\\Users\\Default"));
}
