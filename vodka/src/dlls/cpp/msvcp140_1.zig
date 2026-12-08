// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch msvcp140_1.dll — MSVC C++17 Polymorphic Memory Resource (PMR) runtime.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("stl_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn VodkaGetStlVersion() callconv(.c) u32 {
    return 1401;
}

pub export fn _Aligned_get_default_resource() callconv(.c) *core.MemoryResource {
    return core.pmrAlignedGetDefaultResource();
}

pub export fn _Aligned_new_delete_resource() callconv(.c) *core.MemoryResource {
    return core.pmrAlignedNewDeleteResource();
}

pub export fn _Aligned_set_default_resource(new_res: ?*core.MemoryResource) callconv(.c) *core.MemoryResource {
    return core.pmrAlignedSetDefaultResource(new_res);
}

pub export fn _Unaligned_get_default_resource() callconv(.c) *core.MemoryResource {
    return core.pmrUnalignedGetDefaultResource();
}

pub export fn _Unaligned_new_delete_resource() callconv(.c) *core.MemoryResource {
    return core.pmrUnalignedNewDeleteResource();
}

pub export fn _Unaligned_set_default_resource(new_res: ?*core.MemoryResource) callconv(.c) *core.MemoryResource {
    return core.pmrUnalignedSetDefaultResource(new_res);
}

pub export fn null_memory_resource() callconv(.c) *core.MemoryResource {
    return core.pmrNullMemoryResource();
}

test "msvcp140_1 PMR memory_resource exports" {
    try std.testing.expectEqual(@as(u32, 1401), VodkaGetStlVersion());
    const def_a = _Aligned_get_default_resource();
    const nd_a = _Aligned_new_delete_resource();
    try std.testing.expectEqual(nd_a, def_a);

    const nr = null_memory_resource();
    const prev = _Aligned_set_default_resource(nr);
    try std.testing.expectEqual(nd_a, prev);
    try std.testing.expectEqual(nr, _Aligned_get_default_resource());
    // Passing null restores new_delete_resource per C++17 [mem.res.global]
    _ = _Aligned_set_default_resource(null);
    try std.testing.expectEqual(nd_a, _Aligned_get_default_resource());

    const nd_u = _Unaligned_new_delete_resource();
    try std.testing.expectEqual(nd_u, _Unaligned_get_default_resource());
    const mem = nd_u.vtable.do_allocate(nd_u, 128, 8);
    try std.testing.expect(mem != null);
    nd_u.vtable.do_deallocate(nd_u, mem, 128, 8);
}
