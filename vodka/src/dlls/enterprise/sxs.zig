// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE sxs.dll (x86_64, i386, aarch64).
// From-scratch Side-by-Side (WinSxS) Assembly Cache & CLR GUID Lookup.

const std = @import("std");
const builtin = @import("builtin");
const ec = @import("enterprise_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = ec.win_cc;
const DllBool = ec.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return ec.dllTrue();
}

pub export fn CreateAssemblyCache(pp_cache: ?*?*anyopaque, reserved: u32) callconv(win_cc) i32 {
    return ec.fusionCreateAssemblyCache(pp_cache, reserved);
}

pub export fn CreateAssemblyNameObject(pp_name: ?*?*anyopaque, sz_name: ?[*:0]const u16, flags: u32, reserved: ?*anyopaque) callconv(win_cc) i32 {
    return ec.fusionCreateAssemblyNameObject(pp_name, sz_name, flags, reserved);
}

pub export fn SxsLookupClrGuid(_: u32, clsid: ?*const ec.Guid, _: ?*anyopaque, _: ?*anyopaque, _: u32, pcb_out: ?*u32) callconv(win_cc) DllBool {
    if (pcb_out) |p| p.* = 0;
    if (clsid == null) return ec.dllFalse();
    return ec.dllFalse();
}

pub export fn SxspGenerateManifestPathOnAssemblyIdentity(
    _: ?[*:0]const u16,
    buf: ?[*]u16,
    cch_buf: u32,
    pcch_out: ?*u32,
) callconv(win_cc) DllBool {
    const path = "C:\\Windows\\WinSxS\\Manifests\\vodka.manifest";
    if (pcch_out) |p| p.* = @intCast(path.len + 1);
    if (buf == null or cch_buf <= path.len) return ec.dllFalse();
    _ = ec.copyWStringFromAscii(buf.?[0..cch_buf], path);
    return ec.dllTrue();
}

test "sxs CreateAssemblyCache, CreateAssemblyNameObject and SxsLookupClrGuid" {
    var cache: ?*anyopaque = null;
    try std.testing.expectEqual(ec.S_OK, CreateAssemblyCache(&cache, 0));
    try std.testing.expect(cache != null);

    var name_w: [32]u16 = undefined;
    _ = ec.copyWStringFromAscii(&name_w, "Microsoft.VC90.CRT");
    var an: ?*anyopaque = null;
    try std.testing.expectEqual(ec.S_OK, CreateAssemblyNameObject(&an, @ptrCast(&name_w[0]), 1, null));
    try std.testing.expect(an != null);
    _ = ec.comRelease(an.?);

    var cb: u32 = 99;
    try std.testing.expectEqual(ec.dllFalse(), SxsLookupClrGuid(0, &ec.IID_IUnknown, null, null, 0, &cb));
    try std.testing.expectEqual(@as(u32, 0), cb);
}
