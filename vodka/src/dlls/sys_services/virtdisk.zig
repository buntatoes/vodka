// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE virtdisk.dll (x86_64, i386, aarch64).
// From-scratch Virtual Hard Disk (VHD / VHDX / ISO) management API.

const std = @import("std");
const builtin = @import("builtin");
const sc = @import("sys_services_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = sc.win_cc;
const DllBool = sc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn OpenVirtualDisk(
    storage_type: ?*const sc.VIRTUAL_STORAGE_TYPE,
    path: ?[*:0]const u16,
    _: u32,
    _: u32,
    _: ?*const anyopaque,
    out_handle: ?*?*anyopaque,
) callconv(win_cc) u32 {
    return sc.vhdOpen(storage_type, path, out_handle);
}

pub export fn CreateVirtualDisk(
    storage_type: ?*const sc.VIRTUAL_STORAGE_TYPE,
    path: ?[*:0]const u16,
    _: u32,
    _: ?*anyopaque,
    _: u32,
    _: u32,
    _: ?*const anyopaque,
    _: ?*anyopaque,
    out_handle: ?*?*anyopaque,
) callconv(win_cc) u32 {
    return sc.vhdOpen(storage_type, path, out_handle);
}

pub export fn AttachVirtualDisk(handle: ?*anyopaque, _: ?*anyopaque, _: u32, _: u32, _: ?*const anyopaque, _: ?*anyopaque) callconv(win_cc) u32 {
    return sc.vhdAttach(handle);
}

pub export fn DetachVirtualDisk(handle: ?*anyopaque, _: u32, _: u32) callconv(win_cc) u32 {
    return sc.vhdDetach(handle);
}

pub export fn GetVirtualDiskInformation(
    handle: ?*anyopaque,
    size_inout: ?*u32,
    info_buf: ?*anyopaque,
    size_used: ?*u32,
) callconv(win_cc) u32 {
    return sc.vhdGetInfo(handle, size_inout, info_buf, size_used);
}

pub export fn SetVirtualDiskInformation(_: ?*anyopaque, _: ?*const anyopaque) callconv(win_cc) u32 {
    return sc.ERROR_SUCCESS;
}

pub export fn GetVirtualDiskPhysicalPath(_: ?*anyopaque, size_bytes: ?*u32, dst: ?[*]u16) callconv(win_cc) u32 {
    const sz = size_bytes orelse return sc.ERROR_INVALID_PARAMETER;
    const p = "\\\\.\\PhysicalDrive0";
    const req: u32 = @intCast((p.len + 1) * 2);
    if (dst == null or sz.* < req) {
        sz.* = req;
        return sc.ERROR_INSUFFICIENT_BUFFER;
    }
    _ = sc.copyAsciiToUtf16Z(dst.?[0 .. sz.* / 2], p);
    sz.* = req;
    return sc.ERROR_SUCCESS;
}

pub export fn GetStorageDependencyInformation(
    _: ?*anyopaque,
    _: u32,
    _: u32,
    _: ?*anyopaque,
    size_used: ?*u32,
) callconv(win_cc) u32 {
    if (size_used) |u| u.* = 0;
    return sc.ERROR_NOT_SUPPORTED;
}

pub export fn GetVirtualDiskOperationProgress(_: ?*anyopaque, _: ?*anyopaque, progress: ?*anyopaque) callconv(win_cc) u32 {
    if (progress) |p| {
        const bytes: [*]u8 = @ptrCast(p);
        @memset(bytes[0..24], 0);
    }
    return sc.ERROR_SUCCESS;
}

pub export fn CompactVirtualDisk(_: ?*anyopaque, _: u32, _: ?*const anyopaque, _: ?*anyopaque) callconv(win_cc) u32 {
    return sc.ERROR_SUCCESS;
}

pub export fn ExpandVirtualDisk(_: ?*anyopaque, _: u32, _: ?*const anyopaque, _: ?*anyopaque) callconv(win_cc) u32 {
    return sc.ERROR_SUCCESS;
}

pub export fn ResizeVirtualDisk(_: ?*anyopaque, _: u32, _: ?*const anyopaque, _: ?*anyopaque) callconv(win_cc) u32 {
    return sc.ERROR_SUCCESS;
}

pub export fn MergeVirtualDisk(_: ?*anyopaque, _: u32, _: ?*const anyopaque, _: ?*anyopaque) callconv(win_cc) u32 {
    return sc.ERROR_SUCCESS;
}

test "virtdisk OpenVirtualDisk, GetVirtualDiskInformation, Attach & Detach" {
    const st = sc.VIRTUAL_STORAGE_TYPE{ .DeviceId = 2 };
    var path_w: [32]u16 = undefined;
    _ = sc.copyAsciiToUtf16Z(&path_w, "C:\\disk.vhd");
    var h: ?*anyopaque = null;
    try std.testing.expectEqual(sc.ERROR_SUCCESS, OpenVirtualDisk(&st, @ptrCast(&path_w), 0, 0, null, &h));
    try std.testing.expect(h != null);

    var info = sc.GET_VIRTUAL_DISK_INFO_SIZE{ .Version = 1 };
    var sz: u32 = @sizeOf(sc.GET_VIRTUAL_DISK_INFO_SIZE);
    var used: u32 = 0;
    try std.testing.expectEqual(sc.ERROR_SUCCESS, GetVirtualDiskInformation(h, &sz, &info, &used));
    try std.testing.expectEqual(@as(u64, 64 * 1024 * 1024), info.VirtualSize);
    try std.testing.expectEqual(sc.ERROR_SUCCESS, AttachVirtualDisk(h, null, 0, 0, null, null));
    try std.testing.expectEqual(sc.ERROR_SUCCESS, DetachVirtualDisk(h, 0, 0));
}
