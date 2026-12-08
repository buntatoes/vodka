// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE shell32.dll (x86_64, i386, aarch64).
// From-scratch Shell API: Known Folders, CSIDL, PIDL manipulation,
// CommandLineToArgvW, ShellExecute/Ex, SHFileOperation, NotifyIcon,
// SHCreateDirectoryEx, SHGetFileInfo, ExtractIcon/Ex, DragDrop,
// IShellItem/IShellFolder COM, and AppUserModelID backed by shell_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const com_base = common.com_base;
const core = @import("shell/shell_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const SHELLEXECUTEINFOA = extern struct {
    cbSize: u32,
    fMask: u32,
    hwnd: usize,
    lpVerb: ?[*:0]const u8,
    lpFile: ?[*:0]const u8,
    lpParameters: ?[*:0]const u8,
    lpDirectory: ?[*:0]const u8,
    nShow: i32,
    hInstApp: usize,
    lpIDList: ?*anyopaque,
    lpClass: ?[*:0]const u8,
    hkeyClass: usize,
    dwHotKey: u32,
    hIconOrMonitor: usize,
    hProcess: usize,
};

pub const SHELLEXECUTEINFOW = extern struct {
    cbSize: u32,
    fMask: u32,
    hwnd: usize,
    lpVerb: ?[*:0]const u16,
    lpFile: ?[*:0]const u16,
    lpParameters: ?[*:0]const u16,
    lpDirectory: ?[*:0]const u16,
    nShow: i32,
    hInstApp: usize,
    lpIDList: ?*anyopaque,
    lpClass: ?[*:0]const u16,
    hkeyClass: usize,
    dwHotKey: u32,
    hIconOrMonitor: usize,
    hProcess: usize,
};

pub const SHFILEOPSTRUCTA = extern struct {
    hwnd: usize,
    wFunc: u32,
    pFrom: ?[*:0]const u8,
    pTo: ?[*:0]const u8,
    fFlags: u16,
    fAnyOperationsAborted: i32,
    hNameMappings: ?*anyopaque,
    lpszProgressTitle: ?[*:0]const u8,
};

pub const SHFILEOPSTRUCTW = extern struct {
    hwnd: usize,
    wFunc: u32,
    pFrom: ?[*:0]const u16,
    pTo: ?[*:0]const u16,
    fFlags: u16,
    fAnyOperationsAborted: i32,
    hNameMappings: ?*anyopaque,
    lpszProgressTitle: ?[*:0]const u16,
};

pub const SHFILEINFOA = extern struct {
    hIcon: usize,
    iIcon: i32,
    dwAttributes: u32,
    szDisplayName: [260]u8,
    szTypeName: [80]u8,
};

pub const SHFILEINFOW = extern struct {
    hIcon: usize,
    iIcon: i32,
    dwAttributes: u32,
    szDisplayName: [260]u16,
    szTypeName: [80]u16,
};

pub const DLLVERSIONINFO = extern struct {
    cbSize: u32,
    dwMajorVersion: u32,
    dwMinorVersion: u32,
    dwBuildNumber: u32,
    dwPlatformID: u32,
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn DllGetVersion(pdvi: ?*DLLVERSIONINFO) callconv(win_cc) i32 {
    const dvi = pdvi orelse return abi.E_INVALIDARG;
    dvi.dwMajorVersion = 10;
    dvi.dwMinorVersion = 0;
    dvi.dwBuildNumber = 19045;
    dvi.dwPlatformID = 2;
    return abi.S_OK;
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return abi.S_OK;
}

pub export fn DllGetClassObject(rclsid: ?*const abi.Guid, riid: ?*const abi.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    return com_base.defaultGetClassObject(&.{}, rclsid, riid, ppv);
}

// Known Folders & CSIDL
pub export fn SHGetFolderPathA(_: usize, csidl: i32, _: usize, _: u32, out_path: ?[*]u8) callconv(win_cc) i32 {
    return core.shGetFolderPathA(csidl, out_path);
}

pub export fn SHGetFolderPathW(_: usize, csidl: i32, _: usize, _: u32, out_path: ?[*]u16) callconv(win_cc) i32 {
    return core.shGetFolderPathW(csidl, out_path);
}

pub export fn SHGetKnownFolderPath(rfid: ?*const abi.Guid, flags: u32, htoken: usize, ppsz_path: ?*?[*:0]u16) callconv(win_cc) i32 {
    return core.shGetKnownFolderPath(rfid, flags, htoken, ppsz_path);
}

pub export fn SHGetSpecialFolderPathA(_: usize, out_path: ?[*]u8, csidl: i32, _: i32) callconv(win_cc) i32 {
    return if (core.shGetFolderPathA(csidl, out_path) == abi.S_OK) 1 else 0;
}

pub export fn SHGetSpecialFolderPathW(_: usize, out_path: ?[*]u16, csidl: i32, _: i32) callconv(win_cc) i32 {
    return if (core.shGetFolderPathW(csidl, out_path) == abi.S_OK) 1 else 0;
}

pub export fn SHGetSpecialFolderLocation(_: usize, csidl: i32, ppidl: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.shGetSpecialFolderLocation(csidl, ppidl);
}

// PIDL manipulation
pub export fn SHGetPathFromIDListA(pidl: ?*const anyopaque, out_path: ?[*]u8) callconv(win_cc) i32 {
    return core.shGetPathFromIDListA(pidl, out_path);
}

pub export fn SHGetPathFromIDListW(pidl: ?*const anyopaque, out_path: ?[*]u16) callconv(win_cc) i32 {
    return core.shGetPathFromIDListW(pidl, out_path);
}

pub export fn ILCreateFromPathA(path: ?[*:0]const u8) callconv(win_cc) ?*anyopaque {
    return core.ilCreateFromPathA(path);
}

pub export fn ILCreateFromPathW(path: ?[*:0]const u16) callconv(win_cc) ?*anyopaque {
    return core.ilCreateFromPathW(path);
}

pub export fn ILFree(pidl: ?*anyopaque) callconv(win_cc) void {
    core.ilFree(pidl);
}

pub export fn SHFree(ptr: ?*anyopaque) callconv(win_cc) void {
    core.ilFree(ptr);
}

pub export fn ILClone(pidl: ?*const anyopaque) callconv(win_cc) ?*anyopaque {
    return core.ilClone(pidl);
}

pub export fn ILCombine(pidl1: ?*const anyopaque, pidl2: ?*const anyopaque) callconv(win_cc) ?*anyopaque {
    return core.ilCombine(pidl1, pidl2);
}

pub export fn ILGetSize(pidl: ?*const anyopaque) callconv(win_cc) u32 {
    return core.ilGetSize(pidl);
}

// CommandLineToArgvW
pub export fn CommandLineToArgvW(cmd_line: ?[*:0]const u16, p_num_args: ?*i32) callconv(win_cc) ?[*]?[*:0]u16 {
    return core.commandLineToArgvW(cmd_line, p_num_args);
}

// ShellExecute & SHFileOperation
pub export fn ShellExecuteA(_: usize, _: ?[*:0]const u8, file: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, _: i32) callconv(win_cc) usize {
    return if (file != null) 42 else 2;
}

pub export fn ShellExecuteW(_: usize, _: ?[*:0]const u16, file: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: i32) callconv(win_cc) usize {
    return if (file != null) 42 else 2;
}

pub export fn ShellExecuteExA(p_exec: ?*SHELLEXECUTEINFOA) callconv(win_cc) i32 {
    const info = p_exec orelse return 0;
    if (info.cbSize < @sizeOf(u32) * 4) return 0;
    info.hInstApp = 42;
    info.hProcess = 0;
    return 1;
}

pub export fn ShellExecuteExW(p_exec: ?*SHELLEXECUTEINFOW) callconv(win_cc) i32 {
    const info = p_exec orelse return 0;
    if (info.cbSize < @sizeOf(u32) * 4) return 0;
    info.hInstApp = 42;
    info.hProcess = 0;
    return 1;
}

pub export fn SHFileOperationA(lp_op: ?*SHFILEOPSTRUCTA) callconv(win_cc) i32 {
    const op = lp_op orelse return @intCast(core.ERROR_INVALID_PARAMETER);
    op.fAnyOperationsAborted = 0;
    if (op.wFunc == 2 and op.pTo != null) { // FO_COPY
        _ = core.vfsRegisterPath(core.sliceFromZ(op.pTo), false);
    }
    return 0;
}

pub export fn SHFileOperationW(lp_op: ?*SHFILEOPSTRUCTW) callconv(win_cc) i32 {
    const op = lp_op orelse return @intCast(core.ERROR_INVALID_PARAMETER);
    op.fAnyOperationsAborted = 0;
    if (op.wFunc == 2 and op.pTo != null) {
        var abuf: [260]u8 = undefined;
        _ = core.vfsRegisterPath(core.wToAsciiSlice(core.sliceFromZW(op.pTo), &abuf), false);
    }
    return 0;
}

// Tray Icons
pub export fn Shell_NotifyIconA(dw_message: u32, lp_data: ?*const core.NOTIFYICONDATAA_HEAD) callconv(win_cc) i32 {
    const d = lp_data orelse return 0;
    const tip = std.mem.sliceTo(&d.szTip, 0);
    return core.shellNotifyIcon(dw_message, d.hWnd, d.uID, d.uFlags, d.uCallbackMessage, d.hIcon, tip);
}

pub export fn Shell_NotifyIconW(dw_message: u32, lp_data: ?*const core.NOTIFYICONDATAW_HEAD) callconv(win_cc) i32 {
    const d = lp_data orelse return 0;
    var abuf: [64]u8 = undefined;
    const wslice = std.mem.sliceTo(&d.szTip, 0);
    const tip = core.wToAsciiSlice(wslice, &abuf);
    return core.shellNotifyIcon(dw_message, d.hWnd, d.uID, d.uFlags, d.uCallbackMessage, d.hIcon, tip);
}

// Directory Creation & File Info
pub export fn SHCreateDirectoryExA(_: usize, path: ?[*:0]const u8, _: ?*const anyopaque) callconv(win_cc) i32 {
    return core.shCreateDirectoryExSlice(core.sliceFromZ(path));
}

pub export fn SHCreateDirectoryExW(_: usize, path: ?[*:0]const u16, _: ?*const anyopaque) callconv(win_cc) i32 {
    var abuf: [260]u8 = undefined;
    return core.shCreateDirectoryExSlice(core.wToAsciiSlice(core.sliceFromZW(path), &abuf));
}

fn describeFileType(path: []const u8) []const u8 {
    if (core.endsWithIgnoreCaseA(path, ".exe")) return "Application";
    if (core.endsWithIgnoreCaseA(path, ".dll")) return "Application extension";
    if (core.endsWithIgnoreCaseA(path, ".txt")) return "Text Document";
    if (core.endsWithIgnoreCaseA(path, ".msi")) return "Windows Installer Package";
    if (core.vfsExists(path, true)) return "File folder";
    return "File";
}

pub export fn SHGetFileInfoA(psz_path: ?[*:0]const u8, _: u32, psfi: ?*SHFILEINFOA, cb_file_info: u32, u_flags: u32) callconv(win_cc) usize {
    const sfi = psfi orelse return 0;
    if (cb_file_info < @sizeOf(SHFILEINFOA)) return 0;
    const path = core.sliceFromZ(psz_path);
    const fname = if (psz_path) |p| core.sliceFromZ(core.pathFindFileNameA(p)) else "";
    sfi.hIcon = if ((u_flags & 0x100) != 0) 0x1C01 else 0;
    sfi.iIcon = 1;
    sfi.dwAttributes = if (core.vfsExists(path, true)) 0x20000010 else 0x00000020;
    _ = core.copyStrA(&sfi.szDisplayName, 260, fname);
    _ = core.copyStrA(&sfi.szTypeName, 80, describeFileType(path));
    return 1;
}

pub export fn SHGetFileInfoW(psz_path: ?[*:0]const u16, _: u32, psfi: ?*SHFILEINFOW, cb_file_info: u32, u_flags: u32) callconv(win_cc) usize {
    const sfi = psfi orelse return 0;
    if (cb_file_info < @sizeOf(SHFILEINFOW)) return 0;
    var abuf: [260]u8 = undefined;
    const path = core.wToAsciiSlice(core.sliceFromZW(psz_path), &abuf);
    const fname = if (psz_path) |p| core.sliceFromZW(core.pathFindFileNameW(p)) else &[_]u16{};
    sfi.hIcon = if ((u_flags & 0x100) != 0) 0x1C01 else 0;
    sfi.iIcon = 1;
    sfi.dwAttributes = if (core.vfsExists(path, true)) 0x20000010 else 0x00000020;
    _ = core.copyStrW(&sfi.szDisplayName, 260, fname);
    _ = core.copyAsciiToW(&sfi.szTypeName, 80, describeFileType(path));
    return 1;
}

// Icon Extraction
pub export fn ExtractIconA(_: usize, exe_file: ?[*:0]const u8, icon_index: u32) callconv(win_cc) usize {
    if (exe_file == null) return 0;
    if (icon_index == 0xFFFFFFFF) return 1;
    return 0x1C10 + (icon_index & 0xFF);
}

pub export fn ExtractIconW(_: usize, exe_file: ?[*:0]const u16, icon_index: u32) callconv(win_cc) usize {
    if (exe_file == null) return 0;
    if (icon_index == 0xFFFFFFFF) return 1;
    return 0x1C10 + (icon_index & 0xFF);
}

pub export fn ExtractIconExA(file: ?[*:0]const u8, icon_index: i32, ph_large: ?[*]usize, ph_small: ?[*]usize, n_icons: u32) callconv(win_cc) u32 {
    if (file == null) return 0;
    if (icon_index == -1) return 1;
    const count = @min(n_icons, 1);
    if (count > 0) {
        if (ph_large) |l| l[0] = 0x1C20;
        if (ph_small) |s| s[0] = 0x1C21;
    }
    return count;
}

pub export fn ExtractIconExW(file: ?[*:0]const u16, icon_index: i32, ph_large: ?[*]usize, ph_small: ?[*]usize, n_icons: u32) callconv(win_cc) u32 {
    if (file == null) return 0;
    if (icon_index == -1) return 1;
    const count = @min(n_icons, 1);
    if (count > 0) {
        if (ph_large) |l| l[0] = 0x1C20;
        if (ph_small) |s| s[0] = 0x1C21;
    }
    return count;
}

// Drag & Drop
pub export fn DragAcceptFiles(hwnd: usize, f_accept: i32) callconv(win_cc) void {
    core.dragAcceptFiles(hwnd, f_accept);
}

pub export fn DragQueryFileA(hdrop: usize, i_file: u32, lpsz_file: ?[*]u8, cch: u32) callconv(win_cc) u32 {
    return core.dragQueryFileA(hdrop, i_file, lpsz_file, cch);
}

pub export fn DragQueryFileW(hdrop: usize, i_file: u32, lpsz_file: ?[*]u16, cch: u32) callconv(win_cc) u32 {
    return core.dragQueryFileW(hdrop, i_file, lpsz_file, cch);
}

pub export fn DragFinish(hdrop: usize) callconv(win_cc) void {
    core.dragFinish(hdrop);
}

// Shell COM Items, Admin & AppUserModelID
pub export fn SHCreateItemFromParsingName(psz_path: ?[*:0]const u16, pbc: ?*anyopaque, riid: ?*const abi.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.shCreateItemFromParsingName(psz_path, pbc, riid, ppv);
}

pub export fn SHGetDesktopFolder(ppshf: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.shGetDesktopFolder(ppshf);
}

pub export fn IsUserAnAdmin() callconv(win_cc) i32 {
    return 1;
}

pub export fn SetCurrentProcessExplicitAppUserModelID(app_id: ?[*:0]const u16) callconv(win_cc) i32 {
    return core.setCurrentProcessExplicitAppUserModelID(app_id);
}

pub export fn GetCurrentProcessExplicitAppUserModelID(out_id: ?*?[*:0]u16) callconv(win_cc) i32 {
    return core.getCurrentProcessExplicitAppUserModelID(out_id);
}

test "Vodka PE shell32 folders, PIDLs, CommandLineToArgvW, and ShellItem" {
    var buf: [260]u8 = @splat(0);
    try std.testing.expectEqual(abi.S_OK, SHGetFolderPathA(0, 0x25, 0, 0, &buf));
    try std.testing.expectEqualStrings("C:\\Windows\\System32", std.mem.sliceTo(&buf, 0));

    try std.testing.expectEqual(@as(i32, 0), SHCreateDirectoryExA(0, "C:\\VodkaTest\\Sub", null));
    try std.testing.expect(core.vfsExists("C:\\VodkaTest\\Sub", true));

    var item: ?*anyopaque = null;
    const p = std.unicode.utf8ToUtf16LeStringLiteral("C:\\Windows\\notepad.exe");
    try std.testing.expectEqual(abi.S_OK, SHCreateItemFromParsingName(p, null, &core.IID_IShellItem, &item));
    try std.testing.expect(item != null);
    try std.testing.expectEqual(@as(i32, 1), IsUserAnAdmin());
}
