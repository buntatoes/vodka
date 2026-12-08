// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE fusion.dll (x86_64, i386, aarch64).
// From-scratch .NET Fusion Global Assembly Cache (GAC) engine.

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

pub export fn CreateAssemblyEnum(pp_enum: ?*?*anyopaque, p_unk: ?*anyopaque, p_name: ?*anyopaque, flags: u32, reserved: ?*anyopaque) callconv(win_cc) i32 {
    return ec.fusionCreateAssemblyEnum(pp_enum, p_unk, p_name, flags, reserved);
}

pub export fn CreateInstallReferenceEnum(pp_enum: ?*?*anyopaque, _: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    if (pp_enum) |p| p.* = &ec.g_generic_dispatch_obj;
    return ec.S_OK;
}

pub export fn CreateApplicationContext(_: ?*anyopaque, pp_ctx: ?*?*anyopaque) callconv(win_cc) i32 {
    if (pp_ctx) |p| p.* = &ec.g_generic_dispatch_obj;
    return ec.S_OK;
}

pub export fn GetCachePath(flags: u32, buf: ?[*]u16, pcch: ?*u32) callconv(win_cc) i32 {
    return ec.fusionGetCachePath(flags, buf, pcch);
}

pub export fn ClearDownloadCache() callconv(win_cc) i32 {
    return ec.S_OK;
}

pub export fn InitializeFusion() callconv(win_cc) i32 {
    return ec.S_OK;
}

pub export fn CopyPDBs(_: ?*anyopaque) callconv(win_cc) i32 {
    return ec.S_OK;
}

test "fusion CreateAssemblyCache, CreateAssemblyNameObject, CreateAssemblyEnum" {
    var cache_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(ec.S_OK, CreateAssemblyCache(&cache_ptr, 0));
    const cache: *@import("vodka_dll_common").com_base.ComObject = @ptrCast(@alignCast(cache_ptr.?));
    const cvtbl: *const ec.IAssemblyCacheVtbl = @ptrCast(@alignCast(cache.lpVtbl));

    var name_w: [32]u16 = undefined;
    _ = ec.copyWStringFromAscii(&name_w, "mscorlib");
    var path_w: [128]u16 = undefined;
    var info = ec.ASSEMBLY_INFO{
        .pszCurrentAssemblyPathBuf = &path_w,
        .cchBuf = 128,
    };
    try std.testing.expectEqual(ec.S_OK, cvtbl.QueryAssemblyInfo(cache, 0, @ptrCast(&name_w[0]), &info));
    try std.testing.expectEqual(@as(u32, 1), info.dwAssemblyFlags);

    var enum_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(ec.S_OK, CreateAssemblyEnum(&enum_ptr, null, null, 0, null));
    const en: *ec.AssemblyEnumObject = @ptrCast(@alignCast(enum_ptr.?));
    var item: ?*anyopaque = null;
    try std.testing.expectEqual(ec.S_OK, en.lpVtbl.GetNextAssembly(en, null, &item, 0));
    try std.testing.expect(item != null);
    _ = ec.comRelease(item.?);
    _ = en.lpVtbl.Release(en);
}
