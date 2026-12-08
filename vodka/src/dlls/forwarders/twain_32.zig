// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch TWAIN 2.x Data Source Manager (twain_32.dll) for Vodka.
// Implements DSM_Entry handling DG_CONTROL, DAT_PARENT, DAT_IDENTITY, and DAT_STATUS.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

// Data Groups
pub const DG_CONTROL: u32 = 0x0001;
pub const DG_IMAGE: u32 = 0x0002;
pub const DG_AUDIO: u32 = 0x0004;

// Data Argument Types
pub const DAT_NULL: u16 = 0x0000;
pub const DAT_IDENTITY: u16 = 0x0003;
pub const DAT_PARENT: u16 = 0x0004;
pub const DAT_STATUS: u16 = 0x0008;

// Messages
pub const MSG_GET: u16 = 0x0001;
pub const MSG_GETDEFAULT: u16 = 0x0003;
pub const MSG_GETFIRST: u16 = 0x0004;
pub const MSG_GETNEXT: u16 = 0x0005;
pub const MSG_OPENDSM: u16 = 0x0301;
pub const MSG_CLOSEDSM: u16 = 0x0302;
pub const MSG_OPENDS: u16 = 0x0401;
pub const MSG_CLOSEDS: u16 = 0x0402;
pub const MSG_USERSELECT: u16 = 0x0403;

// Return Codes
pub const TWRC_SUCCESS: u16 = 0;
pub const TWRC_FAILURE: u16 = 1;
pub const TWRC_ENDOFLIST: u16 = 7;

// Condition Codes
pub const TWCC_SUCCESS: u16 = 0;
pub const TWCC_BUMMER: u16 = 1;
pub const TWCC_NODS: u16 = 3;
pub const TWCC_BADPROTOCOL: u16 = 9;
pub const TWCC_SEQERROR: u16 = 11;

pub const TW_VERSION = extern struct {
    MajorNum: u16,
    MinorNum: u16,
    Language: u16,
    Country: u16,
    Info: [34]u8,
};

pub const TW_IDENTITY = extern struct {
    Id: u32,
    Version: TW_VERSION,
    ProtocolMajor: u16,
    ProtocolMinor: u16,
    SupportedGroups: u32,
    Manufacturer: [34]u8,
    ProductFamily: [34]u8,
    ProductName: [34]u8,
};

pub const TW_STATUS = extern struct {
    ConditionCode: u16,
    Reserved: u16,
};

var g_dsm_open: bool = false;
var g_parent_hwnd: usize = 0;
var g_last_condition: u16 = TWCC_SUCCESS;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn DSM_Entry(
    _: ?*TW_IDENTITY,
    _: ?*TW_IDENTITY,
    dg: u32,
    dat: u16,
    msg: u16,
    pData: ?*anyopaque,
) callconv(abi.win_cc) u16 {
    if (dg != DG_CONTROL) {
        g_last_condition = TWCC_BADPROTOCOL;
        return TWRC_FAILURE;
    }

    switch (dat) {
        DAT_PARENT => switch (msg) {
            MSG_OPENDSM => {
                g_dsm_open = true;
                g_parent_hwnd = if (pData) |p| @intFromPtr(p) else 0;
                g_last_condition = TWCC_SUCCESS;
                return TWRC_SUCCESS;
            },
            MSG_CLOSEDSM => {
                g_dsm_open = false;
                g_parent_hwnd = 0;
                g_last_condition = TWCC_SUCCESS;
                return TWRC_SUCCESS;
            },
            else => {
                g_last_condition = TWCC_BADPROTOCOL;
                return TWRC_FAILURE;
            },
        },
        DAT_STATUS => {
            if (msg != MSG_GET) {
                g_last_condition = TWCC_BADPROTOCOL;
                return TWRC_FAILURE;
            }
            const status_ptr = pData orelse {
                g_last_condition = TWCC_BUMMER;
                return TWRC_FAILURE;
            };
            const st: *TW_STATUS = @ptrCast(@alignCast(status_ptr));
            st.ConditionCode = g_last_condition;
            st.Reserved = 0;
            g_last_condition = TWCC_SUCCESS;
            return TWRC_SUCCESS;
        },
        DAT_IDENTITY => {
            if (!g_dsm_open) {
                g_last_condition = TWCC_SEQERROR;
                return TWRC_FAILURE;
            }
            return switch (msg) {
                MSG_GETFIRST, MSG_GETNEXT => {
                    g_last_condition = TWCC_NODS;
                    return TWRC_ENDOFLIST;
                },
                MSG_GETDEFAULT, MSG_OPENDS, MSG_USERSELECT => {
                    g_last_condition = TWCC_NODS;
                    return TWRC_FAILURE;
                },
                MSG_CLOSEDS => {
                    g_last_condition = TWCC_SUCCESS;
                    return TWRC_SUCCESS;
                },
                else => {
                    g_last_condition = TWCC_BADPROTOCOL;
                    return TWRC_FAILURE;
                },
            };
        },
        else => {
            g_last_condition = TWCC_BADPROTOCOL;
            return TWRC_FAILURE;
        },
    }
}

test "twain_32 DSM_Entry open, enumerate, status, and close flow" {
    var app_id = std.mem.zeroes(TW_IDENTITY);
    var ds_id = std.mem.zeroes(TW_IDENTITY);
    var status = std.mem.zeroes(TW_STATUS);
    var dummy_hwnd: usize = 0x1000;

    try std.testing.expectEqual(TWRC_SUCCESS, DSM_Entry(&app_id, null, DG_CONTROL, DAT_PARENT, MSG_OPENDSM, &dummy_hwnd));
    try std.testing.expectEqual(TWRC_ENDOFLIST, DSM_Entry(&app_id, null, DG_CONTROL, DAT_IDENTITY, MSG_GETFIRST, &ds_id));
    try std.testing.expectEqual(TWRC_SUCCESS, DSM_Entry(&app_id, null, DG_CONTROL, DAT_STATUS, MSG_GET, &status));
    try std.testing.expectEqual(TWCC_NODS, status.ConditionCode);

    try std.testing.expectEqual(TWRC_FAILURE, DSM_Entry(&app_id, null, DG_CONTROL, DAT_IDENTITY, MSG_OPENDS, &ds_id));
    try std.testing.expectEqual(TWRC_SUCCESS, DSM_Entry(&app_id, null, DG_CONTROL, DAT_STATUS, MSG_GET, &status));
    try std.testing.expectEqual(TWCC_NODS, status.ConditionCode);

    try std.testing.expectEqual(TWRC_SUCCESS, DSM_Entry(&app_id, null, DG_CONTROL, DAT_PARENT, MSG_CLOSEDSM, &dummy_hwnd));
}
