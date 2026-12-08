// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE snmpapi.dll (x86_64, i386, aarch64).
// From-scratch SNMP Utility Library (Memory, OID, OctetString, AsnAny & VarBind).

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

pub export fn SnmpSvcGetUptime() callconv(win_cc) u32 {
    return sc.snmpSvcGetUptime();
}

pub export fn SnmpUtilMemAlloc(nbytes: u32) callconv(win_cc) ?*anyopaque {
    return sc.snmpMemAlloc(nbytes);
}

pub export fn SnmpUtilMemFree(ptr: ?*anyopaque) callconv(win_cc) void {
    sc.snmpMemFree(ptr);
}

pub export fn SnmpUtilMemReAlloc(ptr: ?*anyopaque, nbytes: u32) callconv(win_cc) ?*anyopaque {
    return sc.snmpMemReAlloc(ptr, nbytes);
}

pub export fn SnmpUtilOidCpy(dst: ?*sc.AsnObjectIdentifier, src: ?*const sc.AsnObjectIdentifier) callconv(win_cc) i32 {
    return sc.snmpOidCpy(dst, src);
}

pub export fn SnmpUtilOidFree(oid: ?*sc.AsnObjectIdentifier) callconv(win_cc) void {
    sc.snmpOidFree(oid);
}

pub export fn SnmpUtilOidAppend(dst: ?*sc.AsnObjectIdentifier, src: ?*const sc.AsnObjectIdentifier) callconv(win_cc) i32 {
    return sc.snmpOidAppend(dst, src);
}

pub export fn SnmpUtilOidCmp(a: ?*const sc.AsnObjectIdentifier, b: ?*const sc.AsnObjectIdentifier) callconv(win_cc) i32 {
    return sc.snmpOidCmp(a, b);
}

pub export fn SnmpUtilOidNCmp(a: ?*const sc.AsnObjectIdentifier, b: ?*const sc.AsnObjectIdentifier, n: u32) callconv(win_cc) i32 {
    return sc.snmpOidNCmp(a, b, n);
}

pub export fn SnmpUtilOidToA(oid: ?*const sc.AsnObjectIdentifier) callconv(win_cc) ?[*:0]u8 {
    const o = oid orelse return sc.snmpIdsToA(null, 0);
    return sc.snmpIdsToA(o.ids, o.idLength);
}

pub export fn SnmpUtilIdsToA(ids: ?[*]const u32, id_len: u32) callconv(win_cc) ?[*:0]u8 {
    return sc.snmpIdsToA(ids, id_len);
}

pub export fn SnmpUtilOctetsCpy(dst: ?*sc.AsnOctetString, src: ?*const sc.AsnOctetString) callconv(win_cc) i32 {
    return sc.snmpOctetsCpy(dst, src);
}

pub export fn SnmpUtilOctetsFree(oct: ?*sc.AsnOctetString) callconv(win_cc) void {
    sc.snmpOctetsFree(oct);
}

pub export fn SnmpUtilOctetsCmp(a: ?*const sc.AsnOctetString, b: ?*const sc.AsnOctetString) callconv(win_cc) i32 {
    const oa = a orelse return 0;
    const ob = b orelse return 0;
    return sc.snmpOctetsNCmp(oa, ob, @max(oa.length, ob.length));
}

pub export fn SnmpUtilOctetsNCmp(a: ?*const sc.AsnOctetString, b: ?*const sc.AsnOctetString, n: u32) callconv(win_cc) i32 {
    return sc.snmpOctetsNCmp(a, b, n);
}

pub export fn SnmpUtilAsnAnyCpy(dst: ?*sc.AsnAny, src: ?*const sc.AsnAny) callconv(win_cc) i32 {
    return sc.snmpAsnAnyCpy(dst, src);
}

pub export fn SnmpUtilAsnAnyFree(val: ?*sc.AsnAny) callconv(win_cc) void {
    sc.snmpAsnAnyFree(val);
}

pub export fn SnmpUtilVarBindCpy(dst: ?*sc.SnmpVarBind, src: ?*const sc.SnmpVarBind) callconv(win_cc) i32 {
    return sc.snmpVarBindCpy(dst, src);
}

pub export fn SnmpUtilVarBindFree(vb: ?*sc.SnmpVarBind) callconv(win_cc) void {
    sc.snmpVarBindFree(vb);
}

pub export fn SnmpUtilVarBindListCpy(dst: ?*sc.SnmpVarBindList, src: ?*const sc.SnmpVarBindList) callconv(win_cc) i32 {
    return sc.snmpVarBindListCpy(dst, src);
}

pub export fn SnmpUtilVarBindListFree(vbl: ?*sc.SnmpVarBindList) callconv(win_cc) void {
    sc.snmpVarBindListFree(vbl);
}

pub export fn SnmpUtilPrintOid(_: ?*const sc.AsnObjectIdentifier) callconv(win_cc) void {}

pub export fn SnmpUtilPrintAsnAny(_: ?*const sc.AsnAny) callconv(win_cc) void {}

pub export fn SnmpUtilDbgPrint(_: i32, _: ?[*:0]const u8) callconv(.c) void {}

test "snmpapi OID, OctetString, VarBindList copy, append & format" {
    var base_ids = [_]u32{ 1, 3, 6, 1 };
    var ext_ids = [_]u32{ 2, 1 };
    const src_base = sc.AsnObjectIdentifier{ .idLength = 4, .ids = &base_ids };
    const src_ext = sc.AsnObjectIdentifier{ .idLength = 2, .ids = &ext_ids };

    var oid = sc.AsnObjectIdentifier{};
    try std.testing.expectEqual(@as(i32, 1), SnmpUtilOidCpy(&oid, &src_base));
    try std.testing.expectEqual(@as(i32, 1), SnmpUtilOidAppend(&oid, &src_ext));
    try std.testing.expectEqual(@as(u32, 6), oid.idLength);

    const text = SnmpUtilOidToA(&oid).?;
    try std.testing.expectEqualStrings("1.3.6.1.2.1", text[0..utf16.lenA(text)]);

    var payload = "vodka".*;
    var vb_src = sc.SnmpVarBind{
        .name = oid,
        .value = .{
            .asnType = sc.ASN_OCTETSTRING,
            .asnValue = .{ .string = .{ .stream = &payload, .length = 5, .dynamic = 0 } },
        },
    };
    var vb_dst = sc.SnmpVarBind{};
    try std.testing.expectEqual(@as(i32, 1), SnmpUtilVarBindCpy(&vb_dst, &vb_src));
    try std.testing.expectEqual(@as(i32, 0), SnmpUtilOidCmp(&vb_src.name, &vb_dst.name));
    try std.testing.expectEqual(@as(i32, 0), SnmpUtilOctetsCmp(&vb_src.value.asnValue.string, &vb_dst.value.asnValue.string));

    SnmpUtilVarBindFree(&vb_dst);
    SnmpUtilOidFree(&oid);
}
