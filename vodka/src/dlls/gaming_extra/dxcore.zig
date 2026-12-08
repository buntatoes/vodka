// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE dxcore.dll (x86_64, i386, aarch64).
// From-scratch DXCore factory returning IDXCoreAdapterFactory -> IDXCoreAdapterList -> IDXCoreAdapter.

const std = @import("std");
const builtin = @import("builtin");
const com_base = @import("vodka_dll_common").com_base;
const core = @import("gaming_extra_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DXCoreCreateAdapterFactory(riid: ?*const core.Guid, ppv_factory: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.dxcoreCreateAdapterFactoryImpl(riid, ppv_factory);
}

test "dxcore DXCoreCreateAdapterFactory enumerates hardware adapter" {
    var fac_raw: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, DXCoreCreateAdapterFactory(&core.IID_IDXCoreAdapterFactory, &fac_raw));
    try std.testing.expect(fac_raw != null);

    const fac: *const com_base.ComObject = @ptrCast(@alignCast(fac_raw.?));
    const fvtbl: *const core.IDXCoreAdapterFactoryVtbl = @ptrCast(@alignCast(fac.lpVtbl));

    var attrs = [_]core.Guid{core.DXCORE_ADAPTER_ATTRIBUTE_D3D12_GRAPHICS};
    var list_raw: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, fvtbl.CreateAdapterList(fac_raw.?, 1, &attrs, &core.IID_IDXCoreAdapterList, &list_raw));
    const list: *const com_base.ComObject = @ptrCast(@alignCast(list_raw.?));
    const lvtbl: *const core.IDXCoreAdapterListVtbl = @ptrCast(@alignCast(list.lpVtbl));
    try std.testing.expectEqual(@as(u32, 1), lvtbl.GetAdapterCount(list_raw.?));

    var adp_raw: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, lvtbl.GetAdapter(list_raw.?, 0, &core.IID_IDXCoreAdapter, &adp_raw));
    const adp: *const com_base.ComObject = @ptrCast(@alignCast(adp_raw.?));
    const avtbl: *const core.IDXCoreAdapterVtbl = @ptrCast(@alignCast(adp.lpVtbl));

    var is_hw: bool = false;
    try std.testing.expectEqual(core.S_OK, avtbl.GetProperty(adp_raw.?, @intFromEnum(core.DXCoreAdapterProperty.IsHardware), 1, &is_hw));
    try std.testing.expect(is_hw);

    var budget: core.DXCoreAdapterMemoryBudget = .{};
    try std.testing.expectEqual(core.S_OK, avtbl.QueryState(adp_raw.?, 0, 0, null, @sizeOf(core.DXCoreAdapterMemoryBudget), &budget));
    try std.testing.expect(budget.budget > 0);
}
