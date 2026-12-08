// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE jscript.dll (x86_64, i386, aarch64).
// From-scratch JScript Active Scripting engine (IActiveScript / IActiveScriptParse).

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
        .{ .clsid = wc.CLSID_JScript, .iid = wc.IID_IActiveScript, .instance = &wc.g_jscript_factory },
        .{ .clsid = wc.CLSID_JScriptEncode, .iid = wc.IID_IActiveScript, .instance = &wc.g_jscript_factory },
    };
    return com_base.defaultGetClassObject(&servers, rclsid, riid, ppv);
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return wc.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return wc.S_OK;
}

test "jscript COM engine evaluates expressions via IActiveScriptParse" {
    var fac_raw: ?*anyopaque = null;
    try std.testing.expectEqual(wc.S_OK, DllGetClassObject(&wc.CLSID_JScript, &wc.IID_IClassFactory, &fac_raw));
    const fac: *wc.ComObject = @ptrCast(@alignCast(fac_raw.?));
    const fvtbl: *const wc.IClassFactoryVtbl = @ptrCast(@alignCast(fac.lpVtbl));

    var as_raw: ?*anyopaque = null;
    try std.testing.expectEqual(wc.S_OK, fvtbl.CreateInstance(fac, null, &wc.IID_IActiveScript, &as_raw));
    const as_obj: *wc.ComObject = @ptrCast(@alignCast(as_raw.?));
    const as_vtbl: *const wc.IActiveScriptVtbl = @ptrCast(@alignCast(as_obj.lpVtbl));
    defer _ = as_vtbl.Release(as_raw.?);

    var parse_raw: ?*anyopaque = null;
    try std.testing.expectEqual(wc.S_OK, as_vtbl.QueryInterface(as_raw.?, &wc.IID_IActiveScriptParse64, &parse_raw));
    const p_obj: *wc.ComObject = @ptrCast(@alignCast(parse_raw.?));
    const p_vtbl: *const wc.IActiveScriptParseVtbl = @ptrCast(@alignCast(p_obj.lpVtbl));
    defer _ = p_vtbl.Release(parse_raw.?);

    try std.testing.expectEqual(wc.S_OK, p_vtbl.InitNew(parse_raw.?));
    var code_w: [64]u16 = undefined;
    _ = common.utf16.asciiToUtf16Buf("var x = 10; (x + 5) * 2", &code_w);
    var res: wc.MiniVariant = .{};
    try std.testing.expectEqual(wc.S_OK, p_vtbl.ParseScriptText(parse_raw.?, @ptrCast(&code_w), null, null, null, 0, 0, 0, &res, null));
    try std.testing.expectEqual(@as(u16, 3), res.vt);
    try std.testing.expectEqual(@as(i32, 30), res.data.i4);
}
