// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Vodka native Windows PE d3d8thk.dll (DirectDraw / D3D8 Kernel Thunks).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const DDHAL_DRIVER_HANDLED: u32 = 1;
pub const DDHAL_DRIVER_NOTHANDLED: u32 = 0;
pub const DD_OK: i32 = 0;

pub const DD_DESTROYSURFACEDATA = extern struct {
    lp_dd: ?*anyopaque,
    lp_dd_surface: ?*anyopaque,
    dd_rval: i32,
};

pub const DD_LOCKDATA = extern struct {
    lp_dd: ?*anyopaque,
    lp_dd_surface: ?*anyopaque,
    b_has_rect: u32,
    r_area: [4]i32,
    lp_surf_data: ?*anyopaque,
    dd_rval: i32,
    dw_flags: u32,
};

pub const DD_UNLOCKDATA = extern struct {
    lp_dd: ?*anyopaque,
    lp_dd_surface: ?*anyopaque,
    dd_rval: i32,
};

pub const DD_FLIPDATA = extern struct {
    lp_dd: ?*anyopaque,
    lp_surf_curr: ?*anyopaque,
    lp_surf_targ: ?*anyopaque,
    dw_flags: u32,
    dd_rval: i32,
};

pub const DD_BLTDATA = extern struct {
    lp_dd: ?*anyopaque,
    lp_dd_dest_surface: ?*anyopaque,
    r_dest: [4]i32,
    lp_dd_src_surface: ?*anyopaque,
    r_src: [4]i32,
    dw_flags: u32,
    dd_rval: i32,
};

pub const DD_WAITFORVERTICALBLANKDATA = extern struct {
    lp_dd: ?*anyopaque,
    dw_flags: u32,
    b_is_in_vb: u32,
    h_event: usize,
    dd_rval: i32,
};

pub const DD_GETDRIVERINFODATA = extern struct {
    dw_size: u32,
    dw_flags: u32,
    guid_info: abi.Guid,
    dw_expected_size: u32,
    lpv_data: ?*anyopaque,
    dw_actual_size: u32,
    dd_rval: i32,
};

pub const DD_GETSCANLINEDATA = extern struct {
    lp_dd: ?*anyopaque,
    dw_scan_line: u32,
    dd_rval: i32,
};

const DdObject = struct {
    active: bool = false,
    hdc: ?*anyopaque = null,
    scanline: u32 = 0,
    vblank_count: u32 = 0,
};

const SurfaceSlot = struct {
    active: bool = false,
    owner_dd: ?*anyopaque = null,
    locked: bool = false,
    flip_count: u32 = 0,
    blt_count: u32 = 0,
    backing: [64]u8 = @splat(0),
};

const MAX_DD = 16;
const MAX_SURFACES = 64;

var g_dd_objects: [MAX_DD]DdObject = @splat(.{});
var g_surfaces: [MAX_SURFACES]SurfaceSlot = @splat(.{});

fn ddHandle(idx: usize) ?*anyopaque {
    const base: usize = if (@sizeOf(usize) == 8) 0x0000_4444_384F_0100 else 0x4438_0100;
    return @ptrFromInt(base + idx * 4);
}

fn ddIndex(h: ?*anyopaque) ?usize {
    const p = h orelse return null;
    const base: usize = if (@sizeOf(usize) == 8) 0x0000_4444_384F_0100 else 0x4438_0100;
    const v = @intFromPtr(p);
    if (v < base) return null;
    const d = v - base;
    if (d % 4 != 0) return null;
    const idx = d / 4;
    if (idx >= MAX_DD or !g_dd_objects[idx].active) return null;
    return idx;
}

fn surfHandle(idx: usize) ?*anyopaque {
    const base: usize = if (@sizeOf(usize) == 8) 0x0000_4444_3853_0100 else 0x4439_0100;
    return @ptrFromInt(base + idx * 4);
}

fn surfIndex(h: ?*anyopaque) ?usize {
    const p = h orelse return null;
    const base: usize = if (@sizeOf(usize) == 8) 0x0000_4444_3853_0100 else 0x4439_0100;
    const v = @intFromPtr(p);
    if (v < base) return null;
    const d = v - base;
    if (d % 4 != 0) return null;
    const idx = d / 4;
    if (idx >= MAX_SURFACES or !g_surfaces[idx].active) return null;
    return idx;
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn OsThunkDdCreateDirectDrawObject(hdc: ?*anyopaque) callconv(abi.win_cc) ?*anyopaque {
    for (&g_dd_objects, 0..) |*slot, i| {
        if (!slot.active) {
            slot.* = .{ .active = true, .hdc = hdc, .scanline = 0, .vblank_count = 0 };
            return ddHandle(i);
        }
    }
    return null;
}

pub export fn OsThunkDdDeleteDirectDrawObject(h_direct_draw_local: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    const idx = ddIndex(h_direct_draw_local) orelse return abi.dllFalse();
    g_dd_objects[idx] = .{};
    return abi.dllTrue();
}

pub export fn OsThunkDdQueryDirectDrawObject(
    h_direct_draw_local: ?*anyopaque,
    p_hal_info: ?*anyopaque,
    p_callbacks: ?*u32,
    p_d3d_callbacks: ?*anyopaque,
    p_d3d_driver_data: ?*anyopaque,
    p_d3d_buffer_callbacks: ?*anyopaque,
    p_d3d_texture_formats: ?*anyopaque,
    pu_num_heaps: ?*u32,
    p_vm_list: ?*anyopaque,
    pu_num_four_cc: ?*u32,
    p_four_cc: ?*u32,
) callconv(abi.win_cc) abi.DllBool {
    _ = p_hal_info;
    _ = p_d3d_callbacks;
    _ = p_d3d_driver_data;
    _ = p_d3d_buffer_callbacks;
    _ = p_d3d_texture_formats;
    _ = p_vm_list;
    _ = p_four_cc;
    _ = ddIndex(h_direct_draw_local) orelse return abi.dllFalse();
    if (p_callbacks) |cb| cb.* = 0;
    if (pu_num_heaps) |nh| nh.* = 0;
    if (pu_num_four_cc) |nf| nf.* = 0;
    return abi.dllTrue();
}

pub export fn OsThunkDdCreateSurface(
    h_direct_draw: ?*anyopaque,
    h_surface: ?[*]?*anyopaque,
    pu_surface_description: ?*anyopaque,
    pu_surface_global_data: ?*anyopaque,
    pu_surface_local_data: ?*anyopaque,
    pu_surface_more_data: ?*anyopaque,
    pu_create_surface_data: ?*anyopaque,
    puh_surface: ?[*]?*anyopaque,
) callconv(abi.win_cc) u32 {
    _ = h_surface;
    _ = pu_surface_description;
    _ = pu_surface_global_data;
    _ = pu_surface_local_data;
    _ = pu_surface_more_data;
    _ = pu_create_surface_data;
    _ = ddIndex(h_direct_draw) orelse return DDHAL_DRIVER_NOTHANDLED;

    for (&g_surfaces, 0..) |*slot, i| {
        if (!slot.active) {
            slot.* = .{ .active = true, .owner_dd = h_direct_draw };
            if (puh_surface) |out_arr| out_arr[0] = surfHandle(i);
            return DDHAL_DRIVER_HANDLED;
        }
    }
    return DDHAL_DRIVER_NOTHANDLED;
}

pub export fn OsThunkDdDestroySurface(
    h_surface: ?*anyopaque,
    b_real_destroy: abi.DllBool,
) callconv(abi.win_cc) u32 {
    _ = b_real_destroy;
    const idx = surfIndex(h_surface) orelse return DDHAL_DRIVER_NOTHANDLED;
    g_surfaces[idx] = .{};
    return DDHAL_DRIVER_HANDLED;
}

pub export fn OsThunkDdLock(
    h_surface: ?*anyopaque,
    pu_lock_data: ?*DD_LOCKDATA,
    hdc_clip: ?*anyopaque,
) callconv(abi.win_cc) u32 {
    _ = hdc_clip;
    const idx = surfIndex(h_surface) orelse return DDHAL_DRIVER_NOTHANDLED;
    const data = pu_lock_data orelse return DDHAL_DRIVER_NOTHANDLED;
    g_surfaces[idx].locked = true;
    data.lp_surf_data = @ptrCast(&g_surfaces[idx].backing);
    data.dd_rval = DD_OK;
    return DDHAL_DRIVER_HANDLED;
}

pub export fn OsThunkDdUnlock(
    h_surface: ?*anyopaque,
    pu_unlock_data: ?*DD_UNLOCKDATA,
) callconv(abi.win_cc) u32 {
    const idx = surfIndex(h_surface) orelse return DDHAL_DRIVER_NOTHANDLED;
    g_surfaces[idx].locked = false;
    if (pu_unlock_data) |data| data.dd_rval = DD_OK;
    return DDHAL_DRIVER_HANDLED;
}

pub export fn OsThunkDdFlip(
    h_surface_current: ?*anyopaque,
    h_surface_target: ?*anyopaque,
    h_surface_current_left: ?*anyopaque,
    h_surface_target_left: ?*anyopaque,
    pu_flip_data: ?*DD_FLIPDATA,
) callconv(abi.win_cc) u32 {
    _ = h_surface_target;
    _ = h_surface_current_left;
    _ = h_surface_target_left;
    const idx = surfIndex(h_surface_current) orelse return DDHAL_DRIVER_NOTHANDLED;
    g_surfaces[idx].flip_count +%= 1;
    if (pu_flip_data) |data| data.dd_rval = DD_OK;
    return DDHAL_DRIVER_HANDLED;
}

pub export fn OsThunkDdBlt(
    h_surface_dest: ?*anyopaque,
    h_surface_src: ?*anyopaque,
    pu_blt_data: ?*DD_BLTDATA,
) callconv(abi.win_cc) u32 {
    _ = h_surface_src;
    const idx = surfIndex(h_surface_dest) orelse return DDHAL_DRIVER_NOTHANDLED;
    g_surfaces[idx].blt_count +%= 1;
    if (pu_blt_data) |data| data.dd_rval = DD_OK;
    return DDHAL_DRIVER_HANDLED;
}

pub export fn OsThunkDdWaitForVerticalBlank(
    h_direct_draw: ?*anyopaque,
    pu_wait_data: ?*DD_WAITFORVERTICALBLANKDATA,
) callconv(abi.win_cc) u32 {
    const idx = ddIndex(h_direct_draw) orelse return DDHAL_DRIVER_NOTHANDLED;
    const data = pu_wait_data orelse return DDHAL_DRIVER_NOTHANDLED;
    g_dd_objects[idx].vblank_count +%= 1;
    data.b_is_in_vb = 1;
    data.dd_rval = DD_OK;
    return DDHAL_DRIVER_HANDLED;
}

pub export fn OsThunkDdGetDriverInfo(
    h_direct_draw: ?*anyopaque,
    pu_get_driver_info_data: ?*DD_GETDRIVERINFODATA,
) callconv(abi.win_cc) u32 {
    _ = ddIndex(h_direct_draw) orelse return DDHAL_DRIVER_NOTHANDLED;
    const data = pu_get_driver_info_data orelse return DDHAL_DRIVER_NOTHANDLED;
    data.dw_actual_size = 0;
    data.dd_rval = DD_OK;
    return DDHAL_DRIVER_HANDLED;
}

pub export fn OsThunkDdGetScanLine(
    h_direct_draw: ?*anyopaque,
    pu_get_scanline_data: ?*DD_GETSCANLINEDATA,
) callconv(abi.win_cc) u32 {
    const idx = ddIndex(h_direct_draw) orelse return DDHAL_DRIVER_NOTHANDLED;
    const data = pu_get_scanline_data orelse return DDHAL_DRIVER_NOTHANDLED;
    const line = g_dd_objects[idx].scanline;
    g_dd_objects[idx].scanline = (line + 1) % 1080;
    data.dw_scan_line = line;
    data.dd_rval = DD_OK;
    return DDHAL_DRIVER_HANDLED;
}

test "d3d8thk DD object, surface lock/flip/blt, and scanline progression" {
    const dd = OsThunkDdCreateDirectDrawObject(null);
    try std.testing.expect(dd != null);
    defer _ = OsThunkDdDeleteDirectDrawObject(dd);

    var heaps: u32 = 9;
    var fourcc: u32 = 9;
    try std.testing.expectEqual(abi.dllTrue(), OsThunkDdQueryDirectDrawObject(dd, null, null, null, null, null, null, &heaps, null, &fourcc, null));
    try std.testing.expectEqual(@as(u32, 0), heaps);

    var surf_arr = [_]?*anyopaque{null};
    try std.testing.expectEqual(DDHAL_DRIVER_HANDLED, OsThunkDdCreateSurface(dd, null, null, null, null, null, null, &surf_arr));
    try std.testing.expect(surf_arr[0] != null);

    var lock_data = std.mem.zeroes(DD_LOCKDATA);
    try std.testing.expectEqual(DDHAL_DRIVER_HANDLED, OsThunkDdLock(surf_arr[0], &lock_data, null));
    try std.testing.expect(lock_data.lp_surf_data != null);
    try std.testing.expectEqual(DD_OK, lock_data.dd_rval);

    var unlock_data = std.mem.zeroes(DD_UNLOCKDATA);
    try std.testing.expectEqual(DDHAL_DRIVER_HANDLED, OsThunkDdUnlock(surf_arr[0], &unlock_data));

    var flip_data = std.mem.zeroes(DD_FLIPDATA);
    try std.testing.expectEqual(DDHAL_DRIVER_HANDLED, OsThunkDdFlip(surf_arr[0], null, null, null, &flip_data));

    var blt_data = std.mem.zeroes(DD_BLTDATA);
    try std.testing.expectEqual(DDHAL_DRIVER_HANDLED, OsThunkDdBlt(surf_arr[0], null, &blt_data));

    var vb = std.mem.zeroes(DD_WAITFORVERTICALBLANKDATA);
    try std.testing.expectEqual(DDHAL_DRIVER_HANDLED, OsThunkDdWaitForVerticalBlank(dd, &vb));
    try std.testing.expectEqual(@as(u32, 1), vb.b_is_in_vb);

    var sl1 = std.mem.zeroes(DD_GETSCANLINEDATA);
    var sl2 = std.mem.zeroes(DD_GETSCANLINEDATA);
    try std.testing.expectEqual(DDHAL_DRIVER_HANDLED, OsThunkDdGetScanLine(dd, &sl1));
    try std.testing.expectEqual(DDHAL_DRIVER_HANDLED, OsThunkDdGetScanLine(dd, &sl2));
    try std.testing.expectEqual(sl1.dw_scan_line + 1, sl2.dw_scan_line);

    try std.testing.expectEqual(DDHAL_DRIVER_HANDLED, OsThunkDdDestroySurface(surf_arr[0], abi.dllTrue()));
}
