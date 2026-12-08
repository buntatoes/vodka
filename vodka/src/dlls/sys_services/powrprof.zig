// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE powrprof.dll (x86_64, i386, aarch64).
// From-scratch Power Profile, Schemes, Capabilities & Notification engine.

const std = @import("std");
const builtin = @import("builtin");
const sc = @import("sys_services_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = sc.win_cc;
const DllBool = sc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn CallNtPowerInformation(
    info_level: i32,
    in_buf: ?*const anyopaque,
    in_len: u32,
    out_buf: ?*anyopaque,
    out_len: u32,
) callconv(win_cc) i32 {
    return sc.powerCallNtInformation(info_level, in_buf, in_len, out_buf, out_len);
}

pub export fn GetPwrCapabilities(caps: ?*sc.SYSTEM_POWER_CAPABILITIES) callconv(win_cc) u8 {
    return if (sc.powerGetCapabilities(caps)) 1 else 0;
}

pub export fn PowerDeterminePlatformRole() callconv(win_cc) u32 {
    return 1; // PlatformRoleDesktop
}

pub export fn PowerDeterminePlatformRoleEx(_: u32) callconv(win_cc) u32 {
    return 1; // PlatformRoleDesktop
}

pub export fn PowerGetActiveScheme(_: ?*anyopaque, out_guid: ?*?*sc.Guid) callconv(win_cc) u32 {
    return sc.powerGetActiveScheme(out_guid);
}

pub export fn PowerSetActiveScheme(_: ?*anyopaque, scheme_guid: ?*const sc.Guid) callconv(win_cc) u32 {
    return sc.powerSetActiveScheme(scheme_guid);
}

pub export fn PowerReadACValue(
    _: ?*anyopaque,
    scheme: ?*const sc.Guid,
    subgroup: ?*const sc.Guid,
    setting: ?*const sc.Guid,
    out_type: ?*u32,
    out_buf: ?[*]u8,
    buf_size: ?*u32,
) callconv(win_cc) u32 {
    return sc.powerReadValue(true, scheme, subgroup, setting, out_type, out_buf, buf_size);
}

pub export fn PowerReadDCValue(
    _: ?*anyopaque,
    scheme: ?*const sc.Guid,
    subgroup: ?*const sc.Guid,
    setting: ?*const sc.Guid,
    out_type: ?*u32,
    out_buf: ?[*]u8,
    buf_size: ?*u32,
) callconv(win_cc) u32 {
    return sc.powerReadValue(false, scheme, subgroup, setting, out_type, out_buf, buf_size);
}

pub export fn PowerReadACValueIndex(
    _: ?*anyopaque,
    scheme: ?*const sc.Guid,
    subgroup: ?*const sc.Guid,
    setting: ?*const sc.Guid,
    out_val: ?*u32,
) callconv(win_cc) u32 {
    const out = out_val orelse return sc.ERROR_INVALID_PARAMETER;
    var buf: [4]u8 = undefined;
    var sz: u32 = 4;
    const rc = sc.powerReadValue(true, scheme, subgroup, setting, null, &buf, &sz);
    if (rc == sc.ERROR_SUCCESS) out.* = std.mem.bytesToValue(u32, &buf);
    return rc;
}

pub export fn PowerReadDCValueIndex(
    _: ?*anyopaque,
    scheme: ?*const sc.Guid,
    subgroup: ?*const sc.Guid,
    setting: ?*const sc.Guid,
    out_val: ?*u32,
) callconv(win_cc) u32 {
    const out = out_val orelse return sc.ERROR_INVALID_PARAMETER;
    var buf: [4]u8 = undefined;
    var sz: u32 = 4;
    const rc = sc.powerReadValue(false, scheme, subgroup, setting, null, &buf, &sz);
    if (rc == sc.ERROR_SUCCESS) out.* = std.mem.bytesToValue(u32, &buf);
    return rc;
}

pub export fn PowerWriteACValueIndex(
    _: ?*anyopaque,
    scheme: ?*const sc.Guid,
    subgroup: ?*const sc.Guid,
    setting: ?*const sc.Guid,
    val: u32,
) callconv(win_cc) u32 {
    return sc.powerWriteValueIndex(true, scheme, subgroup, setting, val);
}

pub export fn PowerWriteDCValueIndex(
    _: ?*anyopaque,
    scheme: ?*const sc.Guid,
    subgroup: ?*const sc.Guid,
    setting: ?*const sc.Guid,
    val: u32,
) callconv(win_cc) u32 {
    return sc.powerWriteValueIndex(false, scheme, subgroup, setting, val);
}

pub export fn PowerReadFriendlyName(
    _: ?*anyopaque,
    scheme: ?*const sc.Guid,
    _: ?*const sc.Guid,
    _: ?*const sc.Guid,
    out_buf: ?[*]u8,
    buf_size: ?*u32,
) callconv(win_cc) u32 {
    return sc.powerReadFriendlyName(scheme, out_buf, buf_size);
}

pub export fn PowerEnumerate(
    _: ?*anyopaque,
    _: ?*const sc.Guid,
    _: ?*const sc.Guid,
    _: u32,
    index: u32,
    out_buf: ?[*]u8,
    buf_size: ?*u32,
) callconv(win_cc) u32 {
    return sc.powerEnumerate(index, out_buf, buf_size);
}

pub export fn PowerRegisterSuspendResumeNotification(
    flags: u32,
    recipient: ?*anyopaque,
    out_handle: ?*?*anyopaque,
) callconv(win_cc) u32 {
    return sc.powerRegisterNotification(flags, recipient, null, out_handle);
}

pub export fn PowerUnregisterSuspendResumeNotification(handle: ?*anyopaque) callconv(win_cc) u32 {
    return sc.powerUnregisterNotification(handle);
}

pub export fn PowerSettingRegisterNotification(
    setting_guid: ?*const sc.Guid,
    flags: u32,
    recipient: ?*anyopaque,
    out_handle: ?*?*anyopaque,
) callconv(win_cc) u32 {
    return sc.powerRegisterNotification(flags, recipient, setting_guid, out_handle);
}

pub export fn PowerSettingUnregisterNotification(handle: ?*anyopaque) callconv(win_cc) u32 {
    return sc.powerUnregisterNotification(handle);
}

pub export fn PowerRegisterForEffectivePowerModeNotifications(
    _: u32,
    cb: ?*const fn (u32, ?*anyopaque) callconv(win_cc) void,
    ctx: ?*anyopaque,
    out_handle: ?*?*anyopaque,
) callconv(win_cc) i32 {
    const out = out_handle orelse return sc.E_INVALIDARG;
    const rc = sc.powerRegisterNotification(0, ctx, null, out);
    if (rc != sc.ERROR_SUCCESS) return sc.E_OUTOFMEMORY;
    if (cb) |f| f(2, ctx); // EffectivePowerModeBalanced
    return sc.S_OK;
}

pub export fn PowerUnregisterFromEffectivePowerModeNotifications(handle: ?*anyopaque) callconv(win_cc) i32 {
    return if (sc.powerUnregisterNotification(handle) == sc.ERROR_SUCCESS) sc.S_OK else sc.E_INVALIDARG;
}

pub export fn GetActivePwrScheme(out_id: ?*u32) callconv(win_cc) u8 {
    return if (sc.powerGetActiveLegacyScheme(out_id)) 1 else 0;
}

pub export fn SetActivePwrScheme(id: u32, _: ?*const anyopaque, _: ?*const anyopaque) callconv(win_cc) u8 {
    return if (sc.powerSetActiveLegacyScheme(id)) 1 else 0;
}

pub export fn CanUserWritePwrScheme() callconv(win_cc) u8 {
    return 1;
}

pub export fn DeletePwrScheme(_: u32) callconv(win_cc) u8 {
    return 1;
}

pub export fn EnumPwrSchemes(_: ?*anyopaque, _: usize) callconv(win_cc) u8 {
    return 1;
}

pub export fn GetCurrentPowerPolicies(global_pol: ?*anyopaque, power_pol: ?*anyopaque) callconv(win_cc) u8 {
    if (global_pol) |g| _ = sc.powerReadGlobalPolicy(g);
    if (power_pol) |p| _ = sc.powerReadLegacyScheme(0, p);
    return 1;
}

pub export fn GetPwrDiskSpindownRange(max_out: ?*u32, min_out: ?*u32) callconv(win_cc) u8 {
    if (max_out) |m| m.* = 3600;
    if (min_out) |m| m.* = 3;
    return 1;
}

pub export fn IsAdminOverrideActive(_: ?*const anyopaque) callconv(win_cc) u8 {
    return 0;
}

pub export fn IsPwrHibernateAllowed() callconv(win_cc) u8 {
    return 1;
}

pub export fn IsPwrShutdownAllowed() callconv(win_cc) u8 {
    return 1;
}

pub export fn IsPwrSuspendAllowed() callconv(win_cc) u8 {
    return 1;
}

pub export fn ReadGlobalPwrPolicy(dst: ?*anyopaque) callconv(win_cc) u8 {
    return if (sc.powerReadGlobalPolicy(dst)) 1 else 0;
}

pub export fn WriteGlobalPwrPolicy(src: ?*const anyopaque) callconv(win_cc) u8 {
    return if (sc.powerWriteGlobalPolicy(src)) 1 else 0;
}

pub export fn ReadPwrScheme(id: u32, dst: ?*anyopaque) callconv(win_cc) u8 {
    return if (sc.powerReadLegacyScheme(id, dst)) 1 else 0;
}

pub export fn WritePwrScheme(id_ptr: ?*u32, _: ?[*:0]const u16, _: ?[*:0]const u16, src: ?*const anyopaque) callconv(win_cc) u8 {
    const id = if (id_ptr) |p| p.* else 0;
    return if (sc.powerWriteLegacyScheme(id, src)) 1 else 0;
}

pub export fn ReadProcessorPwrScheme(id: u32, dst: ?*anyopaque) callconv(win_cc) u8 {
    return if (sc.powerReadProcScheme(id, dst)) 1 else 0;
}

pub export fn WriteProcessorPwrScheme(id: u32, src: ?*const anyopaque) callconv(win_cc) u8 {
    return if (sc.powerWriteProcScheme(id, src)) 1 else 0;
}

pub export fn SetSuspendState(_: u8, _: u8, _: u8) callconv(win_cc) u8 {
    return 1;
}

test "powrprof CallNtPowerInformation, PowerGetActiveScheme & notifications" {
    var caps: sc.SYSTEM_POWER_CAPABILITIES = undefined;
    try std.testing.expectEqual(@as(u8, 1), GetPwrCapabilities(&caps));
    try std.testing.expectEqual(@as(i32, sc.STATUS_SUCCESS), CallNtPowerInformation(4, null, 0, &caps, @sizeOf(sc.SYSTEM_POWER_CAPABILITIES)));

    var procs: [2]sc.PROCESSOR_POWER_INFORMATION = undefined;
    try std.testing.expectEqual(@as(i32, sc.STATUS_SUCCESS), CallNtPowerInformation(11, null, 0, &procs, @sizeOf(@TypeOf(procs))));
    try std.testing.expectEqual(@as(u32, 3600), procs[0].MaxMhz);
    try std.testing.expectEqual(@as(u32, 1), procs[1].Number);

    try std.testing.expectEqual(@as(u32, 1), PowerDeterminePlatformRole());
    try std.testing.expectEqual(@as(u32, 1), PowerDeterminePlatformRoleEx(2));

    var guid: ?*sc.Guid = null;
    try std.testing.expectEqual(sc.ERROR_SUCCESS, PowerGetActiveScheme(null, &guid));
    try std.testing.expect(guid != null);

    var reg: ?*anyopaque = null;
    try std.testing.expectEqual(sc.ERROR_SUCCESS, PowerRegisterSuspendResumeNotification(0, null, &reg));
    try std.testing.expectEqual(sc.ERROR_SUCCESS, PowerUnregisterSuspendResumeNotification(reg));
}
