// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Vodka native Windows PE dplay.dll (DirectPlay 1-4 API).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const com = @import("vodka_dll_common").com_base;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const DP_OK: i32 = 0;

pub const DPSPGUID_TCPIP = abi.Guid{
    .data1 = 0x36E95EE0,
    .data2 = 0x8577,
    .data3 = 0x11CF,
    .data4 = .{ 0x96, 0x0C, 0x00, 0x80, 0xC7, 0x53, 0x4E, 0x82 },
};

pub const DPSPGUID_IPX = abi.Guid{
    .data1 = 0x685BC400,
    .data2 = 0x9D2C,
    .data3 = 0x11CF,
    .data4 = .{ 0xA9, 0xCD, 0x00, 0xAA, 0x00, 0x68, 0x86, 0xE3 },
};

pub const IID_IDirectPlay = abi.Guid{
    .data1 = 0x5454E9A0,
    .data2 = 0xDB65,
    .data3 = 0x11CE,
    .data4 = .{ 0x92, 0x1C, 0x00, 0xAA, 0x00, 0x6C, 0x49, 0x72 },
};

pub const LPDPENUMDPCALLBACKA = *const fn (
    ?*const abi.Guid,
    ?[*:0]u8,
    u32,
    u32,
    ?*anyopaque,
) callconv(abi.win_cc) abi.DllBool;

pub const LPDPENUMDPCALLBACKW = *const fn (
    ?*const abi.Guid,
    ?[*:0]u16,
    u32,
    u32,
    ?*anyopaque,
) callconv(abi.win_cc) abi.DllBool;

const DirectPlayObj = extern struct {
    lpVtbl: *const com.IUnknownVtbl,
    ref_count: u32,
    provider_guid: abi.Guid,
};

const MAX_DP = 16;
var g_dp_pool: [MAX_DP]DirectPlayObj = undefined;
var g_dp_used: [MAX_DP]bool = @splat(false);

var g_tcp_name_a = [_]u8{ 'I', 'n', 't', 'e', 'r', 'n', 'e', 't', ' ', 'T', 'C', 'P', '/', 'I', 'P', 0 };
var g_ipx_name_a = [_]u8{ 'I', 'P', 'X', ' ', 'C', 'o', 'n', 'n', 'e', 'c', 't', 'i', 'o', 'n', 0 };
var g_tcp_name_w = [_]u16{ 'I', 'n', 't', 'e', 'r', 'n', 'e', 't', ' ', 'T', 'C', 'P', '/', 'I', 'P', 0 };
var g_ipx_name_w = [_]u16{ 'I', 'P', 'X', ' ', 'C', 'o', 'n', 'n', 'e', 'c', 't', 'i', 'o', 'n', 0 };

fn dpQueryInterface(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    const obj: *DirectPlayObj = @ptrCast(@alignCast(self));
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_IDirectPlay)) {
        obj.ref_count += 1;
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn dpAddRef(self: *anyopaque) callconv(abi.win_cc) u32 {
    const obj: *DirectPlayObj = @ptrCast(@alignCast(self));
    obj.ref_count += 1;
    return obj.ref_count;
}

fn dpRelease(self: *anyopaque) callconv(abi.win_cc) u32 {
    const obj: *DirectPlayObj = @ptrCast(@alignCast(self));
    if (obj.ref_count > 1) {
        obj.ref_count -= 1;
        return obj.ref_count;
    }
    obj.ref_count = 0;
    const addr = @intFromPtr(obj);
    const base = @intFromPtr(&g_dp_pool[0]);
    if (addr >= base) {
        const idx = (addr - base) / @sizeOf(DirectPlayObj);
        if (idx < MAX_DP) g_dp_used[idx] = false;
    }
    return 0;
}

const g_dp_vtbl = com.IUnknownVtbl{
    .QueryInterface = dpQueryInterface,
    .AddRef = dpAddRef,
    .Release = dpRelease,
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn DirectPlayCreate(
    lp_guid: ?*const abi.Guid,
    lplp_dp: ?*?*anyopaque,
    p_unk_outer: ?*anyopaque,
) callconv(abi.win_cc) i32 {
    if (p_unk_outer != null) return abi.CLASS_E_NOAGGREGATION;
    const out = lplp_dp orelse return abi.E_INVALIDARG;
    const guid = lp_guid orelse return abi.E_INVALIDARG;

    for (&g_dp_used, 0..) |*u, i| {
        if (!u.*) {
            u.* = true;
            g_dp_pool[i] = .{
                .lpVtbl = &g_dp_vtbl,
                .ref_count = 1,
                .provider_guid = guid.*,
            };
            out.* = @ptrCast(&g_dp_pool[i]);
            return DP_OK;
        }
    }
    out.* = null;
    return abi.E_OUTOFMEMORY;
}

pub export fn DirectPlayEnumerateA(
    lp_enum_callback: ?LPDPENUMDPCALLBACKA,
    lp_context: ?*anyopaque,
) callconv(abi.win_cc) i32 {
    const cb = lp_enum_callback orelse return abi.E_INVALIDARG;
    if (cb(&DPSPGUID_TCPIP, @ptrCast(&g_tcp_name_a), 6, 0, lp_context) == abi.dllFalse()) {
        return DP_OK;
    }
    _ = cb(&DPSPGUID_IPX, @ptrCast(&g_ipx_name_a), 6, 0, lp_context);
    return DP_OK;
}

pub export fn DirectPlayEnumerateW(
    lp_enum_callback: ?LPDPENUMDPCALLBACKW,
    lp_context: ?*anyopaque,
) callconv(abi.win_cc) i32 {
    const cb = lp_enum_callback orelse return abi.E_INVALIDARG;
    if (cb(&DPSPGUID_TCPIP, @ptrCast(&g_tcp_name_w), 6, 0, lp_context) == abi.dllFalse()) {
        return DP_OK;
    }
    _ = cb(&DPSPGUID_IPX, @ptrCast(&g_ipx_name_w), 6, 0, lp_context);
    return DP_OK;
}

test "dplay enumerate providers A/W and DirectPlayCreate" {
    const Ctx = struct { count: u32 = 0, stop_after_one: bool = false };
    const cbA = struct {
        fn call(_: ?*const abi.Guid, _: ?[*:0]u8, major: u32, _: u32, ctx_raw: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
            const c: *Ctx = @ptrCast(@alignCast(ctx_raw.?));
            if (major == 6) c.count += 1;
            return if (c.stop_after_one) abi.dllFalse() else abi.dllTrue();
        }
    }.call;
    const cbW = struct {
        fn call(_: ?*const abi.Guid, _: ?[*:0]u16, major: u32, _: u32, ctx_raw: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
            const c: *Ctx = @ptrCast(@alignCast(ctx_raw.?));
            if (major == 6) c.count += 1;
            return abi.dllTrue();
        }
    }.call;

    var ctx_a = Ctx{};
    try std.testing.expectEqual(DP_OK, DirectPlayEnumerateA(cbA, &ctx_a));
    try std.testing.expectEqual(@as(u32, 2), ctx_a.count);

    var ctx_stop = Ctx{ .stop_after_one = true };
    try std.testing.expectEqual(DP_OK, DirectPlayEnumerateA(cbA, &ctx_stop));
    try std.testing.expectEqual(@as(u32, 1), ctx_stop.count);

    var ctx_w = Ctx{};
    try std.testing.expectEqual(DP_OK, DirectPlayEnumerateW(cbW, &ctx_w));
    try std.testing.expectEqual(@as(u32, 2), ctx_w.count);

    var dp: ?*anyopaque = null;
    try std.testing.expectEqual(DP_OK, DirectPlayCreate(&DPSPGUID_TCPIP, &dp, null));
    const obj: *DirectPlayObj = @ptrCast(@alignCast(dp.?));
    try std.testing.expect(obj.provider_guid.eql(DPSPGUID_TCPIP));
    try std.testing.expectEqual(@as(u32, 0), obj.lpVtbl.Release(dp.?));
}
