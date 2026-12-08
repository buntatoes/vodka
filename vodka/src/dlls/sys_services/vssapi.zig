// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE vssapi.dll (x86_64, i386, aarch64).
// From-scratch Volume Shadow Copy Service (VSS) Client & Writer API.

const std = @import("std");
const builtin = @import("builtin");
const sc = @import("sys_services_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = sc.win_cc;
const DllBool = sc.DllBool;

const IID_IVssBackupComponents = sc.Guid{
    .data1 = 0x665C1D5F,
    .data2 = 0xC218,
    .data3 = 0x414D,
    .data4 = .{ 0xA0, 0x5D, 0x7F, 0xEF, 0x5F, 0x9D, 0x5C, 0x86 },
};

const VssBackupObj = sc.makeSimpleComObject(IID_IVssBackupComponents);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return sc.S_FALSE;
}

pub export fn CreateVssBackupComponentsInternal(pp_backup: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_backup orelse return sc.E_INVALIDARG;
    out.* = &VssBackupObj.obj;
    return sc.S_OK;
}

pub export fn IsVolumeSnapshotted(_: ?[*:0]const u16, out_present: ?*i32, out_cap: ?*i32) callconv(win_cc) i32 {
    if (out_present) |p| p.* = 0;
    if (out_cap) |c| c.* = 0;
    return sc.S_OK;
}

pub export fn VssFreeSnapshotProperties(_: ?*anyopaque) callconv(win_cc) void {}

pub export fn ShouldBlockRevert(_: ?[*:0]const u16, out_block: ?*u8) callconv(win_cc) i32 {
    if (out_block) |b| b.* = 0;
    return sc.S_OK;
}

fn vssCreateBackupImpl(pp_backup: ?*?*anyopaque) callconv(win_cc) i32 {
    return CreateVssBackupComponentsInternal(pp_backup);
}

const cpp_method_cc: std.builtin.CallingConvention = if (builtin.os.tag == .windows and builtin.cpu.arch == .x86)
    .{ .x86_thiscall = .{} }
else
    .c;

fn vssWriterCtor(self: ?*anyopaque) callconv(cpp_method_cc) ?*anyopaque {
    return self;
}

fn vssWriterDtor(_: ?*anyopaque) callconv(cpp_method_cc) void {}

fn vssWriterSubscribe(_: ?*anyopaque, _: u32) callconv(cpp_method_cc) i32 {
    return sc.S_OK;
}

fn vssWriterUnsubscribe(_: ?*anyopaque) callconv(cpp_method_cc) i32 {
    return sc.S_OK;
}

comptime {
    if (builtin.os.tag == .windows) {
        if (builtin.cpu.arch == .x86) {
            @export(&vssCreateBackupImpl, .{ .name = "?CreateVssBackupComponents@@YGJPAPAVIVssBackupComponents@@@Z" });
            @export(&vssWriterCtor, .{ .name = "??0CVssWriter@@QAE@XZ" });
            @export(&vssWriterDtor, .{ .name = "??1CVssWriter@@UAE@XZ" });
            @export(&vssWriterSubscribe, .{ .name = "?Subscribe@CVssWriter@@QAGJK@Z" });
            @export(&vssWriterUnsubscribe, .{ .name = "?Unsubscribe@CVssWriter@@QAGJXZ" });
        } else {
            @export(&vssCreateBackupImpl, .{ .name = "?CreateVssBackupComponents@@YAJPEAPEAVIVssBackupComponents@@@Z" });
            @export(&vssWriterCtor, .{ .name = "??0CVssWriter@@QEAA@XZ" });
            @export(&vssWriterDtor, .{ .name = "??1CVssWriter@@UEAA@XZ" });
            @export(&vssWriterSubscribe, .{ .name = "?Subscribe@CVssWriter@@QEAAJK@Z" });
            @export(&vssWriterUnsubscribe, .{ .name = "?Unsubscribe@CVssWriter@@QEAAJXZ" });
        }
    }
}

test "vssapi CreateVssBackupComponentsInternal and IsVolumeSnapshotted" {
    var backup: ?*anyopaque = null;
    try std.testing.expectEqual(sc.S_OK, CreateVssBackupComponentsInternal(&backup));
    try std.testing.expect(backup != null);
    var present: i32 = 1;
    var cap: i32 = 1;
    try std.testing.expectEqual(sc.S_OK, IsVolumeSnapshotted(null, &present, &cap));
    try std.testing.expectEqual(@as(i32, 0), present);
}
