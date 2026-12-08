// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE userenv.dll (x86_64, i386, aarch64).
// From-scratch User Profile Directories, Environment Block & Group Policy API.

const std = @import("std");
const builtin = @import("builtin");
const utf16 = @import("vodka_dll_common").utf16;
const sc = @import("sys_services_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = sc.win_cc;
const DllBool = sc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn GetUserProfileDirectoryA(_: ?*anyopaque, dst: ?[*]u8, size_inout: ?*u32) callconv(win_cc) DllBool {
    return if (sc.writeAsciiSized("C:\\Users\\Vodka", dst, size_inout)) sc.dllTrue() else sc.dllFalse();
}

pub export fn GetUserProfileDirectoryW(_: ?*anyopaque, dst: ?[*]u16, size_inout: ?*u32) callconv(win_cc) DllBool {
    return if (sc.writeUtf16SizedFromAscii("C:\\Users\\Vodka", dst, size_inout)) sc.dllTrue() else sc.dllFalse();
}

pub export fn GetProfilesDirectoryA(dst: ?[*]u8, size_inout: ?*u32) callconv(win_cc) DllBool {
    return if (sc.writeAsciiSized("C:\\Users", dst, size_inout)) sc.dllTrue() else sc.dllFalse();
}

pub export fn GetProfilesDirectoryW(dst: ?[*]u16, size_inout: ?*u32) callconv(win_cc) DllBool {
    return if (sc.writeUtf16SizedFromAscii("C:\\Users", dst, size_inout)) sc.dllTrue() else sc.dllFalse();
}

pub export fn GetAllUsersProfileDirectoryA(dst: ?[*]u8, size_inout: ?*u32) callconv(win_cc) DllBool {
    return if (sc.writeAsciiSized("C:\\ProgramData", dst, size_inout)) sc.dllTrue() else sc.dllFalse();
}

pub export fn GetAllUsersProfileDirectoryW(dst: ?[*]u16, size_inout: ?*u32) callconv(win_cc) DllBool {
    return if (sc.writeUtf16SizedFromAscii("C:\\ProgramData", dst, size_inout)) sc.dllTrue() else sc.dllFalse();
}

pub export fn GetDefaultUserProfileDirectoryA(dst: ?[*]u8, size_inout: ?*u32) callconv(win_cc) DllBool {
    return if (sc.writeAsciiSized("C:\\Users\\Default", dst, size_inout)) sc.dllTrue() else sc.dllFalse();
}

pub export fn GetDefaultUserProfileDirectoryW(dst: ?[*]u16, size_inout: ?*u32) callconv(win_cc) DllBool {
    return if (sc.writeUtf16SizedFromAscii("C:\\Users\\Default", dst, size_inout)) sc.dllTrue() else sc.dllFalse();
}

pub export fn CreateEnvironmentBlock(out_env: ?*?*anyopaque, _: ?*anyopaque, _: i32) callconv(win_cc) DllBool {
    return if (sc.userenvCreateBlock(out_env)) sc.dllTrue() else sc.dllFalse();
}

pub export fn DestroyEnvironmentBlock(env: ?*anyopaque) callconv(win_cc) DllBool {
    return if (sc.userenvDestroyBlock(env)) sc.dllTrue() else sc.dllFalse();
}

pub export fn ExpandEnvironmentStringsForUserA(_: ?*anyopaque, src: ?[*:0]const u8, dst: ?[*]u8, size: u32) callconv(win_cc) DllBool {
    return if (sc.userenvExpandA(src, dst, size)) sc.dllTrue() else sc.dllFalse();
}

pub export fn ExpandEnvironmentStringsForUserW(_: ?*anyopaque, src: ?[*:0]const u16, dst: ?[*]u16, size: u32) callconv(win_cc) DllBool {
    return if (sc.userenvExpandW(src, dst, size)) sc.dllTrue() else sc.dllFalse();
}

pub export fn GetProfileType(flags_out: ?*u32) callconv(win_cc) DllBool {
    const out = flags_out orelse return sc.dllFalse();
    out.* = 0; // Local profile
    return sc.dllTrue();
}

pub export fn LoadUserProfileA(_: ?*anyopaque, profile_info: ?*anyopaque) callconv(win_cc) DllBool {
    if (profile_info == null) return sc.dllFalse();
    return sc.dllTrue();
}

pub export fn LoadUserProfileW(_: ?*anyopaque, profile_info: ?*anyopaque) callconv(win_cc) DllBool {
    if (profile_info == null) return sc.dllFalse();
    return sc.dllTrue();
}

pub export fn UnloadUserProfile(_: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn EnterCriticalPolicySection(_: i32) callconv(win_cc) ?*anyopaque {
    return @ptrFromInt(0x504F4C01);
}

pub export fn LeaveCriticalPolicySection(section: ?*anyopaque) callconv(win_cc) DllBool {
    return if (section != null) sc.dllTrue() else sc.dllFalse();
}

pub export fn RegisterGPNotification(_: ?*anyopaque, _: i32) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn UnregisterGPNotification(_: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn GetAppliedGPOListW(_: u32, _: ?[*:0]const u16, _: ?*anyopaque, _: ?*const sc.Guid, out_list: ?*?*anyopaque) callconv(win_cc) u32 {
    if (out_list) |p| p.* = null;
    return sc.ERROR_SUCCESS;
}

pub export fn CreateAppContainerProfile(_: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?*anyopaque, _: u32, out_sid: ?*?*anyopaque) callconv(win_cc) i32 {
    if (out_sid) |p| p.* = @ptrFromInt(0x41430001);
    return sc.S_OK;
}

pub export fn DeleteAppContainerProfile(_: ?[*:0]const u16) callconv(win_cc) i32 {
    return sc.S_OK;
}

pub export fn USERENV_138(_: i32, _: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, _: i32, _: ?[*:0]const u8, _: i32, _: i32, _: ?[*:0]const u8, _: ?[*:0]const u8, _: i32) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

test "userenv profile directories and environment block" {
    var sz: u32 = 0;
    try std.testing.expectEqual(sc.dllFalse(), GetUserProfileDirectoryA(null, null, &sz));
    try std.testing.expect(sz > 0);
    var buf: [64]u8 = undefined;
    sz = 64;
    try std.testing.expectEqual(sc.dllTrue(), GetUserProfileDirectoryA(null, &buf, &sz));
    try std.testing.expectEqualStrings("C:\\Users\\Vodka", buf[0 .. sz - 1]);

    var pbuf: [64]u16 = undefined;
    var psz: u32 = 64;
    try std.testing.expectEqual(sc.dllTrue(), GetProfilesDirectoryW(&pbuf, &psz));
    try std.testing.expect(utf16.eqlUtf16IgnoreCaseAscii(pbuf[0 .. psz - 1], "C:\\Users"));

    var env: ?*anyopaque = null;
    try std.testing.expectEqual(sc.dllTrue(), CreateEnvironmentBlock(&env, null, 0));
    try std.testing.expect(env != null);
    try std.testing.expectEqual(sc.dllTrue(), DestroyEnvironmentBlock(env));
}
