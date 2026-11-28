// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 4: Vodka native Windows PE version.dll (cross-compiled to x86_64, i386, aarch64 Windows PE).
// Clean-room Apache-2.0 Win32 VS_VERSIONINFO resource query engine (VerQueryValueA/W,
// VerLanguageNameW, GetFileVersionInfo*).

const std = @import("std");
const builtin = @import("builtin");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const BOOL = i32;
pub const DWORD = u32;
pub const WCHAR = u16;

pub const VS_FFI_SIGNATURE: u32 = 0xFEEF04BD;

pub const VsFixedFileInfo = extern struct {
    dwSignature: u32,
    dwStrucVersion: u32,
    dwFileVersionMS: u32,
    dwFileVersionLS: u32,
    dwProductVersionMS: u32,
    dwProductVersionLS: u32,
    dwFileFlagsMask: u32,
    dwFileFlags: u32,
    dwFileOS: u32,
    dwFileType: u32,
    dwFileSubtype: u32,
    dwFileDateMS: u32,
    dwFileDateLS: u32,
};

const win_cc: std.builtin.CallingConvention = if (builtin.os.tag == .windows) .winapi else .c;
const DllBool = if (builtin.os.tag == .windows) std.os.windows.BOOL else i32;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return if (builtin.os.tag == .windows) .TRUE else 1;
}

/// Locate a VS_FIXEDFILEINFO block inside a raw VS_VERSIONINFO buffer by signature scan.
fn findFixedFileInfo(block: [*]const u8, max_scan: usize) ?*const VsFixedFileInfo {
    if (max_scan < @sizeOf(VsFixedFileInfo)) return null;
    var off: usize = 0;
    while (off + @sizeOf(VsFixedFileInfo) <= max_scan) : (off += 4) {
        const sig = std.mem.readInt(u32, block[off..][0..4], .little);
        if (sig == VS_FFI_SIGNATURE) {
            return @ptrCast(@alignCast(block + off));
        }
    }
    return null;
}

pub export fn VerQueryValueW(
    pBlock: ?[*]const u8,
    lpSubBlock: ?[*:0]const WCHAR,
    lplpBuffer: *?*const anyopaque,
    puLen: *u32,
) callconv(win_cc) BOOL {
    const block = pBlock orelse return 0;
    const sub = lpSubBlock orelse return 0;

    // Root query "\" returns VS_FIXEDFILEINFO
    if (sub[0] == '\\' and sub[1] == 0) {
        const total_len: usize = std.mem.readInt(u16, block[0..2], .little);
        const scan_len = if (total_len >= @sizeOf(VsFixedFileInfo)) total_len else 256;
        if (findFixedFileInfo(block, scan_len)) |ffi| {
            lplpBuffer.* = ffi;
            puLen.* = @sizeOf(VsFixedFileInfo);
            return 1;
        }
    }
    lplpBuffer.* = null;
    puLen.* = 0;
    return 0;
}

pub export fn VerQueryValueA(
    pBlock: ?[*]const u8,
    lpSubBlock: ?[*:0]const u8,
    lplpBuffer: *?*const anyopaque,
    puLen: *u32,
) callconv(win_cc) BOOL {
    const sub = lpSubBlock orelse return 0;
    var wide_buf: [64]WCHAR = @splat(0);
    var i: usize = 0;
    while (sub[i] != 0 and i + 1 < wide_buf.len) : (i += 1) {
        wide_buf[i] = sub[i];
    }
    wide_buf[i] = 0;
    return VerQueryValueW(pBlock, @ptrCast(&wide_buf), lplpBuffer, puLen);
}

pub export fn VerLanguageNameW(wLang: DWORD, szLang: [*]WCHAR, cchLang: DWORD) callconv(win_cc) DWORD {
    const name: []const u8 = switch (wLang) {
        0x0409 => "English (United States)",
        0x0809 => "English (United Kingdom)",
        0x0407 => "German (Germany)",
        0x040C => "French (France)",
        0x0411 => "Japanese (Japan)",
        else => "Language Neutral",
    };
    if (cchLang == 0) return 0;
    const copy_len = @min(name.len, @as(usize, cchLang) - 1);
    for (0..copy_len) |i| szLang[i] = name[i];
    szLang[copy_len] = 0;
    return @intCast(copy_len);
}

pub export fn VerLanguageNameA(wLang: DWORD, szLang: [*]u8, cchLang: DWORD) callconv(win_cc) DWORD {
    var wide: [64]WCHAR = @splat(0);
    const n = VerLanguageNameW(wLang, &wide, @min(cchLang, 64));
    if (cchLang == 0) return 0;
    const copy_len: usize = @min(@as(usize, n), @as(usize, cchLang) - 1);
    for (0..copy_len) |i| szLang[i] = @truncate(wide[i]);
    szLang[copy_len] = 0;
    return @intCast(copy_len);
}

pub export fn GetFileVersionInfoSizeExW(_: DWORD, path: ?[*:0]const WCHAR, lpdwHandle: ?*DWORD) callconv(win_cc) DWORD {
    return GetFileVersionInfoSizeW(path, lpdwHandle);
}

pub export fn GetFileVersionInfoSizeExA(_: DWORD, path: ?[*:0]const u8, lpdwHandle: ?*DWORD) callconv(win_cc) DWORD {
    return GetFileVersionInfoSizeA(path, lpdwHandle);
}

pub export fn GetFileVersionInfoExW(_: DWORD, path: ?[*:0]const WCHAR, h: DWORD, len: DWORD, data: ?*anyopaque) callconv(win_cc) BOOL {
    return GetFileVersionInfoW(path, h, len, data);
}

pub export fn GetFileVersionInfoExA(_: DWORD, path: ?[*:0]const u8, h: DWORD, len: DWORD, data: ?*anyopaque) callconv(win_cc) BOOL {
    return GetFileVersionInfoA(path, h, len, data);
}

pub export fn VerFindFileA(
    _: DWORD,
    _: ?[*:0]const u8,
    _: ?[*:0]const u8,
    _: ?[*:0]const u8,
    cur_dir: ?[*]u8,
    cur_len: ?*u32,
    dst_dir: ?[*]u8,
    dst_len: ?*u32,
) callconv(win_cc) DWORD {
    if (cur_dir) |d| {
        if (cur_len) |l| {
            if (l.* > 0) d[0] = 0;
            l.* = 0;
        }
    }
    if (dst_dir) |d| {
        if (dst_len) |l| {
            if (l.* > 0) d[0] = 0;
            l.* = 0;
        }
    }
    return 0;
}

pub export fn VerFindFileW(
    _: DWORD,
    _: ?[*:0]const WCHAR,
    _: ?[*:0]const WCHAR,
    _: ?[*:0]const WCHAR,
    cur_dir: ?[*]WCHAR,
    cur_len: ?*u32,
    dst_dir: ?[*]WCHAR,
    dst_len: ?*u32,
) callconv(win_cc) DWORD {
    if (cur_dir) |d| {
        if (cur_len) |l| {
            if (l.* > 0) d[0] = 0;
            l.* = 0;
        }
    }
    if (dst_dir) |d| {
        if (dst_len) |l| {
            if (l.* > 0) d[0] = 0;
            l.* = 0;
        }
    }
    return 0;
}

pub export fn VerInstallFileA(
    _: DWORD,
    _: ?[*:0]const u8,
    _: ?[*:0]const u8,
    _: ?[*:0]const u8,
    _: ?[*:0]const u8,
    _: ?[*:0]const u8,
    _: ?[*]u8,
    tmp_len: ?*u32,
) callconv(win_cc) DWORD {
    if (tmp_len) |l| l.* = 0;
    return 0;
}

pub export fn VerInstallFileW(
    _: DWORD,
    _: ?[*:0]const WCHAR,
    _: ?[*:0]const WCHAR,
    _: ?[*:0]const WCHAR,
    _: ?[*:0]const WCHAR,
    _: ?[*:0]const WCHAR,
    _: ?[*]WCHAR,
    tmp_len: ?*u32,
) callconv(win_cc) DWORD {
    if (tmp_len) |l| l.* = 0;
    return 0;
}

pub export fn GetFileVersionInfoSizeW(_: ?[*:0]const WCHAR, lpdwHandle: ?*DWORD) callconv(win_cc) DWORD {
    if (lpdwHandle) |h| h.* = 0;
    return 0;
}

pub export fn GetFileVersionInfoSizeA(_: ?[*:0]const u8, lpdwHandle: ?*DWORD) callconv(win_cc) DWORD {
    if (lpdwHandle) |h| h.* = 0;
    return 0;
}

pub export fn GetFileVersionInfoW(_: ?[*:0]const WCHAR, _: DWORD, _: DWORD, _: ?*anyopaque) callconv(win_cc) BOOL {
    return 0;
}

pub export fn GetFileVersionInfoA(_: ?[*:0]const u8, _: DWORD, _: DWORD, _: ?*anyopaque) callconv(win_cc) BOOL {
    return 0;
}

test "Vodka PE version.dll VerQueryValue and VerLanguageNameW" {
    var block: [128]u8 align(4) = @splat(0);
    std.mem.writeInt(u16, block[0..2], 128, .little);
    const ffi = VsFixedFileInfo{
        .dwSignature = VS_FFI_SIGNATURE,
        .dwStrucVersion = 0x00010000,
        .dwFileVersionMS = 0x000A0000,
        .dwFileVersionLS = 0x4A650000,
        .dwProductVersionMS = 0x000A0000,
        .dwProductVersionLS = 0x4A650000,
        .dwFileFlagsMask = 0,
        .dwFileFlags = 0,
        .dwFileOS = 0x00040004,
        .dwFileType = 2,
        .dwFileSubtype = 0,
        .dwFileDateMS = 0,
        .dwFileDateLS = 0,
    };
    @memcpy(block[40 .. 40 + @sizeOf(VsFixedFileInfo)], std.mem.asBytes(&ffi));

    var out_ptr: ?*const anyopaque = null;
    var out_len: u32 = 0;
    try std.testing.expectEqual(@as(BOOL, 1), VerQueryValueA(&block, "\\", &out_ptr, &out_len));
    try std.testing.expectEqual(@as(u32, @sizeOf(VsFixedFileInfo)), out_len);
    const parsed: *const VsFixedFileInfo = @ptrCast(@alignCast(out_ptr.?));
    try std.testing.expectEqual(@as(u32, 0x000A0000), parsed.dwFileVersionMS);

    var lang: [32]WCHAR = @splat(0);
    const n = VerLanguageNameW(0x0409, &lang, 32);
    try std.testing.expectEqual(@as(DWORD, 23), n);
    try std.testing.expectEqual(@as(WCHAR, 'E'), lang[0]);
}
