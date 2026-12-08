// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Vodka native Windows PE bthprops.cpl / bthprops.dll (Bluetooth Discovery & CPL).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const CPL_INIT: u32 = 1;
pub const CPL_GETCOUNT: u32 = 2;
pub const CPL_INQUIRE: u32 = 3;
pub const CPL_SELECT: u32 = 4;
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

pub const SYSTEMTIME = extern struct {
    w_year: u16,
    w_month: u16,
    w_day_of_week: u16,
    w_day: u16,
    w_hour: u16,
    w_minute: u16,
    w_second: u16,
    w_milliseconds: u16,
};

pub const BLUETOOTH_DEVICE_SEARCH_PARAMS = extern struct {
    dw_size: u32,
    f_return_authenticated: abi.DllBool,
    f_return_remembered: abi.DllBool,
    f_return_unknown: abi.DllBool,
    f_return_connected: abi.DllBool,
    f_issue_inquiry: abi.DllBool,
    c_timeout_multiplier: u8,
    h_radio: ?*anyopaque,
};

pub const BLUETOOTH_DEVICE_INFO = extern struct {
    dw_size: u32,
    address: u64,
    ul_class_of_device: u32,
    f_connected: abi.DllBool,
    f_remembered: abi.DllBool,
    f_authenticated: abi.DllBool,
    st_last_seen: SYSTEMTIME,
    st_last_used: SYSTEMTIME,
    sz_name: [BLUETOOTH_MAX_NAME_SIZE]u16,
};

const RadioState = struct {
    address: u64 = 0x001122334455,
    class_of_device: u32 = 0x000C0104,
    discoverable: bool = false,
    connectable: bool = true,
};

const EnumSlot = struct {
    active: bool = false,
    index: usize = 0,
};

const MAX_ENUMS = 16;
var g_radio: RadioState = .{};
var g_radio_enums: [MAX_ENUMS]EnumSlot = @splat(.{});
var g_device_enums: [MAX_ENUMS]EnumSlot = @splat(.{});

fn radioHandle() ?*anyopaque {
    const addr: usize = if (@sizeOf(usize) == 8) 0x0000_4254_4852_0001 else 0x4254_0001;
    return @ptrFromInt(addr);
}

fn radioEnumHandle(idx: usize) ?*anyopaque {
    const base: usize = if (@sizeOf(usize) == 8) 0x0000_4254_4552_0100 else 0x4255_0100;
    return @ptrFromInt(base + idx * 4);
}

fn radioEnumIndex(h: ?*anyopaque) ?usize {
    const p = h orelse return null;
    const base: usize = if (@sizeOf(usize) == 8) 0x0000_4254_4552_0100 else 0x4255_0100;
    const v = @intFromPtr(p);
    if (v < base) return null;
    const d = v - base;
    if (d % 4 != 0) return null;
    const idx = d / 4;
    if (idx >= MAX_ENUMS or !g_radio_enums[idx].active) return null;
    return idx;
}

fn deviceEnumIndex(h: ?*anyopaque) ?usize {
    const p = h orelse return null;
    const base: usize = if (@sizeOf(usize) == 8) 0x0000_4254_4544_0100 else 0x4256_0100;
    const v = @intFromPtr(p);
    if (v < base) return null;
    const d = v - base;
    if (d % 4 != 0) return null;
    const idx = d / 4;
    if (idx >= MAX_ENUMS or !g_device_enums[idx].active) return null;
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
                info.* = .{ .id_icon = 100, .id_name = 101, .id_info = 102, .l_data = 0 };
            }
            break :blk 0;
        },
        CPL_SELECT, CPL_DBLCLK, CPL_STOP, CPL_EXIT => 0,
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

    for (&g_radio_enums, 0..) |*slot, i| {
        if (!slot.active) {
            slot.* = .{ .active = true, .index = 1 };
            out.* = radioHandle();
            return radioEnumHandle(i);
        }
    }
    out.* = null;
    return null;
}

pub export fn BluetoothFindNextRadio(
    h_find: ?*anyopaque,
    ph_radio: ?*?*anyopaque,
) callconv(abi.win_cc) abi.DllBool {
    const out = ph_radio orelse return abi.dllFalse();
    out.* = null;
    _ = radioEnumIndex(h_find) orelse return abi.dllFalse();
    return abi.dllFalse();
}

pub export fn BluetoothFindRadioClose(h_find: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    const idx = radioEnumIndex(h_find) orelse return abi.dllFalse();
    g_radio_enums[idx] = .{};
    return abi.dllTrue();
}

pub export fn BluetoothFindFirstDevice(
    pbtsp: ?*const BLUETOOTH_DEVICE_SEARCH_PARAMS,
    pbtdi: ?*BLUETOOTH_DEVICE_INFO,
) callconv(abi.win_cc) ?*anyopaque {
    const params = pbtsp orelse return null;
    const info = pbtdi orelse return null;
    if (params.dw_size != @sizeOf(BLUETOOTH_DEVICE_SEARCH_PARAMS)) return null;
    if (info.dw_size != @sizeOf(BLUETOOTH_DEVICE_INFO)) return null;
    // No paired remote Bluetooth devices attached by default.
    return null;
}

pub export fn BluetoothFindNextDevice(
    h_find: ?*anyopaque,
    pbtdi: ?*BLUETOOTH_DEVICE_INFO,
) callconv(abi.win_cc) abi.DllBool {
    if (pbtdi == null) return abi.dllFalse();
    _ = deviceEnumIndex(h_find) orelse return abi.dllFalse();
    return abi.dllFalse();
}

pub export fn BluetoothFindDeviceClose(h_find: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    const idx = deviceEnumIndex(h_find) orelse return abi.dllFalse();
    g_device_enums[idx] = .{};
    return abi.dllTrue();
}

pub export fn BluetoothGetRadioInfo(
    h_radio: ?*anyopaque,
    p_radio_info: ?*BLUETOOTH_RADIO_INFO,
) callconv(abi.win_cc) u32 {
    if (h_radio == null or h_radio.? != radioHandle().?) return abi.ERROR_INVALID_HANDLE;
    const info = p_radio_info orelse return abi.ERROR_INVALID_PARAMETER;
    if (info.dw_size != @sizeOf(BLUETOOTH_RADIO_INFO)) return abi.ERROR_INVALID_PARAMETER;

    info.address = g_radio.address;
    @memset(&info.sz_name, 0);
    _ = utf16.asciiToUtf16Buf("Vodka Bluetooth Radio", &info.sz_name);
    info.ul_class_of_device = g_radio.class_of_device;
    info.lmp_subversion = 0x0503;
    info.manufacturer = 0x004C;
    return abi.ERROR_SUCCESS;
}

pub export fn BluetoothEnableDiscovery(
    h_radio: ?*anyopaque,
    f_enabled: abi.DllBool,
) callconv(abi.win_cc) abi.DllBool {
    if (h_radio != null and h_radio.? != radioHandle().?) return abi.dllFalse();
    g_radio.discoverable = (f_enabled != abi.dllFalse());
    return abi.dllTrue();
}

pub export fn BluetoothIsDiscoverable(h_radio: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    if (h_radio != null and h_radio.? != radioHandle().?) return abi.dllFalse();
    return if (g_radio.discoverable) abi.dllTrue() else abi.dllFalse();
}

pub export fn BluetoothIsConnectable(h_radio: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    if (h_radio != null and h_radio.? != radioHandle().?) return abi.dllFalse();
    return if (g_radio.connectable) abi.dllTrue() else abi.dllFalse();
}

test "bthprops CPlApplet, radio enumeration, info, and discovery toggle" {
    try std.testing.expectEqual(@as(isize, 1), CPlApplet(null, CPL_INIT, 0, 0));
    try std.testing.expectEqual(@as(isize, 1), CPlApplet(null, CPL_GETCOUNT, 0, 0));
    var cpl: CPLINFO = std.mem.zeroes(CPLINFO);
    try std.testing.expectEqual(@as(isize, 0), CPlApplet(null, CPL_INQUIRE, 0, @bitCast(@intFromPtr(&cpl))));
    try std.testing.expectEqual(@as(i32, 100), cpl.id_icon);

    var params = BLUETOOTH_FIND_RADIO_PARAMS{ .dw_size = @sizeOf(BLUETOOTH_FIND_RADIO_PARAMS) };
    var h_radio: ?*anyopaque = null;
    const h_find = BluetoothFindFirstRadio(&params, &h_radio);
    try std.testing.expect(h_find != null and h_radio != null);
    try std.testing.expectEqual(abi.dllFalse(), BluetoothFindNextRadio(h_find, &h_radio));

    var rinfo = std.mem.zeroes(BLUETOOTH_RADIO_INFO);
    rinfo.dw_size = @sizeOf(BLUETOOTH_RADIO_INFO);
    const hr_orig = radioHandle();
    try std.testing.expectEqual(abi.ERROR_SUCCESS, BluetoothGetRadioInfo(hr_orig, &rinfo));
    try std.testing.expectEqual(@as(u64, 0x001122334455), rinfo.address);

    try std.testing.expectEqual(abi.dllTrue(), BluetoothEnableDiscovery(hr_orig, abi.dllTrue()));
    try std.testing.expectEqual(abi.dllTrue(), BluetoothIsDiscoverable(hr_orig));
    try std.testing.expectEqual(abi.dllTrue(), BluetoothIsConnectable(hr_orig));
    try std.testing.expectEqual(abi.dllTrue(), BluetoothFindRadioClose(h_find));

    var dparams = std.mem.zeroes(BLUETOOTH_DEVICE_SEARCH_PARAMS);
    dparams.dw_size = @sizeOf(BLUETOOTH_DEVICE_SEARCH_PARAMS);
    var dinfo = std.mem.zeroes(BLUETOOTH_DEVICE_INFO);
    dinfo.dw_size = @sizeOf(BLUETOOTH_DEVICE_INFO);
    try std.testing.expect(BluetoothFindFirstDevice(&dparams, &dinfo) == null);
}
