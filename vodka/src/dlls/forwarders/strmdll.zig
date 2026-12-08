// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Vodka native Windows PE strmdll.dll (Windows Media Streaming COM Server).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const com = @import("vodka_dll_common").com_base;
const fwd = @import("vodka_dll_common").forwarder;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const CLSID_WmsStreamSource = abi.Guid{
    .data1 = 0x6B6D0800,
    .data2 = 0x9ADA,
    .data3 = 0x11D0,
    .data4 = .{ 0xA5, 0x20, 0x00, 0xA0, 0xD1, 0x01, 0x29, 0xC0 },
};

pub const IID_IWmsStreamSource = abi.Guid{
    .data1 = 0x6B6D0801,
    .data2 = 0x9ADA,
    .data3 = 0x11D0,
    .data4 = .{ 0xA5, 0x20, 0x00, 0xA0, 0xD1, 0x01, 0x29, 0xC0 },
};

const StreamObj = extern struct {
    lpVtbl: *const com.IUnknownVtbl,
    ref_count: u32,
};

const MAX_OBJS = 16;
var g_objs: [MAX_OBJS]StreamObj = undefined;
var g_used: [MAX_OBJS]bool = @splat(false);
var g_active: u32 = 0;
var g_locks: u32 = 0;

fn streamQueryInterface(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    const obj: *StreamObj = @ptrCast(@alignCast(self));
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_IWmsStreamSource)) {
        obj.ref_count += 1;
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn streamAddRef(self: *anyopaque) callconv(abi.win_cc) u32 {
    const obj: *StreamObj = @ptrCast(@alignCast(self));
    obj.ref_count += 1;
    return obj.ref_count;
}

fn streamRelease(self: *anyopaque) callconv(abi.win_cc) u32 {
    const obj: *StreamObj = @ptrCast(@alignCast(self));
    if (obj.ref_count > 1) {
        obj.ref_count -= 1;
        return obj.ref_count;
    }
    obj.ref_count = 0;
    const addr = @intFromPtr(obj);
    const base = @intFromPtr(&g_objs[0]);
    if (addr >= base) {
        const idx = (addr - base) / @sizeOf(StreamObj);
        if (idx < MAX_OBJS and g_used[idx]) {
            g_used[idx] = false;
            if (g_active > 0) g_active -= 1;
        }
    }
    return 0;
}

const g_stream_vtbl = com.IUnknownVtbl{
    .QueryInterface = streamQueryInterface,
    .AddRef = streamAddRef,
    .Release = streamRelease,
};

fn factoryCreateInstance(_: *anyopaque, outer: ?*anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
    ppv.* = null;
    if (outer != null) return abi.CLASS_E_NOAGGREGATION;
    const id = riid orelse return abi.E_INVALIDARG;
    if (!id.eql(abi.IID_IUnknown) and !id.eql(IID_IWmsStreamSource)) return abi.E_NOINTERFACE;
    for (&g_used, 0..) |*u, i| {
        if (!u.*) {
            u.* = true;
            g_active += 1;
            g_objs[i] = .{ .lpVtbl = &g_stream_vtbl, .ref_count = 1 };
            ppv.* = @ptrCast(&g_objs[i]);
            return abi.S_OK;
        }
    }
    return abi.E_OUTOFMEMORY;
}

fn factoryLockServer(_: *anyopaque, lock: i32) callconv(abi.win_cc) i32 {
    if (lock != 0) g_locks += 1 else if (g_locks > 0) g_locks -= 1;
    return abi.S_OK;
}

const g_factory_vtbl = com.IClassFactoryVtbl{
    .QueryInterface = com.staticQueryInterface,
    .AddRef = com.staticAddRef,
    .Release = com.staticRelease,
    .CreateInstance = factoryCreateInstance,
    .LockServer = factoryLockServer,
};

var g_factory = com.ComObject{ .lpVtbl = &g_factory_vtbl };

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn DllGetClassObject(
    rclsid: ?*const abi.Guid,
    riid: ?*const abi.Guid,
    ppv: ?*?*anyopaque,
) callconv(abi.win_cc) i32 {
    const servers = [_]com.SimpleComServer{.{
        .clsid = CLSID_WmsStreamSource,
        .iid = IID_IWmsStreamSource,
        .instance = &g_factory,
    }};
    return com.defaultGetClassObject(&servers, rclsid, riid, ppv);
}

pub export fn DllCanUnloadNow() callconv(abi.win_cc) i32 {
    return if (g_active == 0 and g_locks == 0) abi.S_OK else abi.S_FALSE;
}

pub export fn DllRegisterServer() callconv(abi.win_cc) i32 {
    return fwd.selfRegisterOk();
}

pub export fn DllUnregisterServer() callconv(abi.win_cc) i32 {
    return fwd.selfRegisterOk();
}

test "strmdll COM factory lifecycle and unload tracking" {
    var cf_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, DllGetClassObject(&CLSID_WmsStreamSource, &abi.IID_IClassFactory, &cf_raw));
    const cf: *com.ComObject = @ptrCast(@alignCast(cf_raw.?));
    const vtbl: *const com.IClassFactoryVtbl = @ptrCast(@alignCast(cf.lpVtbl));

    var inst: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, vtbl.CreateInstance(cf_raw.?, null, &IID_IWmsStreamSource, &inst));
    try std.testing.expectEqual(abi.S_FALSE, DllCanUnloadNow());

    const obj: *StreamObj = @ptrCast(@alignCast(inst.?));
    try std.testing.expectEqual(@as(u32, 0), obj.lpVtbl.Release(inst.?));
    try std.testing.expectEqual(abi.S_OK, DllCanUnloadNow());
    try std.testing.expectEqual(abi.S_OK, DllRegisterServer());
    try std.testing.expectEqual(abi.S_OK, DllUnregisterServer());
}
