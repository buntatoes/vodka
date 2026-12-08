// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE windows.storage.dll (x86_64, i386, aarch64).
// From-scratch WinRT Windows.Storage activation server & storage shell shims.

const std = @import("std");
const builtin = @import("builtin");
const utf16 = @import("vodka_dll_common").utf16;
const core = @import("winrt_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return core.S_FALSE;
}

pub export fn DllGetClassObject(_: ?*const core.Guid, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.CLASS_E_CLASSNOTAVAILABLE;
}

pub export fn DllGetActivationFactory(activatable_class_id: ?*anyopaque, factory: ?*?*anyopaque) callconv(win_cc) i32 {
    const prefixes = [_][]const u8{"Windows.Storage"};
    return core.dllGetActivationFactoryForNamespaces(&prefixes, activatable_class_id, factory);
}

pub export fn DllRegisterServer() callconv(win_cc) i32 { return core.S_OK; }
pub export fn DllUnregisterServer() callconv(win_cc) i32 { return core.S_OK; }

// Known folder / shell storage entrypoints exported by windows.storage.dll
pub export fn IsUserAnAdmin() callconv(win_cc) i32 { return 1; }
pub export fn IsLFNDriveW(_: ?[*:0]const u16) callconv(win_cc) i32 { return 1; }
pub export fn SHFlushSFCache() callconv(win_cc) void {}
pub export fn SHRestricted(_: u32) callconv(win_cc) u32 { return 0; }
pub export fn SHChangeNotify(_: i32, _: u32, _: ?*const anyopaque, _: ?*const anyopaque) callconv(win_cc) void {}
pub export fn SHChangeNotifyRegister(_: usize, _: i32, _: i32, _: u32, _: i32, _: ?*const anyopaque) callconv(win_cc) u32 { return 1; }
pub export fn SHChangeNotifyDeregister(_: u32) callconv(win_cc) i32 { return 1; }
pub export fn SHChangeNotification_Lock(_: usize, _: u32, _: ?*?*anyopaque, _: ?*i32) callconv(win_cc) ?*anyopaque { return null; }
pub export fn SHChangeNotification_Unlock(_: usize) callconv(win_cc) i32 { return 1; }

pub export fn SHGetFolderPathW(_: usize, _: i32, _: usize, _: u32, psz_path: ?[*]u16) callconv(win_cc) i32 {
    const dst = psz_path orelse return core.E_INVALIDARG;
    _ = utf16.asciiToUtf16Buf("C:\\Users\\Public", dst[0..260]);
    return core.S_OK;
}

pub export fn SHGetFolderPathA(_: usize, _: i32, _: usize, _: u32, psz_path: ?[*]u8) callconv(win_cc) i32 {
    const dst = psz_path orelse return core.E_INVALIDARG;
    const p = "C:\\Users\\Public";
    @memcpy(dst[0..p.len], p);
    dst[p.len] = 0;
    return core.S_OK;
}

pub export fn SHGetSpecialFolderPathW(hwnd: usize, psz_path: ?[*]u16, csidl: i32, _: i32) callconv(win_cc) i32 {
    return if (SHGetFolderPathW(hwnd, csidl, 0, 0, psz_path) == core.S_OK) 1 else 0;
}

pub export fn SHGetSpecialFolderPathA(hwnd: usize, psz_path: ?[*]u8, csidl: i32, _: i32) callconv(win_cc) i32 {
    return if (SHGetFolderPathA(hwnd, csidl, 0, 0, psz_path) == core.S_OK) 1 else 0;
}

pub export fn SHGetFolderPathAndSubDirW(_: usize, _: i32, _: usize, _: u32, _: ?[*:0]const u16, psz_path: ?[*]u16) callconv(win_cc) i32 {
    return SHGetFolderPathW(0, 0, 0, 0, psz_path);
}

pub export fn SHGetFolderPathAndSubDirA(_: usize, _: i32, _: usize, _: u32, _: ?[*:0]const u8, psz_path: ?[*]u8) callconv(win_cc) i32 {
    return SHGetFolderPathA(0, 0, 0, 0, psz_path);
}

pub export fn SHGetFolderPathEx(_: ?*const core.Guid, _: u32, _: usize, psz_path: ?[*]u16, cch_path: u32) callconv(win_cc) i32 {
    const dst = psz_path orelse return core.E_INVALIDARG;
    if (cch_path < 16) return core.E_INVALIDARG;
    _ = utf16.asciiToUtf16Buf("C:\\Users\\Public", dst[0..cch_path]);
    return core.S_OK;
}

pub export fn SHGetKnownFolderPath(_: ?*const core.Guid, _: u32, _: usize, ppsz_path: ?*?[*]u16) callconv(win_cc) i32 {
    if (ppsz_path) |p| p.* = null;
    return core.E_NOTIMPL;
}
pub export fn SHGetKnownFolderIDList(_: ?*const core.Guid, _: u32, _: usize, ppidl: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppidl) |p| p.* = null;
    return core.E_NOTIMPL;
}
pub export fn SHGetKnownFolderItem(_: ?*const core.Guid, _: u32, _: usize, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.E_NOTIMPL;
}
pub export fn SHGetFolderLocation(_: usize, _: i32, _: usize, _: u32, ppidl: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppidl) |p| p.* = null;
    return core.E_NOTIMPL;
}
pub export fn SHGetSpecialFolderLocation(_: usize, _: i32, ppidl: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppidl) |p| p.* = null;
    return core.E_NOTIMPL;
}
pub export fn SHCreateDirectory(_: usize, _: ?[*:0]const u16) callconv(win_cc) i32 { return 0; }
pub export fn SHCreateDirectoryExA(_: usize, _: ?[*:0]const u8, _: ?*const anyopaque) callconv(win_cc) i32 { return 0; }
pub export fn SHCreateDirectoryExW(_: usize, _: ?[*:0]const u16, _: ?*const anyopaque) callconv(win_cc) i32 { return 0; }
pub export fn SHCreateItemFromIDList(_: ?*const anyopaque, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.E_NOTIMPL;
}
pub export fn SHCreateItemFromParsingName(_: ?[*:0]const u16, _: ?*anyopaque, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.E_NOTIMPL;
}
pub export fn SHCreateItemFromRelativeName(_: ?*anyopaque, _: ?[*:0]const u16, _: ?*anyopaque, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.E_NOTIMPL;
}
pub export fn SHCreateItemInKnownFolder(_: ?*const core.Guid, _: u32, _: ?[*:0]const u16, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.E_NOTIMPL;
}
pub export fn SHCreateItemWithParent(_: ?*const anyopaque, _: ?*anyopaque, _: ?*const anyopaque, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.E_NOTIMPL;
}
pub export fn SHCreateShellItemArray(_: ?*const anyopaque, _: ?*anyopaque, _: u32, _: ?*const anyopaque, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.E_NOTIMPL;
}
pub export fn SHCreateShellItemArrayFromDataObject(_: ?*anyopaque, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.E_NOTIMPL;
}
pub export fn SHCreateShellItemArrayFromIDLists(_: u32, _: ?*const anyopaque, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.E_NOTIMPL;
}
pub export fn SHCreateShellItemArrayFromShellItem(_: ?*anyopaque, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.E_NOTIMPL;
}
pub export fn SHGetDesktopFolder(ppshf: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppshf) |p| p.* = null;
    return core.E_NOTIMPL;
}
pub export fn SHGetFileInfoW(_: ?[*:0]const u16, _: u32, _: ?*anyopaque, _: u32, _: u32) callconv(win_cc) usize { return 0; }
pub export fn SHGetIDListFromObject(_: ?*anyopaque, ppidl: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppidl) |p| p.* = null;
    return core.E_NOTIMPL;
}
pub export fn SHGetInstanceExplorer(ppunk: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppunk) |p| p.* = null;
    return core.E_FAIL;
}
pub export fn SHGetItemFromObject(_: ?*anyopaque, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.E_NOTIMPL;
}
pub export fn SHGetNameFromIDList(_: ?*const anyopaque, _: i32, ppsz: ?*?[*]u16) callconv(win_cc) i32 {
    if (ppsz) |p| p.* = null;
    return core.E_NOTIMPL;
}
pub export fn SHGetPathFromIDListW(_: ?*const anyopaque, _: ?[*]u16) callconv(win_cc) i32 { return 0; }
pub export fn SHGetPathFromIDListEx(_: ?*const anyopaque, _: ?[*]u16, _: u32, _: u32) callconv(win_cc) i32 { return 0; }
pub export fn SHGetStockIconInfo(_: u32, _: u32, _: ?*anyopaque) callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn SHOpenFolderAndSelectItems(_: ?*const anyopaque, _: u32, _: ?*const anyopaque, _: u32) callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn SHParseDisplayName(_: ?[*:0]const u16, _: ?*anyopaque, ppidl: ?*?*anyopaque, _: u32, _: ?*u32) callconv(win_cc) i32 {
    if (ppidl) |p| p.* = null;
    return core.E_NOTIMPL;
}
pub export fn SHBindToObject(_: ?*anyopaque, _: ?*const anyopaque, _: ?*anyopaque, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.E_NOTIMPL;
}
pub export fn SHBindToParent(_: ?*const anyopaque, _: ?*const core.Guid, ppv: ?*?*anyopaque, _: ?*?*const anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.E_NOTIMPL;
}
pub export fn SHBindToFolderIDListParent(_: ?*anyopaque, _: ?*const anyopaque, _: ?*const core.Guid, ppv: ?*?*anyopaque, _: ?*?*const anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.E_NOTIMPL;
}
pub export fn SHAssocEnumHandlers(_: ?[*:0]const u16, _: u32, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.E_NOTIMPL;
}
pub export fn SHAssocEnumHandlersForProtocolByApplication(_: ?[*:0]const u16, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.E_NOTIMPL;
}
pub export fn SHCreateAssociationRegistration(_: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.E_NOTIMPL;
}
pub export fn SHCreateDataObject(_: ?*const anyopaque, _: u32, _: ?*const anyopaque, _: ?*anyopaque, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.E_NOTIMPL;
}
pub export fn SHCreateStdEnumFmtEtc(_: u32, _: ?*const anyopaque, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.E_NOTIMPL;
}
pub export fn SHCLSIDFromString(_: ?[*:0]const u16, _: ?*core.Guid) callconv(win_cc) i32 { return core.E_INVALIDARG; }
pub export fn SHILCreateFromPath(_: ?[*:0]const u16, ppidl: ?*?*anyopaque, _: ?*u32) callconv(win_cc) i32 {
    if (ppidl) |p| p.* = null;
    return core.E_NOTIMPL;
}
pub export fn SHGetSetSettings(_: ?*anyopaque, _: u32, _: i32) callconv(win_cc) void {}
pub export fn SHFindFiles(_: ?*const anyopaque, _: ?*const anyopaque) callconv(win_cc) i32 { return 0; }
pub export fn SHHandleUpdateImage(_: ?*const anyopaque) callconv(win_cc) i32 { return -1; }
pub export fn SHSetLocalizedName(_: ?[*:0]const u16, _: ?[*:0]const u16, _: i32) callconv(win_cc) i32 { return core.S_OK; }
pub export fn SHSetTemporaryPropertyForItem(_: ?*anyopaque, _: ?*const anyopaque, _: ?*const anyopaque) callconv(win_cc) i32 { return core.S_OK; }
pub export fn SHUpdateImageA(_: ?[*:0]const u8, _: i32, _: u32, _: i32) callconv(win_cc) void {}
pub export fn SHUpdateImageW(_: ?[*:0]const u16, _: i32, _: u32, _: i32) callconv(win_cc) void {}
pub export fn DragQueryFileW(_: usize, _: u32, _: ?[*]u16, _: u32) callconv(win_cc) u32 { return 0; }
pub export fn PathCleanupSpec(_: ?[*:0]const u16, _: ?[*]u16) callconv(win_cc) i32 { return 0; }
pub export fn PathIsExe(_: ?[*:0]const u16) callconv(win_cc) i32 { return 0; }
pub export fn PathMakeUniqueName(_: ?[*]u16, _: u32, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16) callconv(win_cc) i32 { return 0; }
pub export fn PathYetAnotherMakeUniqueName(_: ?[*]u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16) callconv(win_cc) i32 { return 0; }
pub export fn ShellExecuteA(_: usize, _: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, _: i32) callconv(win_cc) usize { return 33; }
pub export fn ShellExecuteW(_: usize, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: i32) callconv(win_cc) usize { return 33; }
pub export fn ShellExecuteExW(_: ?*anyopaque) callconv(win_cc) i32 { return 1; }
pub export fn ILAppendID(_: ?*anyopaque, _: ?*const anyopaque, _: i32) callconv(win_cc) ?*anyopaque { return null; }
pub export fn ILClone(_: ?*const anyopaque) callconv(win_cc) ?*anyopaque { return null; }
pub export fn ILCloneFirst(_: ?*const anyopaque) callconv(win_cc) ?*anyopaque { return null; }
pub export fn ILCombine(_: ?*const anyopaque, _: ?*const anyopaque) callconv(win_cc) ?*anyopaque { return null; }
pub export fn ILFindChild(_: ?*const anyopaque, _: ?*const anyopaque) callconv(win_cc) ?*anyopaque { return null; }
pub export fn ILFindLastID(_: ?*const anyopaque) callconv(win_cc) ?*anyopaque { return null; }
pub export fn ILFree(_: ?*anyopaque) callconv(win_cc) void {}
pub export fn ILGetNext(_: ?*const anyopaque) callconv(win_cc) ?*anyopaque { return null; }
pub export fn ILGetSize(_: ?*const anyopaque) callconv(win_cc) u32 { return 0; }
pub export fn ILIsEqual(_: ?*const anyopaque, _: ?*const anyopaque) callconv(win_cc) i32 { return 0; }
pub export fn ILIsParent(_: ?*const anyopaque, _: ?*const anyopaque, _: i32) callconv(win_cc) i32 { return 0; }
pub export fn ILRemoveLastID(_: ?*anyopaque) callconv(win_cc) i32 { return 0; }
pub export fn ILSaveToStream(_: ?*anyopaque, _: ?*const anyopaque) callconv(win_cc) i32 { return core.E_NOTIMPL; }
