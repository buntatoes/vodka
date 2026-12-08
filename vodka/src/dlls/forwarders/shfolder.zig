// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Windows PE shfolder.dll — CSIDL known folder path resolution.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;
const fwd = @import("vodka_dll_common").forwarder;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub const CSIDL_DESKTOP: i32 = 0x0000;
pub const CSIDL_PROGRAMS: i32 = 0x0002;
pub const CSIDL_PERSONAL: i32 = 0x0005;
pub const CSIDL_FAVORITES: i32 = 0x0006;
pub const CSIDL_STARTUP: i32 = 0x0007;
pub const CSIDL_STARTMENU: i32 = 0x000B;
pub const CSIDL_DESKTOPDIRECTORY: i32 = 0x0010;
pub const CSIDL_FONTS: i32 = 0x0014;
pub const CSIDL_TEMPLATES: i32 = 0x0015;
pub const CSIDL_COMMON_STARTMENU: i32 = 0x0016;
pub const CSIDL_COMMON_DESKTOPDIRECTORY: i32 = 0x0019;
pub const CSIDL_APPDATA: i32 = 0x001A;
pub const CSIDL_LOCAL_APPDATA: i32 = 0x001C;
pub const CSIDL_COMMON_APPDATA: i32 = 0x0023;
pub const CSIDL_WINDOWS: i32 = 0x0024;
pub const CSIDL_SYSTEM: i32 = 0x0025;
pub const CSIDL_PROGRAM_FILES: i32 = 0x0026;
pub const CSIDL_MYPICTURES: i32 = 0x0027;
pub const CSIDL_PROFILE: i32 = 0x0028;
pub const CSIDL_SYSTEMX86: i32 = 0x0029;
pub const CSIDL_PROGRAM_FILESX86: i32 = 0x002A;
pub const CSIDL_PROGRAM_FILES_COMMON: i32 = 0x002B;
pub const CSIDL_COMMON_DOCUMENTS: i32 = 0x002E;

pub const g_forwards = [_]fwd.ForwardEntry{
    .{ .export_name = "SHGetFolderPathA", .target_dll = "shell32.dll", .target_symbol = "SHGetFolderPathA" },
    .{ .export_name = "SHGetFolderPathW", .target_dll = "shell32.dll", .target_symbol = "SHGetFolderPathW" },
};

fn resolveCsidl(csidl: i32) ?[]const u8 {
    return switch (csidl & 0x00FF) {
        CSIDL_DESKTOP => "C:\\Users\\Default\\Desktop",
        CSIDL_PROGRAMS => "C:\\Users\\Default\\AppData\\Roaming\\Microsoft\\Windows\\Start Menu\\Programs",
        CSIDL_PERSONAL => "C:\\Users\\Default\\Documents",
        CSIDL_FAVORITES => "C:\\Users\\Default\\Favorites",
        CSIDL_STARTUP => "C:\\Users\\Default\\AppData\\Roaming\\Microsoft\\Windows\\Start Menu\\Programs\\Startup",
        CSIDL_STARTMENU => "C:\\Users\\Default\\AppData\\Roaming\\Microsoft\\Windows\\Start Menu",
        CSIDL_DESKTOPDIRECTORY => "C:\\Users\\Default\\Desktop",
        CSIDL_FONTS => "C:\\Windows\\Fonts",
        CSIDL_TEMPLATES => "C:\\Users\\Default\\AppData\\Roaming\\Microsoft\\Windows\\Templates",
        CSIDL_COMMON_STARTMENU => "C:\\ProgramData\\Microsoft\\Windows\\Start Menu",
        CSIDL_COMMON_DESKTOPDIRECTORY => "C:\\Users\\Public\\Desktop",
        CSIDL_APPDATA => "C:\\Users\\Default\\AppData\\Roaming",
        CSIDL_LOCAL_APPDATA => "C:\\Users\\Default\\AppData\\Local",
        CSIDL_COMMON_APPDATA => "C:\\ProgramData",
        CSIDL_WINDOWS => "C:\\Windows",
        CSIDL_SYSTEM => "C:\\Windows\\System32",
        CSIDL_PROGRAM_FILES => "C:\\Program Files",
        CSIDL_MYPICTURES => "C:\\Users\\Default\\Pictures",
        CSIDL_PROFILE => "C:\\Users\\Default",
        CSIDL_SYSTEMX86 => "C:\\Windows\\SysWOW64",
        CSIDL_PROGRAM_FILESX86 => "C:\\Program Files (x86)",
        CSIDL_PROGRAM_FILES_COMMON => "C:\\Program Files\\Common Files",
        CSIDL_COMMON_DOCUMENTS => "C:\\Users\\Public\\Documents",
        else => null,
    };
}

pub export fn SHGetFolderPathA(
    _: usize,
    csidl: i32,
    _: usize,
    dw_flags: u32,
    psz_path: ?[*]u8,
) callconv(abi.win_cc) i32 {
    if (dw_flags > 1) return abi.E_INVALIDARG;
    const dst = psz_path orelse return abi.E_INVALIDARG;
    const path = resolveCsidl(csidl) orelse return abi.E_INVALIDARG;
    @memcpy(dst[0..path.len], path);
    dst[path.len] = 0;
    return abi.S_OK;
}

pub export fn SHGetFolderPathW(
    _: usize,
    csidl: i32,
    _: usize,
    dw_flags: u32,
    psz_path: ?[*]u16,
) callconv(abi.win_cc) i32 {
    if (dw_flags > 1) return abi.E_INVALIDARG;
    const dst = psz_path orelse return abi.E_INVALIDARG;
    const path = resolveCsidl(csidl) orelse return abi.E_INVALIDARG;
    for (path, 0..) |ch, i| dst[i] = ch;
    dst[path.len] = 0;
    return abi.S_OK;
}

test "shfolder resolves standard CSIDL paths for ANSI and UTF-16" {
    var abuf: [260]u8 = @splat(0);
    try std.testing.expectEqual(abi.S_OK, SHGetFolderPathA(0, CSIDL_APPDATA | 0x8000, 0, 0, &abuf));
    try std.testing.expectEqualStrings("C:\\Users\\Default\\AppData\\Roaming", std.mem.sliceTo(&abuf, 0));

    try std.testing.expectEqual(abi.S_OK, SHGetFolderPathA(0, CSIDL_PROGRAM_FILESX86, 0, 0, &abuf));
    try std.testing.expectEqualStrings("C:\\Program Files (x86)", std.mem.sliceTo(&abuf, 0));

    var wbuf: [260]u16 = @splat(0);
    try std.testing.expectEqual(abi.S_OK, SHGetFolderPathW(0, CSIDL_COMMON_DOCUMENTS, 0, 0, &wbuf));
    const wlen = utf16.lenW(@ptrCast(&wbuf));
    try std.testing.expect(utf16.eqlUtf16IgnoreCaseAscii(wbuf[0..wlen], "C:\\Users\\Public\\Documents"));

    try std.testing.expectEqual(abi.E_INVALIDARG, SHGetFolderPathA(0, 0x7F, 0, 0, &abuf));
    try std.testing.expectEqual(abi.E_INVALIDARG, SHGetFolderPathW(0, CSIDL_WINDOWS, 0, 0, null));
    try std.testing.expectEqual(@as(usize, 2), fwd.countTargets(&g_forwards, "shell32.dll"));
}
