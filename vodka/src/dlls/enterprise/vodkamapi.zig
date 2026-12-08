// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE vodkamapi.dll (x86_64, i386, aarch64).
// From-scratch Simple MAPI service provider.

const std = @import("std");
const builtin = @import("builtin");
const ec = @import("enterprise_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = ec.win_cc;
const DllBool = ec.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return ec.dllTrue();
}

pub export fn MAPILogon(_: usize, _: ?[*:0]const u8, _: ?[*:0]const u8, _: u32, _: u32, lplh_session: ?*usize) callconv(win_cc) u32 {
    return ec.mapiLogon(lplh_session);
}

pub export fn MAPILogoff(lh_session: usize, _: usize, _: u32, _: u32) callconv(win_cc) u32 {
    return ec.mapiLogoff(lh_session);
}

pub export fn MAPISendMail(lh_session: usize, _: usize, msg: ?*const anyopaque, _: u32, _: u32) callconv(win_cc) u32 {
    return ec.mapiSendMail(lh_session, msg);
}

pub export fn MAPISendDocuments(_: usize, _: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, _: u32) callconv(win_cc) u32 {
    return ec.MAPI_SUCCESS_SUCCESS;
}

pub export fn MAPISaveMail(_: usize, _: usize, _: ?*const anyopaque, _: u32, _: u32, _: ?[*:0]u8) callconv(win_cc) u32 {
    return ec.MAPI_E_NOT_SUPPORTED;
}

pub export fn MAPIReadMail(_: usize, _: usize, _: ?[*:0]const u8, _: u32, _: u32, pp_msg: ?*?*anyopaque) callconv(win_cc) u32 {
    if (pp_msg) |p| p.* = null;
    return ec.MAPI_E_NO_MESSAGES;
}

pub export fn MAPIFindNext(_: usize, _: usize, _: ?[*:0]const u8, _: ?[*:0]const u8, _: u32, _: u32, _: ?[*:0]u8) callconv(win_cc) u32 {
    return ec.MAPI_E_NO_MESSAGES;
}

pub export fn MAPIDeleteMail(_: usize, _: usize, _: ?[*:0]const u8, _: u32, _: u32) callconv(win_cc) u32 {
    return ec.MAPI_E_NO_MESSAGES;
}

pub export fn MAPIAddress(_: usize, _: usize, _: ?[*:0]const u8, _: u32, _: ?[*:0]const u8, _: u32, _: ?*anyopaque, _: u32, _: u32, count: ?*u32, recips: ?*?*anyopaque) callconv(win_cc) u32 {
    if (count) |c| c.* = 0;
    if (recips) |r| r.* = null;
    return ec.MAPI_E_NOT_SUPPORTED;
}

pub export fn MAPIDetails(_: usize, _: usize, _: ?*anyopaque, _: u32, _: u32) callconv(win_cc) u32 {
    return ec.MAPI_E_NOT_SUPPORTED;
}

pub export fn MAPIResolveName(_: usize, _: usize, _: ?[*:0]const u8, _: u32, _: u32, pp_recip: ?*?*anyopaque) callconv(win_cc) u32 {
    if (pp_recip) |p| p.* = null;
    return ec.MAPI_E_NOT_SUPPORTED;
}
