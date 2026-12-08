// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE ntdsapi.dll (x86_64, i386, aarch64).
// From-scratch Active Directory Domain Services API (DsBind, DsUnBind, DsMakeSpn, DsCrackNames).

const std = @import("std");
const builtin = @import("builtin");
const ec = @import("enterprise_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = ec.win_cc;
const DllBool = ec.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return ec.dllTrue();
}

pub export fn DsBindA(_: ?[*:0]const u8, _: ?[*:0]const u8, ph_ds: ?*usize) callconv(win_cc) u32 {
    return ec.ntdsBind(ph_ds);
}

pub export fn DsBindW(_: ?[*:0]const u16, _: ?[*:0]const u16, ph_ds: ?*usize) callconv(win_cc) u32 {
    return ec.ntdsBind(ph_ds);
}

pub export fn DsUnBindA(ph_ds: ?*usize) callconv(win_cc) u32 {
    return ec.ntdsUnbind(ph_ds);
}

pub export fn DsUnBindW(ph_ds: ?*usize) callconv(win_cc) u32 {
    return ec.ntdsUnbind(ph_ds);
}

pub export fn DsMakeSpnA(
    svc_class: ?[*:0]const u8,
    svc_name: ?[*:0]const u8,
    inst_name: ?[*:0]const u8,
    inst_port: u16,
    referrer: ?[*:0]const u8,
    spn_len: ?*u32,
    spn_buf: ?[*]u8,
) callconv(win_cc) u32 {
    return ec.ntdsMakeSpnA(svc_class, svc_name, inst_name, inst_port, referrer, spn_len, spn_buf);
}

pub export fn DsMakeSpnW(
    svc_class: ?[*:0]const u16,
    svc_name: ?[*:0]const u16,
    inst_name: ?[*:0]const u16,
    inst_port: u16,
    referrer: ?[*:0]const u16,
    spn_len: ?*u32,
    spn_buf: ?[*]u16,
) callconv(win_cc) u32 {
    return ec.ntdsMakeSpnW(svc_class, svc_name, inst_name, inst_port, referrer, spn_len, spn_buf);
}

pub export fn DsClientMakeSpnForTargetServerW(
    svc_class: ?[*:0]const u16,
    svc_name: ?[*:0]const u16,
    spn_len: ?*u32,
    spn_buf: ?[*]u16,
) callconv(win_cc) u32 {
    return ec.ntdsMakeSpnW(svc_class, svc_name, null, 0, null, spn_len, spn_buf);
}

pub export fn DsGetSpnA(
    _: u32,
    _: ?[*:0]const u8,
    _: ?[*:0]const u8,
    _: u16,
    _: u16,
    _: ?*?[*:0]const u8,
    _: ?[*]const u16,
    pc_spn: ?*u32,
    prpsz_spn: ?*?*anyopaque,
) callconv(win_cc) u32 {
    if (pc_spn) |c| c.* = 0;
    if (prpsz_spn) |p| p.* = null;
    return ec.ERROR_SUCCESS;
}

pub export fn DsServerRegisterSpnA(_: u32, _: ?[*:0]const u8, _: ?[*:0]const u8) callconv(win_cc) u32 {
    return ec.ERROR_SUCCESS;
}

pub export fn DsServerRegisterSpnW(_: u32, _: ?[*:0]const u16, _: ?[*:0]const u16) callconv(win_cc) u32 {
    return ec.ERROR_SUCCESS;
}

pub export fn DsCrackNamesA(_: usize, _: u32, _: u32, _: u32, _: u32, _: ?*?[*:0]const u8, pp_res: ?*?*anyopaque) callconv(win_cc) u32 {
    if (pp_res) |p| p.* = null;
    return ec.ERROR_NOT_SUPPORTED;
}

pub export fn DsCrackNamesW(_: usize, _: u32, _: u32, _: u32, _: u32, _: ?*?[*:0]const u16, pp_res: ?*?*anyopaque) callconv(win_cc) u32 {
    if (pp_res) |p| p.* = null;
    return ec.ERROR_NOT_SUPPORTED;
}

test "ntdsapi DsBind/DsUnBind and DsMakeSpnA/W" {
    var hds: usize = 0;
    try std.testing.expectEqual(ec.ERROR_SUCCESS, DsBindA(null, null, &hds));
    try std.testing.expect(hds != 0);
    try std.testing.expectEqual(ec.ERROR_SUCCESS, DsUnBindA(&hds));
    try std.testing.expectEqual(@as(usize, 0), hds);

    var buf: [128]u8 = undefined;
    var len: u32 = 128;
    try std.testing.expectEqual(ec.ERROR_SUCCESS, DsMakeSpnA("LDAP", "dc01.corp.local", null, 389, null, &len, &buf));
    try std.testing.expectEqualStrings("LDAP/dc01.corp.local:389", buf[0 .. len - 1]);
}
