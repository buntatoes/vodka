// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE apphelp.dll (x86_64, i386, aarch64).
// From-scratch Application Compatibility Shim Database (SDB) & AppHelp engine.

const std = @import("std");
const builtin = @import("builtin");
const utf16 = @import("vodka_dll_common").utf16;
const sc = @import("sys_services_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = sc.win_cc;
const DllBool = sc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn SdbInitDatabase(flags: u32, path: ?[*:0]const u16) callconv(win_cc) ?*anyopaque {
    return sc.sdbInitDatabase(flags, path);
}

pub export fn SdbReleaseDatabase(handle: ?*anyopaque) callconv(win_cc) void {
    sc.sdbReleaseDatabase(handle);
}

pub export fn SdbOpenDatabase(path: ?[*:0]const u16, path_type: u32) callconv(win_cc) ?*anyopaque {
    return sc.sdbInitDatabase(path_type, path);
}

pub export fn SdbCloseDatabase(handle: ?*anyopaque) callconv(win_cc) void {
    sc.sdbReleaseDatabase(handle);
}

pub export fn SdbCreateDatabase(path: ?[*:0]const u16, path_type: u32) callconv(win_cc) ?*anyopaque {
    return sc.sdbInitDatabase(path_type | 0x8000, path);
}

pub export fn SdbGetAppPatchDir(_: ?*anyopaque, out_buf: ?[*]u16, buf_cch: u32) callconv(win_cc) DllBool {
    const dst = out_buf orelse return sc.dllFalse();
    if (buf_cch == 0) return sc.dllFalse();
    const dir = "C:\\Windows\\AppPatch\\";
    if (buf_cch <= dir.len) return sc.dllFalse();
    _ = sc.copyAsciiToUtf16Z(dst[0..buf_cch], dir);
    return sc.dllTrue();
}

pub export fn SdbGetFirstChild(pdb: ?*anyopaque, _: u32) callconv(win_cc) u32 {
    if (!sc.sdbIsValid(pdb)) return 0;
    return 0;
}

pub export fn SdbGetPermLayerKeys(_: ?[*:0]const u16, out_layers: ?[*]u16, out_size: ?*u32, _: u32) callconv(win_cc) DllBool {
    return if (sc.sdbGetPermLayer(out_layers, out_size)) sc.dllTrue() else sc.dllFalse();
}

pub export fn SdbSetPermLayerKeys(_: ?[*:0]const u16, layers: ?[*:0]const u16, _: i32) callconv(win_cc) DllBool {
    return if (sc.sdbSetPermLayer(layers)) sc.dllTrue() else sc.dllFalse();
}

pub export fn SetPermLayerState(_: ?[*:0]const u16, layer: ?[*:0]const u16, _: u32, _: i32, enable: i32) callconv(win_cc) DllBool {
    return if (sc.sdbSetPermLayer(if (enable != 0) layer else null)) sc.dllTrue() else sc.dllFalse();
}

pub export fn ApphelpCheckInstallShieldPackage(_: ?*anyopaque, _: ?[*:0]const u16) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn ApphelpCheckMsiPackage(_: ?*anyopaque, _: ?[*:0]const u16) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn ApphelpCheckShellObject(_: ?*const sc.Guid, _: i32, out_flags: ?*u64) callconv(win_cc) DllBool {
    if (out_flags) |f| f.* = 0;
    return sc.dllTrue();
}

pub export fn ApphelpCheckExe(_: ?[*:0]const u16, _: i32, _: i32, _: u32) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn ApphelpCheckRunApp(_: ?*anyopaque, _: ?[*:0]const u16, _: ?*anyopaque, _: u32, _: u32, _: ?*?*anyopaque, _: ?*u32, _: ?*?*anyopaque, _: ?*u32) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn ApphelpCheckRunAppEx(_: ?*anyopaque, _: ?[*:0]const u16, _: ?*anyopaque, _: u32, _: u32, _: ?*?*anyopaque, _: ?*u32, _: ?*?*anyopaque, _: ?*u32, _: ?*u32, _: ?*u32, _: ?*u32) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn ShimFlushCache(_: ?*anyopaque, _: ?*anyopaque, _: ?[*:0]const u8, _: i32) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

test "apphelp SdbInitDatabase, AppPatchDir & PermLayer roundtrip" {
    const db = SdbInitDatabase(0, null).?;
    var dir: [64]u16 = undefined;
    try std.testing.expectEqual(sc.dllTrue(), SdbGetAppPatchDir(db, &dir, 64));
    try std.testing.expect(utf16.eqlUtf16IgnoreCaseAscii(dir[0..utf16.lenW(@ptrCast(&dir))], "C:\\Windows\\AppPatch\\"));

    var layer_in: [32]u16 = undefined;
    _ = sc.copyAsciiToUtf16Z(&layer_in, "WIN8RTM");
    try std.testing.expectEqual(sc.dllTrue(), SdbSetPermLayerKeys(null, @ptrCast(&layer_in), 0));

    var layer_out: [32]u16 = undefined;
    var sz: u32 = 64;
    try std.testing.expectEqual(sc.dllTrue(), SdbGetPermLayerKeys(null, &layer_out, &sz, 0));
    try std.testing.expect(utf16.eqlUtf16IgnoreCaseAscii(layer_out[0..utf16.lenW(@ptrCast(&layer_out))], "WIN8RTM"));

    SdbReleaseDatabase(db);
}
