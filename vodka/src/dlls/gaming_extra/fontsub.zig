// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE fontsub.dll (x86_64, i386, aarch64).
// From-scratch OpenType / TrueType Font Subsetting API (CreateFontPackage, MergeFontPackage).

const std = @import("std");
const builtin = @import("builtin");
const core = @import("gaming_extra_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn CreateFontPackage(
    src_buf: ?[*]const u8,
    src_len: u32,
    out_buf: ?*?[*]u8,
    out_buf_len: ?*u32,
    out_bytes_written: ?*u32,
    _: u16,
    _: u16,
    _: u16,
    _: u16,
    _: u16,
    _: u16,
    _: ?*const u16,
    _: u16,
    alloc_fn: ?core.FontSubAllocFn,
    _: ?core.FontSubReallocFn,
    _: ?core.FontSubFreeFn,
    _: ?*anyopaque,
) callconv(.c) u32 {
    return core.createFontPackageImpl(src_buf, src_len, out_buf, out_buf_len, out_bytes_written, alloc_fn);
}

pub export fn MergeFontPackage(
    pkg1_buf: ?[*]const u8,
    pkg1_len: u32,
    pkg2_buf: ?[*]const u8,
    pkg2_len: u32,
    _: u16,
    alloc_fn: ?core.FontSubAllocFn,
    _: ?core.FontSubReallocFn,
    _: ?core.FontSubFreeFn,
    _: ?*anyopaque,
    out_buf: ?*?[*]u8,
    out_buf_len: ?*u32,
    out_bytes_written: ?*u32,
) callconv(.c) u32 {
    return core.mergeFontPackageImpl(pkg1_buf, pkg1_len, pkg2_buf, pkg2_len, out_buf, out_buf_len, out_bytes_written, alloc_fn);
}

test "fontsub CreateFontPackage and MergeFontPackage validate SFNT header" {
    const testAlloc = struct {
        var arena: [256]u8 = undefined;
        fn alloc(sz: usize) callconv(.c) ?*anyopaque {
            if (sz > arena.len) return null;
            return &arena[0];
        }
    }.alloc;

    const sfnt = [_]u8{ 0x00, 0x01, 0x00, 0x00, 0, 1, 0, 16, 0, 0, 0, 0, 0xDE, 0xAD };
    var out_ptr: ?[*]u8 = null;
    var out_len: u32 = 0;
    var written: u32 = 0;
    try std.testing.expectEqual(
        core.FONTSUB_NO_ERROR,
        CreateFontPackage(&sfnt, sfnt.len, &out_ptr, &out_len, &written, 0, 0, 0, 0, 0, 0, null, 0, testAlloc, null, null, null),
    );
    try std.testing.expect(out_ptr != null);
    try std.testing.expectEqual(@as(u32, sfnt.len), written);
    try std.testing.expectEqual(@as(u8, 0xDE), out_ptr.?[12]);

    const bad = [_]u8{ 1, 2, 3, 4 };
    try std.testing.expectEqual(
        core.FONTSUB_ERR_READOUTOFBOUNDS,
        CreateFontPackage(&bad, bad.len, &out_ptr, &out_len, &written, 0, 0, 0, 0, 0, 0, null, 0, testAlloc, null, null, null),
    );
}
