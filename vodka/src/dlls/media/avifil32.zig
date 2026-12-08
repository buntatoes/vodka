// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE avifil32.dll (x86_64, i386, aarch64).
// From-scratch Video for Windows AVIFile API backed by RIFF/AVI container parser.

const std = @import("std");
const builtin = @import("builtin");
const mc = @import("media_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = mc.win_cc;
const DllBool = mc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return mc.dllTrue();
}

pub export fn AVIFileInit() callconv(win_cc) void {
    mc.aviFileInit();
}

pub export fn AVIFileExit() callconv(win_cc) void {
    mc.aviFileExit();
}

pub export fn AVIFileOpenA(pp_file: ?*?*anyopaque, sz_file: ?[*:0]const u8, _: u32, _: ?*const mc.Guid) callconv(win_cc) i32 {
    if (sz_file == null) return mc.E_INVALIDARG;
    return mc.aviFileOpenDefault(pp_file);
}

pub export fn AVIFileOpenW(pp_file: ?*?*anyopaque, sz_file: ?[*:0]const u16, _: u32, _: ?*const mc.Guid) callconv(win_cc) i32 {
    if (sz_file == null) return mc.E_INVALIDARG;
    return mc.aviFileOpenDefault(pp_file);
}

pub export fn AVIFileOpen(pp_file: ?*?*anyopaque, sz_file: ?[*:0]const u8, mode: u32, clsid: ?*const mc.Guid) callconv(win_cc) i32 {
    return AVIFileOpenA(pp_file, sz_file, mode, clsid);
}

pub export fn AVIFileOpenFromMemory(data: ?[*]const u8, len: u32, pp_file: ?*?*anyopaque) callconv(win_cc) i32 {
    const ptr = data orelse return mc.E_INVALIDARG;
    return mc.aviFileOpenFromMemory(ptr[0..len], pp_file);
}

pub export fn AVIFileInfoA(p_file: ?*anyopaque, p_info: ?*mc.AviFileInfoA, l_size: i32) callconv(win_cc) i32 {
    if (l_size < @sizeOf(mc.AviFileInfoA)) return mc.E_INVALIDARG;
    return mc.aviFileFillInfoA(p_file, p_info);
}

pub export fn AVIFileInfoW(p_file: ?*anyopaque, p_info: ?*mc.AviFileInfoW, l_size: i32) callconv(win_cc) i32 {
    if (l_size < @sizeOf(mc.AviFileInfoW)) return mc.E_INVALIDARG;
    return mc.aviFileFillInfoW(p_file, p_info);
}

pub export fn AVIFileAddRef(p_file: ?*anyopaque) callconv(win_cc) u32 {
    const raw = p_file orelse return 0;
    const h: *mc.AviFileHandle = @ptrCast(@alignCast(raw));
    return h.ref_count.fetchAdd(1, .acq_rel) + 1;
}

pub export fn AVIFileRelease(p_file: ?*anyopaque) callconv(win_cc) u32 {
    return mc.aviFileRelease(p_file);
}

pub export fn AVIFileGetStream(p_file: ?*anyopaque, pp_stream: ?*?*anyopaque, _: u32, _: i32) callconv(win_cc) i32 {
    const out = pp_stream orelse return mc.E_POINTER;
    if (p_file == null) return mc.E_HANDLE;
    _ = AVIFileAddRef(p_file);
    out.* = p_file;
    return mc.AVIERR_OK;
}

pub export fn AVIStreamRelease(p_stream: ?*anyopaque) callconv(win_cc) u32 {
    return mc.aviFileRelease(p_stream);
}

pub export fn AVIStreamStart(_: ?*anyopaque) callconv(win_cc) i32 {
    return 0;
}

pub export fn AVIStreamLength(p_stream: ?*anyopaque) callconv(win_cc) i32 {
    const raw = p_stream orelse return 0;
    const h: *mc.AviFileHandle = @ptrCast(@alignCast(raw));
    return @intCast(h.info.total_frames);
}

pub export fn AVIStreamRead(_: ?*anyopaque, _: i32, _: i32, _: ?*anyopaque, _: i32, pl_bytes: ?*i32, pl_samples: ?*i32) callconv(win_cc) i32 {
    if (pl_bytes) |b| b.* = 0;
    if (pl_samples) |s| s.* = 0;
    return mc.AVIERR_OK;
}

pub export fn DllGetClassObject(_: ?*const mc.Guid, _: ?*const mc.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return mc.CLASS_E_CLASSNOTAVAILABLE;
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return mc.S_FALSE;
}

test "Vodka PE avifil32 RIFF/AVI container header parse and AVIFileInfoA/W" {
    AVIFileInit();
    defer AVIFileExit();

    var avi: [12 + 12 + 8 + 56]u8 = @splat(0);
    @memcpy(avi[0..4], "RIFF");
    avi[4] = 80;
    @memcpy(avi[8..12], "AVI ");
    @memcpy(avi[12..16], "LIST");
    avi[16] = 68;
    @memcpy(avi[20..24], "hdrl");
    @memcpy(avi[24..28], "avih");
    avi[28] = 56;
    avi[32 + 16] = 240;
    avi[32 + 24] = 2;
    avi[32 + 32] = 0x00;
    avi[32 + 33] = 0x05; // 1280
    avi[32 + 36] = 0xD0;
    avi[32 + 37] = 0x02; // 720

    var hf: ?*anyopaque = null;
    try std.testing.expectEqual(mc.AVIERR_OK, AVIFileOpenFromMemory(&avi, avi.len, &hf));
    defer _ = AVIFileRelease(hf);

    var info_a: mc.AviFileInfoA = .{};
    try std.testing.expectEqual(mc.AVIERR_OK, AVIFileInfoA(hf, &info_a, @sizeOf(mc.AviFileInfoA)));
    try std.testing.expectEqual(@as(u32, 1280), info_a.dwWidth);
    try std.testing.expectEqual(@as(u32, 720), info_a.dwHeight);
    try std.testing.expectEqual(@as(u32, 240), info_a.dwLength);

    var info_w: mc.AviFileInfoW = .{};
    try std.testing.expectEqual(mc.AVIERR_OK, AVIFileInfoW(hf, &info_w, @sizeOf(mc.AviFileInfoW)));
    try std.testing.expectEqual(@as(u32, 2), info_w.dwStreams);
    try std.testing.expectEqual(@as(i32, 240), AVIStreamLength(hf));
}
