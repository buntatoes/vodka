// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Unified from-scratch Vodka Shell, Common Controls, Common Dialogs, RichEdit,
// MSI, Cabinet, SetupAPI, CfgMgr32, DbgHelp, ImageHlp & WER core engine.
// Portable across x86_64-windows-gnu, x86-windows-gnu, aarch64-windows-gnu,
// and host `zig test` with zero libc dependencies, zero OS syscalls,
// zero 64-bit atomics, and zero `pub export fn` symbols.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const utf16 = common.utf16;
const com_base = common.com_base;

pub const win_cc = abi.win_cc;
pub const DllBool = abi.DllBool;
pub const dllTrue = abi.dllTrue;
pub const dllFalse = abi.dllFalse;
pub const Guid = abi.Guid;

pub const S_OK: i32 = abi.S_OK;
pub const S_FALSE: i32 = abi.S_FALSE;
pub const E_NOTIMPL: i32 = abi.E_NOTIMPL;
pub const E_NOINTERFACE: i32 = abi.E_NOINTERFACE;
pub const E_POINTER: i32 = abi.E_POINTER;
pub const E_ABORT: i32 = abi.E_ABORT;
pub const E_FAIL: i32 = abi.E_FAIL;
pub const E_UNEXPECTED: i32 = abi.E_UNEXPECTED;
pub const E_ACCESSDENIED: i32 = abi.E_ACCESSDENIED;
pub const E_HANDLE: i32 = abi.E_HANDLE;
pub const E_OUTOFMEMORY: i32 = abi.E_OUTOFMEMORY;
pub const E_INVALIDARG: i32 = abi.E_INVALIDARG;
pub const HRESULT_FROM_WIN32_ERROR_FILE_NOT_FOUND: i32 = @bitCast(@as(u32, 0x80070002));
pub const HRESULT_FROM_WIN32_ERROR_INSUFFICIENT_BUFFER: i32 = @bitCast(@as(u32, 0x8007007A));
pub const HRESULT_FROM_WIN32_ERROR_NOT_FOUND: i32 = @bitCast(@as(u32, 0x80070490));

pub const ERROR_SUCCESS: u32 = 0;
pub const ERROR_FILE_NOT_FOUND: u32 = 2;
pub const ERROR_PATH_NOT_FOUND: u32 = 3;
pub const ERROR_INVALID_HANDLE: u32 = 6;
pub const ERROR_NOT_ENOUGH_MEMORY: u32 = 8;
pub const ERROR_INVALID_DATA: u32 = 13;
pub const ERROR_OUTOFMEMORY: u32 = 14;
pub const ERROR_INVALID_PARAMETER: u32 = 87;
pub const ERROR_CALL_NOT_IMPLEMENTED: u32 = 120;
pub const ERROR_INSUFFICIENT_BUFFER: u32 = 122;
pub const ERROR_MORE_DATA: u32 = 234;
pub const ERROR_NO_MORE_ITEMS: u32 = 259;
pub const ERROR_FUNCTION_FAILED: u32 = 1627;
pub const ERROR_BAD_QUERY_SYNTAX: u32 = 1615;
pub const ERROR_UNKNOWN_PRODUCT: u32 = 1605;

// ============================================================================
// 1. 32-bit Atomic SpinLock (i386-windows-gnu safe) & String Helpers
// ============================================================================

pub const SpinLock = struct {
    state: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),

    pub fn lock(self: *SpinLock) void {
        while (self.state.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
            std.atomic.spinLoopHint();
        }
    }

    pub fn unlock(self: *SpinLock) void {
        self.state.store(0, .release);
    }
};

pub fn toLowerA(c: u8) u8 {
    return if (c >= 'A' and c <= 'Z') c + 32 else c;
}

pub fn toLowerW(c: u16) u16 {
    return if (c >= 'A' and c <= 'Z') c + 32 else c;
}

pub fn toUpperA(c: u8) u8 {
    return if (c >= 'a' and c <= 'z') c - 32 else c;
}

pub fn isAlphaA(c: u8) bool {
    return (c >= 'A' and c <= 'Z') or (c >= 'a' and c <= 'z');
}

pub fn isAlphaW(c: u16) bool {
    return (c >= 'A' and c <= 'Z') or (c >= 'a' and c <= 'z');
}

pub fn isDigitA(c: u8) bool {
    return c >= '0' and c <= '9';
}

pub fn isDigitW(c: u16) bool {
    return c >= '0' and c <= '9';
}

pub fn isHexA(c: u8) ?u8 {
    if (c >= '0' and c <= '9') return c - '0';
    if (c >= 'a' and c <= 'f') return c - 'a' + 10;
    if (c >= 'A' and c <= 'F') return c - 'A' + 10;
    return null;
}

pub fn isHexW(c: u16) ?u8 {
    if (c < 128) return isHexA(@truncate(c));
    return null;
}

pub fn copyStrA(dst: [*]u8, dst_cap: usize, src: []const u8) usize {
    if (dst_cap == 0) return 0;
    const n = @min(src.len, dst_cap - 1);
    @memcpy(dst[0..n], src[0..n]);
    dst[n] = 0;
    return n;
}

pub fn copyAsciiToW(dst: [*]u16, dst_cap: usize, src: []const u8) usize {
    if (dst_cap == 0) return 0;
    const n = @min(src.len, dst_cap - 1);
    for (0..n) |i| dst[i] = src[i];
    dst[n] = 0;
    return n;
}

pub fn copyStrW(dst: [*]u16, dst_cap: usize, src: []const u16) usize {
    if (dst_cap == 0) return 0;
    const n = @min(src.len, dst_cap - 1);
    @memcpy(dst[0..n], src[0..n]);
    dst[n] = 0;
    return n;
}

pub fn wToAsciiSlice(src: []const u16, out: []u8) []const u8 {
    const n = @min(src.len, out.len);
    for (0..n) |i| {
        out[i] = if (src[i] < 0x80) @truncate(src[i]) else '?';
    }
    return out[0..n];
}

pub fn sliceFromZ(ptr: ?[*:0]const u8) []const u8 {
    const p = ptr orelse return "";
    return p[0..utf16.lenA(p)];
}

pub fn sliceFromZW(ptr: ?[*:0]const u16) []const u16 {
    const p = ptr orelse return &.{};
    return p[0..utf16.lenW(p)];
}

pub fn eqlIgnoreCaseA(a: []const u8, b: []const u8) bool {
    return utf16.eqlAsciiIgnoreCase(a, b);
}

pub fn eqlIgnoreCaseW(a: []const u16, b: []const u16) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        if (toLowerW(ca) != toLowerW(cb)) return false;
    }
    return true;
}

pub fn startsWithIgnoreCaseA(haystack: []const u8, prefix: []const u8) bool {
    if (haystack.len < prefix.len) return false;
    return eqlIgnoreCaseA(haystack[0..prefix.len], prefix);
}

pub fn endsWithIgnoreCaseA(haystack: []const u8, suffix: []const u8) bool {
    if (haystack.len < suffix.len) return false;
    return eqlIgnoreCaseA(haystack[haystack.len - suffix.len ..], suffix);
}

// ============================================================================
// 2. Shell32 & ShCore: Known Folders, CSIDL, PIDL, CommandLineToArgvW,
//    Virtual FS Directories, Tray Icons, DragDrop, Shell COM, DPI
// ============================================================================

pub const FOLDERID_Profile = Guid{ .data1 = 0x5E6C858F, .data2 = 0x0E22, .data3 = 0x4760, .data4 = .{ 0x9A, 0xFE, 0xEA, 0x33, 0x17, 0xB6, 0x71, 0x73 } };
pub const FOLDERID_Documents = Guid{ .data1 = 0xFDD39AD0, .data2 = 0x238F, .data3 = 0x46AF, .data4 = .{ 0xAD, 0xB4, 0x6C, 0x85, 0x48, 0x03, 0x69, 0xC7 } };
pub const FOLDERID_Desktop = Guid{ .data1 = 0xB4BFCC3A, .data2 = 0xDB2C, .data3 = 0x424C, .data4 = .{ 0xB0, 0x29, 0x7F, 0xE9, 0x9A, 0x87, 0xC6, 0x41 } };
pub const FOLDERID_LocalAppData = Guid{ .data1 = 0xF1B32785, .data2 = 0x6FBA, .data3 = 0x4FCF, .data4 = .{ 0x9D, 0x55, 0x7B, 0x8E, 0x7F, 0x15, 0x70, 0x91 } };
pub const FOLDERID_LocalAppDataLow = Guid{ .data1 = 0xA520A1A4, .data2 = 0x1780, .data3 = 0x4FF6, .data4 = .{ 0xBD, 0x18, 0x16, 0x73, 0x43, 0xC5, 0xAF, 0x16 } };
pub const FOLDERID_RoamingAppData = Guid{ .data1 = 0x3EB685DB, .data2 = 0x65F9, .data3 = 0x4CF6, .data4 = .{ 0xA0, 0x3A, 0xE3, 0xEF, 0x65, 0x72, 0x9F, 0x3D } };
pub const FOLDERID_ProgramFiles = Guid{ .data1 = 0x905E63B6, .data2 = 0xC1BF, .data3 = 0x494E, .data4 = .{ 0xB2, 0x9C, 0x65, 0xB7, 0x32, 0xD3, 0xD2, 0x1A } };
pub const FOLDERID_ProgramFilesX86 = Guid{ .data1 = 0x7C5A40EF, .data2 = 0xA0FB, .data3 = 0x4BFC, .data4 = .{ 0x87, 0x4A, 0xC0, 0xF2, 0xE0, 0xB9, 0xFA, 0x8E } };
pub const FOLDERID_ProgramFilesCommon = Guid{ .data1 = 0xF7F1ED05, .data2 = 0x9F6D, .data3 = 0x47A2, .data4 = .{ 0xAA, 0xAE, 0x29, 0xD3, 0x17, 0xC6, 0xF0, 0x66 } };
pub const FOLDERID_ProgramData = Guid{ .data1 = 0x62AB5D82, .data2 = 0xFDC1, .data3 = 0x4DC3, .data4 = .{ 0xA9, 0xDD, 0x07, 0x0D, 0x1D, 0x49, 0x5D, 0x97 } };
pub const FOLDERID_System = Guid{ .data1 = 0x1AC14E77, .data2 = 0x02E7, .data3 = 0x4E5D, .data4 = .{ 0xB7, 0x44, 0x2E, 0xB1, 0xAE, 0x51, 0x98, 0xB7 } };
pub const FOLDERID_SystemX86 = Guid{ .data1 = 0xD65231B0, .data2 = 0xB2F1, .data3 = 0x4857, .data4 = .{ 0xA4, 0xCE, 0xA8, 0xE7, 0xC6, 0xEA, 0x7D, 0x27 } };
pub const FOLDERID_Windows = Guid{ .data1 = 0xF38BF404, .data2 = 0x1D43, .data3 = 0x42F2, .data4 = .{ 0x93, 0x05, 0x67, 0xDE, 0x0B, 0x28, 0xFC, 0x23 } };
pub const FOLDERID_SavedGames = Guid{ .data1 = 0x4C5C32FF, .data2 = 0xBB9D, .data3 = 0x43B0, .data4 = .{ 0xB5, 0xB4, 0x2D, 0x72, 0xE5, 0x4E, 0xAA, 0xA4 } };
pub const FOLDERID_Downloads = Guid{ .data1 = 0x374DE290, .data2 = 0x123F, .data3 = 0x4565, .data4 = .{ 0x91, 0x64, 0x39, 0xC4, 0x92, 0x5E, 0x46, 0x7B } };
pub const FOLDERID_Music = Guid{ .data1 = 0x4BD8D571, .data2 = 0x6D19, .data3 = 0x48D3, .data4 = .{ 0xBE, 0x97, 0x42, 0x22, 0x20, 0x08, 0x0E, 0x43 } };
pub const FOLDERID_Pictures = Guid{ .data1 = 0x33E28130, .data2 = 0x4E1E, .data3 = 0x4676, .data4 = .{ 0x83, 0x5A, 0x98, 0x39, 0x5C, 0x3B, 0xC3, 0xBB } };
pub const FOLDERID_Videos = Guid{ .data1 = 0x18989B1D, .data2 = 0x99B5, .data3 = 0x455B, .data4 = .{ 0x84, 0x1C, 0xAB, 0x7C, 0x74, 0xE4, 0xDD, 0xFC } };
pub const FOLDERID_Public = Guid{ .data1 = 0xDFDF76A2, .data2 = 0xC82A, .data3 = 0x4D63, .data4 = .{ 0x90, 0x6A, 0x56, 0x44, 0xAC, 0x45, 0x73, 0x85 } };
pub const FOLDERID_PublicDocuments = Guid{ .data1 = 0xED4824AF, .data2 = 0xDCE4, .data3 = 0x45A8, .data4 = .{ 0x81, 0xE2, 0xFC, 0x79, 0x65, 0x08, 0x36, 0x34 } };
pub const FOLDERID_Fonts = Guid{ .data1 = 0xFD228CB7, .data2 = 0xAE11, .data3 = 0x4AE3, .data4 = .{ 0x86, 0x4C, 0x16, 0xF3, 0x91, 0x0A, 0xB8, 0xFE } };
pub const FOLDERID_Temp = Guid{ .data1 = 0xA52BBA46, .data2 = 0xE9E1, .data3 = 0x435F, .data4 = .{ 0xB3, 0xD9, 0x28, 0xDA, 0xA6, 0x48, 0xC0, 0xF6 } };

pub const KnownFolderEntry = struct {
    id: Guid,
    path: []const u8,
};

pub const known_folders = [_]KnownFolderEntry{
    .{ .id = FOLDERID_Profile, .path = "C:\\Users\\Vodka" },
    .{ .id = FOLDERID_Documents, .path = "C:\\Users\\Vodka\\Documents" },
    .{ .id = FOLDERID_Desktop, .path = "C:\\Users\\Vodka\\Desktop" },
    .{ .id = FOLDERID_LocalAppData, .path = "C:\\Users\\Vodka\\AppData\\Local" },
    .{ .id = FOLDERID_LocalAppDataLow, .path = "C:\\Users\\Vodka\\AppData\\LocalLow" },
    .{ .id = FOLDERID_RoamingAppData, .path = "C:\\Users\\Vodka\\AppData\\Roaming" },
    .{ .id = FOLDERID_ProgramFiles, .path = "C:\\Program Files" },
    .{ .id = FOLDERID_ProgramFilesX86, .path = "C:\\Program Files (x86)" },
    .{ .id = FOLDERID_ProgramFilesCommon, .path = "C:\\Program Files\\Common Files" },
    .{ .id = FOLDERID_ProgramData, .path = "C:\\ProgramData" },
    .{ .id = FOLDERID_System, .path = "C:\\Windows\\System32" },
    .{ .id = FOLDERID_SystemX86, .path = "C:\\Windows\\SysWOW64" },
    .{ .id = FOLDERID_Windows, .path = "C:\\Windows" },
    .{ .id = FOLDERID_SavedGames, .path = "C:\\Users\\Vodka\\Saved Games" },
    .{ .id = FOLDERID_Downloads, .path = "C:\\Users\\Vodka\\Downloads" },
    .{ .id = FOLDERID_Music, .path = "C:\\Users\\Vodka\\Music" },
    .{ .id = FOLDERID_Pictures, .path = "C:\\Users\\Vodka\\Pictures" },
    .{ .id = FOLDERID_Videos, .path = "C:\\Users\\Vodka\\Videos" },
    .{ .id = FOLDERID_Public, .path = "C:\\Users\\Public" },
    .{ .id = FOLDERID_PublicDocuments, .path = "C:\\Users\\Public\\Documents" },
    .{ .id = FOLDERID_Fonts, .path = "C:\\Windows\\Fonts" },
    .{ .id = FOLDERID_Temp, .path = "C:\\Users\\Vodka\\AppData\\Local\\Temp" },
};

pub fn lookupKnownFolder(rfid: *const Guid) ?[]const u8 {
    for (known_folders) |entry| {
        if (entry.id.eql(rfid.*)) return entry.path;
    }
    return null;
}

pub fn lookupCsidlPath(csidl_raw: i32) ?[]const u8 {
    const csidl = @as(u32, @bitCast(csidl_raw)) & 0x00FF;
    return switch (csidl) {
        0x0000 => "C:\\Users\\Vodka\\Desktop", // CSIDL_DESKTOP
        0x0002 => "C:\\Users\\Vodka\\AppData\\Roaming\\Microsoft\\Windows\\Start Menu\\Programs", // CSIDL_PROGRAMS
        0x0005 => "C:\\Users\\Vodka\\Documents", // CSIDL_PERSONAL / MYDOCUMENTS
        0x0006 => "C:\\Users\\Vodka\\Favorites", // CSIDL_FAVORITES
        0x0007 => "C:\\Users\\Vodka\\AppData\\Roaming\\Microsoft\\Windows\\Start Menu\\Programs\\Startup", // CSIDL_STARTUP
        0x0008 => "C:\\Users\\Vodka\\AppData\\Roaming\\Microsoft\\Windows\\Recent", // CSIDL_RECENT
        0x0009 => "C:\\Users\\Vodka\\AppData\\Roaming\\Microsoft\\Windows\\SendTo", // CSIDL_SENDTO
        0x000B => "C:\\Users\\Vodka\\AppData\\Roaming\\Microsoft\\Windows\\Start Menu", // CSIDL_STARTMENU
        0x000D => "C:\\Users\\Vodka\\Music", // CSIDL_MYMUSIC
        0x000E => "C:\\Users\\Vodka\\Videos", // CSIDL_MYVIDEO
        0x0010 => "C:\\Users\\Vodka\\Desktop", // CSIDL_DESKTOPDIRECTORY
        0x0014 => "C:\\Windows\\Fonts", // CSIDL_FONTS
        0x0015 => "C:\\Users\\Vodka\\AppData\\Roaming\\Microsoft\\Windows\\Templates", // CSIDL_TEMPLATES
        0x0016 => "C:\\ProgramData\\Microsoft\\Windows\\Start Menu", // CSIDL_COMMON_STARTMENU
        0x0017 => "C:\\ProgramData\\Microsoft\\Windows\\Start Menu\\Programs", // CSIDL_COMMON_PROGRAMS
        0x0018 => "C:\\ProgramData\\Microsoft\\Windows\\Start Menu\\Programs\\Startup", // CSIDL_COMMON_STARTUP
        0x0019 => "C:\\Users\\Public\\Desktop", // CSIDL_COMMON_DESKTOPDIRECTORY
        0x001A => "C:\\Users\\Vodka\\AppData\\Roaming", // CSIDL_APPDATA
        0x001C => "C:\\Users\\Vodka\\AppData\\Local", // CSIDL_LOCAL_APPDATA
        0x0020 => "C:\\Users\\Vodka\\AppData\\Local\\Microsoft\\Windows\\INetCache", // CSIDL_INTERNET_CACHE
        0x0021 => "C:\\Users\\Vodka\\AppData\\Local\\Microsoft\\Windows\\INetCookies", // CSIDL_COOKIES
        0x0022 => "C:\\Users\\Vodka\\AppData\\Local\\Microsoft\\Windows\\History", // CSIDL_HISTORY
        0x0023 => "C:\\ProgramData", // CSIDL_COMMON_APPDATA
        0x0024 => "C:\\Windows", // CSIDL_WINDOWS
        0x0025 => "C:\\Windows\\System32", // CSIDL_SYSTEM
        0x0026 => "C:\\Program Files", // CSIDL_PROGRAM_FILES
        0x0027 => "C:\\Users\\Vodka\\Pictures", // CSIDL_MYPICTURES
        0x0028 => "C:\\Users\\Vodka", // CSIDL_PROFILE
        0x0029 => "C:\\Windows\\SysWOW64", // CSIDL_SYSTEMX86
        0x002A => "C:\\Program Files (x86)", // CSIDL_PROGRAM_FILESX86
        0x002B => "C:\\Program Files\\Common Files", // CSIDL_PROGRAM_FILES_COMMON
        0x002C => "C:\\Program Files (x86)\\Common Files", // CSIDL_PROGRAM_FILES_COMMONX86
        0x002E => "C:\\Users\\Public\\Documents", // CSIDL_COMMON_DOCUMENTS
        0x0035 => "C:\\Users\\Public\\Music", // CSIDL_COMMON_MUSIC
        0x0036 => "C:\\Users\\Public\\Pictures", // CSIDL_COMMON_PICTURES
        0x0037 => "C:\\Users\\Public\\Videos", // CSIDL_COMMON_VIDEO
        else => null,
    };
}

// Managed UTF-16 string allocation pool for SHGetKnownFolderPath / GetCurrentProcessExplicitAppUserModelID
const CO_STR_SLOTS = 64;
const CO_STR_LEN = 260;
var g_shell_lock = SpinLock{};
var g_co_str_pool: [CO_STR_SLOTS][CO_STR_LEN]u16 = @splat(@splat(0));
var g_co_str_next: usize = 0;

pub fn allocCoTaskStrW(ascii_str: []const u8) ?[*:0]u16 {
    g_shell_lock.lock();
    defer g_shell_lock.unlock();
    const slot = g_co_str_next % CO_STR_SLOTS;
    g_co_str_next +%= 1;
    const buf = &g_co_str_pool[slot];
    _ = copyAsciiToW(buf, CO_STR_LEN, ascii_str);
    return @ptrCast(buf);
}

pub fn allocCoTaskStrFromW(w_str: []const u16) ?[*:0]u16 {
    g_shell_lock.lock();
    defer g_shell_lock.unlock();
    const slot = g_co_str_next % CO_STR_SLOTS;
    g_co_str_next +%= 1;
    const buf = &g_co_str_pool[slot];
    _ = copyStrW(buf, CO_STR_LEN, w_str);
    return @ptrCast(buf);
}

pub fn shGetFolderPathA(csidl: i32, out_path: ?[*]u8) i32 {
    const dst = out_path orelse return E_INVALIDARG;
    const p = lookupCsidlPath(csidl) orelse return E_INVALIDARG;
    _ = copyStrA(dst, 260, p);
    return S_OK;
}

pub fn shGetFolderPathW(csidl: i32, out_path: ?[*]u16) i32 {
    const dst = out_path orelse return E_INVALIDARG;
    const p = lookupCsidlPath(csidl) orelse return E_INVALIDARG;
    _ = copyAsciiToW(dst, 260, p);
    return S_OK;
}

pub fn shGetKnownFolderPath(rfid: ?*const Guid, _: u32, _: usize, ppsz_path: ?*?[*:0]u16) i32 {
    const out = ppsz_path orelse return E_INVALIDARG;
    out.* = null;
    const id = rfid orelse return E_INVALIDARG;
    const p = lookupKnownFolder(id) orelse return HRESULT_FROM_WIN32_ERROR_FILE_NOT_FOUND;
    out.* = allocCoTaskStrW(p);
    return if (out.* != null) S_OK else E_OUTOFMEMORY;
}

// PIDL (ITEMIDLIST) engine: binary layout [u16 cb][u8 tag=0x31][ascii segment]...[u16 0]
const PIDL_SLOTS = 128;
const PIDL_MAX_BYTES = 520;
const PidlSlot = struct {
    used: bool = false,
    data: [PIDL_MAX_BYTES]u8 = @splat(0),
};
var g_pidls: [PIDL_SLOTS]PidlSlot = @splat(.{});

fn allocPidlSlot() ?[*]u8 {
    g_shell_lock.lock();
    defer g_shell_lock.unlock();
    for (&g_pidls) |*slot| {
        if (!slot.used) {
            slot.used = true;
            @memset(&slot.data, 0);
            return &slot.data;
        }
    }
    return null;
}

pub fn ilFree(pidl: ?*anyopaque) void {
    const p = pidl orelse return;
    const addr = @intFromPtr(p);
    g_shell_lock.lock();
    defer g_shell_lock.unlock();
    for (&g_pidls) |*slot| {
        if (slot.used and @intFromPtr(&slot.data) == addr) {
            slot.used = false;
            return;
        }
    }
}

pub fn ilGetSize(pidl: ?*const anyopaque) u32 {
    const p_raw = pidl orelse return 0;
    const p: [*]const u8 = @ptrCast(p_raw);
    var offset: usize = 0;
    while (offset + 2 <= PIDL_MAX_BYTES) {
        const cb = std.mem.readInt(u16, p[offset..][0..2], .little);
        if (cb == 0) return @intCast(offset + 2);
        if (cb < 2) return @intCast(offset + 2);
        offset += cb;
    }
    return @intCast(offset);
}

pub fn ilCreateFromPathSlice(path: []const u8) ?*anyopaque {
    const buf = allocPidlSlot() orelse return null;
    var offset: usize = 0;
    var start: usize = 0;
    var i: usize = 0;
    while (i <= path.len) : (i += 1) {
        const at_end = (i == path.len);
        if (at_end or path[i] == '\\' or path[i] == '/') {
            const seg = path[start..i];
            if (seg.len > 0) {
                const item_cb: usize = 2 + 1 + seg.len + 1;
                if (offset + item_cb + 2 > PIDL_MAX_BYTES) break;
                std.mem.writeInt(u16, buf[offset..][0..2], @intCast(item_cb), .little);
                buf[offset + 2] = 0x31; // SHITEMID file/folder segment tag
                @memcpy(buf[offset + 3 .. offset + 3 + seg.len], seg);
                buf[offset + 3 + seg.len] = 0;
                offset += item_cb;
            }
            start = i + 1;
        }
    }
    std.mem.writeInt(u16, buf[offset..][0..2], 0, .little);
    return @ptrCast(buf);
}

pub fn ilCreateFromPathA(path: ?[*:0]const u8) ?*anyopaque {
    return ilCreateFromPathSlice(sliceFromZ(path));
}

pub fn ilCreateFromPathW(path: ?[*:0]const u16) ?*anyopaque {
    var abuf: [260]u8 = undefined;
    const s = wToAsciiSlice(sliceFromZW(path), &abuf);
    return ilCreateFromPathSlice(s);
}

pub fn ilClone(pidl: ?*const anyopaque) ?*anyopaque {
    const p_raw = pidl orelse return null;
    const sz = ilGetSize(p_raw);
    if (sz == 0 or sz > PIDL_MAX_BYTES) return null;
    const dst = allocPidlSlot() orelse return null;
    const src: [*]const u8 = @ptrCast(p_raw);
    @memcpy(dst[0..sz], src[0..sz]);
    return @ptrCast(dst);
}

pub fn ilCombine(pidl1: ?*const anyopaque, pidl2: ?*const anyopaque) ?*anyopaque {
    if (pidl1 == null and pidl2 == null) return null;
    if (pidl1 == null) return ilClone(pidl2);
    if (pidl2 == null) return ilClone(pidl1);
    const sz1 = ilGetSize(pidl1);
    const sz2 = ilGetSize(pidl2);
    if (sz1 < 2 or sz2 < 2) return null;
    const total = (sz1 - 2) + sz2;
    if (total > PIDL_MAX_BYTES) return null;
    const dst = allocPidlSlot() orelse return null;
    const s1: [*]const u8 = @ptrCast(pidl1.?);
    const s2: [*]const u8 = @ptrCast(pidl2.?);
    @memcpy(dst[0 .. sz1 - 2], s1[0 .. sz1 - 2]);
    @memcpy(dst[sz1 - 2 .. total], s2[0..sz2]);
    return @ptrCast(dst);
}

pub fn shGetPathFromIDListSlice(pidl: ?*const anyopaque, out: []u8) ?usize {
    const p_raw = pidl orelse return null;
    const p: [*]const u8 = @ptrCast(p_raw);
    var offset: usize = 0;
    var out_len: usize = 0;
    while (offset + 2 <= PIDL_MAX_BYTES) {
        const cb = std.mem.readInt(u16, p[offset..][0..2], .little);
        if (cb == 0) break;
        if (cb < 4 or offset + cb > PIDL_MAX_BYTES) return null;
        var seg_len: usize = cb - 3;
        while (seg_len > 0 and p[offset + 3 + seg_len - 1] == 0) : (seg_len -= 1) {}
        if (out_len > 0) {
            if (out_len + 1 >= out.len) return null;
            out[out_len] = '\\';
            out_len += 1;
        }
        if (out_len + seg_len >= out.len) return null;
        @memcpy(out[out_len .. out_len + seg_len], p[offset + 3 .. offset + 3 + seg_len]);
        out_len += seg_len;
        offset += cb;
    }
    if (out_len == 0) return null;
    out[out_len] = 0;
    return out_len;
}

pub fn shGetPathFromIDListA(pidl: ?*const anyopaque, out_path: ?[*]u8) i32 {
    const dst = out_path orelse return 0;
    var tmp: [260]u8 = undefined;
    const n = shGetPathFromIDListSlice(pidl, &tmp) orelse return 0;
    _ = copyStrA(dst, 260, tmp[0..n]);
    return 1;
}

pub fn shGetPathFromIDListW(pidl: ?*const anyopaque, out_path: ?[*]u16) i32 {
    const dst = out_path orelse return 0;
    var tmp: [260]u8 = undefined;
    const n = shGetPathFromIDListSlice(pidl, &tmp) orelse return 0;
    _ = copyAsciiToW(dst, 260, tmp[0..n]);
    return 1;
}

pub fn shGetSpecialFolderLocation(csidl: i32, ppidl: ?*?*anyopaque) i32 {
    const out = ppidl orelse return E_INVALIDARG;
    out.* = null;
    const p = lookupCsidlPath(csidl) orelse return E_INVALIDARG;
    out.* = ilCreateFromPathSlice(p);
    return if (out.* != null) S_OK else E_OUTOFMEMORY;
}

// CommandLineToArgvW (Full Win32 quoting & backslash rules)
const ARGV_POOL_SLOTS = 8;
const ARGV_MAX_ARGS = 64;
const ARGV_MAX_CHARS = 2048;
const ArgvBlock = struct {
    ptrs: [ARGV_MAX_ARGS + 1]?[*:0]u16 = @splat(null),
    chars: [ARGV_MAX_CHARS]u16 = @splat(0),
};
var g_argv_pool: [ARGV_POOL_SLOTS]ArgvBlock = @splat(.{});
var g_argv_next: usize = 0;

pub fn commandLineToArgvW(cmd_line: ?[*:0]const u16, p_num_args: ?*i32) ?[*]?[*:0]u16 {
    const num_out = p_num_args orelse return null;
    num_out.* = 0;
    const src_ptr = cmd_line orelse return null;
    const src = sliceFromZW(src_ptr);

    g_shell_lock.lock();
    defer g_shell_lock.unlock();
    const blk = &g_argv_pool[g_argv_next % ARGV_POOL_SLOTS];
    g_argv_next +%= 1;
    @memset(&blk.ptrs, null);

    var argc: usize = 0;
    var out_pos: usize = 0;
    var i: usize = 0;

    if (src.len == 0) {
        // Empty command line yields single empty argv[0]
        blk.chars[0] = 0;
        blk.ptrs[0] = @ptrCast(&blk.chars[0]);
        num_out.* = 1;
        return &blk.ptrs;
    }

    // Parse argv[0]: special Win32 rules (no backslash escaping, quotes toggle)
    {
        const start_out = out_pos;
        var in_quote = false;
        while (i < src.len) : (i += 1) {
            const ch = src[i];
            if (ch == '"') {
                in_quote = !in_quote;
            } else if (!in_quote and (ch == ' ' or ch == '\t')) {
                break;
            } else {
                if (out_pos + 1 < ARGV_MAX_CHARS) {
                    blk.chars[out_pos] = ch;
                    out_pos += 1;
                }
            }
        }
        if (out_pos < ARGV_MAX_CHARS) {
            blk.chars[out_pos] = 0;
            out_pos += 1;
        }
        blk.ptrs[argc] = @ptrCast(&blk.chars[start_out]);
        argc += 1;
    }

    // Parse remaining arguments (argv[1..])
    while (i < src.len and argc < ARGV_MAX_ARGS) {
        while (i < src.len and (src[i] == ' ' or src[i] == '\t')) : (i += 1) {}
        if (i >= src.len) break;

        const start_out = out_pos;
        var in_quote = false;
        while (i < src.len) {
            const ch = src[i];
            if (!in_quote and (ch == ' ' or ch == '\t')) break;

            if (ch == '\\') {
                var bs_count: usize = 0;
                while (i < src.len and src[i] == '\\') : (i += 1) bs_count += 1;
                if (i < src.len and src[i] == '"') {
                    // 2n backslashes + " -> n backslashes + quote toggle
                    // 2n+1 backslashes + " -> n backslashes + literal "
                    const emit_bs = bs_count / 2;
                    for (0..emit_bs) |_| {
                        if (out_pos + 1 < ARGV_MAX_CHARS) {
                            blk.chars[out_pos] = '\\';
                            out_pos += 1;
                        }
                    }
                    if ((bs_count & 1) == 1) {
                        if (out_pos + 1 < ARGV_MAX_CHARS) {
                            blk.chars[out_pos] = '"';
                            out_pos += 1;
                        }
                    } else {
                        if (in_quote and i + 1 < src.len and src[i + 1] == '"') {
                            if (out_pos + 1 < ARGV_MAX_CHARS) {
                                blk.chars[out_pos] = '"';
                                out_pos += 1;
                            }
                            i += 1;
                        } else {
                            in_quote = !in_quote;
                        }
                    }
                    i += 1;
                } else {
                    for (0..bs_count) |_| {
                        if (out_pos + 1 < ARGV_MAX_CHARS) {
                            blk.chars[out_pos] = '\\';
                            out_pos += 1;
                        }
                    }
                }
            } else if (ch == '"') {
                if (in_quote and i + 1 < src.len and src[i + 1] == '"') {
                    if (out_pos + 1 < ARGV_MAX_CHARS) {
                        blk.chars[out_pos] = '"';
                        out_pos += 1;
                    }
                    i += 2;
                } else {
                    in_quote = !in_quote;
                    i += 1;
                }
            } else {
                if (out_pos + 1 < ARGV_MAX_CHARS) {
                    blk.chars[out_pos] = ch;
                    out_pos += 1;
                }
                i += 1;
            }
        }
        if (out_pos < ARGV_MAX_CHARS) {
            blk.chars[out_pos] = 0;
            out_pos += 1;
        }
        blk.ptrs[argc] = @ptrCast(&blk.chars[start_out]);
        argc += 1;
    }

    blk.ptrs[argc] = null;
    num_out.* = @intCast(argc);
    return &blk.ptrs;
}

// Virtual Directory / File Registry for SHCreateDirectoryEx, PathFileExists, PathIsDirectory, MakeSureDirectoryPathExists
const VFS_MAX_ENTRIES = 128;
const VfsEntry = struct {
    used: bool = false,
    is_dir: bool = true,
    len: usize = 0,
    path: [260]u8 = @splat(0),
};
var g_vfs_entries: [VFS_MAX_ENTRIES]VfsEntry = @splat(.{});

fn normalizePathForVfs(raw: []const u8, out: []u8) usize {
    var n: usize = 0;
    for (raw) |c| {
        if (n >= out.len) break;
        out[n] = if (c == '/') '\\' else c;
        n += 1;
    }
    while (n > 3 and out[n - 1] == '\\') : (n -= 1) {}
    return n;
}

pub fn vfsRegisterPath(path: []const u8, is_dir: bool) bool {
    var norm: [260]u8 = undefined;
    const n = normalizePathForVfs(path, &norm);
    if (n == 0) return false;
    g_shell_lock.lock();
    defer g_shell_lock.unlock();
    for (&g_vfs_entries) |*e| {
        if (e.used and e.len == n and eqlIgnoreCaseA(e.path[0..e.len], norm[0..n])) {
            e.is_dir = is_dir;
            return true;
        }
    }
    for (&g_vfs_entries) |*e| {
        if (!e.used) {
            e.used = true;
            e.is_dir = is_dir;
            e.len = n;
            @memcpy(e.path[0..n], norm[0..n]);
            return true;
        }
    }
    return false;
}

pub fn vfsExists(path: []const u8, require_dir: bool) bool {
    var norm: [260]u8 = undefined;
    const n = normalizePathForVfs(path, &norm);
    if (n == 0) return false;
    const s = norm[0..n];
    // Standard built-in Windows directories
    const builtin_dirs = [_][]const u8{
        "C:",
        "C:\\",
        "C:\\Windows",
        "C:\\Windows\\System32",
        "C:\\Windows\\SysWOW64",
        "C:\\Windows\\Fonts",
        "C:\\Windows\\Temp",
        "C:\\Program Files",
        "C:\\Program Files (x86)",
        "C:\\ProgramData",
        "C:\\Users",
        "C:\\Users\\Public",
        "C:\\Users\\Vodka",
        "C:\\Users\\Vodka\\Desktop",
        "C:\\Users\\Vodka\\Documents",
        "C:\\Users\\Vodka\\Downloads",
        "C:\\Users\\Vodka\\AppData",
        "C:\\Users\\Vodka\\AppData\\Local",
        "C:\\Users\\Vodka\\AppData\\Local\\Temp",
        "C:\\Users\\Vodka\\AppData\\Roaming",
        "C:\\Users\\Vodka\\Saved Games",
    };
    for (builtin_dirs) |bd| {
        if (eqlIgnoreCaseA(s, bd)) return true;
    }
    g_shell_lock.lock();
    defer g_shell_lock.unlock();
    for (g_vfs_entries) |e| {
        if (e.used and e.len == n and eqlIgnoreCaseA(e.path[0..e.len], s)) {
            return if (require_dir) e.is_dir else true;
        }
    }
    return false;
}

pub fn shCreateDirectoryExSlice(path: []const u8) i32 {
    if (path.len == 0) return @intCast(ERROR_INVALID_PARAMETER);
    var norm: [260]u8 = undefined;
    const n = normalizePathForVfs(path, &norm);
    if (n == 0) return @intCast(ERROR_INVALID_PARAMETER);
    // Register every parent prefix
    var i: usize = 0;
    while (i < n) : (i += 1) {
        if (norm[i] == '\\' and i > 2) {
            _ = vfsRegisterPath(norm[0..i], true);
        }
    }
    _ = vfsRegisterPath(norm[0..n], true);
    return @intCast(ERROR_SUCCESS);
}

// Tray icons (Shell_NotifyIconA/W)
const MAX_TRAY_ICONS = 64;
const TrayIcon = struct {
    used: bool = false,
    hwnd: usize = 0,
    uid: u32 = 0,
    callback_msg: u32 = 0,
    hicon: usize = 0,
    version: u32 = 0,
    tip: [128]u8 = @splat(0),
};
var g_tray_icons: [MAX_TRAY_ICONS]TrayIcon = @splat(.{});

pub const NOTIFYICONDATAA_HEAD = extern struct {
    cbSize: u32,
    hWnd: usize,
    uID: u32,
    uFlags: u32,
    uCallbackMessage: u32,
    hIcon: usize,
    szTip: [64]u8,
};

pub const NOTIFYICONDATAW_HEAD = extern struct {
    cbSize: u32,
    hWnd: usize,
    uID: u32,
    uFlags: u32,
    uCallbackMessage: u32,
    hIcon: usize,
    szTip: [64]u16,
};

pub fn shellNotifyIcon(dw_message: u32, hwnd: usize, uid: u32, flags: u32, cb_msg: u32, hicon: usize, tip: []const u8) i32 {
    g_shell_lock.lock();
    defer g_shell_lock.unlock();
    switch (dw_message) {
        0 => { // NIM_ADD
            for (&g_tray_icons) |*t| {
                if (t.used and t.hwnd == hwnd and t.uid == uid) return 0; // duplicate
            }
            for (&g_tray_icons) |*t| {
                if (!t.used) {
                    t.used = true;
                    t.hwnd = hwnd;
                    t.uid = uid;
                    t.callback_msg = if ((flags & 1) != 0) cb_msg else 0;
                    t.hicon = if ((flags & 2) != 0) hicon else 0;
                    _ = copyStrA(&t.tip, t.tip.len, tip);
                    return 1;
                }
            }
            return 0;
        },
        1 => { // NIM_MODIFY
            for (&g_tray_icons) |*t| {
                if (t.used and t.hwnd == hwnd and t.uid == uid) {
                    if ((flags & 1) != 0) t.callback_msg = cb_msg;
                    if ((flags & 2) != 0) t.hicon = hicon;
                    if ((flags & 4) != 0) _ = copyStrA(&t.tip, t.tip.len, tip);
                    return 1;
                }
            }
            return 0;
        },
        2 => { // NIM_DELETE
            for (&g_tray_icons) |*t| {
                if (t.used and t.hwnd == hwnd and t.uid == uid) {
                    t.used = false;
                    return 1;
                }
            }
            return 0;
        },
        3, 4 => return 1, // NIM_SETFOCUS, NIM_SETVERSION
        else => return 0,
    }
}

// Drag & Drop (HDROP) table
const MAX_DROPS = 16;
const MAX_DROP_FILES = 16;
const DropSlot = struct {
    used: bool = false,
    count: usize = 0,
    files: [MAX_DROP_FILES][260]u8 = @splat(@splat(0)),
};
var g_drops: [MAX_DROPS]DropSlot = @splat(.{});
var g_drag_accept_count: u32 = 0;

pub fn createDropHandle(files: []const []const u8) usize {
    g_shell_lock.lock();
    defer g_shell_lock.unlock();
    for (&g_drops, 0..) |*slot, idx| {
        if (!slot.used) {
            slot.used = true;
            slot.count = @min(files.len, MAX_DROP_FILES);
            for (0..slot.count) |i| {
                _ = copyStrA(&slot.files[i], 260, files[i]);
            }
            return 0xD000 + idx + 1;
        }
    }
    return 0;
}

pub fn dragAcceptFiles(_: usize, accept: i32) void {
    g_shell_lock.lock();
    defer g_shell_lock.unlock();
    if (accept != 0) g_drag_accept_count +%= 1;
}

pub fn dragQueryFileA(hdrop: usize, i_file: u32, lpsz_file: ?[*]u8, cch: u32) u32 {
    if (hdrop < 0xD001 or hdrop > 0xD000 + MAX_DROPS) return 0;
    g_shell_lock.lock();
    defer g_shell_lock.unlock();
    const slot = &g_drops[hdrop - 0xD001];
    if (!slot.used) return 0;
    if (i_file == 0xFFFFFFFF) return @intCast(slot.count);
    if (i_file >= slot.count) return 0;
    const s = std.mem.sliceTo(&slot.files[i_file], 0);
    if (lpsz_file == null or cch == 0) return @intCast(s.len);
    return @intCast(copyStrA(lpsz_file.?, cch, s));
}

pub fn dragQueryFileW(hdrop: usize, i_file: u32, lpsz_file: ?[*]u16, cch: u32) u32 {
    if (hdrop < 0xD001 or hdrop > 0xD000 + MAX_DROPS) return 0;
    g_shell_lock.lock();
    defer g_shell_lock.unlock();
    const slot = &g_drops[hdrop - 0xD001];
    if (!slot.used) return 0;
    if (i_file == 0xFFFFFFFF) return @intCast(slot.count);
    if (i_file >= slot.count) return 0;
    const s = std.mem.sliceTo(&slot.files[i_file], 0);
    if (lpsz_file == null or cch == 0) return @intCast(s.len);
    return @intCast(copyAsciiToW(lpsz_file.?, cch, s));
}

pub fn dragFinish(hdrop: usize) void {
    if (hdrop < 0xD001 or hdrop > 0xD000 + MAX_DROPS) return;
    g_shell_lock.lock();
    defer g_shell_lock.unlock();
    g_drops[hdrop - 0xD001].used = false;
}

// AppUserModelID & ShCore DPI Awareness
var g_app_user_model_id: [128]u16 = @splat(0);
var g_app_user_model_len: usize = 0;
var g_dpi_awareness: u32 = 0; // PROCESS_DPI_UNAWARE = 0, SYSTEM = 1, PER_MONITOR = 2
var g_monitor_dpi: u32 = 96;

pub fn setCurrentProcessExplicitAppUserModelID(app_id: ?[*:0]const u16) i32 {
    const p = app_id orelse return E_INVALIDARG;
    const s = sliceFromZW(p);
    if (s.len == 0 or s.len >= 128) return E_INVALIDARG;
    g_shell_lock.lock();
    defer g_shell_lock.unlock();
    g_app_user_model_len = copyStrW(&g_app_user_model_id, 128, s);
    return S_OK;
}

pub fn getCurrentProcessExplicitAppUserModelID(out_id: ?*?[*:0]u16) i32 {
    const out = out_id orelse return E_INVALIDARG;
    out.* = null;
    var tmp: [128]u16 = undefined;
    var n: usize = 0;
    {
        g_shell_lock.lock();
        defer g_shell_lock.unlock();
        if (g_app_user_model_len == 0) return E_FAIL;
        n = g_app_user_model_len;
        @memcpy(tmp[0..n], g_app_user_model_id[0..n]);
    }
    out.* = allocCoTaskStrFromW(tmp[0..n]);
    return if (out.* != null) S_OK else E_OUTOFMEMORY;
}

pub fn setProcessDpiAwareness(value: u32) i32 {
    if (value > 2) return E_INVALIDARG;
    g_shell_lock.lock();
    defer g_shell_lock.unlock();
    g_dpi_awareness = value;
    return S_OK;
}

pub fn getProcessDpiAwareness(_: usize, out_val: ?*u32) i32 {
    const p = out_val orelse return E_INVALIDARG;
    g_shell_lock.lock();
    defer g_shell_lock.unlock();
    p.* = g_dpi_awareness;
    return S_OK;
}

pub fn getDpiForMonitor(_: usize, dpi_type: u32, dpi_x: ?*u32, dpi_y: ?*u32) i32 {
    if (dpi_type > 2) return E_INVALIDARG;
    const x = dpi_x orelse return E_INVALIDARG;
    const y = dpi_y orelse return E_INVALIDARG;
    g_shell_lock.lock();
    const d = g_monitor_dpi;
    g_shell_lock.unlock();
    x.* = d;
    y.* = d;
    return S_OK;
}

pub fn getScaleFactorForMonitor(_: usize, p_scale: ?*u32) i32 {
    const p = p_scale orelse return E_INVALIDARG;
    g_shell_lock.lock();
    const d = g_monitor_dpi;
    g_shell_lock.unlock();
    p.* = (d * 100) / 96;
    return S_OK;
}

// Shell COM objects: IShellItem & IShellFolder
pub const IID_IShellItem = Guid{ .data1 = 0x43826D1E, .data2 = 0xE718, .data3 = 0x42EE, .data4 = .{ 0xBC, 0x55, 0xA1, 0xE2, 0x61, 0xC3, 0x7B, 0xFE } };
pub const IID_IShellFolder = Guid{ .data1 = 0x000214E6, .data2 = 0x0000, .data3 = 0x0000, .data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 } };

pub const IShellItemVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    BindToHandler: *const fn (*anyopaque, ?*anyopaque, ?*const Guid, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    GetParent: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetDisplayName: *const fn (*anyopaque, u32, *?[*:0]u16) callconv(win_cc) i32,
    GetAttributes: *const fn (*anyopaque, u32, *u32) callconv(win_cc) i32,
    Compare: *const fn (*anyopaque, ?*anyopaque, u32, *i32) callconv(win_cc) i32,
};

const ShellItemObj = extern struct {
    lpVtbl: *const IShellItemVtbl,
    ref_count: u32,
    used: u32,
    path_len: u32,
    path: [260]u16,
};

var g_shell_items: [32]ShellItemObj = undefined;
var g_shell_items_init: bool = false;

fn shellItemQI(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_IShellItem)) {
        ppv.* = self;
        _ = shellItemAddRef(self);
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn shellItemAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const obj: *ShellItemObj = @ptrCast(@alignCast(self));
    obj.ref_count +|= 1;
    return obj.ref_count;
}

fn shellItemRelease(self: *anyopaque) callconv(win_cc) u32 {
    const obj: *ShellItemObj = @ptrCast(@alignCast(self));
    if (obj.ref_count > 0) obj.ref_count -= 1;
    if (obj.ref_count == 0) obj.used = 0;
    return obj.ref_count;
}

fn shellItemBindToHandler(_: *anyopaque, _: ?*anyopaque, _: ?*const Guid, _: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    ppv.* = null;
    return E_NOINTERFACE;
}

fn shellItemGetParent(_: *anyopaque, ppsi: *?*anyopaque) callconv(win_cc) i32 {
    ppsi.* = null;
    return E_NOTIMPL;
}

fn shellItemGetDisplayName(self: *anyopaque, _: u32, ppsz_name: *?[*:0]u16) callconv(win_cc) i32 {
    const obj: *ShellItemObj = @ptrCast(@alignCast(self));
    ppsz_name.* = allocCoTaskStrFromW(obj.path[0..obj.path_len]);
    return if (ppsz_name.* != null) S_OK else E_OUTOFMEMORY;
}

fn shellItemGetAttributes(_: *anyopaque, mask: u32, psfgao: *u32) callconv(win_cc) i32 {
    psfgao.* = mask & 0x40000000; // SFGAO_FILESYSTEM
    return S_OK;
}

fn shellItemCompare(self: *anyopaque, other: ?*anyopaque, _: u32, pi_order: *i32) callconv(win_cc) i32 {
    const o_ptr = other orelse return E_INVALIDARG;
    const a: *ShellItemObj = @ptrCast(@alignCast(self));
    const b: *ShellItemObj = @ptrCast(@alignCast(o_ptr));
    const sa = a.path[0..a.path_len];
    const sb = b.path[0..b.path_len];
    if (eqlIgnoreCaseW(sa, sb)) {
        pi_order.* = 0;
        return S_OK;
    }
    pi_order.* = 1;
    return S_FALSE;
}

const g_shell_item_vtbl = IShellItemVtbl{
    .QueryInterface = shellItemQI,
    .AddRef = shellItemAddRef,
    .Release = shellItemRelease,
    .BindToHandler = shellItemBindToHandler,
    .GetParent = shellItemGetParent,
    .GetDisplayName = shellItemGetDisplayName,
    .GetAttributes = shellItemGetAttributes,
    .Compare = shellItemCompare,
};

pub fn shCreateItemFromParsingName(psz_path: ?[*:0]const u16, _: ?*anyopaque, riid: ?*const Guid, ppv: ?*?*anyopaque) i32 {
    const out = ppv orelse return E_POINTER;
    out.* = null;
    const path = psz_path orelse return E_INVALIDARG;
    const id = riid orelse return E_INVALIDARG;
    if (!id.eql(abi.IID_IUnknown) and !id.eql(IID_IShellItem)) return E_NOINTERFACE;

    g_shell_lock.lock();
    defer g_shell_lock.unlock();
    if (!g_shell_items_init) {
        for (&g_shell_items) |*item| {
            item.* = .{ .lpVtbl = &g_shell_item_vtbl, .ref_count = 0, .used = 0, .path_len = 0, .path = @splat(0) };
        }
        g_shell_items_init = true;
    }
    for (&g_shell_items) |*item| {
        if (item.used == 0) {
            item.lpVtbl = &g_shell_item_vtbl;
            item.ref_count = 1;
            item.used = 1;
            item.path_len = @intCast(copyStrW(&item.path, 260, sliceFromZW(path)));
            out.* = @ptrCast(item);
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}

pub const IShellFolderVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    ParseDisplayName: *const fn (*anyopaque, usize, ?*anyopaque, ?[*:0]const u16, ?*u32, ?*?*anyopaque, ?*u32) callconv(win_cc) i32,
    EnumObjects: *const fn (*anyopaque, usize, u32, *?*anyopaque) callconv(win_cc) i32,
    BindToObject: *const fn (*anyopaque, ?*const anyopaque, ?*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    BindToStorage: *const fn (*anyopaque, ?*const anyopaque, ?*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    CompareIDs: *const fn (*anyopaque, isize, ?*const anyopaque, ?*const anyopaque) callconv(win_cc) i32,
    CreateViewObject: *const fn (*anyopaque, usize, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    GetAttributesOf: *const fn (*anyopaque, u32, ?*const ?*const anyopaque, ?*u32) callconv(win_cc) i32,
    GetUIObjectOf: *const fn (*anyopaque, usize, u32, ?*const ?*const anyopaque, ?*const Guid, ?*u32, *?*anyopaque) callconv(win_cc) i32,
    GetDisplayNameOf: *const fn (*anyopaque, ?*const anyopaque, u32, ?*anyopaque) callconv(win_cc) i32,
    SetNameOf: *const fn (*anyopaque, usize, ?*const anyopaque, ?[*:0]const u16, u32, ?*?*anyopaque) callconv(win_cc) i32,
};

fn desktopQI(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_IShellFolder)) {
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn desktopParseDisplayName(_: *anyopaque, _: usize, _: ?*anyopaque, psz_name: ?[*:0]const u16, pch_eaten: ?*u32, ppidl: ?*?*anyopaque, _: ?*u32) callconv(win_cc) i32 {
    const p = psz_name orelse return E_INVALIDARG;
    const s = sliceFromZW(p);
    if (pch_eaten) |pe| pe.* = @intCast(s.len);
    if (ppidl) |out| {
        out.* = ilCreateFromPathW(p);
        if (out.* == null) return E_OUTOFMEMORY;
    }
    return S_OK;
}

fn desktopEnumObjects(_: *anyopaque, _: usize, _: u32, ppv: *?*anyopaque) callconv(win_cc) i32 {
    ppv.* = null;
    return S_FALSE;
}

fn desktopBind(_: *anyopaque, _: ?*const anyopaque, _: ?*anyopaque, _: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    ppv.* = null;
    return E_NOINTERFACE;
}

fn desktopCompareIDs(_: *anyopaque, _: isize, p1: ?*const anyopaque, p2: ?*const anyopaque) callconv(win_cc) i32 {
    const s1 = ilGetSize(p1);
    const s2 = ilGetSize(p2);
    if (s1 == s2) return 0;
    return if (s1 < s2) -1 else 1;
}

fn desktopCreateView(_: *anyopaque, _: usize, _: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    ppv.* = null;
    return E_NOINTERFACE;
}

fn desktopGetAttrs(_: *anyopaque, _: u32, _: ?*const ?*const anyopaque, attrs: ?*u32) callconv(win_cc) i32 {
    if (attrs) |a| a.* &= 0x40000000;
    return S_OK;
}

fn desktopGetUI(_: *anyopaque, _: usize, _: u32, _: ?*const ?*const anyopaque, _: ?*const Guid, _: ?*u32, ppv: *?*anyopaque) callconv(win_cc) i32 {
    ppv.* = null;
    return E_NOINTERFACE;
}

fn desktopGetDisplayNameOf(_: *anyopaque, _: ?*const anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}

fn desktopSetNameOf(_: *anyopaque, _: usize, _: ?*const anyopaque, _: ?[*:0]const u16, _: u32, ppidl: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppidl) |p| p.* = null;
    return E_NOTIMPL;
}

const g_desktop_folder_vtbl = IShellFolderVtbl{
    .QueryInterface = desktopQI,
    .AddRef = com_base.staticAddRef,
    .Release = com_base.staticRelease,
    .ParseDisplayName = desktopParseDisplayName,
    .EnumObjects = desktopEnumObjects,
    .BindToObject = desktopBind,
    .BindToStorage = desktopBind,
    .CompareIDs = desktopCompareIDs,
    .CreateViewObject = desktopCreateView,
    .GetAttributesOf = desktopGetAttrs,
    .GetUIObjectOf = desktopGetUI,
    .GetDisplayNameOf = desktopGetDisplayNameOf,
    .SetNameOf = desktopSetNameOf,
};

var g_desktop_folder = com_base.ComObject{ .lpVtbl = &g_desktop_folder_vtbl };

pub fn shGetDesktopFolder(ppshf: ?*?*anyopaque) i32 {
    const out = ppshf orelse return E_INVALIDARG;
    out.* = @ptrCast(&g_desktop_folder);
    return S_OK;
}

// ============================================================================
// 3. Shlwapi: Path, String, URL, HashData, IStream MemStream, Registry, Assoc
// ============================================================================

pub fn pathFindFileNameA(path: ?[*:0]const u8) ?[*:0]const u8 {
    const p = path orelse return null;
    var last: usize = 0;
    var i: usize = 0;
    while (p[i] != 0) : (i += 1) {
        if ((p[i] == '\\' or p[i] == '/') and p[i + 1] != 0) last = i + 1;
    }
    return @ptrCast(p + last);
}

pub fn pathFindFileNameW(path: ?[*:0]const u16) ?[*:0]const u16 {
    const p = path orelse return null;
    var last: usize = 0;
    var i: usize = 0;
    while (p[i] != 0) : (i += 1) {
        if ((p[i] == '\\' or p[i] == '/') and p[i + 1] != 0) last = i + 1;
    }
    return @ptrCast(p + last);
}

pub fn pathFindExtensionA(path: ?[*:0]const u8) ?[*:0]const u8 {
    const p = path orelse return null;
    var dot: ?usize = null;
    var i: usize = 0;
    while (p[i] != 0) : (i += 1) {
        if (p[i] == '\\' or p[i] == '/' or p[i] == ' ') dot = null;
        if (p[i] == '.') dot = i;
    }
    return @ptrCast(p + (dot orelse i));
}

pub fn pathFindExtensionW(path: ?[*:0]const u16) ?[*:0]const u16 {
    const p = path orelse return null;
    var dot: ?usize = null;
    var i: usize = 0;
    while (p[i] != 0) : (i += 1) {
        if (p[i] == '\\' or p[i] == '/' or p[i] == ' ') dot = null;
        if (p[i] == '.') dot = i;
    }
    return @ptrCast(p + (dot orelse i));
}

pub fn pathRemoveExtensionA(path: ?[*:0]u8) void {
    const p = path orelse return;
    if (pathFindExtensionA(p)) |ext| {
        const mut_ext: [*:0]u8 = @constCast(ext);
        mut_ext[0] = 0;
    }
}

pub fn pathRemoveExtensionW(path: ?[*:0]u16) void {
    const p = path orelse return;
    if (pathFindExtensionW(p)) |ext| {
        const mut_ext: [*:0]u16 = @constCast(ext);
        mut_ext[0] = 0;
    }
}

pub fn pathRenameExtensionA(path: ?[*:0]u8, new_ext: ?[*:0]const u8) i32 {
    const p = path orelse return 0;
    const ext = new_ext orelse return 0;
    pathRemoveExtensionA(p);
    const base_len = utf16.lenA(p);
    const ext_s = sliceFromZ(ext);
    if (base_len + ext_s.len >= 260) return 0;
    @memcpy(p[base_len .. base_len + ext_s.len], ext_s);
    p[base_len + ext_s.len] = 0;
    return 1;
}

pub fn pathRenameExtensionW(path: ?[*:0]u16, new_ext: ?[*:0]const u16) i32 {
    const p = path orelse return 0;
    const ext = new_ext orelse return 0;
    pathRemoveExtensionW(p);
    const base_len = utf16.lenW(p);
    const ext_s = sliceFromZW(ext);
    if (base_len + ext_s.len >= 260) return 0;
    @memcpy(p[base_len .. base_len + ext_s.len], ext_s);
    p[base_len + ext_s.len] = 0;
    return 1;
}

pub fn pathAddBackslashA(path: ?[*:0]u8) ?[*:0]u8 {
    const p = path orelse return null;
    const n = utf16.lenA(p);
    if (n == 0) return p;
    if (p[n - 1] != '\\') {
        if (n + 1 >= 260) return null;
        p[n] = '\\';
        p[n + 1] = 0;
        return @ptrCast(p + n + 1);
    }
    return @ptrCast(p + n);
}

pub fn pathAddBackslashW(path: ?[*:0]u16) ?[*:0]u16 {
    const p = path orelse return null;
    const n = utf16.lenW(p);
    if (n == 0) return p;
    if (p[n - 1] != '\\') {
        if (n + 1 >= 260) return null;
        p[n] = '\\';
        p[n + 1] = 0;
        return @ptrCast(p + n + 1);
    }
    return @ptrCast(p + n);
}

pub fn pathRemoveBackslashA(path: ?[*:0]u8) ?[*:0]u8 {
    const p = path orelse return null;
    const n = utf16.lenA(p);
    if (n > 1 and p[n - 1] == '\\' and !(n == 3 and p[1] == ':')) {
        p[n - 1] = 0;
        return @ptrCast(p + n - 1);
    }
    return @ptrCast(p + if (n > 0) n - 1 else 0);
}

pub fn pathRemoveBackslashW(path: ?[*:0]u16) ?[*:0]u16 {
    const p = path orelse return null;
    const n = utf16.lenW(p);
    if (n > 1 and p[n - 1] == '\\' and !(n == 3 and p[1] == ':')) {
        p[n - 1] = 0;
        return @ptrCast(p + n - 1);
    }
    return @ptrCast(p + if (n > 0) n - 1 else 0);
}

pub fn pathRemoveFileSpecA(path: ?[*:0]u8) i32 {
    const p = path orelse return 0;
    const n = utf16.lenA(p);
    if (n == 0) return 0;
    var i: usize = n;
    while (i > 0) {
        i -= 1;
        if (p[i] == '\\' or p[i] == '/') {
            if (i == 2 and p[1] == ':') {
                if (p[3] == 0) return 0;
                p[3] = 0;
                return 1;
            }
            p[i] = 0;
            return 1;
        }
    }
    return 0;
}

pub fn pathRemoveFileSpecW(path: ?[*:0]u16) i32 {
    const p = path orelse return 0;
    const n = utf16.lenW(p);
    if (n == 0) return 0;
    var i: usize = n;
    while (i > 0) {
        i -= 1;
        if (p[i] == '\\' or p[i] == '/') {
            if (i == 2 and p[1] == ':') {
                if (p[3] == 0) return 0;
                p[3] = 0;
                return 1;
            }
            p[i] = 0;
            return 1;
        }
    }
    return 0;
}

pub fn pathStripPathA(path: ?[*:0]u8) void {
    const p = path orelse return;
    const fname = pathFindFileNameA(p) orelse return;
    const s = sliceFromZ(fname);
    for (0..s.len) |i| p[i] = s[i];
    p[s.len] = 0;
}

pub fn pathStripPathW(path: ?[*:0]u16) void {
    const p = path orelse return;
    const fname = pathFindFileNameW(p) orelse return;
    const s = sliceFromZW(fname);
    for (0..s.len) |i| p[i] = s[i];
    p[s.len] = 0;
}

pub fn pathStripToRootA(path: ?[*:0]u8) i32 {
    const p = path orelse return 0;
    const n = utf16.lenA(p);
    if (n >= 2 and isAlphaA(p[0]) and p[1] == ':') {
        if (n >= 3 and (p[2] == '\\' or p[2] == '/')) {
            p[2] = '\\';
            p[3] = 0;
        } else {
            p[2] = 0;
        }
        return 1;
    }
    if (n >= 1 and (p[0] == '\\' or p[0] == '/')) {
        if (n >= 2 and (p[1] == '\\' or p[1] == '/')) {
            // UNC \\server\share
            var slashes: usize = 0;
            var i: usize = 2;
            while (i < n) : (i += 1) {
                if (p[i] == '\\' or p[i] == '/') {
                    slashes += 1;
                    if (slashes == 2) {
                        p[i] = 0;
                        return 1;
                    }
                }
            }
            return 1;
        }
        p[1] = 0;
        return 1;
    }
    return 0;
}

pub fn pathStripToRootW(path: ?[*:0]u16) i32 {
    const p = path orelse return 0;
    const n = utf16.lenW(p);
    if (n >= 2 and isAlphaW(p[0]) and p[1] == ':') {
        if (n >= 3 and (p[2] == '\\' or p[2] == '/')) {
            p[2] = '\\';
            p[3] = 0;
        } else {
            p[2] = 0;
        }
        return 1;
    }
    if (n >= 1 and (p[0] == '\\' or p[0] == '/')) {
        p[1] = 0;
        return 1;
    }
    return 0;
}

pub fn pathIsRelativeA(path: ?[*:0]const u8) i32 {
    const p = path orelse return 1;
    const s = sliceFromZ(p);
    if (s.len == 0) return 1;
    if (s[0] == '\\' or s[0] == '/') return 0;
    if (s.len >= 2 and isAlphaA(s[0]) and s[1] == ':') return 0;
    return 1;
}

pub fn pathIsRelativeW(path: ?[*:0]const u16) i32 {
    const p = path orelse return 1;
    const s = sliceFromZW(p);
    if (s.len == 0) return 1;
    if (s[0] == '\\' or s[0] == '/') return 0;
    if (s.len >= 2 and isAlphaW(s[0]) and s[1] == ':') return 0;
    return 1;
}

pub fn pathCanonicalizeSlice(src: []const u8, dst: []u8) ?usize {
    if (dst.len == 0) return null;
    var segs: [64][]const u8 = undefined;
    var seg_count: usize = 0;
    var prefix_len: usize = 0;
    var prefix: [4]u8 = @splat(0);
    var idx: usize = 0;
    var is_abs = false;

    if (src.len >= 2 and isAlphaA(src[0]) and src[1] == ':') {
        prefix[0] = src[0];
        prefix[1] = ':';
        prefix_len = 2;
        idx = 2;
        if (idx < src.len and (src[idx] == '\\' or src[idx] == '/')) {
            prefix[2] = '\\';
            prefix_len = 3;
            idx += 1;
            is_abs = true;
        }
    } else if (src.len >= 2 and (src[0] == '\\' or src[0] == '/') and (src[1] == '\\' or src[1] == '/')) {
        prefix[0] = '\\';
        prefix[1] = '\\';
        prefix_len = 2;
        idx = 2;
        is_abs = true;
    } else if (src.len >= 1 and (src[0] == '\\' or src[0] == '/')) {
        prefix[0] = '\\';
        prefix_len = 1;
        idx = 1;
        is_abs = true;
    }

    while (idx <= src.len) {
        while (idx < src.len and (src[idx] == '\\' or src[idx] == '/')) : (idx += 1) {}
        if (idx >= src.len) break;
        const start = idx;
        while (idx < src.len and src[idx] != '\\' and src[idx] != '/') : (idx += 1) {}
        const seg = src[start..idx];
        if (std.mem.eql(u8, seg, ".")) {
            continue;
        } else if (std.mem.eql(u8, seg, "..")) {
            if (seg_count > 0 and !std.mem.eql(u8, segs[seg_count - 1], "..")) {
                seg_count -= 1;
            } else if (!is_abs and seg_count < segs.len) {
                segs[seg_count] = seg;
                seg_count += 1;
            }
        } else if (seg_count < segs.len) {
            segs[seg_count] = seg;
            seg_count += 1;
        }
    }

    var out: usize = 0;
    if (prefix_len > 0) {
        if (out + prefix_len >= dst.len) return null;
        @memcpy(dst[out .. out + prefix_len], prefix[0..prefix_len]);
        out += prefix_len;
    }
    for (0..seg_count) |si| {
        if (si > 0) {
            if (out + 1 >= dst.len) return null;
            dst[out] = '\\';
            out += 1;
        }
        const seg = segs[si];
        if (out + seg.len >= dst.len) return null;
        @memcpy(dst[out .. out + seg.len], seg);
        out += seg.len;
    }
    if (out == 0) {
        if (dst.len < 2) return null;
        dst[0] = '\\';
        out = 1;
    }
    dst[out] = 0;
    return out;
}

pub fn pathCanonicalizeA(dst: ?[*]u8, src: ?[*:0]const u8) i32 {
    const d = dst orelse return 0;
    const s = src orelse return 0;
    var tmp: [260]u8 = undefined;
    const n = pathCanonicalizeSlice(sliceFromZ(s), &tmp) orelse return 0;
    _ = copyStrA(d, 260, tmp[0..n]);
    return 1;
}

pub fn pathCanonicalizeW(dst: ?[*]u16, src: ?[*:0]const u16) i32 {
    const d = dst orelse return 0;
    const s = src orelse return 0;
    var abuf: [260]u8 = undefined;
    var tmp: [260]u8 = undefined;
    const n = pathCanonicalizeSlice(wToAsciiSlice(sliceFromZW(s), &abuf), &tmp) orelse return 0;
    _ = copyAsciiToW(d, 260, tmp[0..n]);
    return 1;
}

pub fn pathCombineSlice(dir: []const u8, file: []const u8, out: []u8) ?usize {
    if (dir.len == 0 and file.len == 0) {
        if (out.len > 0) out[0] = 0;
        return 0;
    }
    if (file.len >= 2 and isAlphaA(file[0]) and file[1] == ':') {
        return pathCanonicalizeSlice(file, out);
    }
    if (file.len >= 2 and (file[0] == '\\' or file[0] == '/') and (file[1] == '\\' or file[1] == '/')) {
        return pathCanonicalizeSlice(file, out);
    }
    var joined: [520]u8 = undefined;
    var pos: usize = 0;
    if (dir.len > 0) {
        const c = @min(dir.len, 256);
        @memcpy(joined[0..c], dir[0..c]);
        pos = c;
        if (file.len > 0 and joined[pos - 1] != '\\' and joined[pos - 1] != '/') {
            joined[pos] = '\\';
            pos += 1;
        }
    }
    if (file.len > 0) {
        var f = file;
        if (pos > 0 and (f[0] == '\\' or f[0] == '/')) f = f[1..];
        const c = @min(f.len, joined.len - pos);
        @memcpy(joined[pos .. pos + c], f[0..c]);
        pos += c;
    }
    return pathCanonicalizeSlice(joined[0..pos], out);
}

pub fn pathCombineA(dst: ?[*]u8, dir: ?[*:0]const u8, file: ?[*:0]const u8) ?[*:0]u8 {
    const d = dst orelse return null;
    var tmp: [260]u8 = undefined;
    const n = pathCombineSlice(sliceFromZ(dir), sliceFromZ(file), &tmp) orelse return null;
    _ = copyStrA(d, 260, tmp[0..n]);
    return @ptrCast(d);
}

pub fn pathCombineW(dst: ?[*]u16, dir: ?[*:0]const u16, file: ?[*:0]const u16) ?[*:0]u16 {
    const d = dst orelse return null;
    var d_a: [260]u8 = undefined;
    var f_a: [260]u8 = undefined;
    var tmp: [260]u8 = undefined;
    const n = pathCombineSlice(wToAsciiSlice(sliceFromZW(dir), &d_a), wToAsciiSlice(sliceFromZW(file), &f_a), &tmp) orelse return null;
    _ = copyAsciiToW(d, 260, tmp[0..n]);
    return @ptrCast(d);
}

pub fn pathAppendA(path: ?[*:0]u8, more: ?[*:0]const u8) i32 {
    const p = path orelse return 0;
    return if (pathCombineA(p, p, more) != null) 1 else 0;
}

pub fn pathAppendW(path: ?[*:0]u16, more: ?[*:0]const u16) i32 {
    const p = path orelse return 0;
    return if (pathCombineW(p, p, more) != null) 1 else 0;
}

fn matchSingleSpec(text: []const u8, pat: []const u8) bool {
    var ti: usize = 0;
    var pi: usize = 0;
    var star_pi: ?usize = null;
    var star_ti: usize = 0;

    while (ti < text.len) {
        if (pi < pat.len and (pat[pi] == '?' or toLowerA(pat[pi]) == toLowerA(text[ti]))) {
            ti += 1;
            pi += 1;
        } else if (pi < pat.len and pat[pi] == '*') {
            star_pi = pi;
            star_ti = ti;
            pi += 1;
        } else if (star_pi) |sp| {
            pi = sp + 1;
            star_ti += 1;
            ti = star_ti;
        } else {
            return false;
        }
    }
    while (pi < pat.len and pat[pi] == '*') : (pi += 1) {}
    return pi == pat.len;
}

pub fn pathMatchSpecSlice(file: []const u8, spec: []const u8) bool {
    if (spec.len == 0) return false;
    var start: usize = 0;
    var i: usize = 0;
    while (i <= spec.len) : (i += 1) {
        if (i == spec.len or spec[i] == ';') {
            var pat = spec[start..i];
            while (pat.len > 0 and pat[0] == ' ') pat = pat[1..];
            while (pat.len > 0 and pat[pat.len - 1] == ' ') pat = pat[0 .. pat.len - 1];
            if (pat.len > 0 and matchSingleSpec(file, pat)) return true;
            start = i + 1;
        }
    }
    return false;
}

pub fn pathQuoteSpacesA(path: ?[*:0]u8) i32 {
    const p = path orelse return 0;
    const s = sliceFromZ(p);
    if (s.len == 0 or s[0] == '"') return 0;
    var has_space = false;
    for (s) |c| {
        if (c == ' ') {
            has_space = true;
            break;
        }
    }
    if (!has_space or s.len + 2 >= 260) return 0;
    var i: usize = s.len;
    while (i > 0) {
        i -= 1;
        p[i + 1] = p[i];
    }
    p[0] = '"';
    p[s.len + 1] = '"';
    p[s.len + 2] = 0;
    return 1;
}

pub fn pathQuoteSpacesW(path: ?[*:0]u16) i32 {
    const p = path orelse return 0;
    const s = sliceFromZW(p);
    if (s.len == 0 or s[0] == '"') return 0;
    var has_space = false;
    for (s) |c| {
        if (c == ' ') {
            has_space = true;
            break;
        }
    }
    if (!has_space or s.len + 2 >= 260) return 0;
    var i: usize = s.len;
    while (i > 0) {
        i -= 1;
        p[i + 1] = p[i];
    }
    p[0] = '"';
    p[s.len + 1] = '"';
    p[s.len + 2] = 0;
    return 1;
}

pub fn pathUnquoteSpacesA(path: ?[*:0]u8) i32 {
    const p = path orelse return 0;
    const n = utf16.lenA(p);
    if (n >= 2 and p[0] == '"' and p[n - 1] == '"') {
        for (0..n - 2) |i| p[i] = p[i + 1];
        p[n - 2] = 0;
        return 1;
    }
    return 0;
}

pub fn pathUnquoteSpacesW(path: ?[*:0]u16) i32 {
    const p = path orelse return 0;
    const n = utf16.lenW(p);
    if (n >= 2 and p[0] == '"' and p[n - 1] == '"') {
        for (0..n - 2) |i| p[i] = p[i + 1];
        p[n - 2] = 0;
        return 1;
    }
    return 0;
}

// String utilities (StrChr, StrRChr, StrStr, StrCmp, StrToInt, StrFormatByteSize, StrTrim, wvnsprintf)
pub fn strChrA(s: ?[*:0]const u8, ch: u8, ignore_case: bool) ?[*:0]const u8 {
    const p = s orelse return null;
    const target = if (ignore_case) toLowerA(ch) else ch;
    var i: usize = 0;
    while (p[i] != 0) : (i += 1) {
        const cur = if (ignore_case) toLowerA(p[i]) else p[i];
        if (cur == target) return @ptrCast(p + i);
    }
    return null;
}

pub fn strChrW(s: ?[*:0]const u16, ch: u16, ignore_case: bool) ?[*:0]const u16 {
    const p = s orelse return null;
    const target = if (ignore_case) toLowerW(ch) else ch;
    var i: usize = 0;
    while (p[i] != 0) : (i += 1) {
        const cur = if (ignore_case) toLowerW(p[i]) else p[i];
        if (cur == target) return @ptrCast(p + i);
    }
    return null;
}

pub fn strRChrA(start: ?[*:0]const u8, end: ?[*]const u8, ch: u8, ignore_case: bool) ?[*:0]const u8 {
    const p = start orelse return null;
    const target = if (ignore_case) toLowerA(ch) else ch;
    const limit = if (end) |e| (@intFromPtr(e) - @intFromPtr(p)) else utf16.lenA(p);
    var found: ?usize = null;
    var i: usize = 0;
    while (i < limit and p[i] != 0) : (i += 1) {
        const cur = if (ignore_case) toLowerA(p[i]) else p[i];
        if (cur == target) found = i;
    }
    return if (found) |idx| @ptrCast(p + idx) else null;
}

pub fn strRChrW(start: ?[*:0]const u16, end: ?[*]const u16, ch: u16, ignore_case: bool) ?[*:0]const u16 {
    const p = start orelse return null;
    const target = if (ignore_case) toLowerW(ch) else ch;
    const limit = if (end) |e| ((@intFromPtr(e) - @intFromPtr(p)) / 2) else utf16.lenW(p);
    var found: ?usize = null;
    var i: usize = 0;
    while (i < limit and p[i] != 0) : (i += 1) {
        const cur = if (ignore_case) toLowerW(p[i]) else p[i];
        if (cur == target) found = i;
    }
    return if (found) |idx| @ptrCast(p + idx) else null;
}

pub fn strStrA(haystack: ?[*:0]const u8, needle: ?[*:0]const u8, ignore_case: bool) ?[*:0]const u8 {
    const h = haystack orelse return null;
    const n = needle orelse return null;
    const hs = sliceFromZ(h);
    const ns = sliceFromZ(n);
    if (ns.len == 0) return h;
    if (ns.len > hs.len) return null;
    for (0..hs.len - ns.len + 1) |i| {
        var matched = true;
        for (0..ns.len) |j| {
            const ca = if (ignore_case) toLowerA(hs[i + j]) else hs[i + j];
            const cb = if (ignore_case) toLowerA(ns[j]) else ns[j];
            if (ca != cb) {
                matched = false;
                break;
            }
        }
        if (matched) return @ptrCast(h + i);
    }
    return null;
}

pub fn strStrW(haystack: ?[*:0]const u16, needle: ?[*:0]const u16, ignore_case: bool) ?[*:0]const u16 {
    const h = haystack orelse return null;
    const n = needle orelse return null;
    const hs = sliceFromZW(h);
    const ns = sliceFromZW(n);
    if (ns.len == 0) return h;
    if (ns.len > hs.len) return null;
    for (0..hs.len - ns.len + 1) |i| {
        var matched = true;
        for (0..ns.len) |j| {
            const ca = if (ignore_case) toLowerW(hs[i + j]) else hs[i + j];
            const cb = if (ignore_case) toLowerW(ns[j]) else ns[j];
            if (ca != cb) {
                matched = false;
                break;
            }
        }
        if (matched) return @ptrCast(h + i);
    }
    return null;
}

pub fn strCmpA(a: ?[*:0]const u8, b: ?[*:0]const u8, max_n: ?usize, ignore_case: bool) i32 {
    const pa = a orelse return if (b == null) 0 else -1;
    const pb = b orelse return 1;
    var i: usize = 0;
    while (true) : (i += 1) {
        if (max_n) |lim| {
            if (i >= lim) return 0;
        }
        const ca = if (ignore_case) toLowerA(pa[i]) else pa[i];
        const cb = if (ignore_case) toLowerA(pb[i]) else pb[i];
        if (ca != cb or ca == 0) return @as(i32, ca) - @as(i32, cb);
    }
}

pub fn strCmpW(a: ?[*:0]const u16, b: ?[*:0]const u16, max_n: ?usize, ignore_case: bool) i32 {
    const pa = a orelse return if (b == null) 0 else -1;
    const pb = b orelse return 1;
    var i: usize = 0;
    while (true) : (i += 1) {
        if (max_n) |lim| {
            if (i >= lim) return 0;
        }
        const ca = if (ignore_case) toLowerW(pa[i]) else pa[i];
        const cb = if (ignore_case) toLowerW(pb[i]) else pb[i];
        if (ca != cb or ca == 0) return @as(i32, ca) - @as(i32, cb);
    }
}

pub fn strToInt64ExSlice(s: []const u8, flags: u32, out_val: *i64) bool {
    var i: usize = 0;
    while (i < s.len and (s[i] == ' ' or s[i] == '\t' or s[i] == '\n' or s[i] == '\r')) : (i += 1) {}
    if (i >= s.len) return false;

    const support_hex = (flags & 1) != 0; // STIF_SUPPORT_HEX
    var neg = false;
    if (s[i] == '-') {
        neg = true;
        i += 1;
    } else if (s[i] == '+') {
        i += 1;
    }

    if (support_hex and i + 2 <= s.len and s[i] == '0' and (s[i + 1] == 'x' or s[i + 1] == 'X')) {
        i += 2;
        var val: u64 = 0;
        var digits: usize = 0;
        while (i < s.len) : (i += 1) {
            const d = isHexA(s[i]) orelse break;
            val = (val << 4) | d;
            digits += 1;
        }
        if (digits == 0) return false;
        out_val.* = @bitCast(val);
        return true;
    }

    var val: u64 = 0;
    var digits: usize = 0;
    while (i < s.len and isDigitA(s[i])) : (i += 1) {
        val = val *% 10 +% (s[i] - '0');
        digits += 1;
    }
    if (digits == 0) return false;
    const signed: i64 = @bitCast(val);
    out_val.* = if (neg) -%signed else signed;
    return true;
}

pub fn strFormatByteSize64Slice(bytes: u64, out: []u8) usize {
    if (out.len == 0) return 0;
    var tmp: [64]u8 = undefined;
    const formatted = blk: {
        if (bytes < 1024) {
            break :blk std.fmt.bufPrint(&tmp, "{d} bytes", .{bytes}) catch return 0;
        } else if (bytes < 1024 * 1024) {
            const whole = bytes / 1024;
            const tenths = ((bytes % 1024) * 10) / 1024;
            break :blk if (whole < 100)
                (std.fmt.bufPrint(&tmp, "{d}.{d} KB", .{ whole, tenths }) catch return 0)
            else
                (std.fmt.bufPrint(&tmp, "{d} KB", .{whole}) catch return 0);
        } else if (bytes < 1024 * 1024 * 1024) {
            const m = 1024 * 1024;
            const whole = bytes / m;
            const tenths = ((bytes % m) * 10) / m;
            break :blk if (whole < 100)
                (std.fmt.bufPrint(&tmp, "{d}.{d} MB", .{ whole, tenths }) catch return 0)
            else
                (std.fmt.bufPrint(&tmp, "{d} MB", .{whole}) catch return 0);
        } else {
            const g: u64 = 1024 * 1024 * 1024;
            const whole = bytes / g;
            const tenths = ((bytes % g) * 10) / g;
            break :blk if (whole < 100)
                (std.fmt.bufPrint(&tmp, "{d}.{d} GB", .{ whole, tenths }) catch return 0)
            else
                (std.fmt.bufPrint(&tmp, "{d} GB", .{whole}) catch return 0);
        }
    };
    return copyStrA(out.ptr, out.len, formatted);
}

pub fn strTrimA(str: ?[*:0]u8, trim_chars: ?[*:0]const u8) i32 {
    const p = str orelse return 0;
    const tc = sliceFromZ(trim_chars);
    const n = utf16.lenA(p);
    if (n == 0 or tc.len == 0) return 0;
    var start: usize = 0;
    while (start < n and std.mem.indexOfScalar(u8, tc, p[start]) != null) : (start += 1) {}
    var end: usize = n;
    while (end > start and std.mem.indexOfScalar(u8, tc, p[end - 1]) != null) : (end -= 1) {}
    if (start == 0 and end == n) return 0;
    const new_len = end - start;
    for (0..new_len) |i| p[i] = p[start + i];
    p[new_len] = 0;
    return 1;
}

pub fn strTrimW(str: ?[*:0]u16, trim_chars: ?[*:0]const u16) i32 {
    const p = str orelse return 0;
    const tc = sliceFromZW(trim_chars);
    const n = utf16.lenW(p);
    if (n == 0 or tc.len == 0) return 0;
    var start: usize = 0;
    while (start < n and std.mem.indexOfScalar(u16, tc, p[start]) != null) : (start += 1) {}
    var end: usize = n;
    while (end > start and std.mem.indexOfScalar(u16, tc, p[end - 1]) != null) : (end -= 1) {}
    if (start == 0 and end == n) return 0;
    const new_len = end - start;
    for (0..new_len) |i| p[i] = p[start + i];
    p[new_len] = 0;
    return 1;
}

// URL utilities
pub fn urlEscapeSlice(src: []const u8, dst: []u8, flags: u32) ?usize {
    const hex = "0123456789ABCDEF";
    const escape_percent = (flags & 0x00001000) != 0;
    var out: usize = 0;
    for (src) |c| {
        const safe = isAlphaA(c) or isDigitA(c) or c == '-' or c == '_' or c == '.' or c == '~' or c == '/' or c == ':' or (!escape_percent and c == '%');
        if (safe) {
            if (out + 1 >= dst.len) return null;
            dst[out] = c;
            out += 1;
        } else {
            if (out + 3 >= dst.len) return null;
            dst[out] = '%';
            dst[out + 1] = hex[c >> 4];
            dst[out + 2] = hex[c & 0xF];
            out += 3;
        }
    }
    dst[out] = 0;
    return out;
}

pub fn urlUnescapeSlice(src: []const u8, dst: []u8) ?usize {
    var i: usize = 0;
    var out: usize = 0;
    while (i < src.len) {
        if (src[i] == '%' and i + 2 < src.len) {
            if (isHexA(src[i + 1])) |hi| {
                if (isHexA(src[i + 2])) |lo| {
                    if (out + 1 >= dst.len) return null;
                    dst[out] = (hi << 4) | lo;
                    out += 1;
                    i += 3;
                    continue;
                }
            }
        }
        if (out + 1 >= dst.len) return null;
        dst[out] = src[i];
        out += 1;
        i += 1;
    }
    dst[out] = 0;
    return out;
}

pub fn urlCanonicalizeSlice(src: []const u8, dst: []u8) ?usize {
    if (dst.len == 0) return null;
    // Preserve scheme://authority then collapse dot segments in path
    const scheme_sep = std.mem.indexOf(u8, src, "://");
    var out: usize = 0;
    var path_start: usize = 0;

    if (scheme_sep) |sep| {
        const after_scheme = sep + 3;
        const slash_after_host = std.mem.indexOfScalarPos(u8, src, after_scheme, '/');
        const prefix_end = slash_after_host orelse src.len;
        if (prefix_end >= dst.len) return null;
        for (0..sep) |k| dst[k] = toLowerA(src[k]);
        @memcpy(dst[sep..prefix_end], src[sep..prefix_end]);
        out = prefix_end;
        path_start = prefix_end;
    }

    const rest = src[path_start..];
    // Split query/fragment
    const qpos = std.mem.indexOfAny(u8, rest, "?#") orelse rest.len;
    const raw_path = rest[0..qpos];
    const query_frag = rest[qpos..];

    var segs: [64][]const u8 = undefined;
    var seg_count: usize = 0;
    var leading_slash = false;
    var trailing_slash = false;
    if (raw_path.len > 0) {
        leading_slash = (raw_path[0] == '/' or raw_path[0] == '\\');
        trailing_slash = (raw_path.len > 1 and (raw_path[raw_path.len - 1] == '/' or raw_path[raw_path.len - 1] == '\\'));
        var idx: usize = 0;
        while (idx < raw_path.len) {
            while (idx < raw_path.len and (raw_path[idx] == '/' or raw_path[idx] == '\\')) : (idx += 1) {}
            if (idx >= raw_path.len) break;
            const s0 = idx;
            while (idx < raw_path.len and raw_path[idx] != '/' and raw_path[idx] != '\\') : (idx += 1) {}
            const seg = raw_path[s0..idx];
            if (std.mem.eql(u8, seg, ".")) {
                continue;
            } else if (std.mem.eql(u8, seg, "..")) {
                if (seg_count > 0) seg_count -= 1;
            } else if (seg_count < segs.len) {
                segs[seg_count] = seg;
                seg_count += 1;
            }
        }
    }

    if (leading_slash) {
        if (out + 1 >= dst.len) return null;
        dst[out] = '/';
        out += 1;
    }
    for (0..seg_count) |si| {
        if (si > 0) {
            if (out + 1 >= dst.len) return null;
            dst[out] = '/';
            out += 1;
        }
        const seg = segs[si];
        if (out + seg.len >= dst.len) return null;
        @memcpy(dst[out .. out + seg.len], seg);
        out += seg.len;
    }
    if (trailing_slash and seg_count > 0) {
        if (out + 1 >= dst.len) return null;
        dst[out] = '/';
        out += 1;
    }
    if (query_frag.len > 0) {
        if (out + query_frag.len >= dst.len) return null;
        @memcpy(dst[out .. out + query_frag.len], query_frag);
        out += query_frag.len;
    }
    dst[out] = 0;
    return out;
}

pub fn urlCombineSlice(base: []const u8, rel: []const u8, dst: []u8) ?usize {
    if (std.mem.indexOf(u8, rel, "://") != null) return urlCanonicalizeSlice(rel, dst);
    var buf: [1024]u8 = undefined;
    var pos: usize = 0;
    if (rel.len > 0 and rel[0] == '/') {
        if (std.mem.indexOf(u8, base, "://")) |sep| {
            const end_host = std.mem.indexOfScalarPos(u8, base, sep + 3, '/') orelse base.len;
            const c = @min(end_host, buf.len);
            @memcpy(buf[0..c], base[0..c]);
            pos = c;
        }
    } else {
        const q = std.mem.indexOfAny(u8, base, "?#") orelse base.len;
        const bpath = base[0..q];
        const last_slash = std.mem.lastIndexOfScalar(u8, bpath, '/');
        const cut = if (last_slash) |ls| ls + 1 else bpath.len;
        const c = @min(cut, buf.len);
        @memcpy(buf[0..c], bpath[0..c]);
        pos = c;
        if (pos > 0 and buf[pos - 1] != '/') {
            buf[pos] = '/';
            pos += 1;
        }
    }
    const r = @min(rel.len, buf.len - pos);
    @memcpy(buf[pos .. pos + r], rel[0..r]);
    pos += r;
    return urlCanonicalizeSlice(buf[0..pos], dst);
}

pub fn urlIsSlice(url: []const u8, url_is: u32) i32 {
    const has_scheme = std.mem.indexOfScalar(u8, url, ':') != null;
    return switch (url_is) {
        0 => if (has_scheme) 1 else 0, // URLIS_URL
        1 => if (has_scheme and std.mem.indexOf(u8, url, "://") == null) 1 else 0, // URLIS_OPAQUE
        2 => if (startsWithIgnoreCaseA(url, "file:")) 1 else 0, // URLIS_FILEURL
        4 => if (url.len > 0 and url[url.len - 1] == '/') 1 else 0, // URLIS_DIRECTORY
        5 => if (std.mem.indexOfScalar(u8, url, '?') != null) 1 else 0, // URLIS_HASQUERY
        else => 0,
    };
}

pub fn urlGetPartSlice(url: []const u8, part: u32, dst: []u8) ?usize {
    const colon = std.mem.indexOfScalar(u8, url, ':') orelse return null;
    switch (part) {
        1 => { // URL_PART_SCHEME
            return copyStrA(dst.ptr, dst.len, url[0..colon]);
        },
        2 => { // URL_PART_HOSTNAME
            if (!std.mem.startsWith(u8, url[colon..], "://")) return null;
            var host = url[colon + 3 ..];
            if (std.mem.indexOfAny(u8, host, "/?#")) |e| host = host[0..e];
            if (std.mem.indexOfScalar(u8, host, '@')) |at| host = host[at + 1 ..];
            if (std.mem.indexOfScalar(u8, host, ':')) |p| host = host[0..p];
            return copyStrA(dst.ptr, dst.len, host);
        },
        5 => { // URL_PART_PORT
            if (!std.mem.startsWith(u8, url[colon..], "://")) return null;
            var host = url[colon + 3 ..];
            if (std.mem.indexOfAny(u8, host, "/?#")) |e| host = host[0..e];
            if (std.mem.indexOfScalar(u8, host, '@')) |at| host = host[at + 1 ..];
            const p = std.mem.indexOfScalar(u8, host, ':') orelse return null;
            return copyStrA(dst.ptr, dst.len, host[p + 1 ..]);
        },
        6 => { // URL_PART_QUERY
            const q = std.mem.indexOfScalar(u8, url, '?') orelse return null;
            var qstr = url[q + 1 ..];
            if (std.mem.indexOfScalar(u8, qstr, '#')) |h| qstr = qstr[0..h];
            return copyStrA(dst.ptr, dst.len, qstr);
        },
        else => return null,
    }
}

pub fn pathCreateFromUrlSlice(url: []const u8, dst: []u8) ?usize {
    if (!startsWithIgnoreCaseA(url, "file:")) return null;
    var rest = url[5..];
    if (std.mem.startsWith(u8, rest, "///")) {
        rest = rest[3..];
    } else if (std.mem.startsWith(u8, rest, "//localhost/")) {
        rest = rest[12..];
    } else if (std.mem.startsWith(u8, rest, "//")) {
        rest = rest[2..];
    }
    var unesc: [520]u8 = undefined;
    const n = urlUnescapeSlice(rest, &unesc) orelse return null;
    for (0..n) |i| {
        if (unesc[i] == '/') unesc[i] = '\\';
    }
    return copyStrA(dst.ptr, dst.len, unesc[0..n]);
}

pub fn urlCreateFromPathSlice(path: []const u8, dst: []u8) ?usize {
    var tmp: [520]u8 = undefined;
    var pos: usize = 0;
    const prefix = "file:///";
    @memcpy(tmp[0..prefix.len], prefix);
    pos = prefix.len;
    for (path) |c| {
        if (pos + 4 >= tmp.len) break;
        if (c == '\\') {
            tmp[pos] = '/';
            pos += 1;
        } else if (c == ' ') {
            tmp[pos] = '%';
            tmp[pos + 1] = '2';
            tmp[pos + 2] = '0';
            pos += 3;
        } else {
            tmp[pos] = c;
            pos += 1;
        }
    }
    return copyStrA(dst.ptr, dst.len, tmp[0..pos]);
}

// HashData (deterministic byte-mixing hash for arbitrary cbHash)
pub fn hashData(pb_data: ?[*]const u8, cb_data: u32, pb_hash: ?[*]u8, cb_hash: u32) i32 {
    const src = pb_data orelse return E_INVALIDARG;
    const dst = pb_hash orelse return E_INVALIDARG;
    if (cb_hash == 0) return S_OK;
    var h: u32 = 0x811C9DC5;
    for (0..cb_data) |i| {
        h ^= src[i];
        h *%= 0x01000193;
    }
    for (0..cb_hash) |j| {
        h ^= @as(u32, @truncate(j)) +% 0x9E3779B9;
        h *%= 0x01000193;
        h ^= h >> 13;
        dst[j] = @truncate(h);
    }
    return S_OK;
}

// SHCreateMemStream: Real COM IStream backed by static memory stream slots
pub const IID_ISequentialStream = Guid{ .data1 = 0x0C733A30, .data2 = 0x2A1C, .data3 = 0x11CE, .data4 = .{ 0xAD, 0xE5, 0x00, 0xAA, 0x00, 0x44, 0x77, 0x3D } };
pub const IID_IStream = Guid{ .data1 = 0x0000000C, .data2 = 0x0000, .data3 = 0x0000, .data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 } };

pub const STATSTG = extern struct {
    pwcsName: ?[*:0]u16 = null,
    type: u32 = 2, // STGTY_STREAM
    cbSize: u64 = 0,
    mtime: u64 = 0,
    ctime: u64 = 0,
    atime: u64 = 0,
    grfMode: u32 = 0,
    grfLocksSupported: u32 = 0,
    clsid: Guid = .{ .data1 = 0, .data2 = 0, .data3 = 0, .data4 = @splat(0) },
    grfStateBits: u32 = 0,
    reserved: u32 = 0,
};

pub const IStreamVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    Read: *const fn (*anyopaque, ?[*]u8, u32, ?*u32) callconv(win_cc) i32,
    Write: *const fn (*anyopaque, ?[*]const u8, u32, ?*u32) callconv(win_cc) i32,
    Seek: *const fn (*anyopaque, i64, u32, ?*u64) callconv(win_cc) i32,
    SetSize: *const fn (*anyopaque, u64) callconv(win_cc) i32,
    CopyTo: *const fn (*anyopaque, ?*anyopaque, u64, ?*u64, ?*u64) callconv(win_cc) i32,
    Commit: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    Revert: *const fn (*anyopaque) callconv(win_cc) i32,
    LockRegion: *const fn (*anyopaque, u64, u64, u32) callconv(win_cc) i32,
    UnlockRegion: *const fn (*anyopaque, u64, u64, u32) callconv(win_cc) i32,
    Stat: *const fn (*anyopaque, ?*STATSTG, u32) callconv(win_cc) i32,
    Clone: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
};

const MEM_STREAM_SLOTS = 32;
const MEM_STREAM_CAP = 8192;
const MemStreamObj = extern struct {
    lpVtbl: *const IStreamVtbl,
    ref_count: u32,
    used: u32,
    len: u32,
    pos: u32,
    data: [MEM_STREAM_CAP]u8,
};

var g_mem_streams: [MEM_STREAM_SLOTS]MemStreamObj = undefined;
var g_mem_streams_init: bool = false;

fn msQI(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_ISequentialStream) or id.eql(IID_IStream)) {
        ppv.* = self;
        _ = msAddRef(self);
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn msAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const s: *MemStreamObj = @ptrCast(@alignCast(self));
    s.ref_count +|= 1;
    return s.ref_count;
}

fn msRelease(self: *anyopaque) callconv(win_cc) u32 {
    const s: *MemStreamObj = @ptrCast(@alignCast(self));
    if (s.ref_count > 0) s.ref_count -= 1;
    if (s.ref_count == 0) s.used = 0;
    return s.ref_count;
}

fn msRead(self: *anyopaque, pv: ?[*]u8, cb: u32, pcb_read: ?*u32) callconv(win_cc) i32 {
    const dst = pv orelse return E_POINTER;
    const s: *MemStreamObj = @ptrCast(@alignCast(self));
    const avail: u32 = if (s.pos < s.len) s.len - s.pos else 0;
    const to_read = @min(cb, avail);
    if (to_read > 0) {
        @memcpy(dst[0..to_read], s.data[s.pos .. s.pos + to_read]);
        s.pos += to_read;
    }
    if (pcb_read) |p| p.* = to_read;
    return if (to_read == cb) S_OK else S_FALSE;
}

fn msWrite(self: *anyopaque, pv: ?[*]const u8, cb: u32, pcb_written: ?*u32) callconv(win_cc) i32 {
    const src = pv orelse return E_POINTER;
    const s: *MemStreamObj = @ptrCast(@alignCast(self));
    const avail: u32 = if (s.pos < MEM_STREAM_CAP) MEM_STREAM_CAP - s.pos else 0;
    const to_write = @min(cb, avail);
    if (to_write > 0) {
        @memcpy(s.data[s.pos .. s.pos + to_write], src[0..to_write]);
        s.pos += to_write;
        if (s.pos > s.len) s.len = s.pos;
    }
    if (pcb_written) |p| p.* = to_write;
    return if (to_write == cb) S_OK else E_OUTOFMEMORY;
}

fn msSeek(self: *anyopaque, move: i64, origin: u32, new_pos: ?*u64) callconv(win_cc) i32 {
    const s: *MemStreamObj = @ptrCast(@alignCast(self));
    const base: i64 = switch (origin) {
        0 => 0, // STREAM_SEEK_SET
        1 => @intCast(s.pos), // STREAM_SEEK_CUR
        2 => @intCast(s.len), // STREAM_SEEK_END
        else => return E_INVALIDARG,
    };
    const target = base + move;
    if (target < 0 or target > MEM_STREAM_CAP) return E_INVALIDARG;
    s.pos = @intCast(target);
    if (new_pos) |p| p.* = @intCast(s.pos);
    return S_OK;
}

fn msSetSize(self: *anyopaque, new_size: u64) callconv(win_cc) i32 {
    const s: *MemStreamObj = @ptrCast(@alignCast(self));
    if (new_size > MEM_STREAM_CAP) return E_OUTOFMEMORY;
    const ns: u32 = @intCast(new_size);
    if (ns > s.len) @memset(s.data[s.len..ns], 0);
    s.len = ns;
    if (s.pos > s.len) s.pos = s.len;
    return S_OK;
}

fn msCopyTo(self: *anyopaque, pstm: ?*anyopaque, cb: u64, pcb_read: ?*u64, pcb_written: ?*u64) callconv(win_cc) i32 {
    const target = pstm orelse return E_POINTER;
    const s: *MemStreamObj = @ptrCast(@alignCast(self));
    const avail: u64 = if (s.pos < s.len) s.len - s.pos else 0;
    const n: u32 = @intCast(@min(cb, avail));
    const target_obj: *const com_base.ComObject = @ptrCast(@alignCast(target));
    const vtbl: *const IStreamVtbl = @ptrCast(@alignCast(target_obj.lpVtbl));
    var written: u32 = 0;
    const hr = vtbl.Write(target, s.data[s.pos..].ptr, n, &written);
    s.pos += n;
    if (pcb_read) |r| r.* = n;
    if (pcb_written) |w| w.* = written;
    return hr;
}

fn msCommit(_: *anyopaque, _: u32) callconv(win_cc) i32 {
    return S_OK;
}

fn msRevert(_: *anyopaque) callconv(win_cc) i32 {
    return S_OK;
}

fn msLock(_: *anyopaque, _: u64, _: u64, _: u32) callconv(win_cc) i32 {
    return S_OK;
}

fn msStat(self: *anyopaque, pstat: ?*STATSTG, _: u32) callconv(win_cc) i32 {
    const st = pstat orelse return E_POINTER;
    const s: *MemStreamObj = @ptrCast(@alignCast(self));
    st.* = .{ .type = 2, .cbSize = s.len };
    return S_OK;
}

fn msClone(self: *anyopaque, ppstm: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppstm orelse return E_POINTER;
    const s: *MemStreamObj = @ptrCast(@alignCast(self));
    out.* = shCreateMemStream(&s.data, s.len);
    if (out.*) |cloned| {
        const c: *MemStreamObj = @ptrCast(@alignCast(cloned));
        c.pos = s.pos;
        return S_OK;
    }
    return E_OUTOFMEMORY;
}

const g_mem_stream_vtbl = IStreamVtbl{
    .QueryInterface = msQI,
    .AddRef = msAddRef,
    .Release = msRelease,
    .Read = msRead,
    .Write = msWrite,
    .Seek = msSeek,
    .SetSize = msSetSize,
    .CopyTo = msCopyTo,
    .Commit = msCommit,
    .Revert = msRevert,
    .LockRegion = msLock,
    .UnlockRegion = msLock,
    .Stat = msStat,
    .Clone = msClone,
};

pub fn shCreateMemStream(p_init: ?[*]const u8, cb_init: u32) ?*anyopaque {
    g_shell_lock.lock();
    defer g_shell_lock.unlock();
    if (!g_mem_streams_init) {
        for (&g_mem_streams) |*s| {
            s.lpVtbl = &g_mem_stream_vtbl;
            s.ref_count = 0;
            s.used = 0;
            s.len = 0;
            s.pos = 0;
        }
        g_mem_streams_init = true;
    }
    for (&g_mem_streams) |*s| {
        if (s.used == 0) {
            s.lpVtbl = &g_mem_stream_vtbl;
            s.ref_count = 1;
            s.used = 1;
            s.pos = 0;
            if (p_init) |src| {
                const n = @min(cb_init, MEM_STREAM_CAP);
                @memcpy(s.data[0..n], src[0..n]);
                s.len = n;
            } else {
                s.len = 0;
            }
            return @ptrCast(s);
        }
    }
    return null;
}

// In-memory SH Registry store (SHGetValue / SHSetValue / SHDeleteKey / SHDeleteValue)
const SH_REG_SLOTS = 128;
const ShRegEntry = struct {
    used: bool = false,
    hkey: usize = 0,
    subkey_len: usize = 0,
    valname_len: usize = 0,
    reg_type: u32 = 0,
    data_len: u32 = 0,
    subkey: [128]u8 = @splat(0),
    valname: [64]u8 = @splat(0),
    data: [256]u8 = @splat(0),
};
var g_sh_reg: [SH_REG_SLOTS]ShRegEntry = @splat(.{});

pub fn shSetValueRaw(hkey: usize, subkey: []const u8, valname: []const u8, reg_type: u32, data: ?[*]const u8, cb_data: u32) u32 {
    if (cb_data > 256) return ERROR_OUTOFMEMORY;
    g_shell_lock.lock();
    defer g_shell_lock.unlock();
    for (&g_sh_reg) |*e| {
        if (e.used and e.hkey == hkey and eqlIgnoreCaseA(e.subkey[0..e.subkey_len], subkey) and eqlIgnoreCaseA(e.valname[0..e.valname_len], valname)) {
            e.reg_type = reg_type;
            e.data_len = cb_data;
            if (data) |d| @memcpy(e.data[0..cb_data], d[0..cb_data]);
            return ERROR_SUCCESS;
        }
    }
    for (&g_sh_reg) |*e| {
        if (!e.used) {
            e.used = true;
            e.hkey = hkey;
            e.subkey_len = copyStrA(&e.subkey, 128, subkey);
            e.valname_len = copyStrA(&e.valname, 64, valname);
            e.reg_type = reg_type;
            e.data_len = cb_data;
            if (data) |d| @memcpy(e.data[0..cb_data], d[0..cb_data]);
            return ERROR_SUCCESS;
        }
    }
    return ERROR_OUTOFMEMORY;
}

pub fn shGetValueRaw(hkey: usize, subkey: []const u8, valname: []const u8, pdw_type: ?*u32, pv_data: ?[*]u8, pcb_data: ?*u32) u32 {
    g_shell_lock.lock();
    defer g_shell_lock.unlock();
    for (g_sh_reg) |e| {
        if (e.used and e.hkey == hkey and eqlIgnoreCaseA(e.subkey[0..e.subkey_len], subkey) and eqlIgnoreCaseA(e.valname[0..e.valname_len], valname)) {
            if (pdw_type) |t| t.* = e.reg_type;
            if (pcb_data) |cb| {
                const cap = cb.*;
                cb.* = e.data_len;
                if (pv_data) |dst| {
                    if (cap < e.data_len) return ERROR_MORE_DATA;
                    @memcpy(dst[0..e.data_len], e.data[0..e.data_len]);
                }
            }
            return ERROR_SUCCESS;
        }
    }
    return ERROR_FILE_NOT_FOUND;
}

pub fn shDeleteValueRaw(hkey: usize, subkey: []const u8, valname: []const u8) u32 {
    g_shell_lock.lock();
    defer g_shell_lock.unlock();
    for (&g_sh_reg) |*e| {
        if (e.used and e.hkey == hkey and eqlIgnoreCaseA(e.subkey[0..e.subkey_len], subkey) and eqlIgnoreCaseA(e.valname[0..e.valname_len], valname)) {
            e.used = false;
            return ERROR_SUCCESS;
        }
    }
    return ERROR_FILE_NOT_FOUND;
}

pub fn shDeleteKeyRaw(hkey: usize, subkey: []const u8) u32 {
    g_shell_lock.lock();
    defer g_shell_lock.unlock();
    var deleted = false;
    for (&g_sh_reg) |*e| {
        if (e.used and e.hkey == hkey) {
            const sk = e.subkey[0..e.subkey_len];
            if (eqlIgnoreCaseA(sk, subkey) or (startsWithIgnoreCaseA(sk, subkey) and sk.len > subkey.len and sk[subkey.len] == '\\')) {
                e.used = false;
                deleted = true;
            }
        }
    }
    return if (deleted) ERROR_SUCCESS else ERROR_FILE_NOT_FOUND;
}

pub fn assocQueryStringSlice(str_type: u32, assoc: []const u8) ?[]const u8 {
    // ASSOCSTR_COMMAND = 1, EXECUTABLE = 2, FRIENDLYDOCNAME = 3, FRIENDLYAPPNAME = 4, CONTENTTYPE = 11
    if (eqlIgnoreCaseA(assoc, ".txt")) {
        return switch (str_type) {
            1 => "\"C:\\Windows\\System32\\notepad.exe\" \"%1\"",
            2 => "C:\\Windows\\System32\\notepad.exe",
            3 => "Text Document",
            4 => "Notepad",
            11 => "text/plain",
            else => "notepad.exe",
        };
    } else if (eqlIgnoreCaseA(assoc, ".exe")) {
        return switch (str_type) {
            1 => "\"%1\" %*",
            2 => "%1",
            3 => "Application",
            4 => "Application",
            11 => "application/x-msdownload",
            else => "%1",
        };
    } else if (eqlIgnoreCaseA(assoc, ".html") or eqlIgnoreCaseA(assoc, ".htm")) {
        return switch (str_type) {
            1 => "\"C:\\Program Files\\Vodka\\browser.exe\" \"%1\"",
            2 => "C:\\Program Files\\Vodka\\browser.exe",
            3 => "HTML Document",
            4 => "Vodka Browser",
            11 => "text/html",
            else => "text/html",
        };
    } else if (eqlIgnoreCaseA(assoc, ".msi")) {
        return switch (str_type) {
            1 => "\"C:\\Windows\\System32\\msiexec.exe\" /i \"%1\"",
            2 => "C:\\Windows\\System32\\msiexec.exe",
            3 => "Windows Installer Package",
            4 => "Windows Installer",
            11 => "application/x-msi",
            else => "msiexec.exe",
        };
    }
    return null;
}

// ============================================================================
// 4. ComCtl32 & ComDlg32: ImageList, DSA, DPA, Subclassing, TaskDialog, FlatSB
// ============================================================================

var g_comctl_lock = SpinLock{};
var g_icc_flags: u32 = 0;

pub fn initCommonControlsEx(icc_flags: u32) i32 {
    g_comctl_lock.lock();
    defer g_comctl_lock.unlock();
    g_icc_flags |= icc_flags;
    return 1;
}

// ImageList engine
const MAX_IMAGELISTS = 64;
const MAX_IMAGES_PER_LIST = 128;
const ImageEntry = struct {
    hbm_image: usize = 0,
    hbm_mask: usize = 0,
    mask_color: u32 = 0xFFFFFFFF,
};
const ImageListObj = struct {
    used: bool = false,
    cx: i32 = 16,
    cy: i32 = 16,
    flags: u32 = 0,
    bk_color: u32 = 0xFFFFFFFF, // CLR_NONE
    count: usize = 0,
    images: [MAX_IMAGES_PER_LIST]ImageEntry = @splat(.{}),
};
var g_image_lists: [MAX_IMAGELISTS]ImageListObj = @splat(.{});

fn imageListFromHandle(himl: usize) ?*ImageListObj {
    if (himl < 0x1001 or himl > 0x1000 + MAX_IMAGELISTS) return null;
    const obj = &g_image_lists[himl - 0x1001];
    return if (obj.used) obj else null;
}

pub fn imageListCreate(cx: i32, cy: i32, flags: u32, _: i32, _: i32) usize {
    if (cx <= 0 or cy <= 0) return 0;
    g_comctl_lock.lock();
    defer g_comctl_lock.unlock();
    for (&g_image_lists, 0..) |*il, idx| {
        if (!il.used) {
            il.* = .{ .used = true, .cx = cx, .cy = cy, .flags = flags };
            return 0x1001 + idx;
        }
    }
    return 0;
}

pub fn imageListDestroy(himl: usize) i32 {
    g_comctl_lock.lock();
    defer g_comctl_lock.unlock();
    const il = imageListFromHandle(himl) orelse return 0;
    il.used = false;
    return 1;
}

pub fn imageListAdd(himl: usize, hbm_image: usize, hbm_mask: usize, mask_color: u32) i32 {
    g_comctl_lock.lock();
    defer g_comctl_lock.unlock();
    const il = imageListFromHandle(himl) orelse return -1;
    if (il.count >= MAX_IMAGES_PER_LIST) return -1;
    const idx = il.count;
    il.images[idx] = .{ .hbm_image = hbm_image, .hbm_mask = hbm_mask, .mask_color = mask_color };
    il.count += 1;
    return @intCast(idx);
}

pub fn imageListReplaceIcon(himl: usize, i: i32, hicon: usize) i32 {
    g_comctl_lock.lock();
    defer g_comctl_lock.unlock();
    const il = imageListFromHandle(himl) orelse return -1;
    if (i == -1) {
        if (il.count >= MAX_IMAGES_PER_LIST) return -1;
        const idx = il.count;
        il.images[idx] = .{ .hbm_image = hicon, .hbm_mask = 0, .mask_color = 0xFFFFFFFF };
        il.count += 1;
        return @intCast(idx);
    }
    if (i < 0 or @as(usize, @intCast(i)) >= il.count) return -1;
    il.images[@intCast(i)].hbm_image = hicon;
    return i;
}

pub fn imageListRemove(himl: usize, i: i32) i32 {
    g_comctl_lock.lock();
    defer g_comctl_lock.unlock();
    const il = imageListFromHandle(himl) orelse return 0;
    if (i == -1) {
        il.count = 0;
        return 1;
    }
    if (i < 0 or @as(usize, @intCast(i)) >= il.count) return 0;
    const idx: usize = @intCast(i);
    var k = idx;
    while (k + 1 < il.count) : (k += 1) {
        il.images[k] = il.images[k + 1];
    }
    il.count -= 1;
    return 1;
}

pub fn imageListGetImageCount(himl: usize) i32 {
    g_comctl_lock.lock();
    defer g_comctl_lock.unlock();
    const il = imageListFromHandle(himl) orelse return 0;
    return @intCast(il.count);
}

pub fn imageListGetIconSize(himl: usize, cx: ?*i32, cy: ?*i32) i32 {
    g_comctl_lock.lock();
    defer g_comctl_lock.unlock();
    const il = imageListFromHandle(himl) orelse return 0;
    if (cx) |p| p.* = il.cx;
    if (cy) |p| p.* = il.cy;
    return 1;
}

pub fn imageListSetIconSize(himl: usize, cx: i32, cy: i32) i32 {
    if (cx <= 0 or cy <= 0) return 0;
    g_comctl_lock.lock();
    defer g_comctl_lock.unlock();
    const il = imageListFromHandle(himl) orelse return 0;
    il.cx = cx;
    il.cy = cy;
    il.count = 0;
    return 1;
}

pub fn imageListSetBkColor(himl: usize, clr_bk: u32) u32 {
    g_comctl_lock.lock();
    defer g_comctl_lock.unlock();
    const il = imageListFromHandle(himl) orelse return 0xFFFFFFFF;
    const old = il.bk_color;
    il.bk_color = clr_bk;
    return old;
}

pub fn imageListGetBkColor(himl: usize) u32 {
    g_comctl_lock.lock();
    defer g_comctl_lock.unlock();
    const il = imageListFromHandle(himl) orelse return 0xFFFFFFFF;
    return il.bk_color;
}

pub fn imageListDuplicate(himl: usize) usize {
    g_comctl_lock.lock();
    defer g_comctl_lock.unlock();
    const src = imageListFromHandle(himl) orelse return 0;
    for (&g_image_lists, 0..) |*dst, idx| {
        if (!dst.used) {
            dst.* = src.*;
            dst.used = true;
            return 0x1001 + idx;
        }
    }
    return 0;
}

pub fn imageListCopy(himl_dst: usize, i_dst: i32, himl_src: usize, i_src: i32, flags: u32) i32 {
    g_comctl_lock.lock();
    defer g_comctl_lock.unlock();
    const dst = imageListFromHandle(himl_dst) orelse return 0;
    const src = imageListFromHandle(himl_src) orelse return 0;
    if (i_dst < 0 or i_src < 0) return 0;
    const d: usize = @intCast(i_dst);
    const s: usize = @intCast(i_src);
    if (d >= dst.count or s >= src.count) return 0;
    if ((flags & 1) != 0) { // ILCF_SWAP
        const tmp = dst.images[d];
        dst.images[d] = src.images[s];
        src.images[s] = tmp;
    } else {
        dst.images[d] = src.images[s];
    }
    return 1;
}

// DSA (Dynamic Structure Array) engine
const MAX_DSAS = 32;
const DSA_BUF_BYTES = 4096;
const DsaObj = struct {
    used: bool = false,
    cb_item: usize = 0,
    count: usize = 0,
    data: [DSA_BUF_BYTES]u8 = @splat(0),
};
var g_dsas: [MAX_DSAS]DsaObj = @splat(.{});

fn dsaFromHandle(h: usize) ?*DsaObj {
    if (h < 0x2001 or h > 0x2000 + MAX_DSAS) return null;
    const obj = &g_dsas[h - 0x2001];
    return if (obj.used) obj else null;
}

pub fn dsaCreate(cb_item: i32, _: i32) usize {
    if (cb_item <= 0 or @as(usize, @intCast(cb_item)) > DSA_BUF_BYTES) return 0;
    g_comctl_lock.lock();
    defer g_comctl_lock.unlock();
    for (&g_dsas, 0..) |*d, idx| {
        if (!d.used) {
            d.used = true;
            d.cb_item = @intCast(cb_item);
            d.count = 0;
            return 0x2001 + idx;
        }
    }
    return 0;
}

pub fn dsaDestroy(h: usize) i32 {
    if (h == 0) return 1;
    g_comctl_lock.lock();
    defer g_comctl_lock.unlock();
    const d = dsaFromHandle(h) orelse return 0;
    d.used = false;
    return 1;
}

pub fn dsaGetItemCount(h: usize) i32 {
    g_comctl_lock.lock();
    defer g_comctl_lock.unlock();
    const d = dsaFromHandle(h) orelse return 0;
    return @intCast(d.count);
}

pub fn dsaGetItemPtr(h: usize, index: i32) ?*anyopaque {
    g_comctl_lock.lock();
    defer g_comctl_lock.unlock();
    const d = dsaFromHandle(h) orelse return null;
    if (index < 0 or @as(usize, @intCast(index)) >= d.count) return null;
    const off = @as(usize, @intCast(index)) * d.cb_item;
    return @ptrCast(&d.data[off]);
}

pub fn dsaGetItem(h: usize, index: i32, p_item: ?[*]u8) i32 {
    const out = p_item orelse return 0;
    g_comctl_lock.lock();
    defer g_comctl_lock.unlock();
    const d = dsaFromHandle(h) orelse return 0;
    if (index < 0 or @as(usize, @intCast(index)) >= d.count) return 0;
    const off = @as(usize, @intCast(index)) * d.cb_item;
    @memcpy(out[0..d.cb_item], d.data[off .. off + d.cb_item]);
    return 1;
}

pub fn dsaSetItem(h: usize, index: i32, p_item: ?[*]const u8) i32 {
    const src = p_item orelse return 0;
    g_comctl_lock.lock();
    defer g_comctl_lock.unlock();
    const d = dsaFromHandle(h) orelse return 0;
    if (index < 0) return 0;
    const idx: usize = @intCast(index);
    const max_items = DSA_BUF_BYTES / d.cb_item;
    if (idx >= max_items) return 0;
    if (idx >= d.count) {
        const zero_start = d.count * d.cb_item;
        const zero_end = idx * d.cb_item;
        @memset(d.data[zero_start..zero_end], 0);
        d.count = idx + 1;
    }
    const off = idx * d.cb_item;
    @memcpy(d.data[off .. off + d.cb_item], src[0..d.cb_item]);
    return 1;
}

pub fn dsaInsertItem(h: usize, index: i32, p_item: ?[*]const u8) i32 {
    const src = p_item orelse return -1;
    g_comctl_lock.lock();
    defer g_comctl_lock.unlock();
    const d = dsaFromHandle(h) orelse return -1;
    const max_items = DSA_BUF_BYTES / d.cb_item;
    if (d.count >= max_items) return -1;
    var pos: usize = if (index < 0) 0 else @intCast(index);
    if (pos > d.count) pos = d.count;
    // Shift right
    if (pos < d.count) {
        var k = d.count;
        while (k > pos) {
            k -= 1;
            const src_off = k * d.cb_item;
            const dst_off = (k + 1) * d.cb_item;
            @memcpy(d.data[dst_off .. dst_off + d.cb_item], d.data[src_off .. src_off + d.cb_item]);
        }
    }
    const off = pos * d.cb_item;
    @memcpy(d.data[off .. off + d.cb_item], src[0..d.cb_item]);
    d.count += 1;
    return @intCast(pos);
}

pub fn dsaDeleteItem(h: usize, index: i32) i32 {
    g_comctl_lock.lock();
    defer g_comctl_lock.unlock();
    const d = dsaFromHandle(h) orelse return 0;
    if (index < 0 or @as(usize, @intCast(index)) >= d.count) return 0;
    const pos: usize = @intCast(index);
    var k = pos;
    while (k + 1 < d.count) : (k += 1) {
        const dst_off = k * d.cb_item;
        const src_off = (k + 1) * d.cb_item;
        @memcpy(d.data[dst_off .. dst_off + d.cb_item], d.data[src_off .. src_off + d.cb_item]);
    }
    d.count -= 1;
    return 1;
}

pub fn dsaDeleteAllItems(h: usize) void {
    g_comctl_lock.lock();
    defer g_comctl_lock.unlock();
    const d = dsaFromHandle(h) orelse return;
    d.count = 0;
}

// DPA (Dynamic Pointer Array) engine
const MAX_DPAS = 64;
const DPA_MAX_PTRS = 256;
const DpaObj = struct {
    used: bool = false,
    count: usize = 0,
    ptrs: [DPA_MAX_PTRS]?*anyopaque = @splat(null),
};
var g_dpas: [MAX_DPAS]DpaObj = @splat(.{});

fn dpaFromHandle(h: usize) ?*DpaObj {
    if (h < 0x3001 or h > 0x3000 + MAX_DPAS) return null;
    const obj = &g_dpas[h - 0x3001];
    return if (obj.used) obj else null;
}

pub fn dpaCreate(_: i32) usize {
    g_comctl_lock.lock();
    defer g_comctl_lock.unlock();
    for (&g_dpas, 0..) |*d, idx| {
        if (!d.used) {
            d.used = true;
            d.count = 0;
            return 0x3001 + idx;
        }
    }
    return 0;
}

pub fn dpaDestroy(h: usize) i32 {
    if (h == 0) return 1;
    g_comctl_lock.lock();
    defer g_comctl_lock.unlock();
    const d = dpaFromHandle(h) orelse return 0;
    d.used = false;
    return 1;
}

pub fn dpaGetPtrCount(h: usize) i32 {
    g_comctl_lock.lock();
    defer g_comctl_lock.unlock();
    const d = dpaFromHandle(h) orelse return 0;
    return @intCast(d.count);
}

pub fn dpaGetPtr(h: usize, index: isize) ?*anyopaque {
    g_comctl_lock.lock();
    defer g_comctl_lock.unlock();
    const d = dpaFromHandle(h) orelse return null;
    if (index < 0 or @as(usize, @intCast(index)) >= d.count) return null;
    return d.ptrs[@intCast(index)];
}

pub fn dpaSetPtr(h: usize, index: i32, ptr: ?*anyopaque) i32 {
    g_comctl_lock.lock();
    defer g_comctl_lock.unlock();
    const d = dpaFromHandle(h) orelse return 0;
    if (index < 0 or @as(usize, @intCast(index)) >= DPA_MAX_PTRS) return 0;
    const idx: usize = @intCast(index);
    while (d.count <= idx) : (d.count += 1) d.ptrs[d.count] = null;
    d.ptrs[idx] = ptr;
    return 1;
}

pub fn dpaInsertPtr(h: usize, index: i32, ptr: ?*anyopaque) i32 {
    g_comctl_lock.lock();
    defer g_comctl_lock.unlock();
    const d = dpaFromHandle(h) orelse return -1;
    if (d.count >= DPA_MAX_PTRS) return -1;
    var pos: usize = if (index < 0) 0 else @intCast(index);
    if (pos > d.count) pos = d.count;
    var k = d.count;
    while (k > pos) {
        k -= 1;
        d.ptrs[k + 1] = d.ptrs[k];
    }
    d.ptrs[pos] = ptr;
    d.count += 1;
    return @intCast(pos);
}

pub fn dpaDeletePtr(h: usize, index: i32) ?*anyopaque {
    g_comctl_lock.lock();
    defer g_comctl_lock.unlock();
    const d = dpaFromHandle(h) orelse return null;
    if (index < 0 or @as(usize, @intCast(index)) >= d.count) return null;
    const pos: usize = @intCast(index);
    const old = d.ptrs[pos];
    var k = pos;
    while (k + 1 < d.count) : (k += 1) d.ptrs[k] = d.ptrs[k + 1];
    d.count -= 1;
    return old;
}

pub fn dpaDeleteAllPtrs(h: usize) i32 {
    g_comctl_lock.lock();
    defer g_comctl_lock.unlock();
    const d = dpaFromHandle(h) orelse return 0;
    d.count = 0;
    return 1;
}

pub fn dpaGetPtrIndex(h: usize, ptr: ?*const anyopaque) i32 {
    g_comctl_lock.lock();
    defer g_comctl_lock.unlock();
    const d = dpaFromHandle(h) orelse return -1;
    for (0..d.count) |i| {
        if (d.ptrs[i] == @as(?*anyopaque, @constCast(ptr))) return @intCast(i);
    }
    return -1;
}

// Window Subclassing (SetWindowSubclass, RemoveWindowSubclass, GetWindowSubclass, DefSubclassProc)
pub const SUBCLASSPROC = *const fn (usize, u32, usize, isize, usize, usize) callconv(win_cc) isize;
const MAX_SUBCLASSES = 64;
const SubclassEntry = struct {
    used: bool = false,
    hwnd: usize = 0,
    pfn: ?SUBCLASSPROC = null,
    id: usize = 0,
    ref_data: usize = 0,
};
var g_subclasses: [MAX_SUBCLASSES]SubclassEntry = @splat(.{});
var g_subclass_depth: usize = 0;
var g_subclass_cursor: [16]usize = @splat(0);

pub fn setWindowSubclass(hwnd: usize, pfn: ?SUBCLASSPROC, id: usize, ref_data: usize) i32 {
    if (hwnd == 0 or pfn == null) return 0;
    g_comctl_lock.lock();
    defer g_comctl_lock.unlock();
    for (&g_subclasses) |*s| {
        if (s.used and s.hwnd == hwnd and s.pfn == pfn and s.id == id) {
            s.ref_data = ref_data;
            return 1;
        }
    }
    for (&g_subclasses) |*s| {
        if (!s.used) {
            s.* = .{ .used = true, .hwnd = hwnd, .pfn = pfn, .id = id, .ref_data = ref_data };
            return 1;
        }
    }
    return 0;
}

pub fn getWindowSubclass(hwnd: usize, pfn: ?SUBCLASSPROC, id: usize, out_ref: ?*usize) i32 {
    if (hwnd == 0 or pfn == null) return 0;
    g_comctl_lock.lock();
    defer g_comctl_lock.unlock();
    for (g_subclasses) |s| {
        if (s.used and s.hwnd == hwnd and s.pfn == pfn and s.id == id) {
            if (out_ref) |r| r.* = s.ref_data;
            return 1;
        }
    }
    return 0;
}

pub fn removeWindowSubclass(hwnd: usize, pfn: ?SUBCLASSPROC, id: usize) i32 {
    if (hwnd == 0 or pfn == null) return 0;
    g_comctl_lock.lock();
    defer g_comctl_lock.unlock();
    for (&g_subclasses) |*s| {
        if (s.used and s.hwnd == hwnd and s.pfn == pfn and s.id == id) {
            s.used = false;
            return 1;
        }
    }
    return 0;
}

pub fn defSubclassProc(hwnd: usize, msg: u32, wparam: usize, lparam: isize) isize {
    var next_pfn: ?SUBCLASSPROC = null;
    var next_id: usize = 0;
    var next_ref: usize = 0;
    {
        g_comctl_lock.lock();
        defer g_comctl_lock.unlock();
        const start_idx = if (g_subclass_depth > 0 and g_subclass_depth <= 16) g_subclass_cursor[g_subclass_depth - 1] else 0;
        var idx = start_idx;
        while (idx < MAX_SUBCLASSES) : (idx += 1) {
            const s = g_subclasses[idx];
            if (s.used and s.hwnd == hwnd) {
                next_pfn = s.pfn;
                next_id = s.id;
                next_ref = s.ref_data;
                if (g_subclass_depth < 16) {
                    g_subclass_cursor[g_subclass_depth] = idx + 1;
                    g_subclass_depth += 1;
                }
                break;
            }
        }
    }
    if (next_pfn) |f| {
        defer {
            g_comctl_lock.lock();
            if (g_subclass_depth > 0) g_subclass_depth -= 1;
            g_comctl_lock.unlock();
        }
        return f(hwnd, msg, wparam, lparam, next_id, next_ref);
    }
    return 0;
}

// ComDlg32 state & GetFileTitle
var g_commdlg_err: u32 = 0;

pub fn commDlgExtendedError() u32 {
    return g_commdlg_err;
}

pub fn setCommDlgError(err: u32) void {
    g_commdlg_err = err;
}

pub fn getFileTitleA(file: ?[*:0]const u8, buf: ?[*]u8, cb_buf: u16) i16 {
    const f = file orelse return -1;
    const fname = pathFindFileNameA(f) orelse return -1;
    const s = sliceFromZ(fname);
    const needed = s.len + 1;
    if (buf == null or cb_buf < needed) return @intCast(needed);
    _ = copyStrA(buf.?, cb_buf, s);
    return 0;
}

pub fn getFileTitleW(file: ?[*:0]const u16, buf: ?[*]u16, cch_buf: u16) i16 {
    const f = file orelse return -1;
    const fname = pathFindFileNameW(f) orelse return -1;
    const s = sliceFromZW(fname);
    const needed = s.len + 1;
    if (buf == null or cch_buf < needed) return @intCast(needed);
    _ = copyStrW(buf.?, cch_buf, s);
    return 0;
}

// ============================================================================
// 5. RichEdit: ITextServices COM Engine & GUIDs
// ============================================================================

pub const IID_IRichEditOle = Guid{ .data1 = 0x00020D00, .data2 = 0x0000, .data3 = 0x0000, .data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 } };
pub const IID_IRichEditOleCallback = Guid{ .data1 = 0x00020D03, .data2 = 0x0000, .data3 = 0x0000, .data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 } };
pub const IID_ITextServices = Guid{ .data1 = 0x8D33F740, .data2 = 0xCF58, .data3 = 0x11CE, .data4 = .{ 0xA8, 0x9D, 0x00, 0xAA, 0x00, 0x6C, 0xAD, 0xC5 } };
pub const IID_ITextHost = Guid{ .data1 = 0xC5BDD8D0, .data2 = 0xD26E, .data3 = 0x11CE, .data4 = .{ 0xA8, 0x9E, 0x00, 0xAA, 0x00, 0x6C, 0xAD, 0xC5 } };
pub const IID_ITextHost2 = Guid{ .data1 = 0x13E670F5, .data2 = 0x1A5A, .data3 = 0x11CF, .data4 = .{ 0xAB, 0xEB, 0x00, 0xAA, 0x00, 0xB6, 0x5E, 0xA1 } };

pub const ITextServicesVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    TxSendMessage: *const fn (*anyopaque, u32, usize, isize, ?*isize) callconv(win_cc) i32,
    TxDraw: *const fn (*anyopaque, u32, isize, ?*anyopaque, ?*anyopaque, usize, usize, ?*const anyopaque, ?*const anyopaque, ?*anyopaque, ?*const anyopaque, u32, isize) callconv(win_cc) i32,
    TxGetHScroll: *const fn (*anyopaque, ?*i32, ?*i32, ?*i32, ?*i32, ?*i32) callconv(win_cc) i32,
    TxGetVScroll: *const fn (*anyopaque, ?*i32, ?*i32, ?*i32, ?*i32, ?*i32) callconv(win_cc) i32,
    OnTxSetCursor: *const fn (*anyopaque, u32, isize, ?*anyopaque, ?*anyopaque, usize, usize, ?*const anyopaque, i32, i32) callconv(win_cc) i32,
    TxQueryHitPoint: *const fn (*anyopaque, u32, isize, ?*anyopaque, ?*anyopaque, usize, usize, ?*const anyopaque, i32, i32, u32, ?*u32) callconv(win_cc) i32,
    OnTxInPlaceActivate: *const fn (*anyopaque, ?*const anyopaque) callconv(win_cc) i32,
    OnTxInPlaceDeactivate: *const fn (*anyopaque) callconv(win_cc) i32,
    OnTxUIActivate: *const fn (*anyopaque) callconv(win_cc) i32,
    OnTxUIDeactivate: *const fn (*anyopaque) callconv(win_cc) i32,
    TxGetText: *const fn (*anyopaque, ?*?[*:0]u16) callconv(win_cc) i32,
    TxSetText: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    TxGetCurTargetX: *const fn (*anyopaque, ?*i32) callconv(win_cc) i32,
    TxGetBaseLinePos: *const fn (*anyopaque, ?*i32) callconv(win_cc) i32,
    TxGetNaturalSize: *const fn (*anyopaque, u32, usize, usize, ?*anyopaque, u32, ?*const anyopaque, ?*i32, ?*i32) callconv(win_cc) i32,
    TxGetDropTarget: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    OnTxPropertyBitsChange: *const fn (*anyopaque, u32, u32) callconv(win_cc) i32,
    TxGetCachedSize: *const fn (*anyopaque, ?*u32, ?*u32) callconv(win_cc) i32,
};

const MAX_TEXT_SERVICES = 16;
const TextServicesObj = extern struct {
    lpVtbl: *const ITextServicesVtbl,
    ref_count: u32,
    used: u32,
    host: ?*anyopaque,
    text_len: u32,
    text: [512]u16,
};
var g_text_services: [MAX_TEXT_SERVICES]TextServicesObj = undefined;
var g_text_services_init: bool = false;

fn tsQI(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_ITextServices)) {
        ppv.* = self;
        _ = tsAddRef(self);
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn tsAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const obj: *TextServicesObj = @ptrCast(@alignCast(self));
    obj.ref_count +|= 1;
    return obj.ref_count;
}

fn tsRelease(self: *anyopaque) callconv(win_cc) u32 {
    const obj: *TextServicesObj = @ptrCast(@alignCast(self));
    if (obj.ref_count > 0) obj.ref_count -= 1;
    if (obj.ref_count == 0) obj.used = 0;
    return obj.ref_count;
}

fn tsSendMessage(self: *anyopaque, msg: u32, wparam: usize, lparam: isize, plresult: ?*isize) callconv(win_cc) i32 {
    const obj: *TextServicesObj = @ptrCast(@alignCast(self));
    var res: isize = 0;
    switch (msg) {
        0x000E => res = @intCast(obj.text_len), // WM_GETTEXTLENGTH
        0x000D => { // WM_GETTEXT
            if (lparam != 0 and wparam > 0) {
                const dst: [*]u16 = @ptrFromInt(@as(usize, @bitCast(lparam)));
                res = @intCast(copyStrW(dst, wparam, obj.text[0..obj.text_len]));
            }
        },
        0x000C => { // WM_SETTEXT
            if (lparam != 0) {
                const src: [*:0]const u16 = @ptrFromInt(@as(usize, @bitCast(lparam)));
                obj.text_len = @intCast(copyStrW(&obj.text, 512, sliceFromZW(src)));
                res = 1;
            }
        },
        else => {},
    }
    if (plresult) |p| p.* = res;
    return S_OK;
}

fn tsDraw(_: *anyopaque, _: u32, _: isize, _: ?*anyopaque, _: ?*anyopaque, _: usize, _: usize, _: ?*const anyopaque, _: ?*const anyopaque, _: ?*anyopaque, _: ?*const anyopaque, _: u32, _: isize) callconv(win_cc) i32 {
    return S_OK;
}

fn tsGetScroll(_: *anyopaque, pmin: ?*i32, pmax: ?*i32, ppos: ?*i32, ppage: ?*i32, penabled: ?*i32) callconv(win_cc) i32 {
    if (pmin) |p| p.* = 0;
    if (pmax) |p| p.* = 0;
    if (ppos) |p| p.* = 0;
    if (ppage) |p| p.* = 0;
    if (penabled) |p| p.* = 0;
    return S_OK;
}

fn tsSetCursor(_: *anyopaque, _: u32, _: isize, _: ?*anyopaque, _: ?*anyopaque, _: usize, _: usize, _: ?*const anyopaque, _: i32, _: i32) callconv(win_cc) i32 {
    return S_OK;
}

fn tsHitPoint(_: *anyopaque, _: u32, _: isize, _: ?*anyopaque, _: ?*anyopaque, _: usize, _: usize, _: ?*const anyopaque, _: i32, _: i32, _: u32, phit: ?*u32) callconv(win_cc) i32 {
    if (phit) |p| p.* = 0;
    return S_OK;
}

fn tsActivate(_: *anyopaque, _: ?*const anyopaque) callconv(win_cc) i32 {
    return S_OK;
}

fn tsSimpleOk(_: *anyopaque) callconv(win_cc) i32 {
    return S_OK;
}

fn tsGetText(self: *anyopaque, pbstr: ?*?[*:0]u16) callconv(win_cc) i32 {
    const out = pbstr orelse return E_POINTER;
    const obj: *TextServicesObj = @ptrCast(@alignCast(self));
    out.* = allocCoTaskStrFromW(obj.text[0..obj.text_len]);
    return if (out.* != null) S_OK else E_OUTOFMEMORY;
}

fn tsSetText(self: *anyopaque, psz: ?[*:0]const u16) callconv(win_cc) i32 {
    const obj: *TextServicesObj = @ptrCast(@alignCast(self));
    obj.text_len = @intCast(copyStrW(&obj.text, 512, sliceFromZW(psz)));
    return S_OK;
}

fn tsGetI32(_: *anyopaque, p: ?*i32) callconv(win_cc) i32 {
    if (p) |v| v.* = 0;
    return S_OK;
}

fn tsGetNaturalSize(_: *anyopaque, _: u32, _: usize, _: usize, _: ?*anyopaque, _: u32, _: ?*const anyopaque, pw: ?*i32, ph: ?*i32) callconv(win_cc) i32 {
    if (pw) |w| w.* = 100;
    if (ph) |h| h.* = 20;
    return S_OK;
}

fn tsGetDropTarget(_: *anyopaque, pp: ?*?*anyopaque) callconv(win_cc) i32 {
    if (pp) |p| p.* = null;
    return E_NOTIMPL;
}

fn tsPropChange(_: *anyopaque, _: u32, _: u32) callconv(win_cc) i32 {
    return S_OK;
}

fn tsGetCachedSize(_: *anyopaque, pw: ?*u32, ph: ?*u32) callconv(win_cc) i32 {
    if (pw) |w| w.* = 100;
    if (ph) |h| h.* = 20;
    return S_OK;
}

const g_text_services_vtbl = ITextServicesVtbl{
    .QueryInterface = tsQI,
    .AddRef = tsAddRef,
    .Release = tsRelease,
    .TxSendMessage = tsSendMessage,
    .TxDraw = tsDraw,
    .TxGetHScroll = tsGetScroll,
    .TxGetVScroll = tsGetScroll,
    .OnTxSetCursor = tsSetCursor,
    .TxQueryHitPoint = tsHitPoint,
    .OnTxInPlaceActivate = tsActivate,
    .OnTxInPlaceDeactivate = tsSimpleOk,
    .OnTxUIActivate = tsSimpleOk,
    .OnTxUIDeactivate = tsSimpleOk,
    .TxGetText = tsGetText,
    .TxSetText = tsSetText,
    .TxGetCurTargetX = tsGetI32,
    .TxGetBaseLinePos = tsGetI32,
    .TxGetNaturalSize = tsGetNaturalSize,
    .TxGetDropTarget = tsGetDropTarget,
    .OnTxPropertyBitsChange = tsPropChange,
    .TxGetCachedSize = tsGetCachedSize,
};

pub fn createTextServices(_: ?*anyopaque, p_host: ?*anyopaque, pp_unk: ?*?*anyopaque) i32 {
    const out = pp_unk orelse return E_POINTER;
    out.* = null;
    g_shell_lock.lock();
    defer g_shell_lock.unlock();
    if (!g_text_services_init) {
        for (&g_text_services) |*ts| {
            ts.* = .{ .lpVtbl = &g_text_services_vtbl, .ref_count = 0, .used = 0, .host = null, .text_len = 0, .text = @splat(0) };
        }
        g_text_services_init = true;
    }
    for (&g_text_services) |*ts| {
        if (ts.used == 0) {
            ts.lpVtbl = &g_text_services_vtbl;
            ts.ref_count = 1;
            ts.used = 1;
            ts.host = p_host;
            ts.text_len = 0;
            ts.text[0] = 0;
            out.* = @ptrCast(ts);
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}

// ============================================================================
// 6. MSI, Cabinet (FDI/FCI), AdvPack, MsPatchA, MsISip
// ============================================================================

var g_msi_lock = SpinLock{};

pub const MSI_NULL_INTEGER: i32 = @bitCast(@as(u32, 0x80000000));
const MSI_REC_SLOTS = 64;
const MSI_MAX_FIELDS = 16;

const MsiFieldKind = enum(u8) { null_val, int_val, str_val };
const MsiField = struct {
    kind: MsiFieldKind = .null_val,
    int_v: i32 = 0,
    str_len: u16 = 0,
    str_v: [128]u8 = @splat(0),
};

const MsiRecord = struct {
    used: bool = false,
    field_count: u32 = 0, // fields 0..field_count inclusive
    fields: [MSI_MAX_FIELDS + 1]MsiField = @splat(.{}),
};

const MSI_DB_SLOTS = 16;
const MSI_DB_MAX_ROWS = 32;
const MsiDbRow = struct {
    table: [32]u8 = @splat(0),
    table_len: usize = 0,
    col1: [64]u8 = @splat(0),
    col1_len: usize = 0,
    col2: [128]u8 = @splat(0),
    col2_len: usize = 0,
};
const MsiDatabase = struct {
    used: bool = false,
    path: [260]u8 = @splat(0),
    row_count: usize = 0,
    rows: [MSI_DB_MAX_ROWS]MsiDbRow = @splat(.{}),
};

const MSI_VIEW_SLOTS = 32;
const MsiView = struct {
    used: bool = false,
    db_idx: usize = 0,
    table: [32]u8 = @splat(0),
    table_len: usize = 0,
    is_insert: bool = false,
    cursor: usize = 0,
    executed: bool = false,
};

const MSI_PROP_SLOTS = 64;
const MsiProp = struct {
    used: bool = false,
    owner: u32 = 0,
    name: [64]u8 = @splat(0),
    name_len: usize = 0,
    val: [256]u8 = @splat(0),
    val_len: usize = 0,
};

const MSI_PROD_SLOTS = 16;
const MsiProduct = struct {
    used: bool = false,
    code: [40]u8 = @splat(0),
    name: [64]u8 = @splat(0),
    version: [32]u8 = @splat(0),
    publisher: [64]u8 = @splat(0),
};

var g_msi_records: [MSI_REC_SLOTS]MsiRecord = @splat(.{});
var g_msi_dbs: [MSI_DB_SLOTS]MsiDatabase = @splat(.{});
var g_msi_views: [MSI_VIEW_SLOTS]MsiView = @splat(.{});
var g_msi_props: [MSI_PROP_SLOTS]MsiProp = @splat(.{});
var g_msi_prods: [MSI_PROD_SLOTS]MsiProduct = @splat(.{});
var g_msi_ui_level: u32 = 2; // INSTALLUILEVEL_BASIC

// Handle encoding: 0x10000+idx = Record, 0x20000+idx = Database, 0x30000+idx = View, 0x40000+idx = Product/Package, 0x50000+idx = SummaryInfo
pub fn msiCreateRecord(c_params: u32) u32 {
    if (c_params > MSI_MAX_FIELDS) return 0;
    g_msi_lock.lock();
    defer g_msi_lock.unlock();
    for (&g_msi_records, 0..) |*r, idx| {
        if (!r.used) {
            r.* = .{ .used = true, .field_count = c_params };
            return 0x10001 + @as(u32, @intCast(idx));
        }
    }
    return 0;
}

fn getMsiRecord(h: u32) ?*MsiRecord {
    if (h < 0x10001 or h > 0x10000 + MSI_REC_SLOTS) return null;
    const r = &g_msi_records[h - 0x10001];
    return if (r.used) r else null;
}

pub fn msiRecordGetFieldCount(h: u32) u32 {
    g_msi_lock.lock();
    defer g_msi_lock.unlock();
    const r = getMsiRecord(h) orelse return 0xFFFFFFFF;
    return r.field_count;
}

pub fn msiRecordIsNull(h: u32, field: u32) i32 {
    g_msi_lock.lock();
    defer g_msi_lock.unlock();
    const r = getMsiRecord(h) orelse return 1;
    if (field > r.field_count) return 1;
    return if (r.fields[field].kind == .null_val) 1 else 0;
}

pub fn msiRecordGetInteger(h: u32, field: u32) i32 {
    g_msi_lock.lock();
    defer g_msi_lock.unlock();
    const r = getMsiRecord(h) orelse return MSI_NULL_INTEGER;
    if (field > r.field_count) return MSI_NULL_INTEGER;
    return switch (r.fields[field].kind) {
        .int_val => r.fields[field].int_v,
        .str_val => blk: {
            var v: i64 = 0;
            if (strToInt64ExSlice(r.fields[field].str_v[0..r.fields[field].str_len], 0, &v)) break :blk @truncate(v);
            break :blk MSI_NULL_INTEGER;
        },
        .null_val => MSI_NULL_INTEGER,
    };
}

pub fn msiRecordSetInteger(h: u32, field: u32, val: i32) u32 {
    g_msi_lock.lock();
    defer g_msi_lock.unlock();
    const r = getMsiRecord(h) orelse return ERROR_INVALID_HANDLE;
    if (field > r.field_count) return ERROR_INVALID_PARAMETER;
    if (val == MSI_NULL_INTEGER) {
        r.fields[field].kind = .null_val;
    } else {
        r.fields[field].kind = .int_val;
        r.fields[field].int_v = val;
    }
    return ERROR_SUCCESS;
}

pub fn msiRecordSetStringSlice(h: u32, field: u32, s: []const u8) u32 {
    g_msi_lock.lock();
    defer g_msi_lock.unlock();
    const r = getMsiRecord(h) orelse return ERROR_INVALID_HANDLE;
    if (field > r.field_count) return ERROR_INVALID_PARAMETER;
    if (s.len == 0) {
        r.fields[field].kind = .null_val;
        r.fields[field].str_len = 0;
    } else {
        r.fields[field].kind = .str_val;
        r.fields[field].str_len = @intCast(copyStrA(&r.fields[field].str_v, 128, s));
    }
    return ERROR_SUCCESS;
}

pub fn msiRecordGetStringSlice(h: u32, field: u32, out: []u8) ?usize {
    g_msi_lock.lock();
    defer g_msi_lock.unlock();
    const r = getMsiRecord(h) orelse return null;
    if (field > r.field_count) return 0;
    switch (r.fields[field].kind) {
        .null_val => {
            if (out.len > 0) out[0] = 0;
            return 0;
        },
        .str_val => {
            const s = r.fields[field].str_v[0..r.fields[field].str_len];
            _ = copyStrA(out.ptr, out.len, s);
            return s.len;
        },
        .int_val => {
            var tmp: [32]u8 = undefined;
            const formatted = std.fmt.bufPrint(&tmp, "{d}", .{r.fields[field].int_v}) catch return 0;
            _ = copyStrA(out.ptr, out.len, formatted);
            return formatted.len;
        },
    }
}

pub fn msiRecordClearData(h: u32) u32 {
    g_msi_lock.lock();
    defer g_msi_lock.unlock();
    const r = getMsiRecord(h) orelse return ERROR_INVALID_HANDLE;
    for (0..r.field_count + 1) |i| r.fields[i] = .{};
    return ERROR_SUCCESS;
}

pub fn msiOpenDatabaseSlice(path: []const u8, ph_db: ?*u32) u32 {
    const out = ph_db orelse return ERROR_INVALID_PARAMETER;
    out.* = 0;
    g_msi_lock.lock();
    defer g_msi_lock.unlock();
    for (&g_msi_dbs, 0..) |*db, idx| {
        if (!db.used) {
            db.* = .{ .used = true };
            _ = copyStrA(&db.path, 260, path);
            // Seed default Property table rows
            db.rows[0] = .{};
            db.rows[0].table_len = copyStrA(&db.rows[0].table, 32, "Property");
            db.rows[0].col1_len = copyStrA(&db.rows[0].col1, 64, "ProductName");
            db.rows[0].col2_len = copyStrA(&db.rows[0].col2, 128, "Vodka Application");
            db.rows[1] = .{};
            db.rows[1].table_len = copyStrA(&db.rows[1].table, 32, "Property");
            db.rows[1].col1_len = copyStrA(&db.rows[1].col1, 64, "ProductVersion");
            db.rows[1].col2_len = copyStrA(&db.rows[1].col2, 128, "1.0.0");
            db.row_count = 2;
            out.* = 0x20001 + @as(u32, @intCast(idx));
            return ERROR_SUCCESS;
        }
    }
    return ERROR_OUTOFMEMORY;
}

fn parseSqlTableName(sql: []const u8, out_table: *[32]u8, is_insert: *bool) usize {
    is_insert.* = false;
    var i: usize = 0;
    while (i < sql.len and sql[i] == ' ') : (i += 1) {}
    if (startsWithIgnoreCaseA(sql[i..], "INSERT")) is_insert.* = true;
    const kw: []const u8 = if (is_insert.*) "INTO " else "FROM ";
    var pos: usize = 0;
    while (pos + kw.len <= sql.len) : (pos += 1) {
        if (eqlIgnoreCaseA(sql[pos .. pos + kw.len], kw)) {
            var t = pos + kw.len;
            while (t < sql.len and (sql[t] == ' ' or sql[t] == '`')) : (t += 1) {}
            const t0 = t;
            while (t < sql.len and (isAlphaA(sql[t]) or isDigitA(sql[t]) or sql[t] == '_')) : (t += 1) {}
            return copyStrA(out_table, 32, sql[t0..t]);
        }
    }
    return copyStrA(out_table, 32, "Property");
}

pub fn msiDatabaseOpenViewSlice(h_db: u32, query: []const u8, ph_view: ?*u32) u32 {
    const out = ph_view orelse return ERROR_INVALID_PARAMETER;
    out.* = 0;
    if (h_db < 0x20001 or h_db > 0x20000 + MSI_DB_SLOTS) return ERROR_INVALID_HANDLE;
    if (query.len == 0) return ERROR_BAD_QUERY_SYNTAX;
    g_msi_lock.lock();
    defer g_msi_lock.unlock();
    const db_idx = h_db - 0x20001;
    if (!g_msi_dbs[db_idx].used) return ERROR_INVALID_HANDLE;
    for (&g_msi_views, 0..) |*v, idx| {
        if (!v.used) {
            v.* = .{ .used = true, .db_idx = db_idx };
            v.table_len = parseSqlTableName(query, &v.table, &v.is_insert);
            out.* = 0x30001 + @as(u32, @intCast(idx));
            return ERROR_SUCCESS;
        }
    }
    return ERROR_OUTOFMEMORY;
}

pub fn msiViewExecute(h_view: u32, h_record: u32) u32 {
    if (h_view < 0x30001 or h_view > 0x30000 + MSI_VIEW_SLOTS) return ERROR_INVALID_HANDLE;
    g_msi_lock.lock();
    defer g_msi_lock.unlock();
    const v = &g_msi_views[h_view - 0x30001];
    if (!v.used) return ERROR_INVALID_HANDLE;
    v.cursor = 0;
    v.executed = true;
    if (v.is_insert and h_record != 0) {
        if (getMsiRecord(h_record)) |rec| {
            const db = &g_msi_dbs[v.db_idx];
            if (db.row_count < MSI_DB_MAX_ROWS) {
                var row = &db.rows[db.row_count];
                row.* = .{};
                row.table_len = copyStrA(&row.table, 32, v.table[0..v.table_len]);
                if (rec.field_count >= 1 and rec.fields[1].kind == .str_val) {
                    row.col1_len = copyStrA(&row.col1, 64, rec.fields[1].str_v[0..rec.fields[1].str_len]);
                }
                if (rec.field_count >= 2 and rec.fields[2].kind == .str_val) {
                    row.col2_len = copyStrA(&row.col2, 128, rec.fields[2].str_v[0..rec.fields[2].str_len]);
                }
                db.row_count += 1;
            }
        }
    }
    return ERROR_SUCCESS;
}

pub fn msiViewFetch(h_view: u32, ph_record: ?*u32) u32 {
    const out = ph_record orelse return ERROR_INVALID_PARAMETER;
    out.* = 0;
    if (h_view < 0x30001 or h_view > 0x30000 + MSI_VIEW_SLOTS) return ERROR_INVALID_HANDLE;
    g_msi_lock.lock();
    defer g_msi_lock.unlock();
    const v = &g_msi_views[h_view - 0x30001];
    if (!v.used or !v.executed) return ERROR_FUNCTION_FAILED;
    const db = &g_msi_dbs[v.db_idx];
    while (v.cursor < db.row_count) {
        const row = &db.rows[v.cursor];
        v.cursor += 1;
        if (eqlIgnoreCaseA(row.table[0..row.table_len], v.table[0..v.table_len])) {
            for (&g_msi_records, 0..) |*r, idx| {
                if (!r.used) {
                    r.* = .{ .used = true, .field_count = 2 };
                    r.fields[1].kind = .str_val;
                    r.fields[1].str_len = @intCast(copyStrA(&r.fields[1].str_v, 128, row.col1[0..row.col1_len]));
                    r.fields[2].kind = .str_val;
                    r.fields[2].str_len = @intCast(copyStrA(&r.fields[2].str_v, 128, row.col2[0..row.col2_len]));
                    out.* = 0x10001 + @as(u32, @intCast(idx));
                    return ERROR_SUCCESS;
                }
            }
            return ERROR_OUTOFMEMORY;
        }
    }
    return ERROR_NO_MORE_ITEMS;
}

pub fn msiViewClose(h_view: u32) u32 {
    if (h_view < 0x30001 or h_view > 0x30000 + MSI_VIEW_SLOTS) return ERROR_INVALID_HANDLE;
    g_msi_lock.lock();
    defer g_msi_lock.unlock();
    const v = &g_msi_views[h_view - 0x30001];
    if (!v.used) return ERROR_INVALID_HANDLE;
    v.executed = false;
    v.cursor = 0;
    return ERROR_SUCCESS;
}

pub fn msiCloseHandle(h: u32) u32 {
    if (h == 0) return ERROR_SUCCESS;
    g_msi_lock.lock();
    defer g_msi_lock.unlock();
    if (h >= 0x10001 and h <= 0x10000 + MSI_REC_SLOTS) {
        g_msi_records[h - 0x10001].used = false;
        return ERROR_SUCCESS;
    }
    if (h >= 0x20001 and h <= 0x20000 + MSI_DB_SLOTS) {
        g_msi_dbs[h - 0x20001].used = false;
        return ERROR_SUCCESS;
    }
    if (h >= 0x30001 and h <= 0x30000 + MSI_VIEW_SLOTS) {
        g_msi_views[h - 0x30001].used = false;
        return ERROR_SUCCESS;
    }
    if (h >= 0x40001 and h <= 0x5FFFF) return ERROR_SUCCESS;
    return ERROR_INVALID_HANDLE;
}

pub fn msiCloseAllHandles() u32 {
    g_msi_lock.lock();
    defer g_msi_lock.unlock();
    var closed: u32 = 0;
    for (&g_msi_records) |*r| {
        if (r.used) {
            r.used = false;
            closed += 1;
        }
    }
    for (&g_msi_dbs) |*d| {
        if (d.used) {
            d.used = false;
            closed += 1;
        }
    }
    for (&g_msi_views) |*v| {
        if (v.used) {
            v.used = false;
            closed += 1;
        }
    }
    return closed;
}

pub fn msiSetPropertySlice(h_install: u32, name: []const u8, val: []const u8) u32 {
    if (name.len == 0) return ERROR_INVALID_PARAMETER;
    g_msi_lock.lock();
    defer g_msi_lock.unlock();
    for (&g_msi_props) |*p| {
        if (p.used and p.owner == h_install and eqlIgnoreCaseA(p.name[0..p.name_len], name)) {
            if (val.len == 0) {
                p.used = false;
            } else {
                p.val_len = copyStrA(&p.val, 256, val);
            }
            return ERROR_SUCCESS;
        }
    }
    if (val.len == 0) return ERROR_SUCCESS;
    for (&g_msi_props) |*p| {
        if (!p.used) {
            p.used = true;
            p.owner = h_install;
            p.name_len = copyStrA(&p.name, 64, name);
            p.val_len = copyStrA(&p.val, 256, val);
            return ERROR_SUCCESS;
        }
    }
    return ERROR_OUTOFMEMORY;
}

pub fn msiGetPropertySlice(h_install: u32, name: []const u8, out: []u8) usize {
    g_msi_lock.lock();
    defer g_msi_lock.unlock();
    for (g_msi_props) |p| {
        if (p.used and p.owner == h_install and eqlIgnoreCaseA(p.name[0..p.name_len], name)) {
            _ = copyStrA(out.ptr, out.len, p.val[0..p.val_len]);
            return p.val_len;
        }
    }
    // Well-known default MSI properties
    const default_val: ?[]const u8 = if (eqlIgnoreCaseA(name, "VersionNT"))
        "1000"
    else if (eqlIgnoreCaseA(name, "WindowsFolder"))
        "C:\\Windows\\"
    else if (eqlIgnoreCaseA(name, "SystemFolder"))
        "C:\\Windows\\System32\\"
    else if (eqlIgnoreCaseA(name, "ProgramFilesFolder"))
        "C:\\Program Files\\"
    else
        null;
    if (default_val) |dv| {
        _ = copyStrA(out.ptr, out.len, dv);
        return dv.len;
    }
    if (out.len > 0) out[0] = 0;
    return 0;
}

pub fn msiInstallProductSlice(pkg_path: []const u8) u32 {
    if (pkg_path.len == 0) return ERROR_INVALID_PARAMETER;
    g_msi_lock.lock();
    defer g_msi_lock.unlock();
    // Derive deterministic product GUID from package path hash
    var h: u32 = 0x811C9DC5;
    for (pkg_path) |c| {
        h ^= toLowerA(c);
        h *%= 0x01000193;
    }
    var guid_buf: [40]u8 = undefined;
    const guid = std.fmt.bufPrint(&guid_buf, "{{{X:0>8}-4B0D-4A1E-9C3F-000000000001}}", .{h}) catch return ERROR_OUTOFMEMORY;
    for (&g_msi_prods) |*pr| {
        if (!pr.used) {
            pr.used = true;
            _ = copyStrA(&pr.code, 40, guid);
            _ = copyStrA(&pr.name, 64, pkg_path);
            _ = copyStrA(&pr.version, 32, "1.0.0");
            _ = copyStrA(&pr.publisher, 64, "Vodka");
            return ERROR_SUCCESS;
        }
    }
    return ERROR_SUCCESS;
}

pub fn msiQueryProductStateSlice(product_code: []const u8) i32 {
    g_msi_lock.lock();
    defer g_msi_lock.unlock();
    for (g_msi_prods) |pr| {
        if (pr.used and eqlIgnoreCaseA(std.mem.sliceTo(&pr.code, 0), product_code)) return 5; // INSTALLSTATE_DEFAULT
    }
    return -1; // INSTALLSTATE_UNKNOWN
}

pub fn msiEnumProductsSlice(index: u32, out_buf: []u8) u32 {
    g_msi_lock.lock();
    defer g_msi_lock.unlock();
    var seen: u32 = 0;
    for (g_msi_prods) |pr| {
        if (pr.used) {
            if (seen == index) {
                _ = copyStrA(out_buf.ptr, out_buf.len, std.mem.sliceTo(&pr.code, 0));
                return ERROR_SUCCESS;
            }
            seen += 1;
        }
    }
    return ERROR_NO_MORE_ITEMS;
}

pub fn msiGetProductInfoSlice(product_code: []const u8, prop: []const u8, out_buf: []u8) ?usize {
    g_msi_lock.lock();
    defer g_msi_lock.unlock();
    for (g_msi_prods) |pr| {
        if (pr.used and eqlIgnoreCaseA(std.mem.sliceTo(&pr.code, 0), product_code)) {
            const s: []const u8 = if (eqlIgnoreCaseA(prop, "InstalledProductName") or eqlIgnoreCaseA(prop, "ProductName"))
                std.mem.sliceTo(&pr.name, 0)
            else if (eqlIgnoreCaseA(prop, "VersionString"))
                std.mem.sliceTo(&pr.version, 0)
            else if (eqlIgnoreCaseA(prop, "Publisher"))
                std.mem.sliceTo(&pr.publisher, 0)
            else
                "";
            _ = copyStrA(out_buf.ptr, out_buf.len, s);
            return s.len;
        }
    }
    return null;
}

pub fn msiSetInternalUI(ui_level: u32) u32 {
    g_msi_lock.lock();
    defer g_msi_lock.unlock();
    const old = g_msi_ui_level;
    if (ui_level != 0) g_msi_ui_level = ui_level;
    return old;
}

// Cabinet (FDI / FCI) Engine
pub const PFNALLOC = *const fn (u32) callconv(.c) ?*anyopaque;
pub const PFNFREE = *const fn (?*anyopaque) callconv(.c) void;
pub const PFNOPEN = *const fn ([*:0]const u8, c_int, c_int) callconv(.c) isize;
pub const PFNREAD = *const fn (isize, [*]u8, u32) callconv(.c) u32;
pub const PFNWRITE = *const fn (isize, [*]const u8, u32) callconv(.c) u32;
pub const PFNCLOSE = *const fn (isize) callconv(.c) c_int;
pub const PFNSEEK = *const fn (isize, i32, c_int) callconv(.c) i32;

pub const FDICABINETINFO = extern struct {
    cbCabinet: i32,
    cFolders: u16,
    cFiles: u16,
    setID: u16,
    iCabinet: u16,
    fReserve: i32,
    hasprev: i32,
    hasnext: i32,
};

pub const ERF = extern struct {
    erfOper: c_int,
    erfType: c_int,
    fError: c_int,
};

const MAX_FDI_CTX = 16;
const FdiContext = struct {
    used: bool = false,
    pfnopen: ?PFNOPEN = null,
    pfnread: ?PFNREAD = null,
    pfnwrite: ?PFNWRITE = null,
    pfnclose: ?PFNCLOSE = null,
    pfnseek: ?PFNSEEK = null,
    perf: ?*ERF = null,
};
var g_fdi_ctxs: [MAX_FDI_CTX]FdiContext = @splat(.{});
var g_cab_lock = SpinLock{};

pub fn fdiCreate(pfnopen: ?PFNOPEN, pfnread: ?PFNREAD, pfnwrite: ?PFNWRITE, pfnclose: ?PFNCLOSE, pfnseek: ?PFNSEEK, perf: ?*ERF) ?*anyopaque {
    g_cab_lock.lock();
    defer g_cab_lock.unlock();
    for (&g_fdi_ctxs) |*c| {
        if (!c.used) {
            c.* = .{
                .used = true,
                .pfnopen = pfnopen,
                .pfnread = pfnread,
                .pfnwrite = pfnwrite,
                .pfnclose = pfnclose,
                .pfnseek = pfnseek,
                .perf = perf,
            };
            return @ptrCast(c);
        }
    }
    return null;
}

pub fn fdiDestroy(hfdi: ?*anyopaque) c_int {
    const p = hfdi orelse return 0;
    const ctx: *FdiContext = @ptrCast(@alignCast(p));
    g_cab_lock.lock();
    defer g_cab_lock.unlock();
    ctx.used = false;
    return 1;
}

pub fn parseCabHeader(hdr: *const [36]u8, out: *FDICABINETINFO) bool {
    // MSCF signature: 'M', 'S', 'C', 'F'
    if (hdr[0] != 'M' or hdr[1] != 'S' or hdr[2] != 'C' or hdr[3] != 'F') return false;
    const cb_cab = std.mem.readInt(i32, hdr[8..12], .little);
    const c_folders = std.mem.readInt(u16, hdr[26..28], .little);
    const c_files = std.mem.readInt(u16, hdr[28..30], .little);
    const flags = std.mem.readInt(u16, hdr[30..32], .little);
    const set_id = std.mem.readInt(u16, hdr[32..34], .little);
    const i_cab = std.mem.readInt(u16, hdr[34..36], .little);
    out.* = .{
        .cbCabinet = cb_cab,
        .cFolders = c_folders,
        .cFiles = c_files,
        .setID = set_id,
        .iCabinet = i_cab,
        .fReserve = if ((flags & 0x0004) != 0) 1 else 0,
        .hasprev = if ((flags & 0x0001) != 0) 1 else 0,
        .hasnext = if ((flags & 0x0002) != 0) 1 else 0,
    };
    return true;
}

pub fn fdiIsCabinet(hfdi: ?*anyopaque, hf: isize, pfdici: ?*FDICABINETINFO) c_int {
    const p = hfdi orelse return 0;
    const out = pfdici orelse return 0;
    const ctx: *FdiContext = @ptrCast(@alignCast(p));
    const read_fn = ctx.pfnread orelse return 0;
    if (ctx.pfnseek) |seek_fn| _ = seek_fn(hf, 0, 0);
    var hdr: [36]u8 = @splat(0);
    const got = read_fn(hf, &hdr, 36);
    if (got < 36) return 0;
    return if (parseCabHeader(&hdr, out)) 1 else 0;
}

// FCI Context
const MAX_FCI_CTX = 8;
const FciContext = struct {
    used: bool = false,
    file_count: u16 = 0,
    folder_count: u16 = 1,
    perf: ?*ERF = null,
};
var g_fci_ctxs: [MAX_FCI_CTX]FciContext = @splat(.{});

pub fn fciCreate(perf: ?*ERF) ?*anyopaque {
    g_cab_lock.lock();
    defer g_cab_lock.unlock();
    for (&g_fci_ctxs) |*c| {
        if (!c.used) {
            c.* = .{ .used = true, .file_count = 0, .folder_count = 1, .perf = perf };
            return @ptrCast(c);
        }
    }
    return null;
}

pub fn fciAddFile(hfci: ?*anyopaque) c_int {
    const p = hfci orelse return 0;
    const ctx: *FciContext = @ptrCast(@alignCast(p));
    ctx.file_count +|= 1;
    return 1;
}

pub fn fciFlush(hfci: ?*anyopaque) c_int {
    const p = hfci orelse return 0;
    const ctx: *FciContext = @ptrCast(@alignCast(p));
    return if (ctx.used) 1 else 0;
}

pub fn fciDestroy(hfci: ?*anyopaque) c_int {
    const p = hfci orelse return 0;
    const ctx: *FciContext = @ptrCast(@alignCast(p));
    g_cab_lock.lock();
    defer g_cab_lock.unlock();
    ctx.used = false;
    return 1;
}

// ============================================================================
// 7. SetupAPI & CfgMgr32: Device Info Sets, PnP Device Tree, INF Parser
// ============================================================================

var g_setup_lock = SpinLock{};

pub const SP_DEVINFO_DATA = extern struct {
    cbSize: u32,
    ClassGuid: Guid,
    DevInst: u32,
    Reserved: usize,
};

pub const SP_DEVICE_INTERFACE_DATA = extern struct {
    cbSize: u32,
    InterfaceClassGuid: Guid,
    Flags: u32,
    Reserved: usize,
};

pub const INFCONTEXT = extern struct {
    Inf: usize,
    CurrentInf: usize,
    Section: u32,
    Line: u32,
};

const VirtualDevice = struct {
    devinst: u32,
    parent: u32,
    child: u32,
    sibling: u32,
    class_guid: Guid,
    device_id: []const u8,
    desc: []const u8,
    hardware_id: []const u8,
    class_name: []const u8,
    mfg: []const u8,
    interface_path: []const u8,
};

pub const GUID_DEVCLASS_DISPLAY = Guid{ .data1 = 0x4D36E968, .data2 = 0xE325, .data3 = 0x11CE, .data4 = .{ 0xBF, 0xC1, 0x08, 0x00, 0x2B, 0xE1, 0x03, 0x18 } };
pub const GUID_DEVCLASS_HIDCLASS = Guid{ .data1 = 0x745A17A0, .data2 = 0x74D3, .data3 = 0x11D0, .data4 = .{ 0xB6, 0xFE, 0x00, 0xA0, 0xC9, 0x0F, 0x57, 0xDA } };
pub const GUID_DEVCLASS_MEDIA = Guid{ .data1 = 0x4D36E96C, .data2 = 0xE325, .data3 = 0x11CE, .data4 = .{ 0xBF, 0xC1, 0x08, 0x00, 0x2B, 0xE1, 0x03, 0x18 } };
pub const GUID_DEVCLASS_SYSTEM = Guid{ .data1 = 0x4D36E97D, .data2 = 0xE325, .data3 = 0x11CE, .data4 = .{ 0xBF, 0xC1, 0x08, 0x00, 0x2B, 0xE1, 0x03, 0x18 } };

const g_virtual_devices = [_]VirtualDevice{
    .{
        .devinst = 1,
        .parent = 0,
        .child = 2,
        .sibling = 0,
        .class_guid = GUID_DEVCLASS_SYSTEM,
        .device_id = "HTREE\\ROOT\\0",
        .desc = "Vodka Root System Bus",
        .hardware_id = "ROOT\\VODKA_BUS",
        .class_name = "System",
        .mfg = "Vodka",
        .interface_path = "\\\\?\\root#vodka_bus#0#{4d36e97d-e325-11ce-bfc1-08002be10318}",
    },
    .{
        .devinst = 2,
        .parent = 1,
        .child = 0,
        .sibling = 3,
        .class_guid = GUID_DEVCLASS_DISPLAY,
        .device_id = "PCI\\VEN_10DE&DEV_2684&SUBSYS_00000000&REV_A1\\4&1",
        .desc = "Vodka Virtual Display Adapter",
        .hardware_id = "PCI\\VEN_10DE&DEV_2684",
        .class_name = "Display",
        .mfg = "Vodka Graphics",
        .interface_path = "\\\\?\\pci#ven_10de&dev_2684#4&1#{4d36e968-e325-11ce-bfc1-08002be10318}",
    },
    .{
        .devinst = 3,
        .parent = 1,
        .child = 0,
        .sibling = 4,
        .class_guid = GUID_DEVCLASS_HIDCLASS,
        .device_id = "HID\\VID_045E&PID_028E\\6&1",
        .desc = "Vodka HID Gamepad",
        .hardware_id = "HID\\VID_045E&PID_028E",
        .class_name = "HIDClass",
        .mfg = "Vodka Input",
        .interface_path = "\\\\?\\hid#vid_045e&pid_028e#6&1#{745a17a0-74d3-11d0-b6fe-00a0c90f57da}",
    },
    .{
        .devinst = 4,
        .parent = 1,
        .child = 0,
        .sibling = 0,
        .class_guid = GUID_DEVCLASS_MEDIA,
        .device_id = "SWD\\MMDEVAPI\\VODKA_AUDIO_0",
        .desc = "Vodka Audio Endpoint",
        .hardware_id = "SWD\\MMDEVAPI\\AUDIO",
        .class_name = "MEDIA",
        .mfg = "Vodka Audio",
        .interface_path = "\\\\?\\swd#mmdevapi#vodka_audio_0#{4d36e96c-e325-11ce-bfc1-08002be10318}",
    },
};

const MAX_DEVINFO_SETS = 32;
const DevInfoSet = struct {
    used: bool = false,
    filter_class: bool = false,
    class_guid: Guid = .{ .data1 = 0, .data2 = 0, .data3 = 0, .data4 = @splat(0) },
};
var g_devinfo_sets: [MAX_DEVINFO_SETS]DevInfoSet = @splat(.{});

pub fn setupDiCreateDeviceInfoList(class_guid: ?*const Guid) usize {
    g_setup_lock.lock();
    defer g_setup_lock.unlock();
    for (&g_devinfo_sets, 0..) |*s, idx| {
        if (!s.used) {
            s.used = true;
            if (class_guid) |cg| {
                s.filter_class = true;
                s.class_guid = cg.*;
            } else {
                s.filter_class = false;
            }
            return 0x5E01 + idx;
        }
    }
    return @bitCast(@as(isize, -1)); // INVALID_HANDLE_VALUE
}

pub fn setupDiDestroyDeviceInfoList(h: usize) i32 {
    if (h < 0x5E01 or h > 0x5E00 + MAX_DEVINFO_SETS) return 0;
    g_setup_lock.lock();
    defer g_setup_lock.unlock();
    const s = &g_devinfo_sets[h - 0x5E01];
    if (!s.used) return 0;
    s.used = false;
    return 1;
}

fn findMatchingDevice(h: usize, class_override: ?*const Guid, member_idx: u32) ?*const VirtualDevice {
    if (h < 0x5E01 or h > 0x5E00 + MAX_DEVINFO_SETS) return null;
    const set = &g_devinfo_sets[h - 0x5E01];
    if (!set.used) return null;
    var count: u32 = 0;
    for (&g_virtual_devices) |*dev| {
        const matches = if (class_override) |co|
            dev.class_guid.eql(co.*)
        else if (set.filter_class)
            dev.class_guid.eql(set.class_guid)
        else
            true;
        if (matches) {
            if (count == member_idx) return dev;
            count += 1;
        }
    }
    return null;
}

pub fn setupDiEnumDeviceInfo(h: usize, member_idx: u32, info: ?*SP_DEVINFO_DATA) i32 {
    const out = info orelse return 0;
    g_setup_lock.lock();
    defer g_setup_lock.unlock();
    const dev = findMatchingDevice(h, null, member_idx) orelse return 0;
    out.ClassGuid = dev.class_guid;
    out.DevInst = dev.devinst;
    out.Reserved = 0;
    return 1;
}

pub fn setupDiEnumDeviceInterfaces(h: usize, _: ?*const SP_DEVINFO_DATA, iface_guid: ?*const Guid, member_idx: u32, data: ?*SP_DEVICE_INTERFACE_DATA) i32 {
    const out = data orelse return 0;
    g_setup_lock.lock();
    defer g_setup_lock.unlock();
    const dev = findMatchingDevice(h, iface_guid, member_idx) orelse return 0;
    out.InterfaceClassGuid = dev.class_guid;
    out.Flags = 1; // SPINT_ACTIVE
    out.Reserved = dev.devinst;
    return 1;
}

pub fn setupDiGetDeviceInterfaceDetail(iface_data: ?*const SP_DEVICE_INTERFACE_DATA, is_wide: bool, detail_buf: ?[*]u8, detail_size: u32, req_size: ?*u32, dev_info: ?*SP_DEVINFO_DATA) i32 {
    const idata = iface_data orelse return 0;
    var found: ?*const VirtualDevice = null;
    for (&g_virtual_devices) |*dev| {
        if (dev.devinst == idata.Reserved or dev.class_guid.eql(idata.InterfaceClassGuid)) {
            found = dev;
            break;
        }
    }
    const dev = found orelse return 0;
    const path = dev.interface_path;
    const needed: u32 = if (is_wide) @intCast(4 + (path.len + 1) * 2) else @intCast(4 + path.len + 1);
    if (req_size) |rs| rs.* = needed;
    if (dev_info) |di| {
        di.ClassGuid = dev.class_guid;
        di.DevInst = dev.devinst;
    }
    const dst = detail_buf orelse return 0;
    if (detail_size < needed) return 0;
    if (is_wide) {
        const wdst: [*]u16 = @ptrCast(@alignCast(dst + 4));
        _ = copyAsciiToW(wdst, path.len + 1, path);
    } else {
        _ = copyStrA(dst + 4, path.len + 1, path);
    }
    return 1;
}

pub fn setupDiGetDeviceRegistryProperty(dev_info: ?*const SP_DEVINFO_DATA, prop: u32, is_wide: bool, reg_type: ?*u32, buf: ?[*]u8, buf_size: u32, req_size: ?*u32) i32 {
    const di = dev_info orelse return 0;
    var found: ?*const VirtualDevice = null;
    for (&g_virtual_devices) |*dev| {
        if (dev.devinst == di.DevInst) {
            found = dev;
            break;
        }
    }
    const dev = found orelse return 0;
    const val: []const u8 = switch (prop) {
        0 => dev.desc, // SPDRP_DEVICEDESC
        1 => dev.hardware_id, // SPDRP_HARDWAREID
        7 => dev.class_name, // SPDRP_CLASS
        11 => dev.mfg, // SPDRP_MFG
        12 => dev.desc, // SPDRP_FRIENDLYNAME
        else => return 0,
    };
    if (reg_type) |rt| rt.* = if (prop == 1) 7 else 1; // REG_MULTI_SZ or REG_SZ
    const extra: usize = if (prop == 1) 2 else 1;
    const needed: u32 = if (is_wide) @intCast((val.len + extra) * 2) else @intCast(val.len + extra);
    if (req_size) |rs| rs.* = needed;
    const dst = buf orelse return 0;
    if (buf_size < needed) return 0;
    if (is_wide) {
        const wdst: [*]u16 = @ptrCast(@alignCast(dst));
        for (val, 0..) |c, i| wdst[i] = c;
        wdst[val.len] = 0;
        if (prop == 1) wdst[val.len + 1] = 0;
    } else {
        @memcpy(dst[0..val.len], val);
        dst[val.len] = 0;
        if (prop == 1) dst[val.len + 1] = 0;
    }
    return 1;
}

// CfgMgr32 helpers backed by g_virtual_devices
pub fn cmLocateDevNode(p_devinst: ?*u32, dev_id: []const u8) u32 {
    const out = p_devinst orelse return 3; // CR_INVALID_POINTER
    if (dev_id.len == 0) {
        out.* = 1; // root
        return 0; // CR_SUCCESS
    }
    for (g_virtual_devices) |dev| {
        if (eqlIgnoreCaseA(dev.device_id, dev_id)) {
            out.* = dev.devinst;
            return 0;
        }
    }
    return 13; // CR_NO_SUCH_DEVNODE
}

pub fn cmGetDeviceIdSlice(devinst: u32) ?[]const u8 {
    for (g_virtual_devices) |dev| {
        if (dev.devinst == devinst) return dev.device_id;
    }
    return null;
}

pub fn cmGetParent(p_parent: ?*u32, devinst: u32) u32 {
    const out = p_parent orelse return 3;
    for (g_virtual_devices) |dev| {
        if (dev.devinst == devinst) {
            if (dev.parent == 0) return 13;
            out.* = dev.parent;
            return 0;
        }
    }
    return 13;
}

pub fn cmGetChild(p_child: ?*u32, devinst: u32) u32 {
    const out = p_child orelse return 3;
    for (g_virtual_devices) |dev| {
        if (dev.devinst == devinst) {
            if (dev.child == 0) return 13;
            out.* = dev.child;
            return 0;
        }
    }
    return 13;
}

pub fn cmGetSibling(p_sib: ?*u32, devinst: u32) u32 {
    const out = p_sib orelse return 3;
    for (g_virtual_devices) |dev| {
        if (dev.devinst == devinst) {
            if (dev.sibling == 0) return 13;
            out.* = dev.sibling;
            return 0;
        }
    }
    return 13;
}

pub fn cmGetDeviceIdListSize(p_len: ?*u32) u32 {
    const out = p_len orelse return 3;
    var total: usize = 1; // double null
    for (g_virtual_devices) |dev| total += dev.device_id.len + 1;
    out.* = @intCast(total);
    return 0;
}

pub fn cmGetDeviceIdListA(buf: ?[*]u8, buf_len: u32) u32 {
    const dst = buf orelse return 3;
    var pos: usize = 0;
    for (g_virtual_devices) |dev| {
        if (pos + dev.device_id.len + 2 > buf_len) return 26; // CR_BUFFER_SMALL
        @memcpy(dst[pos .. pos + dev.device_id.len], dev.device_id);
        pos += dev.device_id.len;
        dst[pos] = 0;
        pos += 1;
    }
    if (pos < buf_len) dst[pos] = 0;
    return 0;
}

pub fn cmGetDeviceIdListW(buf: ?[*]u16, buf_len: u32) u32 {
    const dst = buf orelse return 3;
    var pos: usize = 0;
    for (g_virtual_devices) |dev| {
        if (pos + dev.device_id.len + 2 > buf_len) return 26;
        for (dev.device_id, 0..) |c, i| dst[pos + i] = c;
        pos += dev.device_id.len;
        dst[pos] = 0;
        pos += 1;
    }
    if (pos < buf_len) dst[pos] = 0;
    return 0;
}

// Real INF File Parser Engine
const MAX_INF_HANDLES = 8;
const MAX_INF_LINES = 64;
const MAX_INF_FIELDS = 8;
const InfLine = struct {
    section: [32]u8 = @splat(0),
    section_len: usize = 0,
    key: [32]u8 = @splat(0),
    key_len: usize = 0,
    field_count: usize = 0, // fields[0] = key (or first item), fields[1..] = values
    fields: [MAX_INF_FIELDS][64]u8 = @splat(@splat(0)),
    field_lens: [MAX_INF_FIELDS]usize = @splat(0),
};
const InfFile = struct {
    used: bool = false,
    line_count: usize = 0,
    lines: [MAX_INF_LINES]InfLine = @splat(.{}),
};
var g_inf_files: [MAX_INF_HANDLES]InfFile = @splat(.{});

const default_inf_text =
    \\[Version]
    \\Signature="$Windows NT$"
    \\Class=System
    \\DriverVer=01/01/2026,1.0.0.0
    \\
    \\[DefaultInstall]
    \\CopyFiles=VodkaFiles
    \\
    \\[VodkaFiles]
    \\vodka.sys,vodka.sys,,2
    \\
;

fn trimSpaces(s: []const u8) []const u8 {
    var a: usize = 0;
    var b: usize = s.len;
    while (a < b and (s[a] == ' ' or s[a] == '\t' or s[a] == '\r')) : (a += 1) {}
    while (b > a and (s[b - 1] == ' ' or s[b - 1] == '\t' or s[b - 1] == '\r')) : (b -= 1) {}
    return s[a..b];
}

fn unquoteField(s: []const u8) []const u8 {
    const t = trimSpaces(s);
    if (t.len >= 2 and t[0] == '"' and t[t.len - 1] == '"') return t[1 .. t.len - 1];
    return t;
}

pub fn parseInfFromBuffer(content: []const u8) usize {
    g_setup_lock.lock();
    defer g_setup_lock.unlock();
    var slot_idx: ?usize = null;
    for (&g_inf_files, 0..) |*f, idx| {
        if (!f.used) {
            f.used = true;
            f.line_count = 0;
            slot_idx = idx;
            break;
        }
    }
    const idx = slot_idx orelse return @bitCast(@as(isize, -1));
    var inf = &g_inf_files[idx];

    var cur_sec: [32]u8 = @splat(0);
    var cur_sec_len: usize = 0;

    var pos: usize = 0;
    while (pos < content.len) {
        const nl = std.mem.indexOfScalarPos(u8, content, pos, '\n') orelse content.len;
        var raw = content[pos..nl];
        pos = if (nl < content.len) nl + 1 else content.len;

        // Strip ';' comment outside quotes
        var in_q = false;
        for (raw, 0..) |c, ci| {
            if (c == '"') in_q = !in_q else if (c == ';' and !in_q) {
                raw = raw[0..ci];
                break;
            }
        }
        const line = trimSpaces(raw);
        if (line.len == 0) continue;

        if (line[0] == '[' and line[line.len - 1] == ']') {
            cur_sec_len = copyStrA(&cur_sec, 32, trimSpaces(line[1 .. line.len - 1]));
            continue;
        }
        if (cur_sec_len == 0 or inf.line_count >= MAX_INF_LINES) continue;

        var entry = &inf.lines[inf.line_count];
        entry.* = .{};
        entry.section_len = copyStrA(&entry.section, 32, cur_sec[0..cur_sec_len]);

        // Check for '=' key/value split outside quotes
        var eq_pos: ?usize = null;
        in_q = false;
        for (line, 0..) |c, ci| {
            if (c == '"') in_q = !in_q else if (c == '=' and !in_q) {
                eq_pos = ci;
                break;
            }
        }
        var rhs: []const u8 = line;
        if (eq_pos) |ep| {
            const k = unquoteField(line[0..ep]);
            entry.key_len = copyStrA(&entry.key, 32, k);
            entry.field_lens[0] = copyStrA(&entry.fields[0], 64, k);
            entry.field_count = 1;
            rhs = line[ep + 1 ..];
        } else {
            entry.field_count = 1; // field 0 empty key, values start at index 1
        }

        // Parse comma-separated fields
        var fstart: usize = 0;
        var fi: usize = 0;
        in_q = false;
        while (fi <= rhs.len and entry.field_count < MAX_INF_FIELDS) : (fi += 1) {
            if (fi < rhs.len and rhs[fi] == '"') in_q = !in_q;
            if (fi == rhs.len or (rhs[fi] == ',' and !in_q)) {
                const fval = unquoteField(rhs[fstart..fi]);
                entry.field_lens[entry.field_count] = copyStrA(&entry.fields[entry.field_count], 64, fval);
                entry.field_count += 1;
                fstart = fi + 1;
            }
        }
        inf.line_count += 1;
    }
    return 0x6F01 + idx;
}

pub fn setupOpenInfFileSlice(filename: []const u8) usize {
    if (filename.len == 0) return @bitCast(@as(isize, -1));
    return parseInfFromBuffer(default_inf_text);
}

pub fn setupCloseInfFile(hinf: usize) void {
    if (hinf < 0x6F01 or hinf > 0x6F00 + MAX_INF_HANDLES) return;
    g_setup_lock.lock();
    defer g_setup_lock.unlock();
    g_inf_files[hinf - 0x6F01].used = false;
}

pub fn setupGetLineCountSlice(hinf: usize, section: []const u8) i32 {
    if (hinf < 0x6F01 or hinf > 0x6F00 + MAX_INF_HANDLES) return -1;
    g_setup_lock.lock();
    defer g_setup_lock.unlock();
    const inf = &g_inf_files[hinf - 0x6F01];
    if (!inf.used) return -1;
    var count: i32 = 0;
    for (0..inf.line_count) |i| {
        if (eqlIgnoreCaseA(inf.lines[i].section[0..inf.lines[i].section_len], section)) count += 1;
    }
    return count;
}

pub fn setupFindFirstLineSlice(hinf: usize, section: []const u8, key: ?[]const u8, ctx: ?*INFCONTEXT) i32 {
    const out = ctx orelse return 0;
    if (hinf < 0x6F01 or hinf > 0x6F00 + MAX_INF_HANDLES) return 0;
    g_setup_lock.lock();
    defer g_setup_lock.unlock();
    const inf = &g_inf_files[hinf - 0x6F01];
    if (!inf.used) return 0;
    for (0..inf.line_count) |i| {
        const ln = &inf.lines[i];
        if (!eqlIgnoreCaseA(ln.section[0..ln.section_len], section)) continue;
        if (key) |k| {
            if (k.len > 0 and !eqlIgnoreCaseA(ln.key[0..ln.key_len], k)) continue;
        }
        out.* = .{ .Inf = hinf, .CurrentInf = hinf, .Section = 0, .Line = @intCast(i) };
        return 1;
    }
    return 0;
}

pub fn setupFindNextLine(in_ctx: ?*const INFCONTEXT, out_ctx: ?*INFCONTEXT) i32 {
    const src = in_ctx orelse return 0;
    const dst = out_ctx orelse return 0;
    if (src.Inf < 0x6F01 or src.Inf > 0x6F00 + MAX_INF_HANDLES) return 0;
    g_setup_lock.lock();
    defer g_setup_lock.unlock();
    const inf = &g_inf_files[src.Inf - 0x6F01];
    if (!inf.used or src.Line >= inf.line_count) return 0;
    const cur_sec = inf.lines[src.Line].section[0..inf.lines[src.Line].section_len];
    var i: usize = src.Line + 1;
    while (i < inf.line_count) : (i += 1) {
        if (eqlIgnoreCaseA(inf.lines[i].section[0..inf.lines[i].section_len], cur_sec)) {
            dst.* = .{ .Inf = src.Inf, .CurrentInf = src.CurrentInf, .Section = src.Section, .Line = @intCast(i) };
            return 1;
        }
    }
    return 0;
}

pub fn setupGetStringFieldSlice(ctx: ?*const INFCONTEXT, field_idx: u32, out: []u8) ?usize {
    const c = ctx orelse return null;
    if (c.Inf < 0x6F01 or c.Inf > 0x6F00 + MAX_INF_HANDLES) return null;
    g_setup_lock.lock();
    defer g_setup_lock.unlock();
    const inf = &g_inf_files[c.Inf - 0x6F01];
    if (!inf.used or c.Line >= inf.line_count) return null;
    const ln = &inf.lines[c.Line];
    if (field_idx >= ln.field_count) return null;
    const s = ln.fields[field_idx][0..ln.field_lens[field_idx]];
    _ = copyStrA(out.ptr, out.len, s);
    return s.len;
}

pub fn setupGetIntField(ctx: ?*const INFCONTEXT, field_idx: u32, out_val: ?*i32) i32 {
    const p = out_val orelse return 0;
    var buf: [64]u8 = undefined;
    const n = setupGetStringFieldSlice(ctx, field_idx, &buf) orelse return 0;
    var v: i64 = 0;
    if (!strToInt64ExSlice(buf[0..n], 1, &v)) return 0;
    p.* = @truncate(v);
    return 1;
}

// ============================================================================
// 8. DbgHelp, ImageHlp, DbgEng, DiaSymReader, FaultRep & WER
// ============================================================================

var g_dbg_lock = SpinLock{};

pub const IMAGE_SECTION_HEADER = extern struct {
    Name: [8]u8,
    VirtualSize: u32,
    VirtualAddress: u32,
    SizeOfRawData: u32,
    PointerToRawData: u32,
    PointerToRelocations: u32,
    PointerToLinenumbers: u32,
    NumberOfRelocations: u16,
    NumberOfLinenumbers: u16,
    Characteristics: u32,
};

pub const IMAGE_FILE_HEADER = extern struct {
    Machine: u16,
    NumberOfSections: u16,
    TimeDateStamp: u32,
    PointerToSymbolTable: u32,
    NumberOfSymbols: u32,
    SizeOfOptionalHeader: u16,
    Characteristics: u16,
};

pub const IMAGE_DATA_DIRECTORY = extern struct {
    VirtualAddress: u32,
    Size: u32,
};

pub fn imageNtHeader(base: ?*anyopaque) ?*anyopaque {
    const p_raw = base orelse return null;
    const bytes: [*]const u8 = @ptrCast(p_raw);
    if (bytes[0] != 'M' or bytes[1] != 'Z') return null;
    const e_lfanew = std.mem.readInt(i32, bytes[0x3C..0x40], .little);
    if (e_lfanew < 0 or e_lfanew > 0x10000000) return null;
    const off: usize = @intCast(e_lfanew);
    if (bytes[off] != 'P' or bytes[off + 1] != 'E' or bytes[off + 2] != 0 or bytes[off + 3] != 0) return null;
    return @ptrCast(@constCast(bytes + off));
}

pub fn imageRvaToSection(nt_headers: ?*const anyopaque, _: ?*const anyopaque, rva: u32) ?*IMAGE_SECTION_HEADER {
    const nt_raw = nt_headers orelse return null;
    const nt: [*]const u8 = @ptrCast(nt_raw);
    if (nt[0] != 'P' or nt[1] != 'E' or nt[2] != 0 or nt[3] != 0) return null;
    const num_sec = std.mem.readInt(u16, nt[6..8], .little);
    const opt_size = std.mem.readInt(u16, nt[20..22], .little);
    const sec_base = nt + 4 + 20 + opt_size;
    for (0..num_sec) |i| {
        const s_ptr: *IMAGE_SECTION_HEADER = @ptrCast(@alignCast(@constCast(sec_base + i * 40)));
        const span = @max(s_ptr.VirtualSize, s_ptr.SizeOfRawData);
        if (rva >= s_ptr.VirtualAddress and rva < s_ptr.VirtualAddress + span) {
            return s_ptr;
        }
    }
    return null;
}

pub fn imageRvaToVa(nt_headers: ?*const anyopaque, base: ?*anyopaque, rva: u32, last_rva_section: ?*?*IMAGE_SECTION_HEADER) ?*anyopaque {
    const b = base orelse return null;
    var sec: ?*IMAGE_SECTION_HEADER = null;
    if (last_rva_section) |lrs| {
        if (lrs.*) |prev| {
            const span = @max(prev.VirtualSize, prev.SizeOfRawData);
            if (rva >= prev.VirtualAddress and rva < prev.VirtualAddress + span) sec = prev;
        }
    }
    if (sec == null) {
        sec = imageRvaToSection(nt_headers, base, rva);
        if (last_rva_section) |lrs| lrs.* = sec;
    }
    const s = sec orelse return null;
    const file_off: usize = s.PointerToRawData + (rva - s.VirtualAddress);
    const bytes: [*]u8 = @ptrCast(b);
    return @ptrCast(bytes + file_off);
}

pub fn imageDirectoryEntryToDataEx(base: ?*anyopaque, mapped_as_image: u8, dir_entry: u16, size: ?*u32, found_header: ?*?*IMAGE_SECTION_HEADER) ?*anyopaque {
    if (size) |sz| sz.* = 0;
    if (found_header) |fh| fh.* = null;
    const nt_ptr = imageNtHeader(base) orelse return null;
    const nt: [*]const u8 = @ptrCast(nt_ptr);
    const opt = nt + 24;
    const magic = std.mem.readInt(u16, opt[0..2], .little);
    const dir_offset: usize = if (magic == 0x20B) 112 else if (magic == 0x10B) 96 else return null;
    const num_rva = std.mem.readInt(u32, opt[dir_offset - 4 ..][0..4], .little);
    if (dir_entry >= num_rva or dir_entry >= 16) return null;
    const entry_off = dir_offset + @as(usize, dir_entry) * 8;
    const rva = std.mem.readInt(u32, opt[entry_off..][0..4], .little);
    const dir_sz = std.mem.readInt(u32, opt[entry_off + 4 ..][0..4], .little);
    if (rva == 0) return null;
    if (size) |sz| sz.* = dir_sz;
    if (mapped_as_image != 0) {
        if (found_header) |fh| fh.* = imageRvaToSection(nt_ptr, base, rva);
        const bytes: [*]u8 = @ptrCast(base.?);
        return @ptrCast(bytes + rva);
    }
    return imageRvaToVa(nt_ptr, base, rva, found_header);
}

pub fn checkSumMappedFile(base_address: ?*anyopaque, file_length: u32, header_sum: ?*u32, check_sum: ?*u32) ?*anyopaque {
    const b = base_address orelse return null;
    const bytes: [*]const u8 = @ptrCast(b);
    const nt_ptr = imageNtHeader(b);
    var checksum_off: ?usize = null;
    if (nt_ptr) |ntp| {
        const off = @intFromPtr(ntp) - @intFromPtr(b) + 24 + 64; // OptionalHeader.CheckSum offset is 64 for both PE32 and PE32+
        if (off + 4 <= file_length) {
            checksum_off = off;
            if (header_sum) |hs| hs.* = std.mem.readInt(u32, bytes[off..][0..4], .little);
        }
    } else {
        if (header_sum) |hs| hs.* = 0;
    }

    // Standard PE RFC-1071 16-bit folding checksum skipping the 4-byte CheckSum field
    var sum: u32 = 0;
    var i: usize = 0;
    while (i + 1 < file_length) : (i += 2) {
        const skip = if (checksum_off) |co| (i == co or i == co + 2) else false;
        const word: u32 = if (skip) 0 else std.mem.readInt(u16, bytes[i..][0..2], .little);
        sum += word;
        sum = (sum & 0xFFFF) + (sum >> 16);
    }
    if ((file_length & 1) != 0) {
        sum += bytes[file_length - 1];
        sum = (sum & 0xFFFF) + (sum >> 16);
    }
    sum = (sum & 0xFFFF) + (sum >> 16);
    if (check_sum) |cs| cs.* = sum + file_length;
    return nt_ptr;
}

// Symbol / Module Session Engine
const MAX_SYM_SESSIONS = 8;
const MAX_SYM_MODULES = 32;
const MAX_SYM_ENTRIES = 64;

const SymModule = struct {
    used: bool = false,
    base: u64 = 0,
    size: u32 = 0,
    name: [64]u8 = @splat(0),
    name_len: usize = 0,
    image_path: [260]u8 = @splat(0),
    image_path_len: usize = 0,
};

const SymEntry = struct {
    used: bool = false,
    addr: u64 = 0,
    size: u32 = 0,
    name: [128]u8 = @splat(0),
    name_len: usize = 0,
};

const SymSession = struct {
    used: bool = false,
    h_proc: usize = 0,
    search_path: [260]u8 = @splat(0),
    search_path_len: usize = 0,
    modules: [MAX_SYM_MODULES]SymModule = @splat(.{}),
    symbols: [MAX_SYM_ENTRIES]SymEntry = @splat(.{}),
};

var g_sym_sessions: [MAX_SYM_SESSIONS]SymSession = @splat(.{});
var g_sym_options: u32 = 0x00000006; // SYMOPT_UNDNAME | SYMOPT_DEFERRED_LOADS

pub const SYMBOL_INFO = extern struct {
    SizeOfStruct: u32,
    TypeIndex: u32,
    Reserved: [2]u64,
    Index: u32,
    Size: u32,
    ModBase: u64,
    Flags: u32,
    Value: u64,
    Address: u64,
    Register: u32,
    Scope: u32,
    Tag: u32,
    NameLen: u32,
    MaxNameLen: u32,
    Name: [1]u8,
};

pub const SYMBOL_INFOW = extern struct {
    SizeOfStruct: u32,
    TypeIndex: u32,
    Reserved: [2]u64,
    Index: u32,
    Size: u32,
    ModBase: u64,
    Flags: u32,
    Value: u64,
    Address: u64,
    Register: u32,
    Scope: u32,
    Tag: u32,
    NameLen: u32,
    MaxNameLen: u32,
    Name: [1]u16,
};

pub const IMAGEHLP_MODULE64_HEAD = extern struct {
    SizeOfStruct: u32,
    BaseOfImage: u64,
    ImageSize: u32,
    TimeDateStamp: u32,
    CheckSum: u32,
    NumSyms: u32,
    SymType: u32,
    ModuleName: [32]u8,
    ImageName: [256]u8,
    LoadedImageName: [256]u8,
};

pub const IMAGEHLP_LINE64 = extern struct {
    SizeOfStruct: u32,
    Key: ?*anyopaque,
    LineNumber: u32,
    FileName: ?[*:0]u8,
    Address: u64,
};

pub fn symSetOptions(opts: u32) u32 {
    g_dbg_lock.lock();
    defer g_dbg_lock.unlock();
    g_sym_options = opts;
    return g_sym_options;
}

pub fn symGetOptions() u32 {
    g_dbg_lock.lock();
    defer g_dbg_lock.unlock();
    return g_sym_options;
}

fn findSession(h_proc: usize) ?*SymSession {
    for (&g_sym_sessions) |*s| {
        if (s.used and s.h_proc == h_proc) return s;
    }
    return null;
}

pub fn symInitializeSlice(h_proc: usize, search_path: []const u8) i32 {
    g_dbg_lock.lock();
    defer g_dbg_lock.unlock();
    if (findSession(h_proc)) |s| {
        s.search_path_len = copyStrA(&s.search_path, 260, search_path);
        return 1;
    }
    for (&g_sym_sessions) |*s| {
        if (!s.used) {
            s.* = .{ .used = true, .h_proc = h_proc };
            s.search_path_len = copyStrA(&s.search_path, 260, if (search_path.len > 0) search_path else "C:\\Windows\\System32");
            return 1;
        }
    }
    return 0;
}

pub fn symCleanup(h_proc: usize) i32 {
    g_dbg_lock.lock();
    defer g_dbg_lock.unlock();
    const s = findSession(h_proc) orelse return 0;
    s.used = false;
    return 1;
}

pub fn symSetSearchPathSlice(h_proc: usize, path: []const u8) i32 {
    g_dbg_lock.lock();
    defer g_dbg_lock.unlock();
    const s = findSession(h_proc) orelse return 0;
    s.search_path_len = copyStrA(&s.search_path, 260, path);
    return 1;
}

pub fn symGetSearchPathSlice(h_proc: usize, out: []u8) i32 {
    g_dbg_lock.lock();
    defer g_dbg_lock.unlock();
    const s = findSession(h_proc) orelse return 0;
    _ = copyStrA(out.ptr, out.len, s.search_path[0..s.search_path_len]);
    return 1;
}

pub fn symLoadModuleSlice(h_proc: usize, image_name: []const u8, mod_name: []const u8, base_addr: u64, size: u32) u64 {
    g_dbg_lock.lock();
    defer g_dbg_lock.unlock();
    const s = findSession(h_proc) orelse return 0;
    const base = if (base_addr != 0) base_addr else 0x10000000;
    const sz = if (size != 0) size else 0x10000;
    for (&s.modules) |*m| {
        if (m.used and m.base == base) return base;
    }
    for (&s.modules) |*m| {
        if (!m.used) {
            m.used = true;
            m.base = base;
            m.size = sz;
            const effective_name = if (mod_name.len > 0) mod_name else image_name;
            m.name_len = copyStrA(&m.name, 64, effective_name);
            m.image_path_len = copyStrA(&m.image_path, 260, image_name);
            return base;
        }
    }
    return 0;
}

pub fn symUnloadModule64(h_proc: usize, base_addr: u64) i32 {
    g_dbg_lock.lock();
    defer g_dbg_lock.unlock();
    const s = findSession(h_proc) orelse return 0;
    for (&s.modules) |*m| {
        if (m.used and m.base == base_addr) {
            m.used = false;
            return 1;
        }
    }
    return 0;
}

pub fn symGetModuleBase64(h_proc: usize, addr: u64) u64 {
    g_dbg_lock.lock();
    defer g_dbg_lock.unlock();
    const s = findSession(h_proc) orelse return 0;
    for (s.modules) |m| {
        if (m.used and addr >= m.base and addr < m.base + m.size) return m.base;
    }
    return 0;
}

pub fn symGetModuleInfo64(h_proc: usize, addr: u64, info: ?*IMAGEHLP_MODULE64_HEAD) i32 {
    const out = info orelse return 0;
    g_dbg_lock.lock();
    defer g_dbg_lock.unlock();
    const s = findSession(h_proc) orelse return 0;
    for (s.modules) |m| {
        if (m.used and addr >= m.base and addr < m.base + m.size) {
            out.BaseOfImage = m.base;
            out.ImageSize = m.size;
            out.SymType = 3; // SymPdb
            _ = copyStrA(&out.ModuleName, 32, m.name[0..m.name_len]);
            _ = copyStrA(&out.ImageName, 256, m.image_path[0..m.image_path_len]);
            _ = copyStrA(&out.LoadedImageName, 256, m.image_path[0..m.image_path_len]);
            return 1;
        }
    }
    return 0;
}

pub fn symAddSymbolSlice(h_proc: usize, name: []const u8, addr: u64, size: u32) i32 {
    g_dbg_lock.lock();
    defer g_dbg_lock.unlock();
    const s = findSession(h_proc) orelse return 0;
    for (&s.symbols) |*sym| {
        if (!sym.used) {
            sym.used = true;
            sym.addr = addr;
            sym.size = if (size != 0) size else 16;
            sym.name_len = copyStrA(&sym.name, 128, name);
            return 1;
        }
    }
    return 0;
}

pub fn symFromAddrA(h_proc: usize, addr: u64, displacement: ?*u64, sym_info: ?*SYMBOL_INFO) i32 {
    const out = sym_info orelse return 0;
    g_dbg_lock.lock();
    defer g_dbg_lock.unlock();
    const s = findSession(h_proc) orelse return 0;

    var best: ?*const SymEntry = null;
    for (&s.symbols) |*sym| {
        if (sym.used and sym.addr <= addr and (addr - sym.addr) < @max(sym.size, 0x1000)) {
            if (best == null or sym.addr > best.?.addr) best = sym;
        }
    }
    const max_name: usize = if (out.MaxNameLen > 0) out.MaxNameLen else 1;
    const name_dst: [*]u8 = @ptrCast(&out.Name);
    if (best) |b| {
        out.Address = b.addr;
        out.Size = b.size;
        out.ModBase = 0;
        for (s.modules) |m| {
            if (m.used and addr >= m.base and addr < m.base + m.size) {
                out.ModBase = m.base;
                break;
            }
        }
        const written = copyStrA(name_dst, max_name, b.name[0..b.name_len]);
        out.NameLen = @intCast(written);
        if (displacement) |d| d.* = addr - b.addr;
        return 1;
    }
    for (s.modules) |m| {
        if (m.used and addr >= m.base and addr < m.base + m.size) {
            out.Address = m.base;
            out.ModBase = m.base;
            out.Size = m.size;
            const written = copyStrA(name_dst, max_name, m.name[0..m.name_len]);
            out.NameLen = @intCast(written);
            if (displacement) |d| d.* = addr - m.base;
            return 1;
        }
    }
    return 0;
}

pub fn symFromNameA(h_proc: usize, name: []const u8, sym_info: ?*SYMBOL_INFO) i32 {
    const out = sym_info orelse return 0;
    g_dbg_lock.lock();
    defer g_dbg_lock.unlock();
    const s = findSession(h_proc) orelse return 0;
    for (s.symbols) |sym| {
        if (sym.used and eqlIgnoreCaseA(sym.name[0..sym.name_len], name)) {
            out.Address = sym.addr;
            out.Size = sym.size;
            const max_name: usize = if (out.MaxNameLen > 0) out.MaxNameLen else 1;
            const name_dst: [*]u8 = @ptrCast(&out.Name);
            out.NameLen = @intCast(copyStrA(name_dst, max_name, sym.name[0..sym.name_len]));
            return 1;
        }
    }
    return 0;
}

// MSVC C++ Symbol Undecorator (from-scratch parser for ?name@scope@@... forms)
fn decodeMsvcType(s: []const u8, pos: *usize) []const u8 {
    if (pos.* >= s.len) return "void";
    const c = s[pos.*];
    pos.* += 1;
    return switch (c) {
        'X' => "void",
        'C' => "signed char",
        'D' => "char",
        'E' => "unsigned char",
        'F' => "short",
        'G' => "unsigned short",
        'H' => "int",
        'I' => "unsigned int",
        'J' => "long",
        'K' => "unsigned long",
        'M' => "float",
        'N' => "double",
        'O' => "long double",
        '_' => blk: {
            if (pos.* < s.len) {
                const c2 = s[pos.*];
                pos.* += 1;
                break :blk switch (c2) {
                    'N' => "bool",
                    'J' => "__int64",
                    'K' => "unsigned __int64",
                    'W' => "wchar_t",
                    else => "int",
                };
            }
            break :blk "int";
        },
        'P', 'Q', 'A' => blk: {
            if (pos.* < s.len and (s[pos.*] == 'E' or s[pos.*] == 'A' or s[pos.*] == 'B')) pos.* += 1;
            if (pos.* < s.len and (s[pos.*] == 'A' or s[pos.*] == 'B')) pos.* += 1;
            _ = decodeMsvcType(s, pos);
            break :blk if (c == 'A') "void &" else "void *";
        },
        else => "int",
    };
}

pub fn unDecorateSymbolNameSlice(name: []const u8, out: []u8, flags: u32) u32 {
    if (out.len == 0) return 0;
    if (name.len < 2 or name[0] != '?') {
        return @intCast(copyStrA(out.ptr, out.len, name));
    }

    var pos: usize = 1;
    var is_ctor = false;
    var is_dtor = false;
    var parts: [16][]const u8 = undefined;
    var part_count: usize = 0;

    if (pos + 2 <= name.len and name[pos] == '?') {
        if (name[pos + 1] == '0') {
            is_ctor = true;
            pos += 2;
        } else if (name[pos + 1] == '1') {
            is_dtor = true;
            pos += 2;
        }
    }

    while (pos < name.len and part_count < parts.len) {
        if (name[pos] == '@') {
            pos += 1;
            break;
        }
        const start = pos;
        while (pos < name.len and name[pos] != '@') : (pos += 1) {}
        parts[part_count] = name[start..pos];
        part_count += 1;
        if (pos < name.len and name[pos] == '@') pos += 1;
    }

    var qual_buf: [256]u8 = undefined;
    var qlen: usize = 0;
    // Parts are stored innermost-first; emit outermost-first
    var pi: usize = part_count;
    while (pi > 0) {
        pi -= 1;
        if (qlen > 0 and qlen + 2 < qual_buf.len) {
            qual_buf[qlen] = ':';
            qual_buf[qlen + 1] = ':';
            qlen += 2;
        }
        const seg = parts[pi];
        const c = @min(seg.len, qual_buf.len - qlen);
        @memcpy(qual_buf[qlen .. qlen + c], seg[0..c]);
        qlen += c;
    }
    if ((is_ctor or is_dtor) and part_count > 0) {
        const cls = parts[0];
        if (qlen + 3 + cls.len < qual_buf.len) {
            qual_buf[qlen] = ':';
            qual_buf[qlen + 1] = ':';
            qlen += 2;
            if (is_dtor) {
                qual_buf[qlen] = '~';
                qlen += 1;
            }
            @memcpy(qual_buf[qlen .. qlen + cls.len], cls);
            qlen += cls.len;
        }
    }

    const name_only = (flags & 0x1000) != 0; // UNDNAME_NAME_ONLY
    if (name_only or pos >= name.len) {
        return @intCast(copyStrA(out.ptr, out.len, qual_buf[0..qlen]));
    }

    var access: []const u8 = "";
    var cc: []const u8 = "__cdecl";
    if (pos < name.len) {
        switch (name[pos]) {
            'Q' => {
                access = "public: ";
                pos += 1;
            },
            'I' => {
                access = "protected: ";
                pos += 1;
            },
            'A' => {
                access = "private: ";
                pos += 1;
            },
            'Y' => pos += 1,
            else => {},
        }
    }
    // Skip x64 'E' modifier if present
    if (pos < name.len and name[pos] == 'E') pos += 1;
    // Skip const/volatile 'A'/'B' for member fn
    if (access.len > 0 and pos < name.len and (name[pos] == 'A' or name[pos] == 'B')) pos += 1;
    if (pos < name.len) {
        switch (name[pos]) {
            'A' => {
                cc = "__cdecl";
                pos += 1;
            },
            'G' => {
                cc = "__stdcall";
                pos += 1;
            },
            'I' => {
                cc = "__fastcall";
                pos += 1;
            },
            'E' => {
                cc = "__thiscall";
                pos += 1;
            },
            else => {},
        }
    }

    const ret_type: []const u8 = if (is_ctor or is_dtor) "" else decodeMsvcType(name, &pos);

    var args_buf: [256]u8 = undefined;
    var alen: usize = 0;
    if (pos < name.len and name[pos] == 'X') {
        const v = "void";
        @memcpy(args_buf[0..v.len], v);
        alen = v.len;
    } else {
        while (pos < name.len and name[pos] != '@' and name[pos] != 'Z') {
            const t = decodeMsvcType(name, &pos);
            if (alen > 0 and alen + 2 < args_buf.len) {
                args_buf[alen] = ',';
                args_buf[alen + 1] = ' ';
                alen += 2;
            }
            const c = @min(t.len, args_buf.len - alen);
            @memcpy(args_buf[alen .. alen + c], t[0..c]);
            alen += c;
        }
    }

    var final_buf: [512]u8 = undefined;
    const formatted = if (ret_type.len > 0)
        (std.fmt.bufPrint(&final_buf, "{s}{s} {s} {s}({s})", .{ access, ret_type, cc, qual_buf[0..qlen], args_buf[0..alen] }) catch qual_buf[0..qlen])
    else
        (std.fmt.bufPrint(&final_buf, "{s}{s} {s}({s})", .{ access, cc, qual_buf[0..qlen], args_buf[0..alen] }) catch qual_buf[0..qlen]);
    return @intCast(copyStrA(out.ptr, out.len, formatted));
}

// MiniDump header builder (generates valid 64-byte MDMP header + directory)
pub fn buildMiniDumpHeader(out: *[64]u8) void {
    @memset(out, 0);
    // Signature "MDMP"
    out[0] = 'M';
    out[1] = 'D';
    out[2] = 'M';
    out[3] = 'P';
    std.mem.writeInt(u16, out[4..6], 0xA793, .little); // Version
    std.mem.writeInt(u16, out[6..8], 0x0000, .little); // ImplementationVersion
    std.mem.writeInt(u32, out[8..12], 1, .little); // NumberOfStreams
    std.mem.writeInt(u32, out[12..16], 32, .little); // StreamDirectoryRva
    // Stream 0 at offset 32: SystemInfoStream (type = 7)
    std.mem.writeInt(u32, out[32..36], 7, .little);
    std.mem.writeInt(u32, out[36..40], 16, .little);
    std.mem.writeInt(u32, out[40..44], 48, .little);
    // SystemInfo at offset 48: ProcessorArchitecture = 9 (AMD64)
    std.mem.writeInt(u16, out[48..50], 9, .little);
}

// WER (Windows Error Reporting) handle engine
const MAX_WER_REPORTS = 16;
const WerReport = struct {
    used: bool = false,
    event_type: [64]u16 = @splat(0),
    file_count: u32 = 0,
    submitted: bool = false,
};
var g_wer_reports: [MAX_WER_REPORTS]WerReport = @splat(.{});
var g_wer_mem_blocks: [32]usize = @splat(0);

pub fn werReportCreate(event_type: ?[*:0]const u16, ph_report: ?*usize) i32 {
    const out = ph_report orelse return E_INVALIDARG;
    out.* = 0;
    const et = event_type orelse return E_INVALIDARG;
    g_dbg_lock.lock();
    defer g_dbg_lock.unlock();
    for (&g_wer_reports, 0..) |*r, idx| {
        if (!r.used) {
            r.* = .{ .used = true };
            _ = copyStrW(&r.event_type, 64, sliceFromZW(et));
            out.* = 0x7E01 + idx;
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}

pub fn werReportAddFile(h: usize, path: ?[*:0]const u16) i32 {
    if (path == null or h < 0x7E01 or h > 0x7E00 + MAX_WER_REPORTS) return E_INVALIDARG;
    g_dbg_lock.lock();
    defer g_dbg_lock.unlock();
    const r = &g_wer_reports[h - 0x7E01];
    if (!r.used) return E_HANDLE;
    r.file_count +|= 1;
    return S_OK;
}

pub fn werReportSubmit(h: usize, p_result: ?*u32) i32 {
    if (h < 0x7E01 or h > 0x7E00 + MAX_WER_REPORTS) return E_HANDLE;
    g_dbg_lock.lock();
    defer g_dbg_lock.unlock();
    const r = &g_wer_reports[h - 0x7E01];
    if (!r.used) return E_HANDLE;
    r.submitted = true;
    if (p_result) |pr| pr.* = 4; // WerReportUploaded
    return S_OK;
}

pub fn werReportCloseHandle(h: usize) i32 {
    if (h < 0x7E01 or h > 0x7E00 + MAX_WER_REPORTS) return E_HANDLE;
    g_dbg_lock.lock();
    defer g_dbg_lock.unlock();
    const r = &g_wer_reports[h - 0x7E01];
    if (!r.used) return E_HANDLE;
    r.used = false;
    return S_OK;
}

pub fn werRegisterMemoryBlock(addr: ?*const anyopaque, size: u32) i32 {
    const p = addr orelse return E_INVALIDARG;
    if (size == 0) return E_INVALIDARG;
    g_dbg_lock.lock();
    defer g_dbg_lock.unlock();
    for (&g_wer_mem_blocks) |*slot| {
        if (slot.* == 0) {
            slot.* = @intFromPtr(p);
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}

pub fn werUnregisterMemoryBlock(addr: ?*const anyopaque) i32 {
    const p = addr orelse return E_INVALIDARG;
    const a = @intFromPtr(p);
    g_dbg_lock.lock();
    defer g_dbg_lock.unlock();
    for (&g_wer_mem_blocks) |*slot| {
        if (slot.* == a) {
            slot.* = 0;
            return S_OK;
        }
    }
    return E_INVALIDARG;
}

// ============================================================================
// Unit Tests
// ============================================================================

test "shell_core KnownFolder, CSIDL, and PIDL round-trip" {
    var out_a: [260]u8 = @splat(0);
    try std.testing.expectEqual(S_OK, shGetFolderPathA(0x25, &out_a));
    try std.testing.expectEqualStrings("C:\\Windows\\System32", std.mem.sliceTo(&out_a, 0));

    var p_known: ?[*:0]u16 = null;
    try std.testing.expectEqual(S_OK, shGetKnownFolderPath(&FOLDERID_SavedGames, 0, 0, &p_known));
    try std.testing.expect(p_known != null);
    var abuf: [260]u8 = undefined;
    try std.testing.expectEqualStrings("C:\\Users\\Vodka\\Saved Games", wToAsciiSlice(sliceFromZW(p_known), &abuf));

    const pidl1 = ilCreateFromPathA("C:\\Users\\Vodka").?;
    const pidl2 = ilCreateFromPathA("Documents\\Save.dat").?;
    const combined = ilCombine(pidl1, pidl2).?;
    try std.testing.expect(ilGetSize(combined) > ilGetSize(pidl1));

    var path_out: [260]u8 = @splat(0);
    try std.testing.expectEqual(@as(i32, 1), shGetPathFromIDListA(combined, &path_out));
    try std.testing.expectEqualStrings("C:\\Users\\Vodka\\Documents\\Save.dat", std.mem.sliceTo(&path_out, 0));

    ilFree(combined);
    ilFree(pidl2);
    ilFree(pidl1);
}

test "shell_core CommandLineToArgvW Win32 quoting and backslash rules" {
    const cmd = std.unicode.utf8ToUtf16LeStringLiteral("\"C:\\Program Files\\app.exe\" \"hello \\\"world\\\"\" a\\\\\"b\" c\\\\\\d");
    var argc: i32 = 0;
    const argv = commandLineToArgvW(cmd, &argc).?;
    try std.testing.expectEqual(@as(i32, 4), argc);

    var b0: [128]u8 = undefined;
    var b1: [128]u8 = undefined;
    var b2: [128]u8 = undefined;
    var b3: [128]u8 = undefined;
    try std.testing.expectEqualStrings("C:\\Program Files\\app.exe", wToAsciiSlice(sliceFromZW(argv[0]), &b0));
    try std.testing.expectEqualStrings("hello \"world\"", wToAsciiSlice(sliceFromZW(argv[1]), &b1));
    try std.testing.expectEqualStrings("a\\b", wToAsciiSlice(sliceFromZW(argv[2]), &b2));
    try std.testing.expectEqualStrings("c\\\\\\d", wToAsciiSlice(sliceFromZW(argv[3]), &b3));
}

test "shell_core Shlwapi path canonicalize, match spec, URL, MemStream, and registry" {
    var buf: [260]u8 = @splat(0);
    try std.testing.expectEqual(@as(i32, 1), pathCanonicalizeA(&buf, "C:\\foo\\bar\\..\\baz\\.\\file.txt"));
    try std.testing.expectEqualStrings("C:\\foo\\baz\\file.txt", std.mem.sliceTo(&buf, 0));

    try std.testing.expect(pathMatchSpecSlice("report_2026.PDF", "*.txt; *.pdf"));
    try std.testing.expect(!pathMatchSpecSlice("image.png", "*.txt;*.pdf"));

    var ubuf: [260]u8 = @splat(0);
    const ulen = urlCombineSlice("https://example.com/a/b/index.html", "../c/page.html?x=1", &ubuf).?;
    try std.testing.expectEqualStrings("https://example.com/a/c/page.html?x=1", ubuf[0..ulen]);

    var pbuf: [260]u8 = @splat(0);
    const plen = pathCreateFromUrlSlice("file:///C:/Program%20Files/Vodka/app.exe", &pbuf).?;
    try std.testing.expectEqualStrings("C:\\Program Files\\Vodka\\app.exe", pbuf[0..plen]);

    // SHCreateMemStream read/write/seek
    const stm = shCreateMemStream("Hello", 5).?;
    const obj: *const com_base.ComObject = @ptrCast(@alignCast(stm));
    const vtbl: *const IStreamVtbl = @ptrCast(@alignCast(obj.lpVtbl));
    var rbuf: [16]u8 = @splat(0);
    var nread: u32 = 0;
    try std.testing.expectEqual(S_OK, vtbl.Read(stm, &rbuf, 5, &nread));
    try std.testing.expectEqualStrings("Hello", rbuf[0..nread]);
    _ = vtbl.Release(stm);

    // SHSetValue / SHGetValue
    const val = "VodkaValue";
    try std.testing.expectEqual(ERROR_SUCCESS, shSetValueRaw(0x80000001, "Software\\Vodka", "Theme", 1, val.ptr, @intCast(val.len + 1)));
    var rtype: u32 = 0;
    var rdata: [64]u8 = @splat(0);
    var rsize: u32 = 64;
    try std.testing.expectEqual(ERROR_SUCCESS, shGetValueRaw(0x80000001, "Software\\Vodka", "Theme", &rtype, &rdata, &rsize));
    try std.testing.expectEqualStrings("VodkaValue", std.mem.sliceTo(&rdata, 0));
}

test "shell_core ComCtl32 ImageList, DSA, DPA, and Window Subclassing" {
    const il = imageListCreate(32, 32, 0x20, 4, 4);
    try std.testing.expect(il != 0);
    try std.testing.expectEqual(@as(i32, 0), imageListAdd(il, 0x111, 0, 0));
    try std.testing.expectEqual(@as(i32, 1), imageListAdd(il, 0x222, 0, 0));
    try std.testing.expectEqual(@as(i32, 2), imageListGetImageCount(il));
    try std.testing.expectEqual(@as(i32, 1), imageListRemove(il, 0));
    try std.testing.expectEqual(@as(i32, 1), imageListGetImageCount(il));
    try std.testing.expectEqual(@as(i32, 1), imageListDestroy(il));

    const dsa = dsaCreate(@sizeOf(u32), 4);
    try std.testing.expect(dsa != 0);
    const v1: u32 = 0x12345678;
    try std.testing.expectEqual(@as(i32, 0), dsaInsertItem(dsa, 0, std.mem.asBytes(&v1).ptr));
    var out_v: u32 = 0;
    try std.testing.expectEqual(@as(i32, 1), dsaGetItem(dsa, 0, std.mem.asBytes(&out_v).ptr));
    try std.testing.expectEqual(@as(u32, 0x12345678), out_v);
    try std.testing.expectEqual(@as(i32, 1), dsaDestroy(dsa));

    const dpa = dpaCreate(4);
    var dummy: u32 = 42;
    try std.testing.expectEqual(@as(i32, 0), dpaInsertPtr(dpa, 0x7FFFFFFF, &dummy));
    try std.testing.expectEqual(@as(?*anyopaque, &dummy), dpaGetPtr(dpa, 0));
    try std.testing.expectEqual(@as(i32, 1), dpaDestroy(dpa));
}

test "shell_core MSI record/database/view and Cabinet header parser" {
    const rec = msiCreateRecord(2);
    try std.testing.expect(rec != 0);
    try std.testing.expectEqual(ERROR_SUCCESS, msiRecordSetInteger(rec, 1, 777));
    try std.testing.expectEqual(@as(i32, 777), msiRecordGetInteger(rec, 1));
    try std.testing.expectEqual(ERROR_SUCCESS, msiRecordSetStringSlice(rec, 2, "VodkaMSI"));
    var sbuf: [64]u8 = @splat(0);
    _ = msiRecordGetStringSlice(rec, 2, &sbuf);
    try std.testing.expectEqualStrings("VodkaMSI", std.mem.sliceTo(&sbuf, 0));

    var hdb: u32 = 0;
    try std.testing.expectEqual(ERROR_SUCCESS, msiOpenDatabaseSlice("test.msi", &hdb));
    var hview: u32 = 0;
    try std.testing.expectEqual(ERROR_SUCCESS, msiDatabaseOpenViewSlice(hdb, "SELECT * FROM Property", &hview));
    try std.testing.expectEqual(ERROR_SUCCESS, msiViewExecute(hview, 0));
    var hrow: u32 = 0;
    try std.testing.expectEqual(ERROR_SUCCESS, msiViewFetch(hview, &hrow));
    _ = msiRecordGetStringSlice(hrow, 1, &sbuf);
    try std.testing.expectEqualStrings("ProductName", std.mem.sliceTo(&sbuf, 0));
    _ = msiCloseAllHandles();

    // Cabinet MSCF header test
    var cab_hdr: [36]u8 = @splat(0);
    @memcpy(cab_hdr[0..4], "MSCF");
    std.mem.writeInt(i32, cab_hdr[8..12], 4096, .little);
    std.mem.writeInt(u16, cab_hdr[26..28], 1, .little);
    std.mem.writeInt(u16, cab_hdr[28..30], 3, .little);
    var cab_info: FDICABINETINFO = undefined;
    try std.testing.expect(parseCabHeader(&cab_hdr, &cab_info));
    try std.testing.expectEqual(@as(i32, 4096), cab_info.cbCabinet);
    try std.testing.expectEqual(@as(u16, 3), cab_info.cFiles);
}

test "shell_core SetupAPI device tree, INF parser, DbgHelp PE/symbols/undecorator, and WER" {
    const hdev = setupDiCreateDeviceInfoList(null);
    var dinfo = SP_DEVINFO_DATA{ .cbSize = @sizeOf(SP_DEVINFO_DATA), .ClassGuid = undefined, .DevInst = 0, .Reserved = 0 };
    try std.testing.expectEqual(@as(i32, 1), setupDiEnumDeviceInfo(hdev, 0, &dinfo));
    try std.testing.expectEqual(@as(u32, 1), dinfo.DevInst);
    try std.testing.expectEqual(@as(i32, 1), setupDiDestroyDeviceInfoList(hdev));

    const hinf = parseInfFromBuffer("[Strings]\nAppName=\"Vodka\", 42\n");
    var ictx: INFCONTEXT = undefined;
    try std.testing.expectEqual(@as(i32, 1), setupFindFirstLineSlice(hinf, "Strings", "AppName", &ictx));
    var fbuf: [64]u8 = @splat(0);
    _ = setupGetStringFieldSlice(&ictx, 1, &fbuf);
    try std.testing.expectEqualStrings("Vodka", std.mem.sliceTo(&fbuf, 0));
    var ival: i32 = 0;
    try std.testing.expectEqual(@as(i32, 1), setupGetIntField(&ictx, 2, &ival));
    try std.testing.expectEqual(@as(i32, 42), ival);
    setupCloseInfFile(hinf);

    // DbgHelp PE CheckSum & Symbol Undecorator
    var fake_pe: [512]u8 = @splat(0);
    fake_pe[0] = 'M';
    fake_pe[1] = 'Z';
    std.mem.writeInt(i32, fake_pe[0x3C..0x40], 0x80, .little);
    fake_pe[0x80] = 'P';
    fake_pe[0x81] = 'E';
    std.mem.writeInt(u16, fake_pe[0x80 + 24 ..][0..2], 0x20B, .little);
    var hsum: u32 = 0;
    var csum: u32 = 0;
    try std.testing.expect(checkSumMappedFile(&fake_pe, 512, &hsum, &csum) != null);
    try std.testing.expect(csum > 512);

    var undec: [128]u8 = @splat(0);
    const ulen = unDecorateSymbolNameSlice("?bar@Foo@@QEAAXH@Z", &undec, 0);
    try std.testing.expect(ulen > 0);
    try std.testing.expectEqualStrings("public: void __cdecl Foo::bar(int)", undec[0..ulen]);

    // WER lifecycle
    var hwer: usize = 0;
    const et = std.unicode.utf8ToUtf16LeStringLiteral("VodkaCrash");
    try std.testing.expectEqual(S_OK, werReportCreate(et, &hwer));
    try std.testing.expectEqual(S_OK, werReportAddFile(hwer, et));
    var wres: u32 = 0;
    try std.testing.expectEqual(S_OK, werReportSubmit(hwer, &wres));
    try std.testing.expectEqual(@as(u32, 4), wres);
    try std.testing.expectEqual(S_OK, werReportCloseHandle(hwer));
}
