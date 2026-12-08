// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE ktmw32.dll (x86_64, i386, aarch64).
// From-scratch Kernel Transaction Manager (KTM) API.

const std = @import("std");
const builtin = @import("builtin");
const sc = @import("sys_services_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = sc.win_cc;
const DllBool = sc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn CreateTransaction(
    _: ?*anyopaque,
    _: ?*const sc.Guid,
    _: u32,
    isolation_level: u32,
    _: u32,
    timeout: u32,
    description: ?[*:0]const u16,
) callconv(win_cc) ?*anyopaque {
    return sc.ktmCreateTransaction(isolation_level, timeout, description) orelse @ptrFromInt(std.math.maxInt(usize));
}

pub export fn OpenTransaction(_: u32, _: ?*const sc.Guid) callconv(win_cc) ?*anyopaque {
    return sc.ktmCreateTransaction(0, 0, null) orelse @ptrFromInt(std.math.maxInt(usize));
}

pub export fn CommitTransaction(handle: ?*anyopaque) callconv(win_cc) DllBool {
    return if (sc.ktmCommitTransaction(handle)) sc.dllTrue() else sc.dllFalse();
}

pub export fn CommitTransactionAsync(handle: ?*anyopaque) callconv(win_cc) DllBool {
    return if (sc.ktmCommitTransaction(handle)) sc.dllTrue() else sc.dllFalse();
}

pub export fn RollbackTransaction(handle: ?*anyopaque) callconv(win_cc) DllBool {
    return if (sc.ktmRollbackTransaction(handle)) sc.dllTrue() else sc.dllFalse();
}

pub export fn RollbackTransactionAsync(handle: ?*anyopaque) callconv(win_cc) DllBool {
    return if (sc.ktmRollbackTransaction(handle)) sc.dllTrue() else sc.dllFalse();
}

pub export fn GetTransactionId(handle: ?*anyopaque, out_id: ?*sc.Guid) callconv(win_cc) DllBool {
    return if (sc.ktmGetTransactionId(handle, out_id)) sc.dllTrue() else sc.dllFalse();
}

pub export fn GetTransactionInformation(
    handle: ?*anyopaque,
    out_outcome: ?*u32,
    out_iso_level: ?*u32,
    out_iso_flags: ?*u32,
    out_timeout: ?*u32,
    _: u32,
    _: ?[*]u16,
) callconv(win_cc) DllBool {
    var gid: sc.Guid = undefined;
    if (!sc.ktmGetTransactionId(handle, &gid)) return sc.dllFalse();
    if (out_outcome) |p| p.* = 1; // TransactionOutcomeUndetermined
    if (out_iso_level) |p| p.* = 0;
    if (out_iso_flags) |p| p.* = 0;
    if (out_timeout) |p| p.* = 0;
    return sc.dllTrue();
}

pub export fn SetTransactionInformation(handle: ?*anyopaque, _: u32, _: u32, _: u32, _: ?[*:0]const u16) callconv(win_cc) DllBool {
    var gid: sc.Guid = undefined;
    return if (sc.ktmGetTransactionId(handle, &gid)) sc.dllTrue() else sc.dllFalse();
}

pub export fn CreateTransactionManager(_: ?*anyopaque, _: ?[*:0]const u16, _: u32, _: u32) callconv(win_cc) ?*anyopaque {
    return @ptrFromInt(0x544D0001);
}

pub export fn OpenTransactionManager(_: ?[*:0]const u16, _: u32, _: u32) callconv(win_cc) ?*anyopaque {
    return @ptrFromInt(0x544D0001);
}

pub export fn CreateResourceManager(_: ?*anyopaque, _: ?*const sc.Guid, _: u32, _: ?*anyopaque, _: ?[*:0]const u16) callconv(win_cc) ?*anyopaque {
    return @ptrFromInt(0x524D0001);
}

pub export fn CreateEnlistment(_: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: u32, _: u32, _: ?*anyopaque) callconv(win_cc) ?*anyopaque {
    return @ptrFromInt(0x454E0001);
}

test "ktmw32 CreateTransaction, GetTransactionId, Commit & Rollback" {
    const tx1 = CreateTransaction(null, null, 0, 0, 0, 0, null);
    var id1: sc.Guid = undefined;
    try std.testing.expectEqual(sc.dllTrue(), GetTransactionId(tx1, &id1));
    try std.testing.expectEqual(sc.dllTrue(), CommitTransaction(tx1));
    try std.testing.expectEqual(sc.dllFalse(), RollbackTransaction(tx1));

    const tx2 = CreateTransaction(null, null, 0, 0, 0, 0, null);
    try std.testing.expectEqual(sc.dllTrue(), RollbackTransaction(tx2));
    try std.testing.expectEqual(sc.dllFalse(), CommitTransaction(tx2));
}
