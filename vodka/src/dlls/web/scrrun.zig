// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE scrrun.dll (x86_64, i386, aarch64).
// From-scratch Scripting Runtime (Scripting.Dictionary, Scripting.FileSystemObject).

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const com_base = common.com_base;
const wc = @import("web_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = wc.win_cc;
const DllBool = wc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return wc.dllTrue();
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return wc.S_FALSE;
}

pub export fn DllGetClassObject(rclsid: ?*const wc.Guid, riid: ?*const wc.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com_base.SimpleComServer{
        .{ .clsid = wc.CLSID_Dictionary, .iid = wc.IID_IDictionary, .instance = &wc.g_dict_factory },
        .{ .clsid = wc.CLSID_FileSystemObject, .iid = wc.IID_IFileSystem3, .instance = &wc.g_fso_factory },
    };
    return com_base.defaultGetClassObject(&servers, rclsid, riid, ppv);
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return wc.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return wc.S_OK;
}

pub export fn DoOpenPipeStream(_: usize, _: u32, ppStream: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppStream orelse return wc.E_POINTER;
    out.* = wc.createMemStream(&.{});
    return if (out.* != null) wc.S_OK else wc.E_OUTOFMEMORY;
}

pub export fn DLLGetDocumentation(_: ?*anyopaque, _: u32, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return wc.E_NOTIMPL;
}

test "scrrun Dictionary and FileSystemObject COM servers" {
    var fac_raw: ?*anyopaque = null;
    try std.testing.expectEqual(wc.S_OK, DllGetClassObject(&wc.CLSID_Dictionary, &wc.IID_IClassFactory, &fac_raw));
    const fac: *wc.ComObject = @ptrCast(@alignCast(fac_raw.?));
    const fvtbl: *const wc.IClassFactoryVtbl = @ptrCast(@alignCast(fac.lpVtbl));

    var dict_raw: ?*anyopaque = null;
    try std.testing.expectEqual(wc.S_OK, fvtbl.CreateInstance(fac, null, &wc.IID_IDictionary, &dict_raw));
    const dict: *wc.ScriptingDictionary = @ptrCast(@alignCast(dict_raw.?));
    defer _ = dict.lpVtbl.Release(dict);

    const k_w = [_:0]u16{ 'k', '1' };
    const v_w = [_:0]u16{ 'v', 'a', 'l' };
    try std.testing.expectEqual(wc.S_OK, dict.lpVtbl.Add(dict, &k_w, &v_w));
    var exists: i16 = 0;
    try std.testing.expectEqual(wc.S_OK, dict.lpVtbl.Exists(dict, &k_w, &exists));
    try std.testing.expectEqual(@as(i16, -1), exists);

    var item: ?[*]u16 = null;
    try std.testing.expectEqual(wc.S_OK, dict.lpVtbl.GetItem(dict, &k_w, &item));
    defer wc.freeBstr(item);
    try std.testing.expect(common.utf16.eqlUtf16IgnoreCaseAscii(wc.utf16Slice(@ptrCast(item.?)), "val"));

    // FileSystemObject path helpers
    var fso_fac_raw: ?*anyopaque = null;
    try std.testing.expectEqual(wc.S_OK, DllGetClassObject(&wc.CLSID_FileSystemObject, &wc.IID_IClassFactory, &fso_fac_raw));
    const ffac: *wc.ComObject = @ptrCast(@alignCast(fso_fac_raw.?));
    const ffvtbl: *const wc.IClassFactoryVtbl = @ptrCast(@alignCast(ffac.lpVtbl));
    var fso_raw: ?*anyopaque = null;
    try std.testing.expectEqual(wc.S_OK, ffvtbl.CreateInstance(ffac, null, &wc.IID_IFileSystem3, &fso_raw));
    const fso_obj: *wc.ComObject = @ptrCast(@alignCast(fso_raw.?));
    const fso_vtbl: *const wc.IFileSystemVtbl = @ptrCast(@alignCast(fso_obj.lpVtbl));

    var p_w: [32]u16 = undefined;
    _ = common.utf16.asciiToUtf16Buf("C:\\App\\readme.txt", &p_w);
    var ext: ?[*]u16 = null;
    try std.testing.expectEqual(wc.S_OK, fso_vtbl.GetExtensionName(fso_raw.?, @ptrCast(&p_w), &ext));
    defer wc.freeBstr(ext);
    try std.testing.expect(common.utf16.eqlUtf16IgnoreCaseAscii(wc.utf16Slice(@ptrCast(ext.?)), "txt"));
}
