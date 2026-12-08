// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Vodka native Windows PE drmclien.dll (Windows Media DRM Client).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const com = @import("vodka_dll_common").com_base;
const fwd = @import("vodka_dll_common").forwarder;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const CLSID_DRMClient = abi.Guid{
    .data1 = 0x760C4B82,
    .data2 = 0xC911,
    .data3 = 0x11D2,
    .data4 = .{ 0xA8, 0x05, 0x00, 0x60, 0x97, 0x7F, 0xC2, 0xB8 },
};

pub const IID_IDRMClientSession = abi.Guid{
    .data1 = 0x760C4B83,
    .data2 = 0xC911,
    .data3 = 0x11D2,
    .data4 = .{ 0xA8, 0x05, 0x00, 0x60, 0x97, 0x7F, 0xC2, 0xB8 },
};

const DrmSessionObject = extern struct {
    lpVtbl: *const com.IUnknownVtbl,
    ref_count: u32,
    security_version: u32,
    flags: u32,
    context: ?*anyopaque,
};

const MAX_SESSIONS = 16;
var g_sessions: [MAX_SESSIONS]DrmSessionObject = undefined;
var g_used: [MAX_SESSIONS]bool = @splat(false);
var g_active_count: u32 = 0;

fn drmQueryInterface(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    const obj: *DrmSessionObject = @ptrCast(@alignCast(self));
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_IDRMClientSession)) {
        obj.ref_count += 1;
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn drmAddRef(self: *anyopaque) callconv(abi.win_cc) u32 {
    const obj: *DrmSessionObject = @ptrCast(@alignCast(self));
    obj.ref_count += 1;
    return obj.ref_count;
}

fn drmRelease(self: *anyopaque) callconv(abi.win_cc) u32 {
    const obj: *DrmSessionObject = @ptrCast(@alignCast(self));
    if (obj.ref_count > 1) {
        obj.ref_count -= 1;
        return obj.ref_count;
    }
    obj.ref_count = 0;
    const addr = @intFromPtr(obj);
    const base = @intFromPtr(&g_sessions[0]);
    if (addr >= base) {
        const idx = (addr - base) / @sizeOf(DrmSessionObject);
        if (idx < MAX_SESSIONS and g_used[idx]) {
            g_used[idx] = false;
            if (g_active_count > 0) g_active_count -= 1;
        }
    }
    return 0;
}

const g_drm_vtbl = com.IUnknownVtbl{
    .QueryInterface = drmQueryInterface,
    .AddRef = drmAddRef,
    .Release = drmRelease,
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn DRMCreateClientSession(
    pfn_callback: ?*const anyopaque,
    dw_callback_version: u32,
    wsz_group_id_provider_type: ?[*:0]const u16,
    wsz_group_id: ?[*:0]const u16,
    ph_client: ?*?*anyopaque,
) callconv(abi.win_cc) i32 {
    _ = pfn_callback;
    _ = wsz_group_id_provider_type;
    _ = wsz_group_id;
    const out = ph_client orelse return abi.E_POINTER;
    out.* = null;

    for (&g_used, 0..) |*u, i| {
        if (!u.*) {
            u.* = true;
            g_active_count += 1;
            g_sessions[i] = .{
                .lpVtbl = &g_drm_vtbl,
                .ref_count = 1,
                .security_version = dw_callback_version,
                .flags = 0,
                .context = null,
            };
            out.* = @ptrCast(&g_sessions[i]);
            return abi.S_OK;
        }
    }
    return abi.E_OUTOFMEMORY;
}

pub export fn DllGetClassObject(
    rclsid: ?*const abi.Guid,
    riid: ?*const abi.Guid,
    ppv: ?*?*anyopaque,
) callconv(abi.win_cc) i32 {
    const servers = [_]com.SimpleComServer{.{
        .clsid = CLSID_DRMClient,
        .iid = IID_IDRMClientSession,
        .instance = &com.g_empty_factory,
    }};
    return com.defaultGetClassObject(&servers, rclsid, riid, ppv);
}

pub export fn DllCanUnloadNow() callconv(abi.win_cc) i32 {
    return if (g_active_count == 0) abi.S_OK else abi.S_FALSE;
}

pub export fn DllRegisterServer() callconv(abi.win_cc) i32 {
    return fwd.selfRegisterOk();
}

pub export fn DllUnregisterServer() callconv(abi.win_cc) i32 {
    return fwd.selfRegisterOk();
}

test "drmclien DRMCreateClientSession and COM server exports" {
    var session: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, DRMCreateClientSession(null, 1, null, null, &session));
    try std.testing.expect(session != null);
    try std.testing.expectEqual(abi.S_FALSE, DllCanUnloadNow());

    const obj: *DrmSessionObject = @ptrCast(@alignCast(session.?));
    var qi: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, obj.lpVtbl.QueryInterface(session.?, &IID_IDRMClientSession, &qi));
    try std.testing.expectEqual(@as(u32, 1), obj.lpVtbl.Release(session.?));
    try std.testing.expectEqual(@as(u32, 0), obj.lpVtbl.Release(session.?));
    try std.testing.expectEqual(abi.S_OK, DllCanUnloadNow());

    var cf: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, DllGetClassObject(&CLSID_DRMClient, &abi.IID_IClassFactory, &cf));
    try std.testing.expectEqual(abi.S_OK, DllRegisterServer());
    try std.testing.expectEqual(abi.S_OK, DllUnregisterServer());
}
