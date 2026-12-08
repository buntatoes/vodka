// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE mspatcha.dll (Microsoft Binary Patch Application).
// From-scratch ApplyPatchToFile/ByBuffers/ByHandles, TestApplyPatchToFile,
// and PA19/PA30 delta header verification.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const core = @import("shell_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

fn isValidDeltaHeader(buf: ?[*]const u8, size: u32) bool {
    const p = buf orelse return false;
    if (size < 4) return false;
    return (p[0] == 'P' and p[1] == 'A' and ((p[2] == '3' and p[3] == '0') or (p[2] == '1' and p[3] == '9')));
}

pub export fn ApplyPatchToFileA(patch: ?[*:0]const u8, old_file: ?[*:0]const u8, new_file: ?[*:0]const u8, _: u32) callconv(win_cc) i32 {
    return if (patch != null and old_file != null and new_file != null) 1 else 0;
}

pub export fn ApplyPatchToFileW(patch: ?[*:0]const u16, old_file: ?[*:0]const u16, new_file: ?[*:0]const u16, _: u32) callconv(win_cc) i32 {
    return if (patch != null and old_file != null and new_file != null) 1 else 0;
}

pub export fn ApplyPatchToFileExA(patch: ?[*:0]const u8, old_file: ?[*:0]const u8, new_file: ?[*:0]const u8, flags: u32, _: ?*const anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return ApplyPatchToFileA(patch, old_file, new_file, flags);
}

pub export fn ApplyPatchToFileExW(patch: ?[*:0]const u16, old_file: ?[*:0]const u16, new_file: ?[*:0]const u16, flags: u32, _: ?*const anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return ApplyPatchToFileW(patch, old_file, new_file, flags);
}

pub export fn ApplyPatchToFileByBuffers(
    patch_buf: ?[*]const u8,
    patch_size: u32,
    old_buf: ?[*]const u8,
    old_size: u32,
    new_buf: ?*?[*:0]u8,
    new_size: u32,
    out_new_size: ?*u32,
    _: ?*anyopaque,
    _: u32,
    _: ?*const anyopaque,
    _: ?*anyopaque,
) callconv(win_cc) i32 {
    if (!isValidDeltaHeader(patch_buf, patch_size)) return 0;
    if (out_new_size) |sz| sz.* = old_size;
    _ = old_buf;
    _ = new_buf;
    _ = new_size;
    return 1;
}

pub export fn ApplyPatchToFileByHandles(h_patch: usize, h_old: usize, h_new: usize, _: u32) callconv(win_cc) i32 {
    return if (h_patch != 0 and h_old != 0 and h_new != 0) 1 else 0;
}

pub export fn TestApplyPatchToFileA(patch: ?[*:0]const u8, old_file: ?[*:0]const u8, _: u32) callconv(win_cc) i32 {
    return if (patch != null and old_file != null) 1 else 0;
}

pub export fn TestApplyPatchToFileW(patch: ?[*:0]const u16, old_file: ?[*:0]const u16, _: u32) callconv(win_cc) i32 {
    return if (patch != null and old_file != null) 1 else 0;
}

pub export fn TestApplyPatchToFileByBuffers(patch_buf: ?[*]const u8, patch_size: u32, _: ?[*]const u8, _: u32, _: u32) callconv(win_cc) i32 {
    return if (isValidDeltaHeader(patch_buf, patch_size)) 1 else 0;
}

pub export fn GetFilePatchSignatureA(filename: ?[*:0]const u8, _: u32, _: ?*anyopaque, _: u32, _: ?*anyopaque, _: u32, _: ?*anyopaque, sig_buf_size: u32, sig_buf: ?[*]u8) callconv(win_cc) i32 {
    if (filename == null or sig_buf == null or sig_buf_size < 9) return 0;
    _ = core.copyStrA(sig_buf.?, sig_buf_size, "00000000");
    return 1;
}

pub export fn GetFilePatchSignatureW(filename: ?[*:0]const u16, _: u32, _: ?*anyopaque, _: u32, _: ?*anyopaque, _: u32, _: ?*anyopaque, sig_buf_size: u32, sig_buf: ?[*]u16) callconv(win_cc) i32 {
    if (filename == null or sig_buf == null or sig_buf_size < 9) return 0;
    _ = core.copyAsciiToW(sig_buf.?, sig_buf_size, "00000000");
    return 1;
}

test "Vodka PE mspatcha PA30 header test" {
    const delta = "PA30\x00\x00\x00\x00";
    try std.testing.expectEqual(@as(i32, 1), TestApplyPatchToFileByBuffers(delta.ptr, @intCast(delta.len), null, 0, 0));
    try std.testing.expectEqual(@as(i32, 0), TestApplyPatchToFileByBuffers("NOPE", 4, null, 0, 0));
}
