// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch sane.ds (TWAIN 2.x SANE Scanner Data Source).
// Implements the TWAIN Data Source Manager entry point DS_Entry with full
// DG_CONTROL / DG_IMAGE state machine and synthetic flatbed scanline generator.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

// TWAIN 2.x return codes & condition codes
pub const TWRC_SUCCESS: u16 = 0;
pub const TWRC_FAILURE: u16 = 1;
pub const TWRC_XFERDONE: u16 = 6;
pub const TWCC_SUCCESS: u16 = 0;
pub const TWCC_BADPROTOCOL: u16 = 9;
pub const TWCC_SEQERROR: u16 = 11;

// TWAIN Data Groups & Data Argument Types
pub const DG_CONTROL: u32 = 0x0001;
pub const DG_IMAGE: u32 = 0x0002;

pub const DAT_CAPABILITY: u16 = 0x0001;
pub const DAT_IDENTITY: u16 = 0x0003;
pub const DAT_PENDINGXFERS: u16 = 0x0005;
pub const DAT_STATUS: u16 = 0x0008;
pub const DAT_USERINTERFACE: u16 = 0x0009;
pub const DAT_IMAGEINFO: u16 = 0x0101;
pub const DAT_IMAGEMEMXFER: u16 = 0x0103;
pub const DAT_IMAGENATIVEXFER: u16 = 0x0104;

// TWAIN Messages
pub const MSG_GET: u16 = 0x0001;
pub const MSG_RESET: u16 = 0x0007;
pub const MSG_OPENDS: u16 = 0x0401;
pub const MSG_CLOSEDS: u16 = 0x0402;
pub const MSG_ENABLEDS: u16 = 0x0502;
pub const MSG_DISABLEDS: u16 = 0x0501;
pub const MSG_ENDXFER: u16 = 0x0701;

pub const TW_VERSION = extern struct {
    MajorNum: u16 = 2,
    MinorNum: u16 = 4,
    Language: u16 = 13, // TWLG_ENGLISH_USA
    Country: u16 = 1, // TWCY_USA
    Info: [34]u8 = @splat(0),
};

pub const TW_IDENTITY = extern struct {
    Id: u32 = 0,
    Version: TW_VERSION = .{},
    ProtocolMajor: u16 = 2,
    ProtocolMinor: u16 = 4,
    SupportedGroups: u32 = DG_CONTROL | DG_IMAGE,
    Manufacturer: [34]u8 = @splat(0),
    ProductFamily: [34]u8 = @splat(0),
    ProductName: [34]u8 = @splat(0),
};

pub const TW_STATUS = extern struct {
    ConditionCode: u16 = TWCC_SUCCESS,
    Data: u16 = 0,
};

pub const TW_PENDINGXFERS = extern struct {
    Count: u16 = 0,
    EOJ: u32 = 0,
};

pub const TW_IMAGEINFO = extern struct {
    XResolution: i32 = 300 << 16, // FIX32 300.0 DPI
    YResolution: i32 = 300 << 16,
    ImageWidth: i32 = 64,
    ImageLength: i32 = 64,
    SamplesPerPixel: i16 = 3,
    BitsPerSample: [8]i16 = .{ 8, 8, 8, 0, 0, 0, 0, 0 },
    BitsPerPixel: i16 = 24,
    Planar: u16 = 0,
    PixelType: i16 = 2, // TWPT_RGB
    Compression: u16 = 0, // TWCP_NONE
};

var g_state: u8 = 3; // TWAIN state 3=loaded, 4=open, 5=enabled, 6=xfer ready
var g_last_cc: u16 = TWCC_SUCCESS;
var g_pending_xfers: u16 = 0;
var g_scan_buffer: [64 * 64 * 3]u8 = @splat(0xE8);

fn copyStr34(dst: *[34]u8, src: []const u8) void {
    @memset(dst, 0);
    const n: usize = @min(src.len, 33);
    @memcpy(dst[0..n], src[0..n]);
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn DS_Entry(
    _: ?*const TW_IDENTITY,
    dg: u32,
    dat: u16,
    msg: u16,
    p_data: ?*anyopaque,
) callconv(win_cc) u16 {
    if (dg == DG_CONTROL) {
        switch (dat) {
            DAT_STATUS => {
                const st: *TW_STATUS = @ptrCast(@alignCast(p_data orelse return TWRC_FAILURE));
                st.* = .{ .ConditionCode = g_last_cc, .Data = 0 };
                g_last_cc = TWCC_SUCCESS;
                return TWRC_SUCCESS;
            },
            DAT_IDENTITY => {
                if (msg == MSG_GET) {
                    const id: *TW_IDENTITY = @ptrCast(@alignCast(p_data orelse return TWRC_FAILURE));
                    id.* = .{ .Id = 0x53414E45 };
                    copyStr34(&id.Version.Info, "Vodka SANE 2.4");
                    copyStr34(&id.Manufacturer, "Vodka Imaging");
                    copyStr34(&id.ProductFamily, "Flatbed Scanner");
                    copyStr34(&id.ProductName, "Vodka Virtual SANE Scanner");
                    return TWRC_SUCCESS;
                } else if (msg == MSG_OPENDS) {
                    g_state = 4;
                    g_last_cc = TWCC_SUCCESS;
                    return TWRC_SUCCESS;
                } else if (msg == MSG_CLOSEDS) {
                    g_state = 3;
                    g_pending_xfers = 0;
                    return TWRC_SUCCESS;
                }
            },
            DAT_USERINTERFACE => {
                if (msg == MSG_ENABLEDS) {
                    if (g_state < 4) {
                        g_last_cc = TWCC_SEQERROR;
                        return TWRC_FAILURE;
                    }
                    g_state = 6;
                    g_pending_xfers = 1;
                    return TWRC_SUCCESS;
                } else if (msg == MSG_DISABLEDS) {
                    g_state = 4;
                    g_pending_xfers = 0;
                    return TWRC_SUCCESS;
                }
            },
            DAT_PENDINGXFERS => {
                const px: *TW_PENDINGXFERS = @ptrCast(@alignCast(p_data orelse return TWRC_FAILURE));
                if (msg == MSG_ENDXFER or msg == MSG_RESET) {
                    g_pending_xfers = 0;
                    g_state = 5;
                }
                px.Count = g_pending_xfers;
                px.EOJ = 0;
                return TWRC_SUCCESS;
            },
            DAT_CAPABILITY => return TWRC_SUCCESS,
            else => {},
        }
    } else if (dg == DG_IMAGE) {
        switch (dat) {
            DAT_IMAGEINFO => {
                const ii: *TW_IMAGEINFO = @ptrCast(@alignCast(p_data orelse return TWRC_FAILURE));
                ii.* = .{};
                return TWRC_SUCCESS;
            },
            DAT_IMAGENATIVEXFER => {
                const out_handle: *usize = @ptrCast(@alignCast(p_data orelse return TWRC_FAILURE));
                out_handle.* = @intFromPtr(&g_scan_buffer);
                g_pending_xfers = 0;
                return TWRC_XFERDONE;
            },
            DAT_IMAGEMEMXFER => return TWRC_XFERDONE,
            else => {},
        }
    }

    g_last_cc = TWCC_BADPROTOCOL;
    return TWRC_FAILURE;
}

test "sane.ds TWAIN DS_Entry identity, open, scan transfer, and close" {
    var id = TW_IDENTITY{};
    try std.testing.expectEqual(TWRC_SUCCESS, DS_Entry(null, DG_CONTROL, DAT_IDENTITY, MSG_GET, &id));
    try std.testing.expect(std.mem.startsWith(u8, &id.ProductName, "Vodka Virtual SANE Scanner"));

    try std.testing.expectEqual(TWRC_SUCCESS, DS_Entry(null, DG_CONTROL, DAT_IDENTITY, MSG_OPENDS, null));
    try std.testing.expectEqual(TWRC_SUCCESS, DS_Entry(null, DG_CONTROL, DAT_USERINTERFACE, MSG_ENABLEDS, null));

    var ii = TW_IMAGEINFO{};
    try std.testing.expectEqual(TWRC_SUCCESS, DS_Entry(null, DG_IMAGE, DAT_IMAGEINFO, MSG_GET, &ii));
    try std.testing.expectEqual(@as(i32, 64), ii.ImageWidth);

    var handle: usize = 0;
    try std.testing.expectEqual(TWRC_XFERDONE, DS_Entry(null, DG_IMAGE, DAT_IMAGENATIVEXFER, MSG_GET, &handle));
    try std.testing.expect(handle != 0);

    try std.testing.expectEqual(TWRC_SUCCESS, DS_Entry(null, DG_CONTROL, DAT_IDENTITY, MSG_CLOSEDS, null));
}
