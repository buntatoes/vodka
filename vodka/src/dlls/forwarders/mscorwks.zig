// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch native Windows PE mscorwks.dll (.NET CLR Engine).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const com = @import("vodka_dll_common").com_base;
const utf16 = @import("vodka_dll_common").utf16;
const fwd = @import("vodka_dll_common").forwarder;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const CLSID_CorRuntimeHost = abi.Guid{
    .data1 = 0xCB2F6723,
    .data2 = 0xAB3A,
    .data3 = 0x11D2,
    .data4 = .{ 0x9C, 0x40, 0x00, 0xC0, 0x4F, 0xA3, 0x0A, 0x3E },
};

pub const IID_ICorRuntimeHost = abi.Guid{
    .data1 = 0xCB2F6722,
    .data2 = 0xAB3A,
    .data3 = 0x11D2,
    .data4 = .{ 0x9C, 0x40, 0x00, 0xC0, 0x4F, 0xA3, 0x0A, 0x3E },
};

const CLR_VERSION = "v2.0.50727";
const CLR_SYS_DIR = if (@sizeOf(usize) == 8)
    "C:\\Windows\\Microsoft.NET\\Framework64\\v2.0.50727\\"
else
    "C:\\Windows\\Microsoft.NET\\Framework\\v2.0.50727\\";

var g_lock_count = std.atomic.Value(i32).init(0);

fn hostQueryInterface(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_ICorRuntimeHost)) {
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

const g_host_vtbl = com.IUnknownVtbl{
    .QueryInterface = hostQueryInterface,
    .AddRef = com.staticAddRef,
    .Release = com.staticRelease,
};

var g_host_obj = com.ComObject{ .lpVtbl = &g_host_vtbl };

fn clrCreateInstance(_: *anyopaque, outer: ?*anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
    ppv.* = null;
    if (outer != null) return abi.CLASS_E_NOAGGREGATION;
    return hostQueryInterface(&g_host_obj, riid, ppv);
}

fn clrLockServer(_: *anyopaque, lock: i32) callconv(abi.win_cc) i32 {
    if (lock != 0) {
        _ = g_lock_count.fetchAdd(1, .acq_rel);
    } else if (g_lock_count.load(.acquire) > 0) {
        _ = g_lock_count.fetchSub(1, .acq_rel);
    }
    return abi.S_OK;
}

const g_factory_vtbl = com.IClassFactoryVtbl{
    .QueryInterface = com.staticQueryInterface,
    .AddRef = com.staticAddRef,
    .Release = com.staticRelease,
    .CreateInstance = clrCreateInstance,
    .LockServer = clrLockServer,
};

var g_factory_obj = com.ComObject{ .lpVtbl = &g_factory_vtbl };

const g_servers = [_]com.SimpleComServer{
    .{
        .clsid = CLSID_CorRuntimeHost,
        .iid = abi.IID_IClassFactory,
        .instance = &g_factory_obj,
    },
};

fn writeWideString(src: []const u8, buf: ?[*]u16, cchBuf: u32, dwLength: ?*u32) i32 {
    const needed: u32 = @intCast(src.len + 1);
    if (dwLength) |lp| lp.* = needed;
    const dst = buf orelse return if (cchBuf == 0) abi.S_OK else abi.E_POINTER;
    if (cchBuf < needed) return @bitCast(@as(u32, 0x8007007A)); // HRESULT_FROM_WIN32(ERROR_INSUFFICIENT_BUFFER)
    _ = utf16.asciiToUtf16Buf(src, dst[0..cchBuf]);
    return abi.S_OK;
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn CorBindToRuntimeEx(
    _: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: u32,
    rclsid: ?*const abi.Guid,
    riid: ?*const abi.Guid,
    ppv: ?*?*anyopaque,
) callconv(abi.win_cc) i32 {
    const out = ppv orelse return abi.E_POINTER;
    out.* = null;
    if (rclsid) |c| {
        if (!c.eql(CLSID_CorRuntimeHost)) return abi.CLASS_E_CLASSNOTAVAILABLE;
    }
    return hostQueryInterface(&g_host_obj, riid, out);
}

pub export fn GetCORVersion(pbuffer: ?[*]u16, cchBuffer: u32, dwLength: ?*u32) callconv(abi.win_cc) i32 {
    return writeWideString(CLR_VERSION, pbuffer, cchBuffer, dwLength);
}

pub export fn GetCORSystemDirectory(pbuffer: ?[*]u16, cchBuffer: u32, dwLength: ?*u32) callconv(abi.win_cc) i32 {
    return writeWideString(CLR_SYS_DIR, pbuffer, cchBuffer, dwLength);
}

pub export fn ClrCreateManagedInstance(
    pTypeName: ?[*:0]const u16,
    riid: ?*const abi.Guid,
    ppObject: ?*?*anyopaque,
) callconv(abi.win_cc) i32 {
    const out = ppObject orelse return abi.E_POINTER;
    out.* = null;
    if (pTypeName == null or riid == null) return abi.E_INVALIDARG;
    return abi.CLASS_E_CLASSNOTAVAILABLE;
}

pub export fn StrongNameSignatureVerificationEx(
    wszFilePath: ?[*:0]const u16,
    _: u8,
    pfWasVerified: ?*u8,
) callconv(abi.win_cc) i32 {
    if (wszFilePath == null) {
        if (pfWasVerified) |p| p.* = 0;
        return 0;
    }
    if (pfWasVerified) |p| p.* = 1;
    return 1;
}

pub export fn DllGetClassObject(rclsid: ?*const abi.Guid, riid: ?*const abi.Guid, ppv: ?*?*anyopaque) callconv(abi.win_cc) i32 {
    return com.defaultGetClassObject(&g_servers, rclsid, riid, ppv);
}

pub export fn DllCanUnloadNow() callconv(abi.win_cc) i32 {
    return if (g_lock_count.load(.acquire) == 0) fwd.canUnloadNow() else abi.S_FALSE;
}

test "mscorwks version, system dir, CorBindToRuntimeEx, and StrongName verification" {
    var vbuf: [32]u16 = @splat(0);
    var vlen: u32 = 0;
    try std.testing.expectEqual(abi.S_OK, GetCORVersion(&vbuf, 32, &vlen));
    try std.testing.expectEqual(@as(u32, 11), vlen);
    try std.testing.expect(utf16.eqlUtf16IgnoreCaseAscii(vbuf[0..10], "v2.0.50727"));

    var dbuf: [128]u16 = @splat(0);
    var dlen: u32 = 0;
    try std.testing.expectEqual(abi.S_OK, GetCORSystemDirectory(&dbuf, 128, &dlen));
    try std.testing.expect(dlen > 20);

    var host: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, CorBindToRuntimeEx(null, null, 0, &CLSID_CorRuntimeHost, &IID_ICorRuntimeHost, &host));
    try std.testing.expect(host != null);

    var verified: u8 = 0;
    try std.testing.expectEqual(@as(i32, 1), StrongNameSignatureVerificationEx(@ptrCast(&vbuf), 1, &verified));
    try std.testing.expectEqual(@as(u8, 1), verified);
}
