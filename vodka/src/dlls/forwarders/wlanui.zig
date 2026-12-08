// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Vodka native Windows PE wlanui.dll (Wireless LAN Profile UI).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const ERROR_CANCELLED: u32 = 1223;
pub const WLAN_REASON_CODE_SUCCESS: u32 = 0;
pub const WL_CONNECTION_PAGE: u32 = 0;
pub const WL_SECURITY_PAGE: u32 = 1;

var g_edit_calls: u32 = 0;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn WlanUIEditProfile(
    dw_client_version: u32,
    wstr_profile_name: ?[*:0]const u16,
    p_interface_guid: ?*const abi.Guid,
    hwnd_parent: ?*anyopaque,
    wl_start_page: u32,
    p_reserved: ?*anyopaque,
    p_wlan_reason_code: ?*u32,
) callconv(abi.win_cc) u32 {
    _ = hwnd_parent;
    if (p_reserved != null) return abi.ERROR_INVALID_PARAMETER;
    if (dw_client_version != 1 and dw_client_version != 2) return abi.ERROR_INVALID_PARAMETER;
    if (p_interface_guid == null) return abi.ERROR_INVALID_PARAMETER;
    if (wl_start_page != WL_CONNECTION_PAGE and wl_start_page != WL_SECURITY_PAGE) {
        return abi.ERROR_INVALID_PARAMETER;
    }

    const name_len = utf16.lenW(wstr_profile_name);
    if (name_len == 0 or name_len > 255) return abi.ERROR_INVALID_PARAMETER;

    if (p_wlan_reason_code) |rc| rc.* = WLAN_REASON_CODE_SUCCESS;
    g_edit_calls +%= 1;
    // Headless / non-interactive profile editor cancels cleanly with success reason code.
    return ERROR_CANCELLED;
}

test "wlanui WlanUIEditProfile parameter validation and cancel status" {
    var profile: [32]u16 = undefined;
    _ = utf16.asciiToUtf16Buf("HomeWiFi", &profile);
    const iface = abi.Guid{
        .data1 = 0x12345678,
        .data2 = 0x1111,
        .data3 = 0x2222,
        .data4 = .{ 1, 2, 3, 4, 5, 6, 7, 8 },
    };
    var reason: u32 = 99;

    try std.testing.expectEqual(
        ERROR_CANCELLED,
        WlanUIEditProfile(2, @ptrCast(&profile), &iface, null, WL_SECURITY_PAGE, null, &reason),
    );
    try std.testing.expectEqual(WLAN_REASON_CODE_SUCCESS, reason);

    try std.testing.expectEqual(
        abi.ERROR_INVALID_PARAMETER,
        WlanUIEditProfile(99, @ptrCast(&profile), &iface, null, WL_CONNECTION_PAGE, null, &reason),
    );
    try std.testing.expectEqual(
        abi.ERROR_INVALID_PARAMETER,
        WlanUIEditProfile(2, null, &iface, null, WL_CONNECTION_PAGE, null, &reason),
    );
    try std.testing.expectEqual(
        abi.ERROR_INVALID_PARAMETER,
        WlanUIEditProfile(2, @ptrCast(&profile), &iface, null, 7, null, &reason),
    );
}
