// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE hid.dll (x86_64, i386, aarch64).
// From-scratch Human Interface Device (HID) HidD_* device query and HidP_*
// preparsed report descriptor / usage extraction APIs.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("audio_input_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn HidD_GetHidGuid(HidGuid: ?*core.Guid) callconv(win_cc) void {
    if (HidGuid) |g| g.* = core.GUID_DEVINTERFACE_HID;
}

pub export fn HidD_GetAttributes(_: usize, Attributes: ?*core.HiddAttributes) callconv(win_cc) i32 {
    const attr = Attributes orelse return 0;
    attr.Size = @sizeOf(core.HiddAttributes);
    attr.VendorID = 0x1D6B; // Vodka Virtual USB/HID VID
    attr.ProductID = 0x0564;
    attr.VersionNumber = 0x0100;
    return 1;
}

pub export fn HidD_GetPreparsedData(_: usize, PreparsedData: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = PreparsedData orelse return 0;
    const ppd = core.hidAllocPreparsedData() orelse {
        out.* = null;
        return 0;
    };
    out.* = ppd;
    return 1;
}

pub export fn HidD_FreePreparsedData(PreparsedData: ?*anyopaque) callconv(win_cc) i32 {
    return core.hidFreePreparsedData(PreparsedData);
}

pub export fn HidD_GetFeature(_: usize, ReportBuffer: ?[*]u8, ReportBufferLength: u32) callconv(win_cc) i32 {
    const buf = ReportBuffer orelse return 0;
    if (ReportBufferLength == 0) return 0;
    if (ReportBufferLength > 1) @memset(buf[1..ReportBufferLength], 0);
    return 1;
}

pub export fn HidD_SetFeature(_: usize, ReportBuffer: ?[*]const u8, ReportBufferLength: u32) callconv(win_cc) i32 {
    if (ReportBuffer == null or ReportBufferLength == 0) return 0;
    return 1;
}

pub export fn HidD_GetInputReport(_: usize, ReportBuffer: ?[*]u8, ReportBufferLength: u32) callconv(win_cc) i32 {
    const buf = ReportBuffer orelse return 0;
    if (ReportBufferLength == 0) return 0;
    if (ReportBufferLength > 1) @memset(buf[1..ReportBufferLength], 0);
    return 1;
}

pub export fn HidD_SetOutputReport(_: usize, ReportBuffer: ?[*]const u8, ReportBufferLength: u32) callconv(win_cc) i32 {
    if (ReportBuffer == null or ReportBufferLength == 0) return 0;
    return 1;
}

pub export fn HidD_GetManufacturerString(_: usize, Buffer: ?*anyopaque, BufferLength: u32) callconv(win_cc) i32 {
    const ptr = Buffer orelse return 0;
    if (BufferLength < 4) return 0;
    const wbuf: [*]u16 = @ptrCast(@alignCast(ptr));
    _ = core.copyUtf16("Vodka Input Technologies", wbuf[0..(BufferLength / 2)]);
    return 1;
}

pub export fn HidD_GetProductString(_: usize, Buffer: ?*anyopaque, BufferLength: u32) callconv(win_cc) i32 {
    const ptr = Buffer orelse return 0;
    if (BufferLength < 4) return 0;
    const wbuf: [*]u16 = @ptrCast(@alignCast(ptr));
    _ = core.copyUtf16("Vodka Virtual HID Gamepad", wbuf[0..(BufferLength / 2)]);
    return 1;
}

pub export fn HidD_GetSerialNumberString(_: usize, Buffer: ?*anyopaque, BufferLength: u32) callconv(win_cc) i32 {
    const ptr = Buffer orelse return 0;
    if (BufferLength < 4) return 0;
    const wbuf: [*]u16 = @ptrCast(@alignCast(ptr));
    // Subtle nod: Silent Hill radio static frequency "103.5-SH"
    _ = core.copyUtf16("VDK-HID-1035", wbuf[0..(BufferLength / 2)]);
    return 1;
}

pub export fn HidD_FlushQueue(_: usize) callconv(win_cc) i32 {
    return 1;
}

pub export fn HidD_GetNumInputBuffers(_: usize, NumberBuffers: ?*u32) callconv(win_cc) i32 {
    const out = NumberBuffers orelse return 0;
    out.* = core.hidGetNumBuffers();
    return 1;
}

pub export fn HidD_SetNumInputBuffers(_: usize, NumberBuffers: u32) callconv(win_cc) i32 {
    return core.hidSetNumBuffers(NumberBuffers);
}

fn asPreparsed(ptr: ?*anyopaque) ?*const core.HidPreparsedData {
    const p = ptr orelse return null;
    const ppd: *const core.HidPreparsedData = @ptrCast(@alignCast(p));
    if (ppd.magic != 0x50504844) return null;
    return ppd;
}

pub export fn HidP_GetCaps(PreparsedData: ?*anyopaque, Capabilities: ?*core.HidpCaps) callconv(win_cc) i32 {
    const ppd = asPreparsed(PreparsedData) orelse return core.HIDP_STATUS_INVALID_PREPARSED_DATA;
    const caps = Capabilities orelse return core.HIDP_STATUS_INVALID_PREPARSED_DATA;
    caps.* = ppd.caps;
    return core.HIDP_STATUS_SUCCESS;
}

pub export fn HidP_GetButtonCaps(
    ReportType: u32,
    ButtonCaps: ?[*]core.HidpButtonCaps,
    ButtonCapsLength: ?*u16,
    PreparsedData: ?*anyopaque,
) callconv(win_cc) i32 {
    const ppd = asPreparsed(PreparsedData) orelse return core.HIDP_STATUS_INVALID_PREPARSED_DATA;
    const len_p = ButtonCapsLength orelse return core.HIDP_STATUS_INVALID_PREPARSED_DATA;
    if (ReportType > 2) return core.HIDP_STATUS_INVALID_REPORT_TYPE;
    if (ReportType != 0) {
        len_p.* = 0;
        return core.HIDP_STATUS_SUCCESS;
    }
    if (len_p.* < 1) {
        len_p.* = 1;
        return core.HIDP_STATUS_BUFFER_TOO_SMALL;
    }
    if (ButtonCaps) |dst| dst[0] = ppd.button_caps;
    len_p.* = 1;
    return core.HIDP_STATUS_SUCCESS;
}

pub export fn HidP_GetValueCaps(
    ReportType: u32,
    ValueCaps: ?[*]core.HidpValueCaps,
    ValueCapsLength: ?*u16,
    PreparsedData: ?*anyopaque,
) callconv(win_cc) i32 {
    const ppd = asPreparsed(PreparsedData) orelse return core.HIDP_STATUS_INVALID_PREPARSED_DATA;
    const len_p = ValueCapsLength orelse return core.HIDP_STATUS_INVALID_PREPARSED_DATA;
    if (ReportType > 2) return core.HIDP_STATUS_INVALID_REPORT_TYPE;
    if (ReportType != 0) {
        len_p.* = 0;
        return core.HIDP_STATUS_SUCCESS;
    }
    const avail: u16 = 2;
    const count: usize = @min(@as(usize, len_p.*), @as(usize, avail));
    if (ValueCaps) |dst| {
        for (0..count) |i| dst[i] = ppd.value_caps[i];
    }
    len_p.* = @intCast(count);
    return core.HIDP_STATUS_SUCCESS;
}

pub export fn HidP_MaxUsageListLength(ReportType: u32, UsagePage: u16, PreparsedData: ?*anyopaque) callconv(win_cc) u32 {
    const ppd = asPreparsed(PreparsedData) orelse return 0;
    if (ReportType != 0) return 0;
    if (UsagePage == 0 or UsagePage == ppd.button_caps.UsagePage) {
        return @as(u32, ppd.button_caps.UsageMax - ppd.button_caps.UsageMin + 1);
    }
    return 0;
}

pub export fn HidP_GetUsages(
    ReportType: u32,
    UsagePage: u16,
    _: u16,
    UsageList: ?[*]u16,
    UsageLength: ?*u32,
    PreparsedData: ?*anyopaque,
    Report: ?[*]const u8,
    ReportLength: u32,
) callconv(win_cc) i32 {
    const ppd = asPreparsed(PreparsedData) orelse return core.HIDP_STATUS_INVALID_PREPARSED_DATA;
    const len_p = UsageLength orelse return core.HIDP_STATUS_INVALID_PREPARSED_DATA;
    const rep = Report orelse return core.HIDP_STATUS_INVALID_REPORT_LENGTH;
    if (ReportType != 0) return core.HIDP_STATUS_INVALID_REPORT_TYPE;
    if (ReportLength < ppd.caps.InputReportByteLength) return core.HIDP_STATUS_INVALID_REPORT_LENGTH;
    if (UsagePage != ppd.button_caps.UsagePage) return core.HIDP_STATUS_USAGE_NOT_FOUND;

    // Report layout: byte 0 = report ID, bytes 1..2 = 16-bit button bitmask, bytes 3..4 = X, bytes 5..6 = Y
    const mask: u16 = @as(u16, rep[1]) | (@as(u16, rep[2]) << 8);
    var found: u32 = 0;
    const cap = len_p.*;
    for (0..16) |bit| {
        const sh: u4 = @intCast(bit);
        if ((mask & (@as(u16, 1) << sh)) != 0) {
            if (found < cap) {
                if (UsageList) |ul| ul[found] = @intCast(bit + 1);
            }
            found += 1;
        }
    }
    if (found > cap) {
        len_p.* = found;
        return core.HIDP_STATUS_BUFFER_TOO_SMALL;
    }
    len_p.* = found;
    return core.HIDP_STATUS_SUCCESS;
}

pub export fn HidP_GetUsageValue(
    ReportType: u32,
    UsagePage: u16,
    _: u16,
    Usage: u16,
    UsageValue: ?*u32,
    PreparsedData: ?*anyopaque,
    Report: ?[*]const u8,
    ReportLength: u32,
) callconv(win_cc) i32 {
    const ppd = asPreparsed(PreparsedData) orelse return core.HIDP_STATUS_INVALID_PREPARSED_DATA;
    const out = UsageValue orelse return core.HIDP_STATUS_INVALID_PREPARSED_DATA;
    const rep = Report orelse return core.HIDP_STATUS_INVALID_REPORT_LENGTH;
    if (ReportType != 0) return core.HIDP_STATUS_INVALID_REPORT_TYPE;
    if (ReportLength < ppd.caps.InputReportByteLength) return core.HIDP_STATUS_INVALID_REPORT_LENGTH;
    if (UsagePage != 0x01) return core.HIDP_STATUS_USAGE_NOT_FOUND;

    if (Usage == 0x30) {
        out.* = @as(u32, rep[3]) | (@as(u32, rep[4]) << 8);
        return core.HIDP_STATUS_SUCCESS;
    } else if (Usage == 0x31) {
        out.* = @as(u32, rep[5]) | (@as(u32, rep[6]) << 8);
        return core.HIDP_STATUS_SUCCESS;
    }
    return core.HIDP_STATUS_USAGE_NOT_FOUND;
}

test "Vodka PE hid preparsed data, caps, button usages, and axis extraction" {
    var guid: core.Guid = undefined;
    HidD_GetHidGuid(&guid);
    try std.testing.expect(guid.eql(core.GUID_DEVINTERFACE_HID));

    var ppd: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 1), HidD_GetPreparsedData(1, &ppd));
    defer _ = HidD_FreePreparsedData(ppd);

    var caps: core.HidpCaps = undefined;
    try std.testing.expectEqual(core.HIDP_STATUS_SUCCESS, HidP_GetCaps(ppd, &caps));
    try std.testing.expectEqual(@as(u16, 8), caps.InputReportByteLength);
    try std.testing.expectEqual(@as(u32, 16), HidP_MaxUsageListLength(0, 0x09, ppd));

    // Report with buttons 1 and 3 pressed (0x0005), X = 0x1234, Y = 0x5678
    const report = [_]u8{ 0x00, 0x05, 0x00, 0x34, 0x12, 0x78, 0x56, 0x00 };
    var usages: [8]u16 = @splat(0);
    var ulen: u32 = usages.len;
    try std.testing.expectEqual(core.HIDP_STATUS_SUCCESS, HidP_GetUsages(0, 0x09, 0, &usages, &ulen, ppd, &report, report.len));
    try std.testing.expectEqual(@as(u32, 2), ulen);
    try std.testing.expectEqual(@as(u16, 1), usages[0]);
    try std.testing.expectEqual(@as(u16, 3), usages[1]);

    var x_val: u32 = 0;
    var y_val: u32 = 0;
    try std.testing.expectEqual(core.HIDP_STATUS_SUCCESS, HidP_GetUsageValue(0, 0x01, 0, 0x30, &x_val, ppd, &report, report.len));
    try std.testing.expectEqual(core.HIDP_STATUS_SUCCESS, HidP_GetUsageValue(0, 0x01, 0, 0x31, &y_val, ppd, &report, report.len));
    try std.testing.expectEqual(@as(u32, 0x1234), x_val);
    try std.testing.expectEqual(@as(u32, 0x5678), y_val);
}
