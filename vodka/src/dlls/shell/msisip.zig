// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE msisip.dll (MSI Subject Interface Package).
// From-scratch MSI file type detection, Authenticode SIP hooks, and self-registration.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const core = @import("shell_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

const GUID_MSI_SIP = abi.Guid{
    .data1 = 0x000C10F1,
    .data2 = 0x0000,
    .data3 = 0x0000,
    .data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 },
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn MsiSIPIsMyTypeOfFile(filename: ?[*:0]const u16, pg_subject: ?*abi.Guid) callconv(win_cc) i32 {
    const out = pg_subject orelse return 0;
    var abuf: [260]u8 = undefined;
    const s = core.wToAsciiSlice(core.sliceFromZW(filename), &abuf);
    if (core.endsWithIgnoreCaseA(s, ".msi") or core.endsWithIgnoreCaseA(s, ".msp") or core.endsWithIgnoreCaseA(s, ".mst")) {
        out.* = GUID_MSI_SIP;
        return 1;
    }
    return 0;
}

pub export fn MsiSIPGetSignedDataMsg(_: ?*anyopaque, pdw_encoding: ?*u32, _: u32, pcb_data: ?*u32, _: ?[*]u8) callconv(win_cc) i32 {
    if (pdw_encoding) |e| e.* = 0x00010001; // X509_ASN_ENCODING | PKCS_7_ASN_ENCODING
    if (pcb_data) |cb| cb.* = 0;
    return 0; // unsigned
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return abi.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return abi.S_OK;
}

test "Vodka PE msisip detects MSI packages" {
    var g: abi.Guid = undefined;
    const w = std.unicode.utf8ToUtf16LeStringLiteral("C:\\temp\\app.msi");
    try std.testing.expectEqual(@as(i32, 1), MsiSIPIsMyTypeOfFile(w, &g));
    try std.testing.expect(g.eql(GUID_MSI_SIP));
}
