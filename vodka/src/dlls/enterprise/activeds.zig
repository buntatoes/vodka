// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE activeds.dll (x86_64, i386, aarch64).
// From-scratch Active Directory Service Interfaces (ADSI) runtime & memory helpers.

const std = @import("std");
const builtin = @import("builtin");
const com_base = @import("vodka_dll_common").com_base;
const utf16 = @import("vodka_dll_common").utf16;
const ec = @import("enterprise_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = ec.win_cc;
const DllBool = ec.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return ec.dllTrue();
}

pub export fn DllGetClassObject(rclsid: ?*const ec.Guid, riid: ?*const ec.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com_base.SimpleComServer{
        .{ .clsid = ec.CLSID_ADSystemInfo, .iid = ec.IID_IDispatch, .instance = &ec.GenericComFactory.instance },
        .{ .clsid = ec.CLSID_Pathname, .iid = ec.IID_IDispatch, .instance = &ec.GenericComFactory.instance },
    };
    return com_base.defaultGetClassObject(&servers, rclsid, riid, ppv);
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return ec.S_FALSE;
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return ec.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return ec.S_OK;
}

pub export fn ADsGetObject(path: ?[*:0]const u16, riid: ?*const ec.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    return ec.adsOpenObject(path, riid, ppv);
}

pub export fn ADsOpenObject(path: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: u32, riid: ?*const ec.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    return ec.adsOpenObject(path, riid, ppv);
}

pub export fn AllocADsMem(cb: u32) callconv(win_cc) ?*anyopaque {
    return ec.heapAlloc(cb, null);
}

pub export fn FreeADsMem(ptr: ?*anyopaque) callconv(win_cc) DllBool {
    return if (ec.heapFree(ptr)) ec.dllTrue() else ec.dllFalse();
}

pub export fn ReallocADsMem(ptr: ?*anyopaque, old_cb: u32, new_cb: u32) callconv(win_cc) ?*anyopaque {
    return ec.heapRealloc(ptr, old_cb, new_cb);
}

pub export fn AllocADsStr(str: ?[*:0]const u16) callconv(win_cc) ?[*:0]u16 {
    const s = ec.sliceFromWString(str);
    const bytes = (s.len + 1) * 2;
    const mem = ec.heapAlloc(bytes, null) orelse return null;
    const dst: [*]u16 = @ptrCast(@alignCast(mem));
    _ = ec.copyWString(dst[0 .. s.len + 1], s);
    return @ptrCast(dst);
}

pub export fn FreeADsStr(str: ?[*:0]u16) callconv(win_cc) DllBool {
    return if (ec.heapFree(if (str) |p| @ptrCast(p) else null)) ec.dllTrue() else ec.dllFalse();
}

pub export fn ReallocADsStr(ppstr: ?*?[*:0]u16, new_str: ?[*:0]const u16) callconv(win_cc) DllBool {
    const p = ppstr orelse return ec.dllFalse();
    if (p.*) |old| _ = FreeADsStr(old);
    p.* = AllocADsStr(new_str);
    return if (p.* != null) ec.dllTrue() else ec.dllFalse();
}

pub export fn ADsSetLastError(err: u32, err_str: ?[*:0]const u16, prov_str: ?[*:0]const u16) callconv(win_cc) void {
    ec.adsSetLastError(err, err_str, prov_str);
}

pub export fn ADsGetLastError(err_out: ?*u32, err_buf: ?[*]u16, err_len: u32, prov_buf: ?[*]u16, prov_len: u32) callconv(win_cc) i32 {
    return ec.adsGetLastError(err_out, err_buf, err_len, prov_buf, prov_len);
}

pub export fn ADsEncodeBinaryData(src: ?[*]const u8, len: u32, out_ptr: ?*?[*:0]u16) callconv(win_cc) i32 {
    const out = out_ptr orelse return ec.E_POINTER;
    out.* = null;
    const bytes = src orelse return ec.E_INVALIDARG;
    const wchars = @as(usize, len) * 3 + 1;
    const mem = ec.heapAlloc(wchars * 2, null) orelse return ec.E_OUTOFMEMORY;
    const dst: [*]u16 = @ptrCast(@alignCast(mem));
    const hex = "0123456789ABCDEF";
    for (0..len) |i| {
        const b = bytes[i];
        dst[i * 3 + 0] = '\\';
        dst[i * 3 + 1] = hex[b >> 4];
        dst[i * 3 + 2] = hex[b & 0x0F];
    }
    dst[@as(usize, len) * 3] = 0;
    out.* = @ptrCast(dst);
    return ec.S_OK;
}

pub export fn ADsBuildEnumerator(_: ?*anyopaque, pp_enum: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_enum orelse return ec.E_POINTER;
    out.* = &ec.g_generic_dispatch_obj;
    return ec.S_OK;
}

pub export fn ADsFreeEnumerator(_: ?*anyopaque) callconv(win_cc) i32 {
    return ec.S_OK;
}

pub export fn ADsEnumerateNext(_: ?*anyopaque, _: u32, _: ?*anyopaque, fetched: ?*u32) callconv(win_cc) i32 {
    if (fetched) |f| f.* = 0;
    return ec.S_FALSE;
}

pub export fn ADsBuildVarArrayStr(_: ?*?[*:0]const u16, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return ec.S_OK;
}

pub export fn ADsBuildVarArrayInt(_: ?[*]const u32, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return ec.S_OK;
}

test "activeds memory, ADsGetObject, last error and binary encoding" {
    const mem = AllocADsMem(64) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(ec.dllTrue(), FreeADsMem(mem));

    var path_w: [32]u16 = undefined;
    _ = ec.copyWStringFromAscii(&path_w, "LDAP://RootDSE");
    var obj: ?*anyopaque = null;
    try std.testing.expectEqual(ec.S_OK, ADsGetObject(@ptrCast(&path_w[0]), &ec.IID_IADs, &obj));
    try std.testing.expect(obj != null);

    var err_w: [16]u16 = undefined;
    _ = ec.copyWStringFromAscii(&err_w, "AccessDenied");
    ADsSetLastError(5, @ptrCast(&err_w[0]), @ptrCast(&path_w[0]));
    var code: u32 = 0;
    var out_w: [32]u16 = undefined;
    try std.testing.expectEqual(ec.S_OK, ADsGetLastError(&code, &out_w, 32, null, 0));
    try std.testing.expectEqual(@as(u32, 5), code);
    try std.testing.expect(utf16.eqlUtf16IgnoreCaseAscii(out_w[0..12], "AccessDenied"));

    const bin = [_]u8{ 0xAB, 0x0F };
    var enc: ?[*:0]u16 = null;
    try std.testing.expectEqual(ec.S_OK, ADsEncodeBinaryData(&bin, 2, &enc));
    try std.testing.expect(enc != null);
    try std.testing.expect(utf16.eqlUtf16IgnoreCaseAscii(enc.?[0..6], "\\AB\\0F"));
    try std.testing.expectEqual(ec.dllTrue(), FreeADsMem(@ptrCast(enc.?)));
}
