// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE mscoree.dll (x86_64, i386, aarch64).
// From-scratch .NET CLR Hosting Shim (CLRCreateInstance, CorBindToRuntimeEx,
// GetCORVersion, GetCORSystemDirectory, StrongName, ND_* helpers).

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
        .{ .clsid = ec.CLSID_CorRuntimeHost, .iid = ec.IID_ICorRuntimeHost, .instance = &ec.ClrHostFactory.instance },
        .{ .clsid = ec.CLSID_CLRRuntimeHost, .iid = ec.IID_ICLRRuntimeHost, .instance = &ec.ClrHostFactory.instance },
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

pub export fn CLRCreateInstance(rclsid: ?*const ec.Guid, riid: ?*const ec.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    return ec.clrCreateInstance(rclsid, riid, ppv);
}

pub export fn CreateInterface(rclsid: ?*const ec.Guid, riid: ?*const ec.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    return ec.clrCreateInstance(rclsid, riid, ppv);
}

pub export fn CorBindToRuntimeEx(
    ver: ?[*:0]const u16,
    flavor: ?[*:0]const u16,
    flags: u32,
    rclsid: ?*const ec.Guid,
    riid: ?*const ec.Guid,
    ppv: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return ec.corBindToRuntimeEx(ver, flavor, flags, rclsid, riid, ppv);
}

pub export fn CorBindToRuntimeHost(
    ver: ?[*:0]const u16,
    flavor: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: ?*anyopaque,
    flags: u32,
    rclsid: ?*const ec.Guid,
    riid: ?*const ec.Guid,
    ppv: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return ec.corBindToRuntimeEx(ver, flavor, flags, rclsid, riid, ppv);
}

pub export fn CorBindToCurrentRuntime(_: ?[*:0]const u16, rclsid: ?*const ec.Guid, riid: ?*const ec.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    return ec.corBindToRuntimeEx(null, null, 0, rclsid, riid, ppv);
}

pub export fn GetCORVersion(buf: ?[*]u16, cch_buf: u32, pdw_len: ?*u32) callconv(win_cc) i32 {
    return ec.getCorVersion(buf, cch_buf, pdw_len);
}

pub export fn GetCORSystemDirectory(buf: ?[*]u16, cch_buf: u32, pdw_len: ?*u32) callconv(win_cc) i32 {
    return ec.getCorSystemDirectory(buf, cch_buf, pdw_len);
}

pub export fn GetRequestedRuntimeVersion(_: ?[*:0]const u16, buf: ?[*]u16, cch_buf: u32, pdw_len: ?*u32) callconv(win_cc) i32 {
    return ec.getCorVersion(buf, cch_buf, pdw_len);
}

pub export fn GetVersionFromProcess(_: usize, buf: ?[*]u16, cch_buf: u32, pdw_len: ?*u32) callconv(win_cc) i32 {
    return ec.getCorVersion(buf, cch_buf, pdw_len);
}

pub export fn GetFileVersion(_: ?[*:0]const u16, buf: ?[*]u16, cch_buf: u32, pdw_len: ?*u32) callconv(win_cc) i32 {
    return ec.getCorVersion(buf, cch_buf, pdw_len);
}

pub export fn GetRequestedRuntimeInfo(
    _: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: u32,
    _: u32,
    dir_buf: ?[*]u16,
    dir_cch: u32,
    dir_len: ?*u32,
    ver_buf: ?[*]u16,
    ver_cch: u32,
    ver_len: ?*u32,
) callconv(win_cc) i32 {
    const h1 = ec.getCorSystemDirectory(dir_buf, dir_cch, dir_len);
    if (h1 != ec.S_OK) return h1;
    return ec.getCorVersion(ver_buf, ver_cch, ver_len);
}

pub export fn StrongNameSignatureVerification(_: ?[*:0]const u16, _: u32, out_flags: ?*u32) callconv(win_cc) DllBool {
    if (out_flags) |f| f.* = 1;
    return ec.dllTrue();
}

pub export fn StrongNameSignatureVerificationEx(_: ?[*:0]const u16, _: u8, was_verified: ?*u8) callconv(win_cc) u8 {
    if (was_verified) |v| v.* = 1;
    return 1;
}

pub export fn StrongNameTokenFromAssembly(_: ?[*:0]const u16, pp_tok: ?*?[*]u8, pcb_tok: ?*u32) callconv(win_cc) DllBool {
    if (pp_tok) |p| {
        if (ec.heapAlloc(8, null)) |mem| {
            const dst: [*]u8 = @ptrCast(mem);
            @memcpy(dst[0..8], &[_]u8{ 0xB7, 0x7A, 0x5C, 0x56, 0x19, 0x34, 0xE0, 0x89 });
            p.* = dst;
        } else {
            p.* = null;
            return ec.dllFalse();
        }
    }
    if (pcb_tok) |cb| cb.* = 8;
    return ec.dllTrue();
}

pub export fn CoInitializeCor(_: u32) callconv(win_cc) i32 {
    return ec.S_OK;
}
pub export fn CoEEShutDownCOM() callconv(win_cc) void {}
pub export fn CorExitProcess(_: i32) callconv(win_cc) void {}
pub export fn CorGetSvc(_: ?*?*anyopaque) callconv(win_cc) i32 {
    return ec.E_NOTIMPL;
}
pub export fn CorIsLatestSvc(_: ?*anyopaque, _: ?*u32) callconv(win_cc) i32 {
    return ec.E_NOTIMPL;
}
pub export fn ClrCreateManagedInstance(_: ?[*:0]const u16, _: ?*const ec.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return ec.E_NOTIMPL;
}
pub export fn CreateConfigStream(_: ?[*:0]const u16, pp: ?*?*anyopaque) callconv(win_cc) i32 {
    if (pp) |p| p.* = null;
    return ec.E_NOTIMPL;
}
pub export fn CreateDebuggingInterfaceFromVersion(_: i32, _: ?[*:0]const u16, pp: ?*?*anyopaque) callconv(win_cc) i32 {
    if (pp) |p| p.* = null;
    return ec.E_NOTIMPL;
}
pub export fn GetAssemblyMDImport(_: ?[*:0]const u16, _: ?*const ec.Guid, pp: ?*?*anyopaque) callconv(win_cc) i32 {
    if (pp) |p| p.* = null;
    return ec.E_NOTIMPL;
}
pub export fn GetRealProcAddress(_: ?[*:0]const u8, pp: ?*?*anyopaque) callconv(win_cc) i32 {
    if (pp) |p| p.* = null;
    return ec.E_NOTIMPL;
}
pub export fn GetTokenForVTableEntry(_: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) u32 {
    return 0;
}
pub export fn LoadLibraryShim(_: ?[*:0]const u16, _: ?[*:0]const u16, _: ?*anyopaque, phmod: ?*usize) callconv(win_cc) i32 {
    if (phmod) |p| p.* = 0x10000000;
    return ec.S_OK;
}
pub export fn LockClrVersion(_: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return ec.S_OK;
}
pub export fn LoadStringRC(_: u32, buf: ?[*]u16, max: i32, _: i32) callconv(win_cc) i32 {
    if (buf != null and max > 0) buf.?[0] = 0;
    return ec.S_OK;
}
pub export fn LoadStringRCEx(_: u32, _: u32, buf: ?[*]u16, max: i32, _: i32, pcch: ?*i32) callconv(win_cc) i32 {
    if (buf != null and max > 0) buf.?[0] = 0;
    if (pcch) |p| p.* = 0;
    return ec.S_OK;
}

// ND_* Memory Read/Write Helpers
pub export fn ND_RU1(base: ?[*]const u8, offset: i32) callconv(win_cc) u8 {
    const p = base orelse return 0;
    return p[@intCast(@max(offset, 0))];
}
pub export fn ND_RI2(base: ?[*]const u8, offset: i32) callconv(win_cc) i16 {
    const p = base orelse return 0;
    const off: usize = @intCast(@max(offset, 0));
    return std.mem.readInt(i16, p[off..][0..2], .little);
}
pub export fn ND_RI4(base: ?[*]const u8, offset: i32) callconv(win_cc) i32 {
    const p = base orelse return 0;
    const off: usize = @intCast(@max(offset, 0));
    return std.mem.readInt(i32, p[off..][0..4], .little);
}
pub export fn ND_RI8(base: ?[*]const u8, offset: i32) callconv(win_cc) i64 {
    const p = base orelse return 0;
    const off: usize = @intCast(@max(offset, 0));
    return std.mem.readInt(i64, p[off..][0..8], .little);
}
pub export fn ND_WU1(base: ?[*]u8, offset: i32, val: u8) callconv(win_cc) void {
    const p = base orelse return;
    p[@intCast(@max(offset, 0))] = val;
}
pub export fn ND_WI2(base: ?[*]u8, offset: i32, val: i16) callconv(win_cc) void {
    const p = base orelse return;
    const off: usize = @intCast(@max(offset, 0));
    std.mem.writeInt(i16, p[off..][0..2], val, .little);
}
pub export fn ND_WI4(base: ?[*]u8, offset: i32, val: i32) callconv(win_cc) void {
    const p = base orelse return;
    const off: usize = @intCast(@max(offset, 0));
    std.mem.writeInt(i32, p[off..][0..4], val, .little);
}
pub export fn ND_WI8(base: ?[*]u8, offset: i32, val: i64) callconv(win_cc) void {
    const p = base orelse return;
    const off: usize = @intCast(@max(offset, 0));
    std.mem.writeInt(i64, p[off..][0..8], val, .little);
}
pub export fn ND_CopyObjSrc(src: ?[*]const u8, offset: i32, dst: ?[*]u8, cb: i32) callconv(win_cc) void {
    const s = src orelse return;
    const d = dst orelse return;
    if (cb <= 0) return;
    const off: usize = @intCast(@max(offset, 0));
    const n: usize = @intCast(cb);
    @memcpy(d[0..n], s[off .. off + n]);
}
pub export fn ND_CopyObjDst(src: ?[*]const u8, dst: ?[*]u8, offset: i32, cb: i32) callconv(win_cc) void {
    const s = src orelse return;
    const d = dst orelse return;
    if (cb <= 0) return;
    const off: usize = @intCast(@max(offset, 0));
    const n: usize = @intCast(cb);
    @memcpy(d[off .. off + n], s[0..n]);
}

pub export fn _CorDllMain(_: usize, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return ec.dllTrue();
}
pub export fn _CorExeMain() callconv(win_cc) i32 {
    return 0;
}
pub export fn _CorExeMain2(_: ?*anyopaque, _: u32, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return 0;
}
pub export fn _CorValidateImage(_: ?*?*anyopaque, _: ?[*:0]const u16) callconv(win_cc) i32 {
    return ec.S_OK;
}
pub export fn _CorImageUnloading(_: ?*anyopaque) callconv(win_cc) void {}

test "mscoree CLRCreateInstance, CorBindToRuntimeEx, GetCORVersion, StrongName, ND_*" {
    var ver: [32]u16 = undefined;
    var len: u32 = 0;
    try std.testing.expectEqual(ec.S_OK, GetCORVersion(&ver, 32, &len));
    try std.testing.expect(utf16.eqlUtf16IgnoreCaseAscii(ver[0 .. len - 1], ec.CLR_VERSION_STR));

    var dir: [128]u16 = undefined;
    try std.testing.expectEqual(ec.S_OK, GetCORSystemDirectory(&dir, 128, &len));
    try std.testing.expect(len > 10);

    var mh: ?*anyopaque = null;
    try std.testing.expectEqual(ec.S_OK, CLRCreateInstance(&ec.CLSID_CLRMetaHost, &ec.IID_ICLRMetaHost, &mh));
    try std.testing.expect(mh != null);

    var host: ?*anyopaque = null;
    try std.testing.expectEqual(ec.S_OK, CorBindToRuntimeEx(null, null, 0, &ec.CLSID_CorRuntimeHost, &ec.IID_ICorRuntimeHost, &host));
    try std.testing.expect(host != null);

    var verified: u8 = 0;
    try std.testing.expectEqual(@as(u8, 1), StrongNameSignatureVerificationEx(null, 1, &verified));
    try std.testing.expectEqual(@as(u8, 1), verified);

    var raw: [16]u8 = @splat(0);
    ND_WI4(&raw, 4, 0x12345678);
    try std.testing.expectEqual(@as(i32, 0x12345678), ND_RI4(&raw, 4));
}
