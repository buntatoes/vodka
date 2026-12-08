// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE mlang.dll (x86_64, i386, aarch64).
// From-scratch MultiLanguage CodePage Conversion, RFC1766<->LCID & IMultiLanguage2 COM server.

const std = @import("std");
const builtin = @import("builtin");
const com_base = @import("vodka_dll_common").com_base;
const utf16 = @import("vodka_dll_common").utf16;
const sc = @import("sys_services_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = sc.win_cc;
const DllBool = sc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn IsConvertINetStringAvailable(src_enc: u32, dst_enc: u32) callconv(win_cc) i32 {
    if (src_enc == 0 or dst_enc == 0) return sc.S_FALSE;
    return sc.S_OK;
}

pub export fn ConvertINetString(
    mode: ?*u32,
    _: u32,
    _: u32,
    src_ptr: ?[*]const u8,
    src_size: ?*i32,
    dst_ptr: ?[*]u8,
    dst_size: ?*i32,
) callconv(win_cc) i32 {
    if (mode) |m| m.* = 0;
    const src = src_ptr orelse return sc.E_INVALIDARG;
    const dsz = dst_size orelse return sc.E_INVALIDARG;
    const slen: usize = if (src_size) |p| blk: {
        if (p.* < 0) {
            var n: usize = 0;
            while (src[n] != 0) : (n += 1) {}
            p.* = @intCast(n);
            break :blk n;
        }
        break :blk @intCast(p.*);
    } else 0;
    const n = if (dst_ptr != null and dsz.* >= 0) @min(slen, @as(usize, @intCast(dsz.*))) else slen;
    if (dst_ptr) |d| @memcpy(d[0..n], src[0..n]);
    if (src_size) |p| p.* = @intCast(n);
    dsz.* = @intCast(n);
    return sc.S_OK;
}

pub export fn ConvertINetUnicodeToMultiByte(
    mode: ?*u32,
    encoding: u32,
    src_ptr: ?[*]const u16,
    src_size: ?*i32,
    dst_ptr: ?[*]u8,
    dst_size: ?*i32,
) callconv(win_cc) i32 {
    return sc.mlangUnicodeToMultiByte(mode, encoding, src_ptr, src_size, dst_ptr, dst_size);
}

pub export fn ConvertINetMultiByteToUnicode(
    mode: ?*u32,
    encoding: u32,
    src_ptr: ?[*]const u8,
    src_size: ?*i32,
    dst_ptr: ?[*]u16,
    dst_size: ?*i32,
) callconv(win_cc) i32 {
    return sc.mlangMultiByteToUnicode(mode, encoding, src_ptr, src_size, dst_ptr, dst_size);
}

pub export fn ConvertINetReset() callconv(win_cc) i32 {
    return sc.S_OK;
}

pub export fn LcidToRfc1766A(lcid: u32, dst: ?[*]u8, nchar: i32) callconv(win_cc) i32 {
    return sc.mlangLcidToRfc1766A(lcid, dst, nchar);
}

pub export fn LcidToRfc1766W(lcid: u32, dst: ?[*]u16, nchar: i32) callconv(win_cc) i32 {
    return sc.mlangLcidToRfc1766W(lcid, dst, nchar);
}

pub export fn Rfc1766ToLcidA(out_lcid: ?*u32, rfc: ?[*:0]const u8) callconv(win_cc) i32 {
    return sc.mlangRfc1766ToLcidA(out_lcid, rfc);
}

pub export fn Rfc1766ToLcidW(out_lcid: ?*u32, rfc: ?[*:0]const u16) callconv(win_cc) i32 {
    return sc.mlangRfc1766ToLcidW(out_lcid, rfc);
}

pub export fn GetGlobalFontLinkObject(pp_obj: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_obj orelse return sc.E_INVALIDARG;
    out.* = &sc.g_mlang_obj;
    return sc.S_OK;
}

pub export fn DllGetClassObject(rclsid: ?*const sc.Guid, riid: ?*const sc.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com_base.SimpleComServer{.{
        .clsid = sc.CLSID_CMultiLanguage,
        .iid = sc.IID_IMultiLanguage2,
        .instance = &sc.MlangClassFactory.instance,
    }};
    return com_base.defaultGetClassObject(&servers, rclsid, riid, ppv);
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return sc.S_FALSE;
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return sc.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return sc.S_OK;
}

test "mlang UTF-8 roundtrip, RFC1766 and IMultiLanguage2 COM" {
    const utf8_in = "Hello Vodka";
    var src_len: i32 = utf8_in.len;
    var wbuf: [32]u16 = undefined;
    var dst_len: i32 = 32;
    try std.testing.expectEqual(sc.S_OK, ConvertINetMultiByteToUnicode(null, 65001, utf8_in.ptr, &src_len, &wbuf, &dst_len));
    try std.testing.expectEqual(@as(i32, 11), dst_len);

    var abuf: [32]u8 = undefined;
    var a_len: i32 = 32;
    try std.testing.expectEqual(sc.S_OK, ConvertINetUnicodeToMultiByte(null, 65001, &wbuf, &dst_len, &abuf, &a_len));
    try std.testing.expectEqualStrings("Hello Vodka", abuf[0..@intCast(a_len)]);

    var lcid: u32 = 0;
    try std.testing.expectEqual(sc.S_OK, Rfc1766ToLcidA(&lcid, "de-de"));
    try std.testing.expectEqual(@as(u32, 0x0407), lcid);

    var fac_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(sc.S_OK, DllGetClassObject(&sc.CLSID_CMultiLanguage, &sc.IID_IClassFactory, &fac_ptr));
    const fac: *com_base.ComObject = @ptrCast(@alignCast(fac_ptr.?));
    const vtbl: *const com_base.IClassFactoryVtbl = @ptrCast(@alignCast(fac.lpVtbl));
    var ml2: ?*anyopaque = null;
    try std.testing.expectEqual(sc.S_OK, vtbl.CreateInstance(fac, null, &sc.IID_IMultiLanguage2, &ml2));
    try std.testing.expect(ml2 != null);
}
