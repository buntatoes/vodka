// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE t2embed.dll (x86_64, i386, aarch64).
// From-scratch OpenType / TrueType Embedded Font Services (TTLoadEmbeddedFont,
// TTDeleteEmbeddedFont, TTGetEmbeddingType, TTIsEmbeddingEnabled, TTEmbedFont).

const std = @import("std");
const builtin = @import("builtin");
const core = @import("gaming_extra_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn TTLoadEmbeddedFont(
    out_handle: ?*usize,
    flags: u32,
    out_priv_status: ?*u32,
    priv_type: u32,
    out_status: ?*u32,
    read_cb: ?core.ReadEmbedProc,
    read_stream: ?*anyopaque,
    win_family_name: ?[*:0]const u16,
    mac_font_name: ?[*:0]const u8,
    load_info: ?*const core.TTLoadInfo,
) callconv(win_cc) i32 {
    return core.ttLoadEmbeddedFontImpl(
        out_handle,
        flags,
        out_priv_status,
        priv_type,
        out_status,
        read_cb,
        read_stream,
        win_family_name,
        mac_font_name,
        load_info,
    );
}

pub export fn TTDeleteEmbeddedFont(handle: usize, flags: u32, out_status: ?*u32) callconv(win_cc) i32 {
    return core.ttDeleteEmbeddedFontImpl(handle, flags, out_status);
}

pub export fn TTGetEmbeddingType(hdc: usize, out_status: ?*u32) callconv(win_cc) i32 {
    return core.ttGetEmbeddingTypeImpl(hdc, out_status);
}

pub export fn TTIsEmbeddingEnabled(hdc: usize, out_enabled: ?*i32) callconv(win_cc) i32 {
    return core.ttIsEmbeddingEnabledImpl(hdc, out_enabled);
}

pub export fn TTIsEmbeddingEnabledForFacename(facename: ?[*:0]const u8, out_enabled: ?*i32) callconv(win_cc) i32 {
    return core.ttIsEmbeddingEnabledForFacenameImpl(facename, out_enabled);
}

pub export fn TTEnableEmbeddingForFacename(facename: ?[*:0]const u8, enable: i32) callconv(win_cc) i32 {
    return core.ttEnableEmbeddingForFacenameImpl(facename, enable);
}

pub export fn TTEmbedFont(
    hdc: usize,
    _: u32,
    _: u32,
    out_priv_status: ?*u32,
    out_status: ?*u32,
    write_cb: ?core.WriteEmbedProc,
    write_stream: ?*anyopaque,
    _: ?*const u16,
    _: u16,
    _: u16,
    _: ?*const anyopaque,
) callconv(win_cc) i32 {
    if (hdc == 0) return core.T2_E_HDCINVALID;
    if (write_cb) |cb| {
        const stub_sfnt = [_]u8{ 0x00, 0x01, 0x00, 0x00, 0, 0, 0, 0, 0, 0, 0, 0 };
        _ = cb(write_stream, &stub_sfnt, stub_sfnt.len);
    }
    if (out_priv_status) |ps| ps.* = core.EMBED_INSTALLABLE;
    if (out_status) |st| st.* = 0;
    return core.T2_E_NONE;
}

pub export fn TTEmbedFontEx(
    hdc: usize,
    flags: u32,
    charset: u32,
    out_priv_status: ?*u32,
    out_status: ?*u32,
    write_cb: ?core.WriteEmbedProc,
    write_stream: ?*anyopaque,
    _: ?*const u32,
    _: u16,
    _: u16,
    _: ?*const anyopaque,
) callconv(win_cc) i32 {
    return TTEmbedFont(hdc, flags, charset, out_priv_status, out_status, write_cb, write_stream, null, 0, 0, null);
}

pub export fn TTEmbedFontFromFileA(
    hdc: usize,
    _: ?[*:0]const u8,
    _: u16,
    _: u16,
    _: u32,
    _: u32,
    out_priv_status: ?*u32,
    out_status: ?*u32,
    write_cb: ?core.WriteEmbedProc,
    write_stream: ?*anyopaque,
    _: ?*const u16,
    _: u16,
    _: ?*const anyopaque,
) callconv(win_cc) i32 {
    return TTEmbedFont(hdc, 0, 0, out_priv_status, out_status, write_cb, write_stream, null, 0, 0, null);
}

pub export fn TTGetEmbeddedFontInfo(
    _: u32,
    out_priv_status: ?*u32,
    _: u32,
    out_status: ?*u32,
    _: ?core.ReadEmbedProc,
    _: ?*anyopaque,
    _: ?*const core.TTLoadInfo,
) callconv(win_cc) i32 {
    if (out_priv_status) |ps| ps.* = core.EMBED_INSTALLABLE;
    if (out_status) |st| st.* = 0;
    return core.T2_E_NONE;
}

pub export fn TTCharToUnicode(_: usize, _: ?[*]const u8, _: u32, _: ?[*]u16, _: u32, _: u32) callconv(win_cc) i32 {
    return core.T2_E_NONE;
}

pub export fn TTRunValidationTests(_: usize, _: ?*const anyopaque) callconv(win_cc) i32 {
    return core.T2_E_NONE;
}

pub export fn TTRunValidationTestsEx(_: usize, _: ?*const anyopaque) callconv(win_cc) i32 {
    return core.T2_E_NONE;
}

pub export fn TTGetNewFontName(_: ?*usize, _: ?[*]u16, _: i32, _: ?[*]u8, _: i32) callconv(win_cc) i32 {
    return core.T2_E_NONE;
}

test "t2embed load, query embedding type/enabled, and delete embedded font" {
    const readStream = struct {
        fn read(_: ?*anyopaque, dst: ?*anyopaque, count: u32) callconv(win_cc) u32 {
            const p: [*]u8 = @ptrCast(dst.?);
            const n = @min(count, 16);
            @memset(p[0..n], 0x42);
            return n;
        }
    }.read;

    var handle: usize = 0;
    var priv_st: u32 = 99;
    var st: u32 = 99;
    try std.testing.expectEqual(
        core.T2_E_NONE,
        TTLoadEmbeddedFont(&handle, 0, &priv_st, 0, &st, readStream, null, null, "VodkaSans", null),
    );
    try std.testing.expect(handle != 0);
    try std.testing.expectEqual(core.EMBED_INSTALLABLE, priv_st);

    var emb_type: u32 = 99;
    try std.testing.expectEqual(core.T2_E_NONE, TTGetEmbeddingType(1, &emb_type));
    try std.testing.expectEqual(core.EMBED_INSTALLABLE, emb_type);

    var enabled: i32 = 0;
    try std.testing.expectEqual(core.T2_E_NONE, TTIsEmbeddingEnabled(1, &enabled));
    try std.testing.expectEqual(@as(i32, 1), enabled);

    try std.testing.expectEqual(core.T2_E_NONE, TTIsEmbeddingEnabledForFacename("Arial", &enabled));
    try std.testing.expectEqual(@as(i32, 1), enabled);

    try std.testing.expectEqual(core.T2_E_NONE, TTDeleteEmbeddedFont(handle, 0, &st));
    try std.testing.expectEqual(core.T2_E_FONTREFERENCEINVALID, TTDeleteEmbeddedFont(handle, 0, &st));
}
