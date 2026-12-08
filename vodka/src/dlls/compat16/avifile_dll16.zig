// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE avifile.dll16 (x86_64, i386, aarch64).
// From-scratch 16-bit AVIFile / AVIStream runtime.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

var g_avi_init = std.atomic.Value(u32).init(0);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn AVIFileInit() callconv(win_cc) void {
    _ = g_avi_init.fetchAdd(1, .monotonic);
}

pub export fn AVIFileExit() callconv(win_cc) void {
    const cur = g_avi_init.load(.monotonic);
    if (cur > 0) _ = g_avi_init.fetchSub(1, .monotonic);
}

pub export fn AVIFileOpenA(ppfile: ?*u32, _: ?[*:0]const u8, _: u16, _: ?*const core.Guid) callconv(win_cc) i32 {
    if (ppfile) |p| p.* = 0;
    return core.E_FAIL;
}

pub export fn AVIStreamOpenFromFileA(ppavi: ?*u32, _: ?[*:0]const u8, _: u32, _: i32, _: u16, _: ?*const core.Guid) callconv(win_cc) i32 {
    if (ppavi) |p| p.* = 0;
    return core.E_FAIL;
}

pub export fn AVIStreamCreate(ppavi: ?*u32, _: i32, _: i32, _: ?*const core.Guid) callconv(win_cc) i32 {
    if (ppavi) |p| p.* = 0;
    return core.E_NOTIMPL;
}

pub export fn AVIStreamGetFrameOpen16(_: u32, _: ?*const anyopaque) callconv(win_cc) u32 {
    return 0;
}

pub export fn AVIStreamGetFrame16(_: u32, _: i32) callconv(win_cc) u32 {
    return 0;
}

pub export fn AVIStreamGetFrameClose16(_: u32) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn AVIStreamStart(_: u32) callconv(win_cc) i32 {
    return 0;
}

pub export fn AVIStreamLength(_: u32) callconv(win_cc) i32 {
    return 0;
}

pub export fn AVIStreamTimeToSample(_: u32, time_ms: i32) callconv(win_cc) i32 {
    return time_ms;
}

pub export fn AVIStreamSampleToTime(_: u32, sample: i32) callconv(win_cc) i32 {
    return sample;
}

pub export fn AVIFileAddRef(_: u32) callconv(win_cc) u32 {
    return 1;
}

pub export fn AVIFileRelease(_: u32) callconv(win_cc) u32 {
    return 0;
}

pub export fn AVIBuildFilterA(filter: ?[*]u8, cb: i32, _: u16) callconv(win_cc) i32 {
    if (filter != null and cb > 0) _ = core.copyCString(filter.?[0..@intCast(cb)], "AVI Files (*.avi)");
    return core.S_OK;
}

pub export fn AVISaveOptionsFree(_: u16, _: ?*anyopaque) callconv(win_cc) i32 {
    return core.S_OK;
}

test "avifile_dll16 init and filter builder" {
    AVIFileInit();
    var buf: [64]u8 = undefined;
    try std.testing.expectEqual(core.S_OK, AVIBuildFilterA(&buf, 64, 0));
    AVIFileExit();
}
