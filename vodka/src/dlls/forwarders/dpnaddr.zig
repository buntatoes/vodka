// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Vodka native Windows PE dpnaddr.dll (DirectPlay8 Address COM Server).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const com = @import("vodka_dll_common").com_base;
const fwd = @import("vodka_dll_common").forwarder;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const CLSID_DirectPlay8Address = abi.Guid{
    .data1 = 0x934A9523,
    .data2 = 0xA3CA,
    .data3 = 0x4BC5,
    .data4 = .{ 0xAD, 0xA0, 0xD6, 0xD9, 0x5D, 0x97, 0x94, 0x21 },
};

pub const IID_IDirectPlay8Address = abi.Guid{
    .data1 = 0x83783300,
    .data2 = 0x4063,
    .data3 = 0x4C8A,
    .data4 = .{ 0x9D, 0xB3, 0x82, 0x83, 0x0A, 0x7F, 0xEB, 0x31 },
};

const IDirectPlay8AddressVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(abi.win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(abi.win_cc) u32,
    Release: *const fn (*anyopaque) callconv(abi.win_cc) u32,
    Clear: *const fn (*anyopaque) callconv(abi.win_cc) i32,
    GetSP: *const fn (*anyopaque, ?*abi.Guid) callconv(abi.win_cc) i32,
    SetSP: *const fn (*anyopaque, ?*const abi.Guid) callconv(abi.win_cc) i32,
};

const DpnAddressObj = extern struct {
    lpVtbl: *const IDirectPlay8AddressVtbl,
    ref_count: u32,
    has_sp: bool,
    sp_guid: abi.Guid,
};

const MAX_ADDRS = 16;
var g_addrs: [MAX_ADDRS]DpnAddressObj = undefined;
var g_used: [MAX_ADDRS]bool = @splat(false);
var g_active: u32 = 0;
var g_locks: u32 = 0;

fn addrQueryInterface(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    const obj: *DpnAddressObj = @ptrCast(@alignCast(self));
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_IDirectPlay8Address)) {
        obj.ref_count += 1;
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn addrAddRef(self: *anyopaque) callconv(abi.win_cc) u32 {
    const obj: *DpnAddressObj = @ptrCast(@alignCast(self));
    obj.ref_count += 1;
    return obj.ref_count;
}

fn addrRelease(self: *anyopaque) callconv(abi.win_cc) u32 {
    const obj: *DpnAddressObj = @ptrCast(@alignCast(self));
    if (obj.ref_count > 1) {
        obj.ref_count -= 1;
        return obj.ref_count;
    }
    obj.ref_count = 0;
    const addr = @intFromPtr(obj);
    const base = @intFromPtr(&g_addrs[0]);
    if (addr >= base) {
        const idx = (addr - base) / @sizeOf(DpnAddressObj);
        if (idx < MAX_ADDRS and g_used[idx]) {
            g_used[idx] = false;
            if (g_active > 0) g_active -= 1;
        }
    }
    return 0;
}

fn addrClear(self: *anyopaque) callconv(abi.win_cc) i32 {
    const obj: *DpnAddressObj = @ptrCast(@alignCast(self));
    obj.has_sp = false;
    obj.sp_guid = abi.IID_IUnknown;
    return abi.S_OK;
}

fn addrGetSP(self: *anyopaque, out_guid: ?*abi.Guid) callconv(abi.win_cc) i32 {
    const dst = out_guid orelse return abi.E_POINTER;
    const obj: *DpnAddressObj = @ptrCast(@alignCast(self));
    if (!obj.has_sp) return @bitCast(@as(u32, 0x80158100)); // DPNERR_DOESNOTEXIST
    dst.* = obj.sp_guid;
    return abi.S_OK;
}

fn addrSetSP(self: *anyopaque, in_guid: ?*const abi.Guid) callconv(abi.win_cc) i32 {
    const src = in_guid orelse return abi.E_INVALIDARG;
    const obj: *DpnAddressObj = @ptrCast(@alignCast(self));
    obj.sp_guid = src.*;
    obj.has_sp = true;
    return abi.S_OK;
}

const g_addr_vtbl = IDirectPlay8AddressVtbl{
    .QueryInterface = addrQueryInterface,
    .AddRef = addrAddRef,
    .Release = addrRelease,
    .Clear = addrClear,
    .GetSP = addrGetSP,
    .SetSP = addrSetSP,
};

fn factoryCreateInstance(_: *anyopaque, outer: ?*anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
    ppv.* = null;
    if (outer != null) return abi.CLASS_E_NOAGGREGATION;
    const id = riid orelse return abi.E_INVALIDARG;
    if (!id.eql(abi.IID_IUnknown) and !id.eql(IID_IDirectPlay8Address)) return abi.E_NOINTERFACE;
    for (&g_used, 0..) |*u, i| {
        if (!u.*) {
            u.* = true;
            g_active += 1;
            g_addrs[i] = .{
                .lpVtbl = &g_addr_vtbl,
                .ref_count = 1,
                .has_sp = false,
                .sp_guid = abi.IID_IUnknown,
            };
            ppv.* = @ptrCast(&g_addrs[i]);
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
        .clsid = CLSID_DirectPlay8Address,
        .iid = IID_IDirectPlay8Address,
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

test "dpnaddr COM server and IDirectPlay8Address SetSP/GetSP/Clear" {
    var cf_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, DllGetClassObject(&CLSID_DirectPlay8Address, &abi.IID_IClassFactory, &cf_raw));
    const cf: *com.ComObject = @ptrCast(@alignCast(cf_raw.?));
    const cf_vtbl: *const com.IClassFactoryVtbl = @ptrCast(@alignCast(cf.lpVtbl));

    var addr_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, cf_vtbl.CreateInstance(cf_raw.?, null, &IID_IDirectPlay8Address, &addr_raw));
    const obj: *DpnAddressObj = @ptrCast(@alignCast(addr_raw.?));

    const sp_tcp = abi.Guid{
        .data1 = 0xEBFE7BA0,
        .data2 = 0x628D,
        .data3 = 0x11D2,
        .data4 = .{ 0xAE, 0x0F, 0x00, 0x60, 0x97, 0xB0, 0x14, 0x11 },
    };
    try std.testing.expectEqual(abi.S_OK, obj.lpVtbl.SetSP(addr_raw.?, &sp_tcp));
    var got: abi.Guid = undefined;
    try std.testing.expectEqual(abi.S_OK, obj.lpVtbl.GetSP(addr_raw.?, &got));
    try std.testing.expect(got.eql(sp_tcp));

    try std.testing.expectEqual(abi.S_OK, obj.lpVtbl.Clear(addr_raw.?));
    try std.testing.expect(obj.lpVtbl.GetSP(addr_raw.?, &got) != abi.S_OK);

    try std.testing.expectEqual(@as(u32, 0), obj.lpVtbl.Release(addr_raw.?));
    try std.testing.expectEqual(abi.S_OK, DllCanUnloadNow());
}
