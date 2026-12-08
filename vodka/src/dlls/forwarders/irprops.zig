// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Vodka native Windows PE irprops.cpl / irprops.dll (Infrared & Legacy Bluetooth CPL).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const CPL_INIT: u32 = 1;
pub const CPL_GETCOUNT: u32 = 2;
pub const CPL_INQUIRE: u32 = 3;
pub const CPL_DBLCLK: u32 = 5;
pub const CPL_STOP: u32 = 6;
pub const CPL_EXIT: u32 = 7;

pub const BLUETOOTH_MAX_NAME_SIZE = 248;

pub const CPLINFO = extern struct {
    id_icon: i32,
    id_name: i32,
    id_info: i32,
    l_data: isize,
};

pub const BLUETOOTH_FIND_RADIO_PARAMS = extern struct {
    dw_size: u32,
};

pub const BLUETOOTH_RADIO_INFO = extern struct {
    dw_size: u32,
    address: u64,
    sz_name: [BLUETOOTH_MAX_NAME_SIZE]u16,
    ul_class_of_device: u32,
    lmp_subversion: u16,
    manufacturer: u16,
};

const MAX_ENUMS = 8;
var g_enum_active: [MAX_ENUMS]bool = @splat(false);

fn localRadioHandle() ?*anyopaque {
    const addr: usize = if (@sizeOf(usize) == 8) 0x0000_4952_5052_0001 else 0x4952_0001;
    return @ptrFromInt(addr);
}

fn findHandleFromIndex(idx: usize) ?*anyopaque {
    const base: usize = if (@sizeOf(usize) == 8) 0x0000_4952_454E_0100 else 0x4953_0100;
    return @ptrFromInt(base + idx * 4);
}

fn indexFromFindHandle(h: ?*anyopaque) ?usize {
    const p = h orelse return null;
    const base: usize = if (@sizeOf(usize) == 8) 0x0000_4952_454E_0100 else 0x4953_0100;
    const v = @intFromPtr(p);
    if (v < base) return null;
    const d = v - base;
    if (d % 4 != 0) return null;
    const idx = d / 4;
    if (idx >= MAX_ENUMS or !g_enum_active[idx]) return null;
    return idx;
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn CPlApplet(
    hwnd_cpl: ?*anyopaque,
    u_msg: u32,
    l_param1: isize,
    l_param2: isize,
) callconv(abi.win_cc) isize {
    _ = hwnd_cpl;
    _ = l_param1;
    return switch (u_msg) {
        CPL_INIT => 1,
        CPL_GETCOUNT => 1,
        CPL_INQUIRE => blk: {
            if (l_param2 != 0) {
                const info: *CPLINFO = @ptrFromInt(@as(usize, @bitCast(l_param2)));
                info.* = .{ .id_icon = 200, .id_name = 201, .id_info = 202, .l_data = 0 };
            }
            break :blk 0;
        },
        CPL_DBLCLK, CPL_STOP, CPL_EXIT => 0,
        else => 0,
    };
}

pub export fn BluetoothFindFirstRadio(
    pbtfrp: ?*const BLUETOOTH_FIND_RADIO_PARAMS,
    ph_radio: ?*?*anyopaque,
) callconv(abi.win_cc) ?*anyopaque {
    const params = pbtfrp orelse return null;
    const out = ph_radio orelse return null;
    if (params.dw_size != @sizeOf(BLUETOOTH_FIND_RADIO_PARAMS)) return null;

    for (&g_enum_active, 0..) |*active, i| {
        if (!active.*) {
            active.* = true;
            out.* = localRadioHandle();
            return findHandleFromIndex(i);
        }
    }
    out.* = null;
    return null;
}

pub export fn BluetoothFindRadioClose(h_find: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    const idx = indexFromFindHandle(h_find) orelse return abi.dllFalse();
    g_enum_active[idx] = false;
    return abi.dllTrue();
}

pub export fn BluetoothGetRadioInfo(
    h_radio: ?*anyopaque,
    p_radio_info: ?*BLUETOOTH_RADIO_INFO,
) callconv(abi.win_cc) u32 {
    if (h_radio == null or h_radio.? != localRadioHandle().?) return abi.ERROR_INVALID_HANDLE;
    const info = p_radio_info orelse return abi.ERROR_INVALID_PARAMETER;
    if (info.dw_size != @sizeOf(BLUETOOTH_RADIO_INFO)) return abi.ERROR_INVALID_PARAMETER;

    info.address = 0x001122334466;
    @memset(&info.sz_name, 0);
    _ = utf16.asciiToUtf16Buf("Vodka IR/BT Radio", &info.sz_name);
    info.ul_class_of_device = 0x000C0104;
    info.lmp_subversion = 0x0400;
    info.manufacturer = 0x000F;
    return abi.ERROR_SUCCESS;
}

test "irprops CPlApplet and legacy Bluetooth radio query" {
    try std.testing.expectEqual(@as(isize, 1), CPlApplet(null, CPL_INIT, 0, 0));
    try std.testing.expectEqual(@as(isize, 1), CPlApplet(null, CPL_GETCOUNT, 0, 0));

    var params = BLUETOOTH_FIND_RADIO_PARAMS{ .dw_size = @sizeOf(BLUETOOTH_FIND_RADIO_PARAMS) };
    var radio: ?*anyopaque = null;
    const h = BluetoothFindFirstRadio(&params, &radio);
    try std.testing.expect(h != null and radio != null);

    var info = std.mem.zeroes(BLUETOOTH_RADIO_INFO);
    info.dw_size = @sizeOf(BLUETOOTH_RADIO_INFO);
    try std.testing.expectEqual(abi.ERROR_SUCCESS, BluetoothGetRadioInfo(radio, &info));
    try std.testing.expectEqual(@as(u64, 0x001122334466), info.address);
    try std.testing.expectEqual(abi.dllTrue(), BluetoothFindRadioClose(h));
    try std.testing.expectEqual(abi.dllFalse(), BluetoothFindRadioClose(h));
}
