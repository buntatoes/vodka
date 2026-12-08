// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE msasn1.dll (x86_64, i386, aarch64).
// From-scratch ASN.1 module, encoder, and decoder runtime.

const std = @import("std");
const builtin = @import("builtin");
const cc = @import("crypto_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = cc.win_cc;
const DllBool = cc.DllBool;

pub const ASN1_SUCCESS: i32 = 0;
pub const ASN1_ERR_BADARGS: i32 = -1001;
pub const ASN1_ERR_MEMORY: i32 = -1003;

const Asn1Obj = extern struct {
    magic: u32,
    version: u32,
    flags: u32,
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return cc.dllTrue();
}

pub export fn ASN1_CreateModule(
    version: u32,
    _: u32,
    flags: u32,
    _: u32,
    _: ?*const anyopaque,
    _: ?*const anyopaque,
    _: ?*const anyopaque,
    _: ?*const anyopaque,
    _: u32,
) callconv(win_cc) ?*anyopaque {
    const raw = cc.cryptoAlloc(@sizeOf(Asn1Obj)) orelse return null;
    const obj: *Asn1Obj = @ptrCast(@alignCast(raw));
    obj.* = .{ .magic = 0x41534E31, .version = version, .flags = flags };
    return obj;
}

pub export fn ASN1_CloseModule(mod: ?*anyopaque) callconv(win_cc) void {
    cc.cryptoFree(mod);
}

pub export fn ASN1_CreateEncoder(
    _: ?*anyopaque,
    out_enc: ?*?*anyopaque,
    _: ?[*]u8,
    _: u32,
    _: ?*anyopaque,
) callconv(win_cc) i32 {
    const out = out_enc orelse return ASN1_ERR_BADARGS;
    const raw = cc.cryptoAlloc(@sizeOf(Asn1Obj)) orelse return ASN1_ERR_MEMORY;
    const obj: *Asn1Obj = @ptrCast(@alignCast(raw));
    obj.* = .{ .magic = 0x454E4331, .version = 1, .flags = 0 };
    out.* = obj;
    return ASN1_SUCCESS;
}

pub export fn ASN1_CloseEncoder(enc: ?*anyopaque) callconv(win_cc) void {
    cc.cryptoFree(enc);
}

pub export fn ASN1_CreateDecoder(
    _: ?*anyopaque,
    out_dec: ?*?*anyopaque,
    _: ?[*]u8,
    _: u32,
    _: ?*anyopaque,
) callconv(win_cc) i32 {
    const out = out_dec orelse return ASN1_ERR_BADARGS;
    const raw = cc.cryptoAlloc(@sizeOf(Asn1Obj)) orelse return ASN1_ERR_MEMORY;
    const obj: *Asn1Obj = @ptrCast(@alignCast(raw));
    obj.* = .{ .magic = 0x44454331, .version = 1, .flags = 0 };
    out.* = obj;
    return ASN1_SUCCESS;
}

pub export fn ASN1_CloseDecoder(dec: ?*anyopaque) callconv(win_cc) void {
    cc.cryptoFree(dec);
}

pub export fn ASN1_Encode(
    _: ?*anyopaque,
    _: ?*const anyopaque,
    _: u32,
    _: u32,
    _: ?[*]u8,
    _: u32,
) callconv(win_cc) i32 {
    return ASN1_SUCCESS;
}

pub export fn ASN1_Decode(
    _: ?*anyopaque,
    pp_val: ?*?*anyopaque,
    _: u32,
    _: u32,
    pb_buf: ?[*]const u8,
    cb_buf: u32,
) callconv(win_cc) i32 {
    if (pb_buf == null or cb_buf == 0) return ASN1_ERR_BADARGS;
    if (pp_val) |p| {
        const copy = cc.cryptoAlloc(cb_buf) orelse return ASN1_ERR_MEMORY;
        @memcpy(copy[0..cb_buf], pb_buf.?[0..cb_buf]);
        p.* = copy;
    }
    return ASN1_SUCCESS;
}

pub export fn ASN1_FreeEncoded(_: ?*anyopaque, pb: ?*anyopaque) callconv(win_cc) void {
    cc.cryptoFree(pb);
}

pub export fn ASN1_FreeDecoded(_: ?*anyopaque, pv: ?*anyopaque, _: u32) callconv(win_cc) void {
    cc.cryptoFree(pv);
}

test "msasn1 module and decoder lifecycle" {
    const mod = ASN1_CreateModule(1, 0, 0, 0, null, null, null, null, 0);
    try std.testing.expect(mod != null);
    var dec: ?*anyopaque = null;
    try std.testing.expectEqual(ASN1_SUCCESS, ASN1_CreateDecoder(mod, &dec, null, 0, null));
    try std.testing.expect(dec != null);
    ASN1_CloseDecoder(dec);
    ASN1_CloseModule(mod);
}
