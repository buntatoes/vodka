// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE tdh.dll (x86_64, i386, aarch64).
// From-scratch Trace Data Helper (TDH / ETW) decoding & provider enumeration API.

const std = @import("std");
const builtin = @import("builtin");
const sc = @import("sys_services_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = sc.win_cc;
const DllBool = sc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn TdhEnumerateProviders(buf: ?[*]u8, size_inout: ?*u32) callconv(win_cc) u32 {
    return sc.tdhEnumerateProviders(buf, size_inout);
}

pub export fn TdhGetEventInformation(
    event_record: ?*const anyopaque,
    _: u32,
    _: ?*const anyopaque,
    buf: ?[*]u8,
    size_inout: ?*u32,
) callconv(win_cc) u32 {
    return sc.tdhGetEventInformation(event_record, buf, size_inout);
}

pub export fn TdhLoadManifest(_: ?[*:0]const u16) callconv(win_cc) u32 {
    return sc.ERROR_SUCCESS;
}

pub export fn TdhLoadManifestFromBinary(_: ?[*:0]const u16) callconv(win_cc) u32 {
    return sc.ERROR_SUCCESS;
}

pub export fn TdhUnloadManifest(_: ?[*:0]const u16) callconv(win_cc) u32 {
    return sc.ERROR_SUCCESS;
}

pub export fn TdhOpenDecodingHandle(out_handle: ?*?*anyopaque) callconv(win_cc) u32 {
    const out = out_handle orelse return sc.ERROR_INVALID_PARAMETER;
    out.* = @ptrFromInt(0x54444801);
    return sc.ERROR_SUCCESS;
}

pub export fn TdhCloseDecodingHandle(handle: ?*anyopaque) callconv(win_cc) u32 {
    return if (handle != null) sc.ERROR_SUCCESS else sc.ERROR_INVALID_HANDLE;
}

pub export fn TdhGetPropertySize(_: ?*const anyopaque, _: u32, _: ?*const anyopaque, _: u32, _: ?*const anyopaque, out_size: ?*u32) callconv(win_cc) u32 {
    if (out_size) |s| s.* = 0;
    return sc.ERROR_NOT_FOUND;
}

pub export fn TdhGetProperty(_: ?*const anyopaque, _: u32, _: ?*const anyopaque, _: u32, _: ?*const anyopaque, _: u32, _: ?[*]u8) callconv(win_cc) u32 {
    return sc.ERROR_NOT_FOUND;
}

pub export fn TdhFormatProperty(_: ?*const anyopaque, _: ?*const anyopaque, _: u32, _: u16, _: u16, _: u16, _: u16, _: ?[*]const u8, buf_size: ?*u32, buf: ?[*]u16, consumed: ?*u16) callconv(win_cc) u32 {
    if (consumed) |c| c.* = 0;
    if (buf_size) |s| {
        if (buf != null and s.* >= 2) buf.?[0] = 0;
        s.* = 2;
    }
    return sc.ERROR_SUCCESS;
}

test "tdh TdhEnumerateProviders and TdhGetEventInformation" {
    var sz: u32 = 0;
    try std.testing.expectEqual(sc.ERROR_INSUFFICIENT_BUFFER, TdhEnumerateProviders(null, &sz));
    try std.testing.expect(sz >= @sizeOf(sc.PROVIDER_ENUMERATION_INFO));
    var buf: [256]u8 align(8) = undefined;
    sz = buf.len;
    try std.testing.expectEqual(sc.ERROR_SUCCESS, TdhEnumerateProviders(&buf, &sz));
    const info: *const sc.PROVIDER_ENUMERATION_INFO = @ptrCast(@alignCast(&buf));
    try std.testing.expectEqual(@as(u32, 1), info.NumberOfProviders);

    var dummy_ev: u32 = 1;
    var ev_buf: [256]u8 align(8) = undefined;
    var ev_sz: u32 = ev_buf.len;
    try std.testing.expectEqual(sc.ERROR_SUCCESS, TdhGetEventInformation(&dummy_ev, 0, null, &ev_buf, &ev_sz));
}
