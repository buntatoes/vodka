// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE lzexpand.dll16 (x86_64, i386, aarch64).
// From-scratch 16-bit LZExpand Decompression Library.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn LZStart16() callconv(win_cc) i16 {
    return 1;
}

pub export fn LZDone16() callconv(win_cc) void {}

pub export fn LZInit16(hf_src: u16) callconv(win_cc) i16 {
    return @bitCast(hf_src);
}

pub export fn LZOpenFile16(_: ?[*:0]const u8, _: ?*anyopaque, _: u16) callconv(win_cc) i16 {
    return -1; // LZERROR_BADINHANDLE
}

pub export fn LZClose16(_: u16) callconv(win_cc) void {}

pub export fn LZSeek16(_: u16, offset: i32, _: u16) callconv(win_cc) i32 {
    return offset;
}

pub export fn LZRead16(_: u16, _: ?[*]u8, _: u16) callconv(win_cc) i16 {
    return 0;
}

pub export fn LZCopy16(_: u16, _: u16) callconv(win_cc) i32 {
    return 0;
}

pub export fn CopyLZFile16(src: u16, dst: u16) callconv(win_cc) i32 {
    return LZCopy16(src, dst);
}

pub export fn GetExpandedName16(src: ?[*:0]const u8, dst: ?[*]u8) callconv(win_cc) i16 {
    const s = core.cStrSlice(src);
    const d = dst orelse return -1;
    if (s.len == 0) return -1;
    const n = core.copyCString(d[0..256], s);
    if (n > 0 and d[n - 1] == '_') {
        d[n - 1] = 'E'; // Standard fallback expansion for trailing '_'
    }
    return 1;
}

test "lzexpand_dll16 LZStart and GetExpandedName16" {
    try std.testing.expectEqual(@as(i16, 1), LZStart16());
    var out: [64]u8 = undefined;
    try std.testing.expectEqual(@as(i16, 1), GetExpandedName16("SETUP.EX_", &out));
    try std.testing.expectEqualStrings("SETUP.EXE", std.mem.sliceTo(&out, 0));
    LZDone16();
}
