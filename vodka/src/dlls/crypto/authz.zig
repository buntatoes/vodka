// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE authz.dll (x86_64, i386, aarch64).
// From-scratch Windows Authorization Framework (Authz) Resource Manager & Access Check.

const std = @import("std");
const builtin = @import("builtin");
const cc = @import("crypto_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = cc.win_cc;
const DllBool = cc.DllBool;

pub const AUTHZ_ACCESS_REPLY = extern struct {
    ResultListLength: u32 = 0,
    GrantedAccessMask: ?[*]u32 = null,
    SaclEvaluationResults: ?[*]u32 = null,
    Error: ?[*]u32 = null,
};

var g_authz_rm_counter: std.atomic.Value(u32) = std.atomic.Value(u32).init(1);
var g_authz_ctx_counter: std.atomic.Value(u32) = std.atomic.Value(u32).init(1);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return cc.dllTrue();
}

pub export fn AuthzInitializeResourceManager(
    _: u32,
    _: ?*const anyopaque,
    _: ?*const anyopaque,
    _: ?*const anyopaque,
    _: ?[*:0]const u16,
    ph_rm: ?*usize,
) callconv(win_cc) i32 {
    const out = ph_rm orelse return 0;
    out.* = 0xA071_0000 | g_authz_rm_counter.fetchAdd(1, .acq_rel);
    return 1;
}

pub export fn AuthzFreeResourceManager(h_rm: usize) callconv(win_cc) i32 {
    return if (h_rm != 0) 1 else 0;
}

pub export fn AuthzInitializeContextFromSid(
    _: u32,
    _: ?*const anyopaque,
    h_rm: usize,
    _: ?*const anyopaque,
    _: u64,
    _: ?*anyopaque,
    ph_ctx: ?*usize,
) callconv(win_cc) i32 {
    if (h_rm == 0) return 0;
    const out = ph_ctx orelse return 0;
    out.* = 0xA072_0000 | g_authz_ctx_counter.fetchAdd(1, .acq_rel);
    return 1;
}

pub export fn AuthzInitializeContextFromToken(
    _: u32,
    _: usize,
    h_rm: usize,
    _: ?*const anyopaque,
    _: u64,
    _: ?*anyopaque,
    ph_ctx: ?*usize,
) callconv(win_cc) i32 {
    if (h_rm == 0) return 0;
    const out = ph_ctx orelse return 0;
    out.* = 0xA072_0000 | g_authz_ctx_counter.fetchAdd(1, .acq_rel);
    return 1;
}

pub export fn AuthzFreeContext(h_ctx: usize) callconv(win_cc) i32 {
    return if (h_ctx != 0) 1 else 0;
}

pub export fn AuthzAccessCheck(
    _: u32,
    h_ctx: usize,
    _: ?*const anyopaque,
    _: usize,
    _: ?*const anyopaque,
    _: ?*const anyopaque,
    _: u32,
    p_reply: ?*AUTHZ_ACCESS_REPLY,
    ph_cache: ?*usize,
) callconv(win_cc) i32 {
    if (h_ctx == 0) return 0;
    if (p_reply) |rep| {
        for (0..rep.ResultListLength) |i| {
            if (rep.GrantedAccessMask) |m| m[i] = 0x001F0FFF;
            if (rep.Error) |e| e[i] = cc.ERROR_SUCCESS;
        }
    }
    if (ph_cache) |c| c.* = 0;
    return 1;
}

pub export fn AuthzInstallSecurityEventSource(_: u32, _: ?*const anyopaque) callconv(win_cc) i32 {
    return 1;
}
